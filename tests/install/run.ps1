<#
  Scenario checks for install.ps1 (global-install acceptance criteria).

  Every scenario builds a throwaway repository (a copy of install.ps1 plus a
  small test payload) and a throwaway target directory under the system temp
  directory. The real ~/.claude is only read, never written.

  Usage:
    powershell -NoProfile -ExecutionPolicy Bypass -File tests/install/run.ps1 [-Only <name,...>]

  Keep this file ASCII-only (Windows PowerShell 5.1 without BOM).
#>
param([string[]]$Only)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$RepoRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$InstallScript = Join-Path $RepoRoot 'install.ps1'
$WorkRoot = Join-Path ([IO.Path]::GetTempPath()) ('claude-settings-tests-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($WorkRoot)

$script:Failures = New-Object System.Collections.Generic.List[string]
$script:Passed = New-Object System.Collections.Generic.List[string]
$script:Current = ''

# Korean text built from code points so this file stays ASCII.
$Hangul = [string][char]0xD55C + [char]0xAE00

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

function Assert-That([bool]$Condition, [string]$Message) {
    if (-not $Condition) { $script:Failures.Add("[$script:Current] $Message") }
}

function New-Sandbox([string]$RepoName = 'repo') {
    $base = Join-Path $WorkRoot ([guid]::NewGuid().ToString('N').Substring(0, 8))
    $repo = Join-Path $base $RepoName
    $global = Join-Path $repo 'global'
    foreach ($d in @("$global\skills\alpha", "$global\skills\beta\sub", "$global\output-styles")) {
        [void][IO.Directory]::CreateDirectory($d)
    }
    [IO.File]::WriteAllText("$global\skills\alpha\SKILL.md", "alpha v1`n")
    [IO.File]::WriteAllText("$global\skills\beta\SKILL.md", "beta v1`n")
    [IO.File]::WriteAllText("$global\skills\beta\sub\note.txt", "note`n")
    [IO.File]::WriteAllText("$global\output-styles\style.md", "style v1`n")
    [IO.File]::WriteAllText("$global\settings.json", "{`n  `"outputStyle`": `"style`"`n}`n")
    Copy-Item -LiteralPath $InstallScript -Destination (Join-Path $repo 'install.ps1')
    return [pscustomobject]@{
        Base   = $base
        Repo   = $repo
        Global = $global
        Target = Join-Path $base 'target'
        Items  = @('settings.json', 'skills/alpha', 'skills/beta', 'output-styles/style.md')
    }
}

function Invoke-Install($Sandbox, [string[]]$ExtraArgs = @(), [string]$Faults = '') {
    $old = $env:CLAUDE_SETTINGS_TEST_FAULTS
    if ($Faults) { $env:CLAUDE_SETTINGS_TEST_FAULTS = $Faults } else { Remove-Item Env:CLAUDE_SETTINGS_TEST_FAULTS -ErrorAction SilentlyContinue }
    try {
        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Sandbox.Repo 'install.ps1'), '-Target', $Sandbox.Target) + $ExtraArgs
        $out = & powershell.exe @argList 2>&1 | ForEach-Object { "$_" }
        $code = $LASTEXITCODE
    } finally {
        if ($null -ne $old) { $env:CLAUDE_SETTINGS_TEST_FAULTS = $old } else { Remove-Item Env:CLAUDE_SETTINGS_TEST_FAULTS -ErrorAction SilentlyContinue }
    }
    return [pscustomobject]@{ Code = $code; Output = ($out -join "`n") }
}

function Get-Link([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $item -or -not $item.LinkType) { return $null }
    $t = $item.Target
    if ($t -is [array]) { $t = $t[0] }
    return [pscustomobject]@{ Type = [string]$item.LinkType; Target = [string]$t }
}

function Test-SamePath([string]$A, [string]$B) {
    $n = { param($p) $p = [string]$p; if ($p.StartsWith('\\?\')) { $p = $p.Substring(4) }; $p.TrimEnd('\', '/').ToLowerInvariant() }
    return (& $n $A) -eq (& $n $B)
}

function Assert-LinkedItems($Sandbox, [string]$Type = 'SymbolicLink') {
    foreach ($rel in $Sandbox.Items) {
        $dst = Join-Path $Sandbox.Target $rel
        $src = Join-Path $Sandbox.Global $rel
        $link = Get-Link $dst
        Assert-That ($null -ne $link) "$rel should be a link"
        if ($link) {
            Assert-That ($link.Type -eq $Type) "$rel should be $Type but is $($link.Type)"
            Assert-That (Test-SamePath $link.Target $src) "$rel should point to $src but points to $($link.Target)"
        }
    }
}

function Get-Snapshot([string]$Root, [string[]]$Paths) {
    # File list with size and LastWriteTime for the given relative paths (recursive).
    $lines = foreach ($rel in $Paths) {
        $p = Join-Path $Root $rel
        if (-not (Test-Path -LiteralPath $p)) { "$rel|absent"; continue }
        foreach ($f in @(Get-Item -LiteralPath $p -Force) + @(Get-ChildItem -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue)) {
            '{0}|{1}|{2}' -f $f.FullName, $f.LastWriteTimeUtc.Ticks, $(if ($f.PSIsContainer) { 'd' } else { $f.Length })
        }
    }
    return ($lines | Sort-Object) -join "`n"
}

function Remove-Tree([string]$Path) {
    # Delete a directory tree without ever following symbolic links or junctions.
    $attr = $null
    try { $attr = [IO.File]::GetAttributes($Path) } catch { return }
    if (($attr -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        if (($attr -band [IO.FileAttributes]::Directory) -ne 0) { [IO.Directory]::Delete($Path, $false) }
        else { [IO.File]::Delete($Path) }
        return
    }
    if (($attr -band [IO.FileAttributes]::Directory) -ne 0) {
        foreach ($child in [IO.Directory]::GetFileSystemEntries($Path)) { Remove-Tree $child }
        [IO.Directory]::Delete($Path, $false)
        return
    }
    [IO.File]::SetAttributes($Path, [IO.FileAttributes]::Normal)
    [IO.File]::Delete($Path)
}

function Invoke-Scenario([string]$Name, [scriptblock]$Body) {
    if ($Only -and ($Only -notcontains $Name)) { return }
    $script:Current = $Name
    $before = $script:Failures.Count
    try { & $Body } catch { $script:Failures.Add("[$Name] exception: $($_.Exception.Message)") }
    if ($script:Failures.Count -eq $before) { $script:Passed.Add($Name); Write-Host "PASS $Name" -ForegroundColor Green }
    else { Write-Host "FAIL $Name" -ForegroundColor Red }
}

# ---------------------------------------------------------------------------
# Scenarios
# ---------------------------------------------------------------------------

Invoke-Scenario 'AC-1+AC-2 empty target gets links' {
    $s = New-Sandbox
    $r = Invoke-Install $s
    Assert-That ($r.Code -eq 0) "exit code should be 0 but was $($r.Code)`n$($r.Output)"
    Assert-LinkedItems $s
}

Invoke-Scenario 'AC-3 repo edit is visible through link' {
    $s = New-Sandbox
    [void](Invoke-Install $s)
    [IO.File]::WriteAllText("$($s.Global)\skills\alpha\SKILL.md", "alpha v2`n")
    $seen = [IO.File]::ReadAllText((Join-Path $s.Target 'skills\alpha\SKILL.md'))
    Assert-That ($seen -eq "alpha v2`n") "target should show edited content but shows '$seen'"
}

Invoke-Scenario 'AC-5 second run is unchanged and makes no backup' {
    $s = New-Sandbox
    [void](Invoke-Install $s)
    $r = Invoke-Install $s
    Assert-That ($r.Code -eq 0) "second run exit code should be 0 but was $($r.Code)"
    foreach ($rel in $s.Items) {
        Assert-That ($r.Output -match ('\[unchanged\] ' + [regex]::Escape($rel) + '(\s|$)')) "$rel should be unchanged on second run`n$($r.Output)"
    }
    Assert-That (-not ($r.Output -match '\[(linked|junction|copied|replaced|failed)\]')) "second run should not change anything`n$($r.Output)"
    Assert-That (-not (Test-Path -LiteralPath (Join-Path $s.Target 'claude-settings-backups'))) 'no backup directory should exist'
}

Invoke-Scenario 'AC-9 repo path with spaces and Hangul' {
    $s = New-Sandbox -RepoName "repo $Hangul test"
    $r = Invoke-Install $s
    Assert-That ($r.Code -eq 0) "exit code should be 0 but was $($r.Code)`n$($r.Output)"
    Assert-LinkedItems $s
}

Invoke-Scenario 'AC-10 no symlink: junctions, copies, guidance' {
    $s = New-Sandbox
    $r = Invoke-Install $s -Faults 'nosymlink'
    Assert-That ($r.Code -eq 0) "exit code should be 0 but was $($r.Code)`n$($r.Output)"
    foreach ($rel in @('skills/alpha', 'skills/beta')) {
        $link = Get-Link (Join-Path $s.Target $rel)
        Assert-That ($null -ne $link -and $link.Type -eq 'Junction') "$rel should be a junction"
        if ($link) { Assert-That (Test-SamePath $link.Target (Join-Path $s.Global $rel)) "$rel junction should point to the repo" }
    }
    foreach ($rel in @('settings.json', 'output-styles/style.md')) {
        $dst = Join-Path $s.Target $rel
        Assert-That ((Test-Path -LiteralPath $dst -PathType Leaf) -and -not (Get-Link $dst)) "$rel should be a plain copy"
        Assert-That ($r.Output -match ('\[copied\] ' + [regex]::Escape($rel))) "$rel should be reported as copied"
    }
    Assert-That ($r.Output -match 'Developer Mode') "output should explain how to enable Developer Mode`n$($r.Output)"
    $r2 = Invoke-Install $s -Faults 'nosymlink'
    Assert-That ($r2.Code -eq 0 -and -not ($r2.Output -match '\[(linked|junction|copied|replaced|failed)\]')) "rerun without symlinks should be unchanged`n$($r2.Output)"
    # Once symbolic links work again (e.g. Developer Mode turned on), copies become links.
    $r3 = Invoke-Install $s
    Assert-That ($r3.Code -eq 0) "rerun with symlinks should succeed`n$($r3.Output)"
    foreach ($rel in @('settings.json', 'output-styles/style.md')) {
        $link = Get-Link (Join-Path $s.Target $rel)
        Assert-That ($null -ne $link -and $link.Type -eq 'SymbolicLink') "$rel should become a symbolic link after symlinks are available`n$($r3.Output)"
    }
}

Invoke-Scenario 'AC-11 explicit target leaves real config untouched' {
    $real = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
    $watch = @('CLAUDE.md', 'settings.json', 'skills', 'agents', 'commands', 'output-styles', 'hooks', 'claude-settings-backups')
    $before = Get-Snapshot $real $watch
    $s = New-Sandbox
    $r = Invoke-Install $s
    $after = Get-Snapshot $real $watch
    Assert-That ($r.Code -eq 0) "exit code should be 0 but was $($r.Code)"
    Assert-That ($before -eq $after) 'real config directory changed during the run'
    Assert-That (Test-Path -LiteralPath (Join-Path $s.Target 'settings.json')) 'explicit target should receive the items'
}

function Get-Hash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }

function Get-TreeHashes([string]$Root) {
    if (-not (Test-Path -LiteralPath $Root)) { return '' }
    $full = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $lines = foreach ($f in (Get-ChildItem -LiteralPath $Root -Recurse -Force -File | Sort-Object FullName)) {
        $f.FullName.Substring($full.Length) + '|' + (Get-Hash $f.FullName)
    }
    return ($lines -join "`n")
}

Invoke-Scenario 'AC-4 different settings.json is backed up and replaced' {
    $s = New-Sandbox
    [void][IO.Directory]::CreateDirectory($s.Target)
    $orig = Join-Path $s.Target 'settings.json'
    [IO.File]::WriteAllText($orig, "{ `"model`": `"local`" }`n")
    $origHash = Get-Hash $orig
    $r = Invoke-Install $s
    Assert-That ($r.Code -eq 0) "exit code should be 0 but was $($r.Code)`n$($r.Output)"
    Assert-That ($r.Output -match '\[replaced\] settings\.json') "settings.json should be reported as replaced`n$($r.Output)"
    $backups = @(Get-ChildItem -LiteralPath (Join-Path $s.Target 'claude-settings-backups') -Directory -ErrorAction SilentlyContinue)
    Assert-That ($backups.Count -eq 1) "exactly one backup directory should exist, found $($backups.Count)"
    if ($backups.Count -eq 1) {
        $bk = Join-Path $backups[0].FullName 'settings.json'
        Assert-That ((Test-Path -LiteralPath $bk) -and ((Get-Hash $bk) -eq $origHash)) 'backup should hold the original settings.json content'
        Assert-That ($r.Output -match [regex]::Escape($backups[0].FullName)) 'output should show the backup location'
    }
    Assert-LinkedItems $s
}

Invoke-Scenario 'AC-6 unmanaged items are preserved' {
    $s = New-Sandbox
    foreach ($d in @('skills\synced\pkg', 'projects\p1', 'skills\mine')) { [void][IO.Directory]::CreateDirectory((Join-Path $s.Target $d)) }
    [IO.File]::WriteAllText((Join-Path $s.Target 'skills\synced\pkg\SKILL.md'), "synced`n")
    [IO.File]::WriteAllText((Join-Path $s.Target 'projects\p1\log.txt'), "log`n")
    [IO.File]::WriteAllText((Join-Path $s.Target 'skills\mine\SKILL.md'), "mine`n")
    $watch = @('skills\synced', 'projects', 'skills\mine')
    $before = ($watch | ForEach-Object { Get-TreeHashes (Join-Path $s.Target $_) }) -join "`n--`n"
    $r = Invoke-Install $s
    $after = ($watch | ForEach-Object { Get-TreeHashes (Join-Path $s.Target $_) }) -join "`n--`n"
    Assert-That ($r.Code -eq 0) "exit code should be 0 but was $($r.Code)`n$($r.Output)"
    Assert-That ($before -eq $after) 'unmanaged items changed'
    Assert-That (-not ($r.Output -match 'synced|projects|skills/mine')) "unmanaged items should not appear in the output`n$($r.Output)"
}

Invoke-Scenario 'AC-12 unwritable path fails with nonzero exit and summary' {
    $s = New-Sandbox
    [void][IO.Directory]::CreateDirectory($s.Target)
    [IO.File]::WriteAllText((Join-Path $s.Target 'skills'), 'not a directory')
    [IO.File]::WriteAllText((Join-Path $s.Target 'settings.json'), "{ }`n")
    $r = Invoke-Install $s
    Assert-That ($r.Code -eq 1) "exit code should be 1 but was $($r.Code)`n$($r.Output)"
    foreach ($rel in @('skills/alpha', 'skills/beta')) {
        Assert-That ($r.Output -match ('\[failed\] ' + [regex]::Escape($rel))) "$rel should be reported as failed`n$($r.Output)"
    }
    Assert-That ($r.Output -match '\[replaced\] settings\.json') 'other items should still be processed'
    Assert-That ($r.Output -match 'Summary:') 'output should contain a summary'
    Assert-That ($r.Output -match 'Backups: ') 'output should show the backup location'
}

Invoke-Scenario 'AC-13 failure during replace restores the original' {
    $s = New-Sandbox
    [void][IO.Directory]::CreateDirectory($s.Target)
    $orig = Join-Path $s.Target 'settings.json'
    [IO.File]::WriteAllText($orig, "{ `"keep`": true }`n")
    $origHash = Get-Hash $orig
    $r = Invoke-Install $s -Faults 'failcreate:settings.json'
    Assert-That ($r.Code -eq 1) "exit code should be 1 but was $($r.Code)`n$($r.Output)"
    Assert-That ((Test-Path -LiteralPath $orig) -and -not (Get-Link $orig) -and ((Get-Hash $orig) -eq $origHash)) "original settings.json should be back in place`n$($r.Output)"
    Assert-That ($r.Output -match 'original restored') "output should say the original was restored`n$($r.Output)"
}

Invoke-Scenario 'AC-14 credentials file is never touched' {
    $s = New-Sandbox
    [void][IO.Directory]::CreateDirectory($s.Target)
    $cred = Join-Path $s.Target '.credentials.json'
    $secret = 'SECRET-' + [guid]::NewGuid().ToString('N')
    [IO.File]::WriteAllText($cred, "{ `"token`": `"$secret`" }")
    [IO.File]::WriteAllText((Join-Path $s.Target 'settings.json'), "{ }`n")
    # Also put a credentials file into the payload: it must be skipped, not linked.
    [IO.File]::WriteAllText((Join-Path $s.Global 'skills\.credentials.json'), 'payload secret')
    $hash = Get-Hash $cred
    $mtime = (Get-Item -LiteralPath $cred -Force).LastWriteTimeUtc
    $r = Invoke-Install $s
    Assert-That ($r.Code -eq 0) "exit code should be 0 but was $($r.Code)`n$($r.Output)"
    Assert-That ((Get-Hash $cred) -eq $hash -and (Get-Item -LiteralPath $cred -Force).LastWriteTimeUtc -eq $mtime) 'credentials file changed'
    Assert-That (-not ($r.Output -match [regex]::Escape($secret))) 'output must not contain the credentials content'
    $bkRoot = Join-Path $s.Target 'claude-settings-backups'
    $leaked = @(Get-ChildItem -LiteralPath $bkRoot -Recurse -Force -Filter '.credentials.json' -ErrorAction SilentlyContinue)
    Assert-That ($leaked.Count -eq 0) 'backup directory must not contain a credentials file'
    Assert-That (-not (Test-Path -LiteralPath (Join-Path $s.Target 'skills\.credentials.json'))) 'credentials file in the payload must not be applied'
}

Invoke-Scenario 'junction replace never deletes the junction target' {
    $s = New-Sandbox
    $decoy = Join-Path $s.Base 'decoy'
    [void][IO.Directory]::CreateDirectory("$decoy\deep")
    [IO.File]::WriteAllText("$decoy\deep\keep.txt", "keep`n")
    [void][IO.Directory]::CreateDirectory((Join-Path $s.Target 'skills'))
    [void](New-Item -ItemType Junction -Path (Join-Path $s.Target 'skills\alpha') -Target $decoy)
    $decoyBefore = Get-TreeHashes $decoy
    $repoBefore = Get-TreeHashes $s.Global
    $r = Invoke-Install $s
    Assert-That ($r.Code -eq 0) "exit code should be 0 but was $($r.Code)`n$($r.Output)"
    Assert-That ((Get-TreeHashes $decoy) -eq $decoyBefore) 'junction target contents changed'
    Assert-That ((Get-TreeHashes $s.Global) -eq $repoBefore) 'repository payload changed'
    Assert-LinkedItems $s
}

Invoke-Scenario 'AC-7 links to deleted payload items are removed' {
    $s = New-Sandbox
    [void](Invoke-Install $s)
    # An unrelated link that points outside the payload must survive.
    $other = Join-Path $s.Base 'other-skill'
    [void][IO.Directory]::CreateDirectory($other)
    [IO.File]::WriteAllText("$other\SKILL.md", "other`n")
    [void](New-Item -ItemType Junction -Path (Join-Path $s.Target 'skills\external') -Target $other)
    $alphaBefore = Get-TreeHashes (Join-Path $s.Global 'skills\alpha')
    [IO.Directory]::Delete((Join-Path $s.Global 'skills\beta'), $true)
    $r = Invoke-Install $s
    Assert-That ($r.Code -eq 0) "exit code should be 0 but was $($r.Code)`n$($r.Output)"
    Assert-That ($r.Output -match '\[removed\] skills/beta') "skills/beta should be reported as removed`n$($r.Output)"
    Assert-That ($null -eq (Get-Item -LiteralPath (Join-Path $s.Target 'skills\beta') -Force -ErrorAction SilentlyContinue)) 'orphan link should be gone'
    Assert-That ((Get-TreeHashes (Join-Path $s.Global 'skills\alpha')) -eq $alphaBefore) 'other payload items must not change'
    Assert-That ($null -ne (Get-Link (Join-Path $s.Target 'skills\external'))) 'links pointing outside the payload must stay'
    Assert-That ((Get-TreeHashes $other) -eq "SKILL.md|$(Get-Hash "$other\SKILL.md")") 'external link target must stay intact'
}

Invoke-Scenario 'AC-7 orphan junctions are removed without symlinks' {
    $s = New-Sandbox
    [void](Invoke-Install $s -Faults 'nosymlink')
    [IO.Directory]::Delete((Join-Path $s.Global 'skills\beta'), $true)
    $r = Invoke-Install $s -Faults 'nosymlink'
    Assert-That ($r.Code -eq 0) "exit code should be 0 but was $($r.Code)`n$($r.Output)"
    Assert-That ($r.Output -match '\[removed\] skills/beta') "orphan junction should be reported as removed`n$($r.Output)"
    Assert-That ($null -eq (Get-Item -LiteralPath (Join-Path $s.Target 'skills\beta') -Force -ErrorAction SilentlyContinue)) 'orphan junction should be gone'
    Assert-That (Test-Path -LiteralPath (Join-Path $s.Global 'skills\alpha\SKILL.md')) 'remaining payload must stay'
}

Invoke-Scenario 'AC-8 dry run changes nothing' {
    # Target does not exist yet.
    $s = New-Sandbox
    $r = Invoke-Install $s -ExtraArgs @('-DryRun')
    Assert-That ($r.Code -eq 0) "dry run exit code should be 0 but was $($r.Code)`n$($r.Output)"
    Assert-That (-not (Test-Path -LiteralPath $s.Target)) 'dry run must not create the target directory'
    Assert-That ($r.Output -match '\[would-link\] skills/alpha') "dry run should describe planned actions`n$($r.Output)"
    # Target exists with something to replace and an orphan to remove.
    [void](Invoke-Install $s)
    [IO.File]::Delete((Join-Path $s.Target 'settings.json'))
    [IO.File]::WriteAllText((Join-Path $s.Target 'settings.json'), "{ `"local`": 1 }`n")
    [IO.Directory]::Delete((Join-Path $s.Global 'skills\beta'), $true)
    $before = (Get-Snapshot $s.Target @('.')) + "`n" + (Get-TreeHashes $s.Target)
    $r2 = Invoke-Install $s -ExtraArgs @('-DryRun')
    $after = (Get-Snapshot $s.Target @('.')) + "`n" + (Get-TreeHashes $s.Target)
    Assert-That ($r2.Code -eq 0) "dry run exit code should be 0 but was $($r2.Code)`n$($r2.Output)"
    Assert-That ($before -eq $after) 'dry run changed the target directory'
    Assert-That ($r2.Output -match '\[would-replace\] settings\.json') "dry run should report the replacement`n$($r2.Output)"
    Assert-That ($r2.Output -match '\[would-remove\] skills/beta') "dry run should report the orphan removal`n$($r2.Output)"
}

# ---------------------------------------------------------------------------
# Report
# ---------------------------------------------------------------------------

try { Remove-Tree $WorkRoot } catch { Write-Warning "Could not remove $WorkRoot : $($_.Exception.Message)" }

$failedScenarios = @($script:Failures | ForEach-Object { ($_ -split '\]')[0] } | Sort-Object -Unique)
Write-Host ''
Write-Host ("Passed: {0}  Failed: {1}" -f $script:Passed.Count, $failedScenarios.Count)
foreach ($f in $script:Failures) { Write-Host "  $f" -ForegroundColor Red }
if ($script:Failures.Count -gt 0) { exit 1 }
exit 0
