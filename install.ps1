<# Apply agent-settings with Windows PowerShell 5.1. #>
[CmdletBinding()]
param(
    [ValidateSet('Claude', 'Codex')][string]$Tool,
    [string]$Target,
    [string]$SkillsTarget,
    [switch]$DryRun,
    [switch]$EnableAutoSync,
    [Parameter(DontShow = $true)][switch]$RegisterAutoSync
)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

if (-not $Tool) {
    if ([Console]::IsInputRedirected) {
        [Console]::Error.WriteLine('Specify -Tool Claude or -Tool Codex in non-interactive mode.')
        exit 2
    }
    do {
        Write-Host 'Apply settings to [1] Claude Code, [2] Codex, or [q] Cancel: ' -NoNewline
        $choice = [Console]::ReadLine()
        switch ($choice) {
            { $_ -in '1','claude' } { $Tool = 'Claude' }
            { $_ -in '2','codex' } { $Tool = 'Codex' }
            { [string]::IsNullOrWhiteSpace($_) -or $_ -eq 'q' } { exit 0 }
            default { Write-Host 'Choose 1, 2, or q.' }
        }
    } until ($Tool)
}

$RepoRoot = [IO.Path]::GetFullPath($PSScriptRoot)
$Payload = Join-Path $RepoRoot 'global'
$TopFiles = @('CLAUDE.md', 'settings.json')
$ItemDirs = @('skills', 'agents', 'commands', 'output-styles', 'hooks')
$Excluded = @('.credentials.json', 'settings.local.json', 'auth.json')

if ($Tool -eq 'Codex') {
    if (-not $SkillsTarget) {
        if ($Target) { $SkillsTarget = Join-Path $Target 'skills' }
        else { $SkillsTarget = Join-Path $HOME '.agents/skills' }
    }
    if (-not $Target) {
        if ($env:CODEX_HOME) { $Target = $env:CODEX_HOME }
        else { $Target = Join-Path $HOME '.codex' }
    }
    $TopFiles = @('AGENTS.md')
    $ItemDirs = @('skills')
} else {
    if ($SkillsTarget) { throw '-SkillsTarget requires Codex.' }
    if (-not $Target) {
        if ($env:CLAUDE_CONFIG_DIR) { $Target = $env:CLAUDE_CONFIG_DIR }
        else { $Target = Join-Path $HOME '.claude' }
    }
    $SkillsTarget = Join-Path $Target 'skills'
}
$Target = [IO.Path]::GetFullPath($Target).TrimEnd('\')
$SkillsTarget = [IO.Path]::GetFullPath($SkillsTarget).TrimEnd('\')

function Test-UnderPath([string]$Path, [string]$Root) {
    return ($Path -eq $Root) -or $Path.StartsWith(($Root + '\'), [StringComparison]::OrdinalIgnoreCase)
}

foreach ($root in $Target, $SkillsTarget) {
    if ((Test-UnderPath $RepoRoot $root) -or (Test-UnderPath $root $Payload)) {
        throw 'Target overlaps the repository root or payload.'
    }
}
if ($Tool -eq 'Codex' -and $SkillsTarget -ne (Join-Path $Target 'skills') -and
    ((Test-UnderPath $Target $SkillsTarget) -or (Test-UnderPath $SkillsTarget $Target))) {
    throw 'Settings and skills directories overlap.'
}

function Register-Install {
    & (Join-Path $RepoRoot 'scripts/auto-sync.ps1') -Action Register -Tool $Tool -Target $Target -SkillsTarget $SkillsTarget
}

if ($RegisterAutoSync) {
    if (-not $DryRun) { Register-Install }
    exit 0
}

$Faults = @()
$rawFaults = $env:AGENT_SETTINGS_TEST_FAULTS
if ($null -eq $rawFaults) { $rawFaults = $env:AGENT_CONFIG_TEST_FAULTS }
if ($null -eq $rawFaults) { $rawFaults = $env:CLAUDE_SETTINGS_TEST_FAULTS }
if ($rawFaults) {
    $Faults = @($rawFaults -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

# ---------------------------------------------------------------------------
# Native symbolic link creation
# ---------------------------------------------------------------------------

$NativeAvailable = $false
try {
    Add-Type -Namespace AgentSettings -Name Native -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern bool CreateSymbolicLink(string lpSymlinkFileName, string lpTargetFileName, int dwFlags);
[DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern bool MoveFileEx(string existingFileName, string newFileName, int flags);
[DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern bool CreateDirectory(string pathName, IntPtr securityAttributes);
'@
    $NativeAvailable = $true
} catch {
    # Add-Type can be blocked (e.g. constrained language mode). Fall back to junction/copy.
    $NativeAvailable = $false
}

function New-SymLink([string]$Path, [string]$LinkTarget, [bool]$IsDirectory) {
    if ($Faults -contains 'nosymlink') { return $false }
    if (-not $NativeAvailable) { return $false }
    $flags = 0x2                       # SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE
    if ($IsDirectory) { $flags += 0x1 } # SYMBOLIC_LINK_FLAG_DIRECTORY
    return [AgentSettings.Native]::CreateSymbolicLink($Path, $LinkTarget, $flags)
}

# Decide once per run whether symbolic links can be created, using a scratch
# directory outside the target so that a dry run never touches the target.
function Test-SymlinkSupport {
    $probe = Join-Path ([IO.Path]::GetTempPath()) ('agent-settings-probe-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($probe)
    try {
        $src = Join-Path $probe 'src'
        [IO.File]::WriteAllText($src, 'probe')
        return (New-SymLink (Join-Path $probe 'link') $src $false)
    } finally {
        [IO.Directory]::Delete($probe, $true)
    }
}

# ---------------------------------------------------------------------------
# Path inspection helpers (never follow links)
# ---------------------------------------------------------------------------

function Get-Attributes([string]$Path) {
    try { return [IO.File]::GetAttributes($Path) } catch { return $null }
}

function Test-IsLink([string]$Path) {
    $attr = Get-Attributes $Path
    return ($null -ne $attr) -and (($attr -band [IO.FileAttributes]::ReparsePoint) -ne 0)
}

function Get-LinkInfo([string]$Path) {
    # Returns @{ Type = 'SymbolicLink' | 'Junction' | <other>; Target = <string> } or $null.
    try {
        $item = Get-Item -LiteralPath $Path -Force
    } catch {
        return $null
    }
    if (-not $item.LinkType) { return $null }
    $t = $item.Target
    if ($t -is [array]) { $t = $t[0] }
    return @{ Type = [string]$item.LinkType; Target = [string]$t }
}

function Get-NormalizedPath([string]$Path) {
    if (-not $Path) { return '' }
    $p = $Path
    if ($p.StartsWith('\\?\')) { $p = $p.Substring(4) }
    return $p.TrimEnd('\', '/').ToLowerInvariant()
}

function Get-FileHashString([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

function Get-TreeSignature([string]$Root) {
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $lines = foreach ($f in (Get-ChildItem -LiteralPath $Root -Recurse -Force -File | Sort-Object FullName)) {
        $rel = $f.FullName.Substring($rootFull.Length)
        $rel + '|' + (Get-FileHashString $f.FullName)
    }
    return ($lines -join "`n")
}

function Test-SameContent([string]$A, [string]$B) {
    $aDir = Test-Path -LiteralPath $A -PathType Container
    $bDir = Test-Path -LiteralPath $B -PathType Container
    if ($aDir -ne $bDir) { return $false }
    if ($aDir) { return (Get-TreeSignature $A) -eq (Get-TreeSignature $B) }
    return (Get-FileHashString $A) -eq (Get-FileHashString $B)
}

# ---------------------------------------------------------------------------
# Managed items
# ---------------------------------------------------------------------------

function Get-ManagedItems {
    $items = New-Object System.Collections.Generic.List[string]
    foreach ($name in $TopFiles) {
        if ($name -eq "CLAUDE.md" -and (Test-Path -LiteralPath (Join-Path $Payload "AGENTS.md") -PathType Leaf)) { $items.Add($name); continue }
        if (Test-Path -LiteralPath (Join-Path $Payload $name)) { $items.Add($name) }
    }
    foreach ($dir in $ItemDirs) {
        $full = Join-Path $Payload $dir
        if (-not (Test-Path -LiteralPath $full -PathType Container)) { continue }
        foreach ($child in (Get-ChildItem -LiteralPath $full -Force | Sort-Object Name)) {
            if ($Excluded -contains $child.Name) {
                Write-Warning "Skipping excluded file in payload: $dir/$($child.Name)"
                continue
            }
            $items.Add("$dir/$($child.Name)")
        }
    }
    return $items
}

# ---------------------------------------------------------------------------
# Applying one item
# ---------------------------------------------------------------------------

$Results = New-Object System.Collections.Generic.List[object]

function Add-Result([string]$Status, [string]$Rel, [string]$Detail = '') {
    $Results.Add([pscustomobject]@{ Status = $Status; Item = $Rel; Detail = $Detail })
    $line = '[{0}] {1}' -f $Status, $Rel
    if ($Detail) { $line += "  ($Detail)" }
    if ($Status -eq 'failed') { Write-Host $line -ForegroundColor Red }
    elseif ($Status -eq 'copied') { Write-Host $line -ForegroundColor Yellow }
    else { Write-Host $line }
}

# Create $Dst for $Src. Returns 'linked', 'junction' or 'copied'; throws on failure.
function New-ManagedItem([string]$Rel, [string]$Src, [string]$Dst, [bool]$IsDirectory) {
    if ($Faults -contains "failcreate:$Rel") { throw "injected failure (failcreate:$Rel)" }
    $parent = Split-Path -Parent $Dst
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        [void][IO.Directory]::CreateDirectory($parent)
    }
    if ($script:CanSymlink -and (New-SymLink $Dst $Src $IsDirectory)) { return 'linked' }
    if ($IsDirectory) {
        try {
            [void](New-Item -ItemType Junction -Path $Dst -Target $Src)
            return 'junction'
        } catch {
            # Fall through to copy.
        }
    }
    Copy-Item -LiteralPath $Src -Destination $Dst -Recurse -Force
    $script:CopiedAny = $true
    return 'copied'
}

# Move a path (file, directory, symbolic link or junction) without following links.
# Both paths are inside the target directory, so this is a rename on one volume.
function Move-PathEntry([string]$From, [string]$To) {
    $attr = Get-Attributes $From
    if (($attr -band [IO.FileAttributes]::Directory) -ne 0) { [IO.Directory]::Move($From, $To) }
    else { [IO.File]::Move($From, $To) }
}

function Get-BackupRoot {
    if (-not $script:BackupRoot) {
        $parent = Join-Path $Target 'agent-settings-backups'
        if (Test-IsLink $parent) { throw "Backup directory is a link." }
        $candidate = Join-Path $parent $script:RunStamp
        $n = 1
        while (Test-Path -LiteralPath $candidate) {
            $candidate = Join-Path $parent ('{0}-{1}' -f $script:RunStamp, $n)
            $n++
        }
        [void][IO.Directory]::CreateDirectory($candidate)
        $script:BackupRoot = $candidate
    }
    return $script:BackupRoot
}

# Replace an existing $Dst: move it into the backup directory, create the new
# item, and move the original back if creation fails (NFR-1).
function Update-ManagedItem([string]$Rel, [string]$Src, [string]$Dst, [bool]$IsDirectory) {
    $backup = Join-Path (Get-BackupRoot) $Rel
    try {
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $backup))
        Move-PathEntry $Dst $backup
    } catch {
        Add-Result 'failed' $Rel ("could not back up existing item: " + $_.Exception.Message)
        return
    }
    try {
        $how = New-ManagedItem $Rel $Src $Dst $IsDirectory
        Add-Result 'replaced' $Rel "$how; backup: $backup"
    } catch {
        $reason = $_.Exception.Message
        try {
            if ($null -ne (Get-Attributes $Dst)) { throw "a partial item exists at the target path" }
            Move-PathEntry $backup $Dst
            Add-Result 'failed' $Rel "$reason; original restored"
        } catch {
            Add-Result 'failed' $Rel "$reason; original kept at $backup ($($_.Exception.Message))"
        }
    }
}

# What a create would do in this environment (used by dry run).
function Get-PlannedCreate([bool]$IsDirectory) {
    if ($script:CanSymlink) { return 'link' }
    if ($IsDirectory) { return 'junction' }
    return 'copy'
}

function Get-Destination([string]$Rel) {
    if ($Rel.StartsWith('skills/')) { return (Join-Path $SkillsTarget $Rel.Substring(7)) }
    return (Join-Path $Target $Rel)
}

function Test-LinkedAncestor([string]$Path) {
    while ($Path) {
        if (Test-IsLink $Path) { return $true }
        $Path = Split-Path -Parent $Path
    }
    return $false
}

function Sync-ManagedItem([string]$Rel) {
    $src = Join-Path $Payload $Rel
    $dst = Get-Destination $Rel
    if ($Rel -eq 'CLAUDE.md' -and (Test-Path -LiteralPath (Join-Path $Payload 'AGENTS.md') -PathType Leaf)) {
        $src = Join-Path $Payload 'AGENTS.md'
    }
    if (Test-LinkedAncestor (Split-Path -Parent $dst)) { Add-Result 'failed' $Rel 'linked parent'; return }
    $isDir = Test-Path -LiteralPath $src -PathType Container

    if ($null -eq (Get-Attributes $dst)) {
        if ($DryRun) { Add-Result ('would-' + (Get-PlannedCreate $isDir)) $Rel; return }
        try {
            $how = New-ManagedItem $Rel $src $dst $isDir
            Add-Result $how $Rel
        } catch {
            Add-Result 'failed' $Rel $_.Exception.Message
        }
        return
    }

    $link = Get-LinkInfo $dst
    if ($link -and ((Get-NormalizedPath $link.Target) -eq (Get-NormalizedPath $src))) {
        Add-Result 'unchanged' $Rel
        return
    }
    if (-not $link -and -not $script:CanSymlink -and (Test-SameContent $src $dst)) {
        Add-Result 'unchanged' $Rel 'copy'
        return
    }

    if ($DryRun) { Add-Result 'would-replace' $Rel ('backup, then ' + (Get-PlannedCreate $isDir)); return }
    Update-ManagedItem $Rel $src $dst $isDir
}

# ---------------------------------------------------------------------------
# Orphan links (FR-8)
# ---------------------------------------------------------------------------

function Remove-LinkEntry([string]$Path) {
    # Removes only the link itself; never touches what it points to.
    $attr = Get-Attributes $Path
    if (($attr -band [IO.FileAttributes]::Directory) -ne 0) { [IO.Directory]::Delete($Path, $false) }
    else { [IO.File]::Delete($Path) }
}

# Remove links in the target that point into this repository's payload but whose
# source no longer exists. Plain files, directories and links pointing anywhere
# else are left alone.
function Remove-OrphanLinks {
    $payloadPrefix = (Get-NormalizedPath $Payload) + '\'
    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($name in $TopFiles) { $candidates.Add($name) }
    foreach ($dir in $ItemDirs) {
        $full = Join-Path $Target $dir
        if ($dir -eq "skills") { $full = $SkillsTarget }
        if (Test-LinkedAncestor $full) { continue }
        if (-not (Test-Path -LiteralPath $full -PathType Container)) { continue }
        foreach ($entry in [IO.Directory]::GetFileSystemEntries($full)) {
            $candidates.Add("$dir/" + [IO.Path]::GetFileName($entry))
        }
    }
    foreach ($rel in $candidates) {
        if ($Excluded -contains [IO.Path]::GetFileName($rel)) { continue }
        $path = Get-Destination $rel
        if (-not (Test-IsLink $path)) { continue }
        $link = Get-LinkInfo $path
        if (-not $link -or -not $link.Target) { continue }
        $linkTarget = Get-NormalizedPath $link.Target
        if (-not $linkTarget.StartsWith($payloadPrefix)) { continue }
        if ($null -ne (Get-Attributes $link.Target)) { continue }
        if ($DryRun) { Add-Result 'would-remove' $rel 'orphan link'; continue }
        try {
            Remove-LinkEntry $path
            Add-Result 'removed' $rel 'orphan link'
        } catch {
            Add-Result 'failed' $rel ('could not remove orphan link: ' + $_.Exception.Message)
        }
    }
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

if (-not (Test-Path -LiteralPath $Payload -PathType Container)) {
    Write-Host "Payload directory not found: $Payload" -ForegroundColor Red
    exit 1
}

Write-Host "Repository: $RepoRoot"
Write-Host "Agent:      $Tool"
Write-Host "Target:     $Target"
Write-Host "Skills:     $SkillsTarget"
if ($DryRun) { Write-Host 'Dry run: nothing will be changed.' }

$script:RunStamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$script:BackupRoot = $null
$script:CopiedAny = $false
$script:CanSymlink = Test-SymlinkSupport
if (-not $script:CanSymlink) {
    Write-Warning 'Symbolic links cannot be created here; falling back to junctions (directories) and copies (files).'
}

if ((Test-LinkedAncestor $Target) -or ($Tool -eq "Codex" -and (Test-LinkedAncestor $SkillsTarget))) { throw "Linked target directory." }
if (-not $DryRun -and -not (Test-Path -LiteralPath $Target -PathType Container)) {
    [void][IO.Directory]::CreateDirectory($Target)
}

function Get-CodexConfigUpdate([string]$Text) {
    # Track quoted strings and bracket nesting before recognizing assignments.
    $lines = [regex]::Split($Text, '(?<=\n)')
    $stack = New-Object 'System.Collections.Generic.Stack[char]'
    $quote = ''
    $top = $true
    $keyIndex = -1
    $tableIndex = -1
    $keyPattern = '(?:model_reasoning_effort|"model_reasoning_effort"|''model_reasoning_effort'')'
    $eol = "`n"
    if ($Text -match '\r\n') { $eol = "`r`n" }
    for ($i = 0; $i -lt $lines.Length; $i++) {
        $line = $lines[$i].TrimEnd("`r", "`n")
        if (-not $quote -and $stack.Count -eq 0) {
            if ($line -match '^[ \t]*\[') {
                if ($tableIndex -lt 0) { $tableIndex = $i }
                $top = $false
                if ($line -cmatch "^[ \t]*\[\[?[ \t]*$keyPattern([ \t]|\.|\])") { throw 'Managed TOML key is a table.' }
            } elseif ($top -and $line -cmatch "^[ \t]*$keyPattern[ \t]*[=.]") {
                if ($keyIndex -ge 0) { throw 'Duplicate managed TOML key.' }
                $keyIndex = $i
                $match = [regex]::Match($lines[$i], ('^([ \t]*' + $keyPattern + '[ \t]*=[ \t]*)("[^"\\\r\n]*"|''[^''\r\n]*'')([ \t]*(?:#[^\r\n]*)?(?:\r?\n)?\z)'))
                if (-not $match.Success) { throw 'Unsupported managed TOML value.' }
                if ($match.Groups[2].Value.Trim('"', "'") -cne 'high') {
                    $lines[$i] = $match.Groups[1].Value + '"high"' + $match.Groups[3].Value
                }
            } elseif ($top -and $line -match '^\s*"([^"\\]|\\.)*\\([^"\\]|\\.)*"\s*[=.]') {
                throw 'Unsupported escaped top-level TOML key.'
            }
        }
        for ($j = 0; $j -lt $line.Length; $j++) {
            $ch = $line[$j]
            $triple = $j + 2 -lt $line.Length -and $ch -eq $line[$j+1] -and $ch -eq $line[$j+2]
            if ($quote) {
                if ($quote[0] -eq '"' -and $ch -eq '\') { $j++; continue }
                if ($ch -eq $quote[0]) {
                    if ($quote.Length -eq 1) { $quote = '' }
                    elseif ($triple) {
                        $j += 2
                        while ($j + 1 -lt $line.Length -and $line[$j+1] -eq $ch) { $j++ }
                        $quote = ''
                    }
                }
                continue
            }
            if ($ch -eq '#') { break }
            if ($ch -eq '"' -or $ch -eq "'") {
                $quote = [string]$ch
                if ($triple) { $quote *= 3; $j += 2 }
            } elseif ($ch -eq '[' -or $ch -eq '{') {
                $stack.Push($ch)
            } elseif ($ch -eq ']' -or $ch -eq '}') {
                if (-not $stack.Count) { throw 'Unbalanced TOML structure.' }
                $open = $stack.Pop()
                if (($ch -eq ']' -and $open -ne '[') -or ($ch -eq '}' -and $open -ne '{')) {
                    throw 'Unbalanced TOML structure.'
                }
            }
        }
        if ($quote.Length -eq 1) { throw 'Unclosed TOML string.' }
    }
    if ($quote -or $stack.Count) { throw 'Incomplete TOML structure.' }
    if ($keyIndex -ge 0) { return ($lines -join '') }
    $entry = 'model_reasoning_effort = "high"' + $eol
    if ($tableIndex -ge 0) {
        $lines[$tableIndex] = $entry + $lines[$tableIndex]
        return ($lines -join '')
    }
    if ($Text -and -not $Text.EndsWith("`n")) { $Text += $eol }
    return ($Text + $entry)
}

function Sync-CodexConfig {
    $path = Join-Path $Target 'config.toml'
    $scratch = $null
    try {
        $attributes = Get-Attributes $path
        $existing = $null -ne $attributes
        if ($existing -and ($attributes -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint))) {
            throw 'Expected a regular config.toml.'
        }
        $encoding = [Text.UTF8Encoding]::new($false, $true)
        $before = [byte[]]@()
        if ($existing) { $before = [IO.File]::ReadAllBytes($path) }
        $original = $encoding.GetString($before)
        if ($original.StartsWith([string][char]0xFEFF, [StringComparison]::Ordinal)) { throw 'Unsupported config.toml encoding.' }
        $desired = Get-CodexConfigUpdate $original
        if ($desired -ceq $original) { Add-Result 'unchanged' 'config.toml'; return }
        if ($DryRun) { Add-Result 'would-update' 'config.toml' 'managed reasoning effort'; return }
        $scratch = Join-Path $Target ('.agent-settings-' + [guid]::NewGuid().ToString('N'))
        $stream = [IO.File]::Open($scratch, [IO.FileMode]::CreateNew)
        try {
            $bytes = $encoding.GetBytes($desired)
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush($true)
        } finally { $stream.Dispose() }

        if ($Faults -contains 'failcreate:config.toml') { throw 'Injected config replacement failure.' }
        if ($existing) {
            $backup = Join-Path (Get-BackupRoot) 'config.toml'
            if (Test-IsLink $path) { throw 'Config path changed during installation.' }
            $current = [IO.File]::ReadAllBytes($path)
            if ([Convert]::ToBase64String($current) -cne [Convert]::ToBase64String($before)) {
                throw 'Config content changed during installation.'
            }
            [IO.File]::Replace($scratch, $path, $backup)
        } else {
            [IO.File]::Move($scratch, $path)
        }
        Add-Result 'updated' 'config.toml' 'managed reasoning effort'
    } catch {
        Add-Result 'failed' 'config.toml' 'Could not safely update Codex settings.'
    } finally {
        if ($scratch) { [IO.File]::Delete($scratch) }
    }
}

$installLock = $null
try {
    if (-not $DryRun) {
        $lockPath = Join-Path $Target '.agent-settings-install.lock'
        if ($NativeAvailable) {
            if (-not [AgentSettings.Native]::CreateDirectory($lockPath, [IntPtr]::Zero)) {
                throw 'Settings target is busy or unavailable. Retry when the active install finishes.'
            }
        } else {
            try { $null = New-Item -Path $lockPath -ItemType Directory -ErrorAction Stop }
            catch { throw 'Settings target is busy or unavailable. Retry when the active install finishes.' }
        }
        $installLock = $lockPath
    }
    $harnessLib = Join-Path $Payload 'harness/lib'
    $harnessInstaller = Join-Path $harnessLib 'install-hooks.ps1'
    $manifestPath = Join-Path $Payload ('harness/' + $Tool.ToLowerInvariant() + '.windows.json')
    $hasHarnessInput = ($null -ne (Get-Attributes $manifestPath)) -or
        ($null -ne (Get-Attributes (Join-Path $Target '.agent-settings-harness.json'))) -or
        ($null -ne (Get-Attributes (Join-Path $Target '.agent-settings-harness-pending.json')))
    if ($hasHarnessInput) {
        if (-not $NativeAvailable) { throw 'Native atomic file replacement is unavailable for harness settings.' }
        foreach ($path in $harnessLib, (Split-Path -Parent $harnessLib), $harnessInstaller,
            (Join-Path $harnessLib 'json.ps1'), (Join-Path $harnessLib 'merge.ps1')) {
            if (Test-IsLink $path) { throw 'Linked harness library path.' }
        }
        . (Join-Path $harnessLib 'json.ps1')
        . (Join-Path $harnessLib 'merge.ps1')
        . $harnessInstaller
        $hasHarness = Sync-Harness
        if ($Tool -eq 'Claude' -and $hasHarness) { $TopFiles = @('CLAUDE.md') }
    }
    if ($Tool -eq 'Codex') {
        if (Test-Path -LiteralPath (Join-Path $Target 'AGENTS.override.md')) {
            Write-Host 'Note: Codex may load AGENTS.override.md before AGENTS.md.'
        }
        Sync-CodexConfig
        Write-Host 'Claude-specific settings and output styles use Codex equivalents; Claude-only directories are skipped.'
    }

    if (-not @($Results | Where-Object { $_.Status -eq 'failed' }).Count) {
        foreach ($rel in (Get-ManagedItems)) {
            Sync-ManagedItem $rel
        }
        Remove-OrphanLinks
    }
} catch {
    Add-Result failed harness $_.Exception.Message
} finally {
    if ($installLock) { [IO.Directory]::Delete($installLock) }
}

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------

Write-Host ''
Write-Host 'Summary:'
foreach ($group in ($Results | Group-Object Status | Sort-Object Name)) {
    Write-Host ('  {0,-10} {1}' -f $group.Name, $group.Count)
}

if ($script:BackupRoot -and (Test-Path -LiteralPath $script:BackupRoot)) {
    Write-Host ''
    Write-Host "Backups: $script:BackupRoot"
}

if ($DryRun) {
    Write-Host ''
    Write-Host 'Dry run: no changes were made.'
}

if ($script:CopiedAny -or ($DryRun -and @($Results | Where-Object { $_.Status -eq 'would-copy' -or $_.Detail -like '*then copy' }).Count -gt 0)) {
    Write-Host ''
    Write-Host 'Some items were copied because symbolic links could not be created.' -ForegroundColor Yellow
    Write-Host "Copied items are not updated by 'git pull'; run this script again after updating the repository."
    Write-Host 'To use links instead, turn on Windows Developer Mode:'
    Write-Host '  Settings > System > Advanced > Developer Mode (recent Windows 11 builds).'
    Write-Host '  If your Settings app differs, search for "developer" in Settings.'
    Write-Host 'Then run this script again; the copies will be replaced with links.'
}

if (@($Results | Where-Object { $_.Status -eq 'failed' }).Count -gt 0) { exit 1 }
if ($EnableAutoSync -and -not $DryRun) {
    try { Register-Install }
    catch {
        [Console]::Error.WriteLine("Installation succeeded, but auto-sync registration failed: $($_.Exception.Message)")
        exit 1
    }
}
exit 0
