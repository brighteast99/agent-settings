[CmdletBinding()]
param(
    [ValidateSet('Enable', 'Status', 'Disable', 'Register')][string]$Action = 'Status',
    [ValidateSet('Claude', 'Codex')][string]$Tool,
    [string]$Target,
    [string]$SkillsTarget
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if ($Action -eq 'Enable') {
    if (-not $Tool) { throw 'Specify -Tool Claude or -Tool Codex.' }
    $options = @{ Tool = $Tool; RegisterAutoSync = $true }
    if ($Target) { $options.Target = $Target }
    if ($SkillsTarget) { $options.SkillsTarget = $SkillsTarget }
    & (Join-Path $root 'install.ps1') @options
    exit $LASTEXITCODE
}

function Invoke-Git {
    $result = & git -C $root @args
    if ($LASTEXITCODE -ne 0) { throw 'Cannot read or update Git registration.' }
    return $result
}

$gitDir = Invoke-Git rev-parse --absolute-git-dir
$commonDir = Invoke-Git rev-parse --path-format=absolute --git-common-dir
$top = Invoke-Git rev-parse --show-toplevel
if ($gitDir -ne $commonDir -or [IO.Path]::GetFullPath($top) -ne $root -or
    (Invoke-Git symbolic-ref -q HEAD) -cne 'refs/heads/main') {
    throw 'Use the main branch of the primary checkout.'
}

$state = Join-Path $gitDir 'agent-settings-auto-sync'
$hooks = Join-Path $gitDir 'hooks'
$owner = Join-Path $state 'hook-template'
$hookNames = @('post-merge', 'post-commit', 'post-rewrite')

function Test-SameFile([string]$First, [string]$Second) {
    if (-not [IO.File]::Exists($First) -or -not [IO.File]::Exists($Second)) { return $false }
    if (([IO.File]::GetAttributes($First) -bor [IO.File]::GetAttributes($Second)) -band [IO.FileAttributes]::ReparsePoint) { return $false }
    return ((Get-FileHash -LiteralPath $First).Hash -eq (Get-FileHash -LiteralPath $Second).Hash)
}

if ($Action -eq 'Status') {
    foreach ($name in 'claude', 'codex') {
        $conf = Join-Path $state "$name.config"
        if ([IO.File]::Exists($conf)) {
            Write-Output "${name}: enabled"
            Invoke-Git config --file $conf --get install.target
            Invoke-Git config --file $conf --get install.skills
            $last = Join-Path $state "$name.last"
            if ([IO.File]::Exists($last)) { Get-Content -LiteralPath $last -Tail 1 }
        } else { Write-Output "${name}: disabled" }
    }
    return
}
if (-not $Tool) { throw 'Specify -Tool Claude or -Tool Codex.' }

[void][IO.Directory]::CreateDirectory($state)
if ([IO.File]::GetAttributes($state) -band [IO.FileAttributes]::ReparsePoint) {
    throw 'Registration directory is linked.'
}
$busy = Join-Path $state 'busy'
try { $null = New-Item -Path $busy -ItemType Directory }
catch { throw 'Another auto-sync operation is active.' }

$name = $Tool.ToLowerInvariant()
$config = Join-Path $state "$name.config"
$createdHooks = @()
$pending = $null
try {
    if ($Action -eq 'Disable') {
        [IO.File]::Delete($config)
        [IO.File]::Delete((Join-Path $state "$name.last"))
        if (-not [IO.File]::Exists((Join-Path $state 'claude.config')) -and
            -not [IO.File]::Exists((Join-Path $state 'codex.config'))) {
            foreach ($hook in $hookNames) {
                $installed = Join-Path $hooks $hook
                if (Test-SameFile $owner $installed) { [IO.File]::Delete($installed) }
            }
        }
        Write-Output "${name}: disabled"
        return
    }

    if (-not $Target -or -not $SkillsTarget) { throw 'Registration requires resolved install paths.' }
    $null = & git -C $root config --get core.hooksPath
    if ($LASTEXITCODE -ne 1) { throw 'Custom core.hooksPath; existing hooks were preserved.' }
    [void][IO.Directory]::CreateDirectory($hooks)
    if ([IO.File]::GetAttributes($hooks) -band [IO.FileAttributes]::ReparsePoint) {
        throw 'Git hooks directory is linked.'
    }

    $template = Join-Path $PSScriptRoot 'auto-sync-hook.sh'
    foreach ($hook in $hookNames) {
        $installed = Join-Path $hooks $hook
        if (Test-Path -LiteralPath $installed) {
            if (-not (Test-SameFile $owner $installed)) { throw "Existing $hook hook was preserved." }
            if (-not (Test-SameFile $owner $template)) {
                throw 'Disable both registrations before updating the local auto-sync hooks.'
            }
        }
    }
    [IO.File]::Copy($template, $owner, $true)
    foreach ($hook in $hookNames) {
        $installed = Join-Path $hooks $hook
        if (-not (Test-Path -LiteralPath $installed)) {
            [IO.File]::Copy($owner, $installed)
            $createdHooks += $installed
        }
    }

    $pending = Join-Path $state ('config-' + [Guid]::NewGuid().ToString('N'))
    Invoke-Git config --file $pending install.target $Target
    Invoke-Git config --file $pending install.skills $SkillsTarget
    Invoke-Git config --file $pending install.baseline (Invoke-Git rev-parse HEAD)
    if ([IO.File]::Exists($config)) { [IO.File]::Replace($pending, $config, [NullString]::Value) }
    else { [IO.File]::Move($pending, $config) }
    $createdHooks = @()
    Write-Output "${name}: enabled. Scripts from future main commits run with your user permissions."
} finally {
    foreach ($installed in $createdHooks) { [IO.File]::Delete($installed) }
    if ($pending) { [IO.File]::Delete($pending) }
    [IO.Directory]::Delete($busy)
}
