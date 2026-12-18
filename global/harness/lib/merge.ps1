# Called by the Windows installer with the target lock held.
function Read-HarnessJson([string]$Path) {
    if (-not [IO.File]::Exists($Path)) {
        if ($null -ne (Get-Attributes $Path)) { throw 'Expected a regular hook configuration file.' }
        return [AgentSettings.JsonReader]::Parse('{}')
    }
    if (Test-IsLink $Path) { throw 'Linked hook configuration file.' }
    $encoding = [Text.UTF8Encoding]::new($false, $true)
    return [AgentSettings.JsonReader]::Parse($encoding.GetString([IO.File]::ReadAllBytes($Path)))
}

function Get-HarnessString($Object, [string]$Key) {
    $node = $Object.Get($Key)
    if (-not $node -or $node.Kind -ne 'string') { throw "Expected a string field in hook configuration: $Key" }
    return $node.Text
}

function New-HarnessGroup {
    $group = [AgentSettings.JsonValue]::new('object')
    $group.Set('hooks', [AgentSettings.JsonValue]::new('array'))
    return $group
}

function Get-HarnessInlineEvents([string]$Path) {
    if (-not [IO.File]::Exists($Path)) { return }
    if (Test-IsLink $Path) { throw 'Linked config.toml.' }
    $text = [Text.UTF8Encoding]::new($false, $true).GetString([IO.File]::ReadAllBytes($Path))
    # Reuse the existing validation for the syntax we can safely inspect.
    $null = Get-CodexConfigUpdate $text
    $inRoot = $true
    $inHooks = $false
    $quote = ''
    $depth = 0
    $key = '(?<key>[A-Za-z0-9_-]+|"([^"\\]|\\.)*"|''[^'']*'')'
    foreach ($line in [regex]::Split($text, '\r?\n')) {
        if (-not $quote -and $depth -eq 0) {
            $table = $line.TrimStart().StartsWith('[')
            $prefix = if ($table) { '^\s*\[\[?\s*' } else { '^\s*' }
            $part = [regex]::Match($line, ($prefix + $key))
            if ($part.Success -and ($table -or $inRoot -or $inHooks)) {
                $first = $part.Groups['key'].Value
                if ($first.StartsWith('"')) { $first = [AgentSettings.JsonReader]::Parse($first).Text }
                else { $first = $first.Trim("'") }
                $rest = $line.Substring($part.Length).TrimStart()
                if ($table) {
                    $inRoot = $false
                    $inHooks = $first -ceq 'hooks' -and $rest.StartsWith(']')
                }
                if ($first -ceq 'hooks' -and $rest.StartsWith('.')) {
                    $second = [regex]::Match($rest.Substring(1), ('^\s*' + $key)).Groups['key'].Value
                    if ($second.StartsWith('"')) { $second = [AgentSettings.JsonReader]::Parse($second).Text }
                    else { $second = $second.Trim("'") }
                    if ($second -cne 'state') { if ($second) { $second } else { '*' } }
                } elseif ($first -ceq 'hooks' -and (-not $table -or -not $rest.StartsWith(']'))) {
                    '*'
                } elseif (-not $table -and $inHooks -and $first -cne 'state') {
                    $first
                }
            }
        }
        for ($i = 0; $i -lt $line.Length; $i++) {
            $c = $line[$i]
            $triple = $i + 2 -lt $line.Length -and $line[$i+1] -eq $c -and $line[$i+2] -eq $c
            if ($quote) {
                if ($quote[0] -eq '"' -and $c -eq '\') { $i++; continue }
                if ($c -ne $quote[0]) { continue }
                if ($quote.Length -eq 1) { $quote = '' }
                elseif ($triple) {
                    $i += 2
                    while ($i + 1 -lt $line.Length -and $line[$i+1] -eq $c) { $i++ }
                    $quote = ''
                }
                continue
            }
            if ($c -eq '#') { break }
            if ($c -eq '"' -or $c -eq "'") {
                $quote = [string]$c
                if ($triple) { $quote *= 3; $i += 2 }
            } elseif ($c -eq '[' -or $c -eq '{') { $depth++ }
            elseif ($c -eq ']' -or $c -eq '}') { $depth-- }
        }
    }
}

# Hook commands must not resolve "bash" from PATH: on Windows that can be WSL.
function Get-HarnessGitBash {
    if (Test-Path -LiteralPath 'variable:script:harnessGitBash') { return $script:harnessGitBash }
    $script:harnessGitBash = ''
    $git = Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $git) { return '' }
    $directory = & $git.Source --exec-path 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $directory) { return '' }
    $directory = [IO.Path]::GetFullPath(([string]$directory).Trim())
    while ($directory) {
        $candidate = Join-Path $directory 'bin\bash.exe'
        if ([IO.File]::Exists($candidate)) { break }
        $parent = [IO.Path]::GetDirectoryName($directory)
        $directory = if ($parent -and $parent -ne $directory) { $parent } else { '' }
    }
    $system = [Environment]::GetFolderPath('System')
    if ($directory -and -not $candidate.StartsWith($system, [StringComparison]::OrdinalIgnoreCase)) {
        $script:harnessGitBash = $candidate
    }
    return $script:harnessGitBash
}

function New-HarnessCommand([string]$Script, [string]$Digest, [string]$Event) {
    $quoted = "'" + $Script.Replace("'", "''") + "'"
    $isBash = $Script.EndsWith('.sh', [StringComparison]::OrdinalIgnoreCase)
    $runner = if ($isBash) { '& ' + "'" + (Get-HarnessGitBash).Replace("'", "''") + "'" } else { '&' }
    if ($Tool -eq 'Claude') {
        $scriptText = $runner + ' ' + $quoted + '; exit $LASTEXITCODE'
    } else {
        $failure = if ($Event -ceq 'PreToolUse') { 2 } else { 1 }
        $scriptText = @'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$tmp = $null
try {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('agent-settings-' + [Guid]::NewGuid().ToString('N') + 'EXTENSION')
    [IO.File]::Copy(SOURCE_PATH, $tmp)
    if ((Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ne 'EXPECTED_HASH') { throw 'Digest mismatch.' }
    $code = 0
} catch {
    [Console]::Error.WriteLine('Hook script verification failed. Reinstall and review the hook in Codex.')
    $code = FAILURE_CODE
}
try {
    if ($code -eq 0) {
        RUN_COMMAND $tmp
        $code = $LASTEXITCODE
    }
} finally {
    if ($tmp) { [IO.File]::Delete($tmp) }
}
exit $code
'@
        $extension = if ($isBash) { '.sh' } else { '.ps1' }
        $run = if ($isBash) { $runner } else { '& powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File' }
        $scriptText = $scriptText.Replace('EXPECTED_HASH', $Digest).Replace('FAILURE_CODE', [string]$failure)
        $scriptText = $scriptText.Replace('EXTENSION', $extension).Replace('RUN_COMMAND', $run).Replace('SOURCE_PATH', $quoted)
    }
    $command = 'powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand ' +
        [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($scriptText))
    if ($Tool -eq 'Codex' -or $isBash) {
        # The outer PowerShell otherwise translates a nonzero exit code to 1.
        # In Git Bash the empty variable makes this a plain "exit" with the last status.
        return $command + '; exit $LASTEXITCODE'
    }
    return $command
}

function Get-HarnessGroupSlot($Groups, $Group) {
    if (-not $Groups) { return -1 }
    if ($Groups.Kind -ne 'array') { throw 'Expected a hook group array.' }
    $slot = -1
    for ($i=0; $i -lt $Groups.Items.Count; $i++) {
        if ([AgentSettings.JsonValue]::Same($Groups.Items[$i], $Group)) {
            if ($slot -ge 0) { return -2 }
            $slot = $i
        }
    }
    return $slot
}

function Test-HarnessScriptReference($Events, [string]$File, $OldCommands) {
    $path = Join-Path $hookDirectory $File
    foreach ($groups in $Events.Items) {
        foreach ($group in $groups.Items) {
            $handlers = $group.Get('hooks')
            foreach ($handler in $handlers.Items) {
                $command = $handler.Get('command')
                if (-not $command -or $command.Kind -ne 'string') { continue }
                if ($command.Text.IndexOf($path, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
                foreach ($oldCommand in $OldCommands) {
                    if ($oldCommand -and $command.Text.Contains($oldCommand)) { return $true }
                }
            }
        }
    }
    return $false
}

function Get-HarnessLayout($Incoming, $Current, $Previous, [string[]]$InlineEvents) {
    if ($Incoming.Kind -ne 'object' -or $Current.Kind -ne 'object' -or $Previous.Kind -ne 'object') {
        throw 'Expected user settings, hook declarations and managed state to be objects.'
    }
    $events = @('SessionStart', 'UserPromptSubmit', 'PreToolUse', 'PostToolUse', 'PostToolUseFailure', 'Stop', 'SubagentStart', 'SubagentStop')
    $next = [AgentSettings.JsonValue]::new('object')
    $records = [AgentSettings.JsonValue]::new('array')
    $next.Set('records', $records)
    $desired = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
    $oldFiles = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::OrdinalIgnoreCase)
    $oldCommands = @{}
    $desiredScripts = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::OrdinalIgnoreCase)
    $remainingFiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $protectedFiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $declarations = $Incoming.Get('hooks')
    if ($declarations -and $declarations.Kind -ne 'object') { throw 'Expected a hooks object.' }
    if ($declarations) {
        for ($i=0; $i -lt $declarations.Items.Count; $i++) {
            $event = $declarations.Names[$i]
            if ($event -cnotin $events) { Write-Host "Skipping unsupported hook event: $event"; continue }
            $groups = $declarations.Items[$i]
            if ($groups.Kind -ne 'array') { throw 'Expected a hook group array.' }
            foreach ($group in $groups.Items) {
                if ($group.Kind -ne 'object') { throw 'Expected a hook group object.' }
                $matcher = $group.Get('matcher')
                if ($matcher -and $matcher.Kind -ne 'string') { throw 'Expected a matcher string.' }
                $handlers = $group.Get('hooks')
                if (-not $handlers -or $handlers.Kind -ne 'array') { throw 'Expected a hook handler array.' }
                foreach ($handler in $handlers.Items) {
                    if ((Get-HarnessString $handler 'type') -cne 'command') {
                        Write-Host "Skipping unsupported hook handler in $event"
                        continue
                    }
                    $async = $handler.Get('async')
                    if ($Tool -eq 'Codex' -and $event -ceq 'PreToolUse' -and $async -and $async.Raw -cne 'false') {
                        Write-Host 'Skipping asynchronous Codex PreToolUse hook'
                        continue
                    }
                    $file = Get-HarnessString $handler 'command'
                    if ($file -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*\.(ps1|sh)$' -or
                        $handler.Get('commandWindows') -or $handler.Get('command_windows')) {
                        Write-Host "Skipping invalid hook script in $event"
                        continue
                    }
                    if ($file.EndsWith('.sh') -and -not (Get-HarnessGitBash)) {
                        Write-Host "Skipping bash hook script in ${event}: Git Bash was not found"
                        continue
                    }
                    $sourcePath = Join-Path $hookAssets $file
                    if (-not [IO.File]::Exists($sourcePath) -or (Test-IsLink $sourcePath)) {
                        Write-Host "Skipping missing or linked hook script in $event"
                        continue
                    }
                    $digest = (Get-FileHash -LiteralPath $sourcePath).Hash.ToLowerInvariant()
                    $matcherText = if ($matcher) { [AgentSettings.JsonValue]::Quote($matcher.Text) } else { 'null' }
                    $id = [AgentSettings.JsonValue]::Quote($event) + ':' + $matcherText + ':' + [AgentSettings.JsonValue]::Quote($file)
                    if ($desired.Contains($id)) { throw 'Repeated repository hook identity.' }
                    $command = New-HarnessCommand (Join-Path $hookDirectory $file) $digest $event
                    $handler.Set('command', [AgentSettings.JsonValue]::String($command))
                    $rendered = New-HarnessGroup
                    if ($matcher) { $rendered.Set('matcher', $matcher) }
                    $rendered.Get('hooks').Items.Add($handler)
                    $record = [AgentSettings.JsonValue]::new('object')
                    $record.Set('id', [AgentSettings.JsonValue]::String($id))
                    $record.Set('event', [AgentSettings.JsonValue]::String($event))
                    $record.Set('file', [AgentSettings.JsonValue]::String($file))
                    $record.Set('digest', [AgentSettings.JsonValue]::String($digest))
                    $record.Set('group', $rendered)
                    $desired.Add($id, $record)
                }
            }
        }
    }
    $userHooks = $Current.Get('hooks')
    if ($userHooks -and $userHooks.Kind -ne 'object') { throw 'Invalid user hooks declaration.' }
    if (-not $userHooks) { $userHooks = [AgentSettings.JsonValue]::new('object') }
    $oldRecords = $Previous.Get('records')
    if ($oldRecords -and $oldRecords.Kind -ne 'array') { throw 'Invalid managed hook state.' }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    if ($oldRecords) {
        foreach ($old in $oldRecords.Items) {
            $id = Get-HarnessString $old 'id'
            $event = Get-HarnessString $old 'event'
            $file = Get-HarnessString $old 'file'
            $digest = Get-HarnessString $old 'digest'
            if ($event -cnotin $events -or $file -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*\.(ps1|sh)$' -or
                $digest -notmatch '^[a-f0-9]{64}$' -or -not $seen.Add($id)) { throw 'Invalid managed hook state.' }
            if ($oldFiles.ContainsKey($file) -and $oldFiles[$file] -cne $digest) { throw 'Inconsistent managed hook state.' }
            $oldFiles[$file] = $digest
            $oldHandlers = $old.Get('group').Get('hooks')
            if ($oldHandlers -and $oldHandlers.Items.Count) {
                if (-not $oldCommands.ContainsKey($file)) { $oldCommands[$file] = [Collections.Generic.List[string]]::new() }
                $oldCommands[$file].Add((Get-HarnessString $oldHandlers.Items[0] 'command'))
            }
            $groups = $userHooks.Get($event)
            $slot = Get-HarnessGroupSlot $groups ($old.Get('group'))
            if ($slot -lt 0) {
                Write-Host "Preserved a changed or ambiguous user hook in $event"
                $null = $protectedFiles.Add($file)
                $records.Items.Add($old)
                continue
            }
            if ($desired.Contains($id)) {
                $new = $desired[$id]
                if (-not [AgentSettings.JsonValue]::Same($old.Get('group'), $new.Get('group'))) {
                    if ($Tool -eq 'Codex' -and ($event -cin $InlineEvents -or '*' -in $InlineEvents)) {
                        throw "Could not separate a managed hook from an inline Codex hook in $event"
                    }
                    $groups.Items[$slot] = $new.Get('group')
                }
                $records.Items.Add($new)
                $desiredScripts[$file] = Get-HarnessString $new 'digest'
            } else {
                if ($Tool -eq 'Codex' -and $slot -lt $groups.Items.Count - 1) {
                    $groups.Items[$slot] = New-HarnessGroup
                } else { $groups.Items.RemoveAt($slot) }
                Write-Host "Removing managed hook in $event"
            }
        }
    }
    foreach ($id in $desired.Keys) {
        if ($seen.Contains($id)) { continue }
        $new = $desired[$id]
        $event = Get-HarnessString $new 'event'
        $groups = $userHooks.Get($event)
        if ((Get-HarnessGroupSlot $groups ($new.Get('group'))) -ne -1) {
            Write-Host "Preserved an existing equivalent hook in $event"
            continue
        }
        if ($Tool -eq 'Codex' -and ($event -cin $InlineEvents -or '*' -in $InlineEvents)) {
            throw "Could not separate a managed hook from an inline Codex hook in $event"
        }
        if (-not $groups) {
            $groups = [AgentSettings.JsonValue]::new('array')
            $userHooks.Set($event, $groups)
        }
        $groups.Items.Add($new.Get('group'))
        $records.Items.Add($new)
        $desiredScripts[(Get-HarnessString $new 'file')] = Get-HarnessString $new 'digest'
        Write-Host "Adding managed hook in $event"
    }
    if ($userHooks.Items.Count) { $Current.Set('hooks', $userHooks) }
    foreach ($record in $records.Items) { $null = $remainingFiles.Add((Get-HarnessString $record 'file')) }
    $removals = @{}
    foreach ($file in $protectedFiles) {
        if ($desiredScripts.ContainsKey($file) -and $desiredScripts[$file] -cne $oldFiles[$file]) {
            throw "A user-edited hook shares the script being updated: $file"
        }
    }
    foreach ($file in $oldFiles.Keys) {
        if (-not $remainingFiles.Contains($file) -and -not $InlineEvents.Count -and
            -not (Test-HarnessScriptReference $userHooks $file $oldCommands[$file])) {
            $removals[$file] = $oldFiles[$file]
        }
    }
    return @{ State = $next; Install = $desiredScripts; Previous = $oldFiles; Remove = $removals }
}
