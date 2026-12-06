# Local transaction state never includes the contents of user settings.
function Get-HarnessStamp([string]$Path) {
    $attr = Get-Attributes $Path
    if ($null -eq $attr) { return 'missing' }
    if ($attr -band [IO.FileAttributes]::Directory) { throw 'Expected a hook configuration file.' }
    $digest = (Get-FileHashString $Path).ToLowerInvariant()
    if (Test-IsLink $Path) {
        return 'link:' + (Get-LinkInfo $Path).Target + ':' + $digest
    }
    return 'file:' + $digest
}

function Get-HarnessTextHash([string]$Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Set-HarnessFile([string]$Path, [string]$Text, [string]$Expected, [string]$Backup) {
    $temp = Join-Path (Split-Path -Parent $Path) ('.hook-write-' + [Guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::WriteAllText($temp, $Text, [Text.UTF8Encoding]::new($false))
        if ((Get-HarnessStamp $Path) -cne $Expected) { throw 'Settings changed during installation. Rerun the installer.' }
        if ($Backup) {
            [IO.File]::Copy($Path, $Backup)
            if ((Get-HarnessStamp $Path) -cne $Expected) { throw 'Settings changed while backing up. Rerun the installer.' }
        }
        if (-not [AgentSettings.Native]::MoveFileEx($temp, $Path, 9)) {
            throw 'Could not safely replace the hook configuration entry.'
        }
    } finally { [IO.File]::Delete($temp) }
}

function Test-HarnessAsset([string]$Name, [string]$Expected, [bool]$AllowCurrent, [string]$Desired) {
    $output = Join-Path $hookDirectory $Name
    $source = Join-Path $hookAssets $Name
    $state = Get-Attributes $output
    if ($null -eq $state) { return $true }
    if ($state -band [IO.FileAttributes]::Directory -or (-not $Expected -and -not $AllowCurrent)) { return $false }
    if (Test-IsLink $output) {
        return (Get-NormalizedPath (Get-LinkInfo $output).Target) -eq (Get-NormalizedPath $source)
    }
    $actual = (Get-FileHashString $output).ToLowerInvariant()
    return $actual -ceq $Expected -or ($AllowCurrent -and $actual -ceq $Desired)
}

function Set-HarnessAsset([string]$Name, [string]$Digest) {
    $output = Join-Path $hookDirectory $Name
    $source = Join-Path $hookAssets $Name
    if ((Get-FileHashString $source).ToLowerInvariant() -cne $Digest) { throw 'Hook source changed during installation.' }
    if ((Get-Attributes $output) -and (Get-FileHashString $output).ToLowerInvariant() -ceq $Digest) { return }
    $temp = Join-Path $hookDirectory ('.hook-write-' + [Guid]::NewGuid().ToString('N'))
    try {
        $null = New-ManagedItem "hooks/agent-settings/$Name" $source $temp $false
        if (-not [AgentSettings.Native]::MoveFileEx($temp, $output, 9)) { throw "Could not apply hook script: $Name" }
    } finally { [IO.File]::Delete($temp) }
}

function Complete-HarnessTransaction($Transaction) {
    if ($Transaction.StateText) {
        Set-HarnessFile $statePath $Transaction.StateText (Get-HarnessStamp $statePath) ''
    }
    if ($Faults -contains 'harness-before-cleanup') { throw 'Injected hook installation interruption.' }
    foreach ($item in $Transaction.Removals) {
        if (-not $item) { continue }
        $file = [string]$item.File
        $digest = [string]$item.Digest
        if ($file -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]*\.(ps1|sh)$' -or $digest -notmatch '^[a-f0-9]{64}$') {
            throw 'Invalid hook recovery record.'
        }
        $path = Join-Path $hookDirectory $file
        if ($null -ne (Get-Attributes $path) -and (Test-HarnessAsset $file $digest $false '')) {
            [IO.File]::Delete($path)
        }
    }
    [IO.File]::Delete($journalPath)
}

function Merge-HarnessLegacyValue($TargetObject, [string]$Name, $SourceValue) {
    $prior = $TargetObject.Get($Name)
    if ($SourceValue.Kind -ne 'object' -or -not $prior -or $prior.Kind -ne 'object') {
        $TargetObject.Set($Name, $SourceValue)
        return
    }
    for ($i=0; $i -lt $SourceValue.Items.Count; $i++) {
        Merge-HarnessLegacyValue $prior $SourceValue.Names[$i] $SourceValue.Items[$i]
    }
}

function Sync-Harness {
    $source = Join-Path $Payload 'harness'
    $manifestPath = Join-Path $source ($Tool.ToLowerInvariant() + '.windows.json')
    $statePath = Join-Path $Target '.agent-settings-harness.json'
    $journalPath = Join-Path $Target '.agent-settings-harness-pending.json'
    if ($null -eq (Get-Attributes $manifestPath) -and $null -eq (Get-Attributes $statePath) -and
        $null -eq (Get-Attributes $journalPath)) { return $false }

    $hookAssets = Join-Path $source 'scripts'
    $hookDirectory = Join-Path $Target 'hooks/agent-settings'
    foreach ($path in $hookAssets, $hookDirectory, (Split-Path -Parent $hookDirectory), $statePath, $journalPath) {
        if (Test-IsLink $path) { throw 'Linked hook asset or state path.' }
    }
    $name = if ($Tool -eq 'Claude') { 'settings.json' } else { 'hooks.json' }
    $settings = Join-Path $Target $name
    $basePath = Join-Path $Payload 'settings.json'
    if (Test-IsLink $settings) {
        if ($Tool -ne 'Claude' -or (Get-NormalizedPath (Get-LinkInfo $settings).Target) -ne (Get-NormalizedPath $basePath)) {
            throw 'Existing settings link is not owned by this clone.'
        }
    }
    $before = Get-HarnessStamp $settings
    $pending = $null
    if ([IO.File]::Exists($journalPath)) {
        if ($DryRun) { throw 'Previous hook installation needs recovery. Rerun without -DryRun.' }
        $pending = ConvertFrom-Json ([IO.File]::ReadAllText($journalPath))
        if ($before -ceq $pending.After -and $pending.Prepared) {
            Complete-HarnessTransaction $pending
            $pending = $null
        } elseif ($before -cne $pending.Before) {
            throw 'User settings changed after an interrupted installation.'
        }
    }

    $old = if ($before.StartsWith('link:')) { Read-HarnessJson $basePath } else { Read-HarnessJson $settings }
    $current = [AgentSettings.JsonReader]::Parse($old.Encode())
    $state = Read-HarnessJson $statePath
    $inline = @()
    if ($Tool -eq 'Codex') { $inline = @(Get-HarnessInlineEvents (Join-Path $Target 'config.toml')) }
    $layout = Get-HarnessLayout (Read-HarnessJson $manifestPath) $current $state $inline
    if ($Tool -eq 'Claude') {
        $base = Read-HarnessJson $basePath
        if ($base.Kind -ne 'object') { throw 'Expected a Claude Code payload settings object.' }
        for ($i=0; $i -lt $base.Items.Count; $i++) {
            # Every payload key is managed except the hook declaration, which the hook records own.
            if ($base.Names[$i] -cne 'hooks') {
                Merge-HarnessLegacyValue $current $base.Names[$i] $base.Items[$i]
            }
        }
    }
    $changeState = ($layout.State.Get('records').Items.Count -or $state.Get('records')) -and
        -not [AgentSettings.JsonValue]::Same($state,$layout.State)
    $changeSettings = -not [AgentSettings.JsonValue]::Same($old,$current) -or ($changeState -and $before.StartsWith('link:'))
    $missingScript = $false
    $scriptPlan = foreach ($file in $layout.Install.Keys) {
        $previous = if ($layout.Previous.ContainsKey($file)) { $layout.Previous[$file] } else { '' }
        $digest = $layout.Install[$file]
        if (-not (Test-HarnessAsset $file $previous ($null -ne $pending) $digest)) { throw "Hook script conflict: $file" }
        if ($null -eq (Get-Attributes (Join-Path $hookDirectory $file))) { $missingScript = $true }
        [pscustomobject]@{ File=$file; Digest=$digest; Previous=$previous }
    }
    if (-not $changeState -and -not $changeSettings -and -not $pending -and -not $missingScript) {
        Add-Result unchanged $name harness
        return $true
    }
    if ($DryRun) {
        Add-Result 'would-update' $name harness
        return $true
    }

    $text = $current.Encode() + "`n"
    $after = if ($changeSettings) { 'file:' + (Get-HarnessTextHash $text) } else { $before }
    if ($pending -and $pending.After -cne $after) { throw 'Repository or user settings changed during interrupted installation.' }
    if (-not $pending) {
        $removals = foreach ($file in $layout.Remove.Keys) { [pscustomobject]@{ File=$file; Digest=$layout.Remove[$file] } }
        $stateText = if ($changeState) { $layout.State.Encode() + "`n" } else { '' }
        $pending = [pscustomobject]@{ Before=$before; After=$after; Prepared=$false; StateText=$stateText; Removals=@($removals) }
        Set-HarnessFile $journalPath (ConvertTo-Json $pending -Depth 4 -Compress) missing ''
    }
    foreach ($item in $scriptPlan) {
        Set-HarnessAsset $item.File $item.Digest
    }
    if ($Faults -contains 'harness-after-scripts') { throw 'Injected hook installation interruption.' }
    $pending.Prepared = $true
    Set-HarnessFile $journalPath (ConvertTo-Json $pending -Depth 4 -Compress) (Get-HarnessStamp $journalPath) ''
    if ($changeSettings) {
        $backup = if ($before -ne 'missing') { Join-Path (Get-BackupRoot) $name } else { '' }
        Set-HarnessFile $settings $text $before $backup
        Add-Result 'updated' $name harness
    }
    if ($Faults -contains 'harness-after-declaration') { throw 'Injected hook installation interruption.' }
    Complete-HarnessTransaction $pending
    return $true
}
