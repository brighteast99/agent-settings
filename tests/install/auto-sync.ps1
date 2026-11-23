# Integration checks using disposable Git repositories and installation targets.
$ErrorActionPreference = 'Stop'
$sourceRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$base = Join-Path ([IO.Path]::GetTempPath()) ('agent-settings-auto-sync-test-' + [guid]::NewGuid().ToString('N'))
$repo = Join-Path $base ('repo ' + [char]0xD55C)
$remote = Join-Path $base 'origin'
$target = Join-Path $base 'claude home'
$codex = Join-Path $base 'codex home'
$skills = Join-Path $base ('skills ' + [char]0xD55C)

function Assert-Test([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}

function Run-Git {
    $ErrorActionPreference = 'Continue'
    $result = & git @args 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { throw ($result -join "`n") }
    return ($result -join "`n")
}

function Add-Skill([string]$Root, [string]$Name) {
    $path = Join-Path $Root "global/skills/$Name"
    [void][IO.Directory]::CreateDirectory($path)
    [IO.File]::WriteAllText((Join-Path $path 'SKILL.md'), "skill $Name")
    $null = Run-Git -C $Root add global
}

function Clear-Fixture([string]$Path) {
    $attributes = [IO.File]::GetAttributes($Path)
    if ($attributes -band [IO.FileAttributes]::Directory) {
        if (-not ($attributes -band [IO.FileAttributes]::ReparsePoint)) {
            foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($Path)) { Clear-Fixture $entry }
        }
        [IO.Directory]::Delete($Path)
    } else {
        if ($attributes -band [IO.FileAttributes]::ReadOnly) { [IO.File]::SetAttributes($Path, [IO.FileAttributes]::Normal) }
        [IO.File]::Delete($Path)
    }
}

try {
    [void][IO.Directory]::CreateDirectory((Join-Path $repo 'global'))
    [void][IO.Directory]::CreateDirectory((Join-Path $repo 'scripts'))
    foreach ($rel in 'install.ps1', 'scripts/auto-sync.ps1', 'scripts/auto-sync-hook.sh') {
        Copy-Item -LiteralPath (Join-Path $sourceRoot $rel) -Destination (Join-Path $repo $rel)
    }
    [IO.File]::WriteAllText((Join-Path $repo 'global/settings.json'), '{}')
    [IO.File]::WriteAllText((Join-Path $repo 'global/AGENTS.md'), 'test instructions')
    $null = Run-Git init -qb main $repo
    $null = Run-Git -C $repo config user.name Fixture
    $null = Run-Git -C $repo config user.email fixture@example.invalid
    $null = Run-Git -C $repo config commit.gpgsign false
    $null = Run-Git -C $repo add .
    $null = Run-Git -C $repo commit -qm initial
    $null = Run-Git clone -q $repo $remote
    $null = Run-Git -C $remote config user.name Fixture
    $null = Run-Git -C $remote config user.email fixture@example.invalid
    $null = Run-Git -C $remote config commit.gpgsign false
    $null = Run-Git -C $repo remote add origin $remote
    $null = Run-Git -C $repo config branch.main.remote origin
    $null = Run-Git -C $repo config branch.main.merge refs/heads/main

    $manage = Join-Path $repo 'scripts/auto-sync.ps1'
    $install = Join-Path $repo 'install.ps1'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $manage Enable -Tool Claude -Target $target
    Assert-Test ($LASTEXITCODE -eq 0 -and -not (Test-Path -LiteralPath $target)) 'Registration must not install files.'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $install -Tool Codex -Target $codex -SkillsTarget $skills -EnableAutoSync
    Assert-Test ($LASTEXITCODE -eq 0 -and (Test-Path (Join-Path $codex 'config.toml'))) 'Installation and registration failed.'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $manage Enable -Tool Codex -Target $codex -SkillsTarget $skills
    Assert-Test ($LASTEXITCODE -eq 0) 'Re-registration failed.'

    Add-Skill $remote ff
    $null = Run-Git -C $remote commit -qm upstream
    $out = Run-Git -C $repo pull --ff-only
    Assert-Test ([regex]::Matches($out, 'auto-sync: installing').Count -eq 2) "Expected two automatic installations. $out"
    Assert-Test (Test-Path (Join-Path $target 'skills/ff/SKILL.md')) 'Claude skill missing.'
    Assert-Test (Test-Path (Join-Path $skills 'ff/SKILL.md')) 'Codex skill missing.'
    $out = Run-Git -C $repo pull --ff-only
    Assert-Test ($out -notmatch 'auto-sync: installing') 'No-op pull ran the installer.'

    $null = Run-Git -C $repo switch -qc feature
    Add-Skill $repo squash
    $null = Run-Git -C $repo commit -qm feature
    $null = Run-Git -C $repo switch -q main
    $out = Run-Git -C $repo merge --squash feature
    Assert-Test (-not (Test-Path (Join-Path $skills 'squash'))) 'Staged squash must not install.'
    $out = Run-Git -C $repo commit -qm squash
    Assert-Test ([regex]::Matches($out, 'auto-sync: installing').Count -eq 2) "Expected the squash commit to install both tools. $out"

    $null = Run-Git -C $remote fetch -q $repo main
    $null = Run-Git -C $remote merge -q --ff-only FETCH_HEAD
    [IO.File]::WriteAllText((Join-Path $repo 'equivalent'), 'shared')
    [IO.File]::WriteAllText((Join-Path $remote 'equivalent'), 'shared')
    $null = Run-Git -C $repo add equivalent
    $null = Run-Git -C $repo commit -qm local-equivalent
    $null = Run-Git -C $remote add equivalent
    $null = Run-Git -C $remote commit -qm remote-equivalent
    Add-Skill $remote manual
    $null = Run-Git -C $remote commit -qm manual-fallback
    $out = Run-Git -C $repo pull --rebase
    Assert-Test ($out -notmatch 'auto-sync: installing') 'Unexpected install during rebase without a completion hook.'
    Assert-Test (Test-Path (Join-Path $repo 'global/skills/manual/SKILL.md')) 'Rebase did not move main.'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $install -Tool Codex -Target $codex -SkillsTarget $skills
    Assert-Test ($LASTEXITCODE -eq 0 -and (Test-Path (Join-Path $skills 'manual/SKILL.md'))) 'Manual fallback did not install the new skill.'

    $harness = Join-Path $remote 'global/harness'
    [void][IO.Directory]::CreateDirectory((Join-Path $harness 'scripts'))
    Copy-Item -LiteralPath (Join-Path $sourceRoot 'global/harness/lib') -Destination (Join-Path $harness 'lib') -Recurse
    [IO.File]::WriteAllText((Join-Path $harness 'scripts/probe.ps1'), 'Write-Output "hook fixture"')
    $manifest = Join-Path $harness 'codex.windows.json'
    [IO.File]::WriteAllText($manifest, '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"probe.ps1"}]}]}}')
    $null = Run-Git -C $remote add global/harness
    $null = Run-Git -C $remote commit -qm add-harness
    $out = Run-Git -C $repo pull --ff-only
    Assert-Test ($out -match 'auto-sync: installing codex') "The deployed hook did not run for a harness change. $out"
    $hookScript = Join-Path $codex 'hooks/agent-settings/probe.ps1'
    Assert-Test ((Test-Path -LiteralPath $hookScript) -and (Test-Path (Join-Path $codex 'hooks.json'))) 'Auto-sync did not install the Codex hook.'
    Assert-Test ((Get-Content -Raw (Join-Path $target 'settings.json')).Trim() -eq '{}') 'Auto-sync changed Claude settings without a Claude hook declaration.'
    [IO.File]::WriteAllText($manifest, '{"hooks":{}}')
    $null = Run-Git -C $remote add global/harness/codex.windows.json
    $null = Run-Git -C $remote commit -qm remove-harness
    $null = Run-Git -C $repo pull --ff-only
    Assert-Test (-not (Test-Path -LiteralPath $hookScript)) 'Auto-sync did not remove the managed Codex hook script.'

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $manage Disable -Tool Codex
    Assert-Test ($LASTEXITCODE -eq 0 -and (Test-Path (Join-Path $repo '.git/hooks/post-commit'))) 'Other tool lost its hook.'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $manage Disable -Tool Claude
    Assert-Test ($LASTEXITCODE -eq 0 -and -not (Test-Path (Join-Path $repo '.git/hooks/post-commit'))) 'Last tool did not remove the managed hook.'

    $customHooks = Join-Path $base 'custom hooks'
    $null = Run-Git -C $repo config core.hooksPath $customHooks
    $ErrorActionPreference = 'Continue'
    try {
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $manage Enable -Tool Codex -Target $codex 2>&1 | Out-String
        Assert-Test ($LASTEXITCODE -ne 0 -and $out -match 'core.hooksPath') 'Custom hooks path was not rejected.'
    } finally {
        $ErrorActionPreference = 'Stop'
    }
    Assert-Test ((Run-Git -C $repo config core.hooksPath) -eq $customHooks) 'Custom hooks path was changed.'
    Write-Host 'PASS auto-sync'
} finally {
    if ([IO.Directory]::Exists($base)) { Clear-Fixture $base }
}
