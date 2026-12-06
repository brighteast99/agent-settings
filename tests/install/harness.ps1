# Keep fixtures in sync with harness.sh.
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$fixtures = Join-Path $root 'tests/install/fixtures/harness'
. (Join-Path $root 'global/harness/lib/json.ps1')

$value = [AgentSettings.JsonReader]::Parse([IO.File]::ReadAllText((Join-Path $fixtures 'preserve.json')))
if ($value.Get('hooks').Kind -ne 'object') { throw 'Escaped key was lost.' }
if ($value.Get('arbitrary').Raw -cne '9007199254740993') { throw 'Original number was lost.' }
$nested = $value.Get('Arbitrary')
if ($nested.Get('Name').Text -cne 'first' -or $nested.Get('name').Text -cne 'second') { throw 'Ordinal keys were merged.' }
if (-not [AgentSettings.JsonValue]::Same($value, [AgentSettings.JsonReader]::Parse($value.Encode()))) { throw 'Round trip changed the JSON.' }
foreach ($name in 'duplicate.json', 'invalid.json') {
    $failed = $false
    try { $null = [AgentSettings.JsonReader]::Parse([IO.File]::ReadAllText((Join-Path $fixtures $name))) }
    catch { if ($_.Exception.Message -notmatch 'Invalid JSON') { throw }; $failed = $true }
    if (-not $failed) { throw "Accepted invalid fixture: $name" }
}
Write-Host 'PASS harness JSON fixtures'

function Clear-HarnessFixture([string]$Path) {
    $attrs = [IO.File]::GetAttributes($Path)
    if ($attrs -band [IO.FileAttributes]::Directory) {
        if (-not ($attrs -band [IO.FileAttributes]::ReparsePoint)) {
            foreach ($child in [IO.Directory]::EnumerateFileSystemEntries($Path)) { Clear-HarnessFixture $child }
        }
        [IO.Directory]::Delete($Path)
    } else { [IO.File]::Delete($Path) }
}

$temp = Join-Path ([IO.Path]::GetTempPath()) ('harness-test-' + [Guid]::NewGuid().ToString('N'))
$repo = Join-Path $temp ('repo ' + [char]0xD55C)
$claude = Join-Path $temp 'claude home'
$codex = Join-Path $temp ("codex 'home' & " + [char]0xD55C)
try {
    $assets = Join-Path $repo 'global/harness/scripts'
    [void][IO.Directory]::CreateDirectory($assets)
    [void][IO.Directory]::CreateDirectory($claude)
    $local = Join-Path $claude 'settings.json'
    Copy-Item -LiteralPath (Join-Path $fixtures 'preserve.json') -Destination $local
    Copy-Item -LiteralPath (Join-Path $root 'install.ps1') -Destination (Join-Path $repo 'install.ps1')
    Copy-Item -LiteralPath (Join-Path $root 'global/settings.json') -Destination (Join-Path $repo 'global/settings.json')
    Copy-Item -LiteralPath (Join-Path $root 'global/harness/lib') -Destination (Join-Path $repo 'global/harness/lib') -Recurse
    $installer = Join-Path $repo 'install.ps1'
    $legacy = Join-Path $temp 'old claude home'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Claude -Target $legacy
    if ($LASTEXITCODE -ne 0) { throw 'Could not install the pre-harness settings fixture.' }
    $repoSettings = Join-Path $repo 'global/settings.json'
    $originalPayload = [IO.File]::ReadAllText($repoSettings)
    $sample = Join-Path $assets 'sample.ps1'
    [IO.File]::WriteAllText($sample, 'Write-Output "harness fixture"')
    $codexManifest = Join-Path $repo 'global/harness/codex.windows.json'
    $unsupported = [IO.File]::ReadAllText((Join-Path $fixtures 'unsupported.json')).Replace('.EXT', '.ps1')
    [IO.File]::WriteAllText($codexManifest, $unsupported)
    $skipped = Join-Path $temp 'unsupported'
    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $skipped | Out-String
    if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath (Join-Path $skipped 'hooks.json')) -or
        $output -notmatch 'Skipping unsupported hook event: SessionEnd' -or $output -notmatch 'Skipping unsupported hook handler' -or
        $output -notmatch 'Skipping invalid hook script' -or $output -notmatch 'Skipping missing or linked hook script' -or
        $output -notmatch 'Skipping asynchronous Codex PreToolUse hook') { throw 'Unsupported hooks were not skipped.' }
    $declaration = '{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"sample.ps1"}]}]}}'
    foreach ($name in 'claude','codex') {
        [IO.File]::WriteAllText((Join-Path $repo "global/harness/$name.windows.json"), $declaration)
    }
    $preview = Join-Path $temp 'dry-run'
    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $preview -DryRun | Out-String
    if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath $preview) -or $output -notmatch 'Adding managed hook in PreToolUse') {
        throw 'Hook dry-run did not report its plan without writing.'
    }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Claude -Target $legacy
    $legacySettings = Get-Item -LiteralPath (Join-Path $legacy 'settings.json') -Force
    if ($LASTEXITCODE -ne 0 -or $legacySettings.LinkType -or [IO.File]::ReadAllText($repoSettings) -cne $originalPayload) {
        throw 'Migration did not preserve the payload while producing an independent user file.'
    }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Claude -Target $claude
    if ($LASTEXITCODE -ne 0 -or (Get-Content -Raw -LiteralPath $local) -notmatch '9007199254740993') {
        throw 'Claude Code hook install did not preserve the user settings.'
    }
    if ((Get-Content -Raw -LiteralPath $local) -notmatch '"personal-model":\{"effortLevel":"low"\}') {
        throw 'An unrelated model setting was lost.'
    }
    [void][IO.Directory]::CreateDirectory($codex)
    $codexConfig = Join-Path $codex 'config.toml'
    Copy-Item -LiteralPath (Join-Path $fixtures 'with-inline-hooks.toml') -Destination $codexConfig
    $configBefore = [IO.File]::ReadAllText($codexConfig)
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $codex
    if ($LASTEXITCODE -ne 0) { throw 'Codex hook install failed.' }
    if ([IO.File]::ReadAllText($codexConfig) -cne $configBefore) { throw 'Inline Codex hooks or trust state changed.' }
    $hookFile = Join-Path $codex 'hooks.json'
    $originalHooks = [IO.File]::ReadAllText($hookFile)
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $codex
    if ($LASTEXITCODE -ne 0 -or [IO.File]::ReadAllText($hookFile) -cne $originalHooks) {
        throw 'A repeated install changed the user hook declaration.'
    }
    $installedScript = Join-Path $codex 'hooks/agent-settings/sample.ps1'
    [IO.File]::Delete($installedScript)
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $codex
    if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($installedScript) -or [IO.File]::ReadAllText($hookFile) -cne $originalHooks) {
        throw 'Reinstall did not restore a missing managed script.'
    }
    $invalidTarget = Join-Path $temp 'invalid'
    [void][IO.Directory]::CreateDirectory($invalidTarget)
    $invalidHooks = Join-Path $invalidTarget 'hooks.json'
    $duplicates = [IO.File]::ReadAllText((Join-Path $fixtures 'duplicate.json'))
    [IO.File]::WriteAllText($invalidHooks, $duplicates)
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $invalidTarget
    if ($LASTEXITCODE -eq 0 -or [IO.File]::ReadAllText($invalidHooks) -cne $duplicates) {
        throw 'Ambiguous JSON was accepted or modified.'
    }
    $cfg = [AgentSettings.JsonReader]::Parse($originalHooks)
    $command = $cfg.Get('hooks').Get('PreToolUse').Items[0].Get('hooks').Items[0].Get('command').Text
    $run = & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $command
    if ($LASTEXITCODE -ne 0 -or $run -ne 'harness fixture') { throw 'Generated hook command failed.' }
    [IO.File]::WriteAllText($sample, 'Write-Output "changed harness"')
    $ErrorActionPreference = 'Continue'
    try {
        $run = & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $command 2>&1 | Out-String
        if ($LASTEXITCODE -ne 2 -or $run -match 'changed harness') { throw 'Changed script was not blocked.' }
    } finally { $ErrorActionPreference = 'Stop' }
    foreach ($interruption in 'harness-after-scripts', 'harness-after-declaration', 'harness-before-cleanup') {
        $destination = Join-Path $temp $interruption
        $savedFaults = $env:AGENT_SETTINGS_TEST_FAULTS
        try {
            $env:AGENT_SETTINGS_TEST_FAULTS = $interruption
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $destination
            if ($LASTEXITCODE -eq 0) { throw "Expected interruption at $interruption" }
        } finally { $env:AGENT_SETTINGS_TEST_FAULTS = $savedFaults }
        $journal = Join-Path $destination '.agent-settings-harness-pending.json'
        if (-not (Test-Path -LiteralPath $journal)) { throw 'Missing hook recovery record.' }
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $destination
        if ($LASTEXITCODE -ne 0 -or (Test-Path -LiteralPath $journal)) { throw "Recovery failed after $interruption" }
        if (-not (Test-Path -LiteralPath (Join-Path $destination '.agent-settings-harness.json'))) {
            throw 'Recovery lost hook ownership.'
        }
    }
    $reuse = Join-Path $temp 'personal-reuse'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $reuse
    if ($LASTEXITCODE -ne 0) { throw 'Could not prepare the personal hook fixture.' }
    $reuseConfig = Join-Path $reuse 'hooks.json'
    $personalConfig = [AgentSettings.JsonReader]::Parse([IO.File]::ReadAllText($reuseConfig))
    $groups = $personalConfig.Get('hooks').Get('PreToolUse')
    $personal = [AgentSettings.JsonReader]::Parse($groups.Items[0].Encode())
    $personal.Set('matcher', [AgentSettings.JsonValue]::String('personal'))
    $groups.Items.Add($personal)
    [IO.File]::WriteAllText($reuseConfig, $personalConfig.Encode())
    [IO.File]::WriteAllText($codexManifest, '{"hooks":{}}')
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $reuse
    if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists((Join-Path $reuse 'hooks/agent-settings/sample.ps1')) -or
        [IO.File]::ReadAllText($reuseConfig) -notmatch '"matcher":"personal"') {
        throw 'Removing a managed declaration broke a personal hook that reuses its script.'
    }
    Write-Host 'PASS harness managed settings smoke test'

    # Every top-level payload key except hooks is a managed key of a regular Claude Code settings file.
    [IO.File]::WriteAllText($repoSettings, '{"outputStyle":"style","attribution":{"commit":"","pr":"","sessionUrl":false},"extraText":"repo","hooks":{"Stop":[{"hooks":[{"type":"command","command":"payload-only.ps1"}]}]}}')
    $keys = Join-Path $temp 'claude keys'
    [void][IO.Directory]::CreateDirectory($keys)
    $keySettings = Join-Path $keys 'settings.json'
    $keysBefore = '{"attribution":false,"extraText":"mine","personal":{"keep":true},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"mine.ps1"}]}]}}'
    [IO.File]::WriteAllText($keySettings, $keysBefore)
    [IO.File]::WriteAllText((Join-Path $keys '.credentials.json'), 'secret')
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Claude -Target $keys | Out-Null
    $keysCode = $LASTEXITCODE
    $after = [IO.File]::ReadAllText($keySettings)
    $backup = Get-ChildItem -LiteralPath $keys -Recurse -Force -Filter 'settings.json' |
        Where-Object { $_.FullName -like '*agent-settings-backups*' } | Select-Object -First 1
    if ($keysCode -ne 0 -or
        $after -notmatch '"attribution":\{"commit":"","pr":"","sessionUrl":false\}' -or
        $after -notmatch '"extraText":"repo"' -or $after -notmatch '"outputStyle":"style"' -or
        $after -notmatch '"personal":\{"keep":true\}' -or $after -notmatch 'mine\.ps1' -or $after -match 'payload-only' -or
        -not $backup -or [IO.File]::ReadAllText($backup.FullName) -cne $keysBefore -or
        [IO.File]::ReadAllText((Join-Path $keys '.credentials.json')) -cne 'secret') {
        throw 'Claude Code managed keys were not applied from every payload key.'
    }
    [IO.File]::WriteAllText($repoSettings, $originalPayload)
    Write-Host 'PASS harness Claude Code managed keys'

    # Bash hooks on Windows run through Git Bash; new events are registered like the others.
    $bashSample = Join-Path $assets 'sample.sh'
    [IO.File]::WriteAllText($bashSample, "input=`$(cat)`nprintf 'bash:%s\n' `"`$input`"`nexit 3`n")
    $psHandler = '[{"hooks":[{"type":"command","command":"sample.ps1"}]}]'
    $bashDeclaration = '{"hooks":{"UserPromptSubmit":' + $psHandler + ',"SubagentStart":' + $psHandler +
        ',"SubagentStop":' + $psHandler + ',"PreToolUse":[{"hooks":[{"type":"command","command":"sample.sh"}]}]}}'
    foreach ($name in 'claude','codex') {
        [IO.File]::WriteAllText((Join-Path $repo "global/harness/$name.windows.json"), $bashDeclaration)
    }
    foreach ($tool in 'Claude','Codex') {
        $destination = Join-Path $temp "bash-$tool"
        $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool $tool -Target $destination | Out-String
        if ($LASTEXITCODE -ne 0 -or $output -match 'Skipping') { throw "Bash or new-event hooks were skipped for ${tool}:`n$output" }
        $file = if ($tool -eq 'Claude') { 'settings.json' } else { 'hooks.json' }
        $cfg = [AgentSettings.JsonReader]::Parse([IO.File]::ReadAllText((Join-Path $destination $file)))
        foreach ($event in 'UserPromptSubmit','SubagentStart','SubagentStop') {
            if (-not $cfg.Get('hooks').Get($event)) { throw "Missing $event hook for $tool." }
        }
        $command = $cfg.Get('hooks').Get('PreToolUse').Items[0].Get('hooks').Items[0].Get('command').Text
        $ErrorActionPreference = 'Continue'
        try {
            $run = '{"probe":1}' | & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $command 2>&1 | Out-String
            $code = $LASTEXITCODE
        } finally { $ErrorActionPreference = 'Stop' }
        if ($code -ne 3 -or $run -notmatch 'bash:\S*\{"probe":1\}') {
            throw "Git Bash hook did not receive its input and exit code for ${tool} (exit $code):`n$run"
        }
        if ($tool -eq 'Claude') {
            # Claude Code runs hook commands in Git Bash when it is installed.
            $gitBash = Join-Path (Split-Path -Parent (Split-Path -Parent (Get-Command git.exe).Source)) 'bin\bash.exe'
            $ErrorActionPreference = 'Continue'
            try {
                $run = '{"probe":1}' | & $gitBash -c $command 2>&1 | Out-String
                $code = $LASTEXITCODE
            } finally { $ErrorActionPreference = 'Stop' }
            if ($code -ne 3 -or $run -notmatch 'bash:\S*\{"probe":1\}') {
                throw "The Claude Code hook command failed in Git Bash (exit $code):`n$run"
            }
        }
    }
    [IO.File]::WriteAllText($bashSample, "printf 'changed bash\n'`n")
    $ErrorActionPreference = 'Continue'
    try {
        $run = '{}' | & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command $command 2>&1 | Out-String
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = 'Stop' }
    if ($code -ne 2 -or $run -match 'changed bash') { throw 'A changed Codex bash script was not blocked.' }
    $savedPath = $env:PATH
    try {
        # Leave System32 on PATH so that the WSL bash.exe stays reachable by name.
        $env:PATH = [Environment]::GetFolderPath('System') + ';' + (Split-Path -Parent (Get-Command powershell.exe).Source)
        $destination = Join-Path $temp 'no-git-bash'
        $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Tool Codex -Target $destination | Out-String
        $code = $LASTEXITCODE
    } finally { $env:PATH = $savedPath }
    $cfg = [AgentSettings.JsonReader]::Parse([IO.File]::ReadAllText((Join-Path $destination 'hooks.json')))
    if ($code -ne 0 -or $output -notmatch 'Skipping bash hook script in PreToolUse: Git Bash was not found' -or
        $cfg.Get('hooks').Get('PreToolUse') -or -not $cfg.Get('hooks').Get('UserPromptSubmit')) {
        throw 'A bash hook was registered without Git Bash.'
    }
    Write-Host 'PASS harness Git Bash hooks and new events'
} finally { if ([IO.Directory]::Exists($temp)) { Clear-HarnessFixture $temp } }
