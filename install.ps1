<#
.SYNOPSIS
  Apply this repository's global/ payload to the Claude Code config directory.

.DESCRIPTION
  Each managed item (top-level CLAUDE.md and settings.json, and every entry
  directly under skills/, agents/, commands/, output-styles/, hooks/) is linked
  into the target directory so that 'git pull' updates it in place.

  Link order: symbolic link -> junction (directories only) -> copy.
  Windows PowerShell 5.1's New-Item ignores Developer Mode for symbolic links,
  so links are created through CreateSymbolicLink with the
  SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE flag.

  Usage:
    powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1 [-Target <dir>] [-DryRun]

  Test only:
    CLAUDE_SETTINGS_TEST_FAULTS  comma-separated fault injections
      nosymlink              treat symbolic link creation as failed
      failcreate:<relpath>   fail creating the new item for <relpath>

  This file must stay ASCII-only so that Windows PowerShell 5.1 reads it
  correctly without a byte order mark.
#>
[CmdletBinding()]
param(
    [string]$Target,
    [switch]$DryRun
)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

$RepoRoot = [IO.Path]::GetFullPath($PSScriptRoot)
$Payload = Join-Path $RepoRoot 'global'
$TopFiles = @('CLAUDE.md', 'settings.json')
$ItemDirs = @('skills', 'agents', 'commands', 'output-styles', 'hooks')
# Never managed even if present in the payload: credentials and machine-local files.
$Excluded = @('.credentials.json', 'settings.local.json')

if (-not $Target) {
    if ($env:CLAUDE_CONFIG_DIR) { $Target = $env:CLAUDE_CONFIG_DIR }
    else { $Target = Join-Path $HOME '.claude' }
}
$Target = [IO.Path]::GetFullPath($Target)

$Faults = @()
if ($env:CLAUDE_SETTINGS_TEST_FAULTS) {
    $Faults = @($env:CLAUDE_SETTINGS_TEST_FAULTS -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

# ---------------------------------------------------------------------------
# Native symbolic link creation
# ---------------------------------------------------------------------------

$NativeAvailable = $false
try {
    Add-Type -Namespace ClaudeSettings -Name Native -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern bool CreateSymbolicLink(string lpSymlinkFileName, string lpTargetFileName, int dwFlags);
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
    return [ClaudeSettings.Native]::CreateSymbolicLink($Path, $LinkTarget, $flags)
}

# Decide once per run whether symbolic links can be created, using a scratch
# directory outside the target so that a dry run never touches the target.
function Test-SymlinkSupport {
    $probe = Join-Path ([IO.Path]::GetTempPath()) ('claude-settings-probe-' + [guid]::NewGuid().ToString('N'))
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
        $parent = Join-Path $Target 'claude-settings-backups'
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

function Sync-ManagedItem([string]$Rel) {
    $src = Join-Path $Payload $Rel
    $dst = Join-Path $Target $Rel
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
        if (-not (Test-Path -LiteralPath $full -PathType Container)) { continue }
        foreach ($entry in [IO.Directory]::GetFileSystemEntries($full)) {
            $candidates.Add("$dir/" + [IO.Path]::GetFileName($entry))
        }
    }
    foreach ($rel in $candidates) {
        $path = Join-Path $Target $rel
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
Write-Host "Target:     $Target"
if ($DryRun) { Write-Host 'Dry run: nothing will be changed.' }

$script:RunStamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$script:BackupRoot = $null
$script:CopiedAny = $false
$script:CanSymlink = Test-SymlinkSupport
if (-not $script:CanSymlink) {
    Write-Warning 'Symbolic links cannot be created here; falling back to junctions (directories) and copies (files).'
}

if (-not $DryRun -and -not (Test-Path -LiteralPath $Target -PathType Container)) {
    [void][IO.Directory]::CreateDirectory($Target)
}

foreach ($rel in (Get-ManagedItems)) {
    Sync-ManagedItem $rel
}
Remove-OrphanLinks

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
exit 0
