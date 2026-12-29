<#
.SYNOPSIS
    Installs the Witchspire mod in this folder into the game.

.DESCRIPTION
    Two things happen:

      1. Every .as file the mod ships is copied into its own folder under the
         game's live Hercules\Script\Mods. Witchspire recompiles that folder
         from source on every launch, even in the Shipping build, which is what
         makes a plain source drop-in work at all.

      2. A handful of small hooks are applied inside the game's own scripts.
         Angelscript cannot override or monkey-patch an existing class, and the
         interesting members are protected, so some features have no other way
         in. Each hook is one or two lines wrapped in WITCHSPIRE-MOD BEGIN/END
         markers that do nothing but call into a file from step 1. The pristine
         original of every file touched is copied to
         Hercules\WitchspireModBackups first, and -Revert puts them all back.

    The hooks live in tools\hooks.json, shared with the Linux installer so the
    two can't drift apart. An anchor must match the game source exactly once; if
    a game update moves one, this fails loudly and changes nothing rather than
    half-applying.

    Safe to re-run: an already-patched file is rolled back to pristine and
    re-patched, so hooks are refreshed rather than stacked.

    Each mod keeps to its own folder under Mods and its own list of game files,
    so installing Witchspire Quality of Life and Witchspire Passive Skill
    Effects together is safe in either order, and removing one leaves the other
    working.

.PARAMETER GamePath
    The Witchspire install folder - the one containing "Hercules". Found
    automatically from Steam when omitted.

.PARAMETER Revert
    Remove this mod and restore the game files it touched from their backups.

.PARAMETER DryRun
    Print what would change and write nothing.

.PARAMETER Mod
    Which mod to install, when running from a checkout of the repo rather than
    from a release download - the name of a folder under mods\. Ignored (and
    unnecessary) when this script sits next to the mod it installs, which is how
    a release download is laid out.

.EXAMPLE
    .\install.ps1
.EXAMPLE
    .\install.ps1 -GamePath "D:\SteamLibrary\steamapps\common\Witchspire"
.EXAMPLE
    .\install.ps1 -Revert
.EXAMPLE
    .\tools\install.ps1 -Mod WitchspireQoL          # from a checkout of the repo
#>
[CmdletBinding()]
param(
    [string] $GamePath,
    [string] $Mod,
    [switch] $Revert,
    [switch] $DryRun
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$Marker          = 'WITCHSPIRE-MOD'
$BackupDirName   = 'WitchspireModBackups'
$Root            = Split-Path -Parent $PSScriptRoot

# A release download has hooks.json next to this script and the mod around it; a
# checkout has one shared copy of this script and the mods under mods\.
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'hooks.json') -PathType Leaf) {
    $ModRoot = $Root
} else {
    if (-not $Mod) {
        Write-Host "Run this from a release download, or pass -Mod with one of:" -ForegroundColor Red
        Get-ChildItem -LiteralPath (Join-Path $Root 'mods') -Directory | ForEach-Object { Write-Host "  $($_.Name)" }
        exit 1
    }
    $ModRoot = Join-Path (Join-Path $Root 'mods') $Mod
}

$HooksFile = Join-Path (Join-Path $ModRoot 'tools') 'hooks.json'

$script:Failed = $false

function Write-Step { param([string] $Message) Write-Host $Message }
function Write-Item { param([string] $Message) Write-Host "  $Message" }
function Write-Problem {
    param([string] $Message)
    Write-Host "  $Message" -ForegroundColor Red
    $script:Failed = $true
}

#--------------------------------------------------------------------------
# Finding the game
#--------------------------------------------------------------------------

# Steam records its own location in the registry and every extra library folder
# in steamapps\libraryfolders.vdf, so a game on a second drive is still found.
function Get-SteamLibraryRoots {
    $roots = New-Object System.Collections.Generic.List[string]

    foreach ($candidate in @(
        @{ Path = 'HKCU:\Software\Valve\Steam';             Name = 'SteamPath' },
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam'; Name = 'InstallPath' },
        @{ Path = 'HKLM:\SOFTWARE\Valve\Steam';             Name = 'InstallPath' }
    )) {
        try {
            $value = (Get-ItemProperty -Path $candidate.Path -Name $candidate.Name -ErrorAction Stop).($candidate.Name)
            if ($value) { $roots.Add(($value -replace '/', '\')) }
        } catch {
            # No such key on this machine; try the next one.
        }
    }

    foreach ($steamRoot in @($roots)) {
        $vdf = Join-Path (Join-Path $steamRoot 'steamapps') 'libraryfolders.vdf'
        if (-not (Test-Path -LiteralPath $vdf)) { continue }
        foreach ($line in Get-Content -LiteralPath $vdf) {
            # Lines look like:    "path"    "D:\\SteamLibrary"
            if ($line -match '"path"\s+"(.+)"') {
                $roots.Add(($matches[1] -replace '\\\\', '\'))
            }
        }
    }

    return ($roots | Select-Object -Unique)
}

function Find-GamePath {
    foreach ($library in Get-SteamLibraryRoots) {
        $candidate = Join-Path (Join-Path (Join-Path $library 'steamapps') 'common') 'Witchspire'
        if (Test-Path -LiteralPath (Join-Path (Join-Path $candidate 'Hercules') 'Script')) {
            return $candidate
        }
    }
    return $null
}

#--------------------------------------------------------------------------
# File helpers - byte-exact, so a patched game file differs only where a hook
# was added. The game ships CRLF; this keeps whatever each file already uses
# and never introduces a BOM.
#--------------------------------------------------------------------------

function Read-GameText {
    param([string] $Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    $encoding = New-Object System.Text.UTF8Encoding($false)
    $text = $encoding.GetString($bytes)
    $newline = "`n"
    if ($text.Contains("`r`n")) { $newline = "`r`n" }
    return @{
        Text    = $text.Replace("`r`n", "`n")
        Newline = $newline
    }
}

function Write-GameText {
    param([string] $Path, [string] $Text, [string] $Newline)
    $directory = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllBytes($Path, $encoding.GetBytes($Text.Replace("`n", $Newline)))
}

function Measure-Occurrence {
    param([string] $Haystack, [string] $Needle)
    $count = 0
    $index = $Haystack.IndexOf($Needle, [System.StringComparison]::Ordinal)
    while ($index -ge 0) {
        $count++
        $index = $Haystack.IndexOf($Needle, $index + $Needle.Length, [System.StringComparison]::Ordinal)
    }
    return $count
}

# Replaces the first occurrence only, matching the Linux installer. Replacing
# every occurrence would differ whenever one hook's replacement happens to
# contain a later hook's anchor.
function Replace-Once {
    param([string] $Haystack, [string] $Needle, [string] $Replacement)
    $index = $Haystack.IndexOf($Needle, [System.StringComparison]::Ordinal)
    if ($index -lt 0) { return $Haystack }
    return $Haystack.Substring(0, $index) + $Replacement + $Haystack.Substring($index + $Needle.Length)
}

# This version's hooks, applied in declared order.
function Invoke-ApplyHunks {
    param([string] $Text, $Hooks)
    foreach ($hook in $Hooks) {
        $Text = Replace-Once -Haystack $Text -Needle $hook.anchor -Replacement $hook.replacement
    }
    return $Text
}

# Removes this version's hooks from a patched file, or $null if it can't.
#
# The pristine source of a hooked file is recoverable from the file itself:
# every replacement in hooks.json contains its own anchor verbatim, so undoing
# them - last first, since one hook's anchor can sit inside another's
# replacement - leaves exactly the game's own code. $null means the file carries
# hooks that are not this version's.
#
# This is preferred over restoring the backup because undoing our own lines can
# only ever yield the game source as it is on disk *now*, whereas a backup is a
# copy of the game as it was at install time, and a game update in between makes
# restoring it a downgrade.
function Invoke-UnpatchHunks {
    param([string] $Text, $Hooks)

    for ($i = $Hooks.Count - 1; $i -ge 0; $i--) {
        $hook = $Hooks[$i]
        if ($Text.IndexOf($hook.replacement, [System.StringComparison]::Ordinal) -lt 0) {
            return $null
        }
        $Text = Replace-Once -Haystack $Text -Needle $hook.replacement -Replacement $hook.anchor
    }

    if ($Text.Contains($Marker)) { return $null }
    return $Text
}

#--------------------------------------------------------------------------
# Hooks
#--------------------------------------------------------------------------

# hooks.json is keyed by feature; a patch is applied per game file, so flatten
# to by-file while keeping each file's hooks in their declared order.
function Get-HooksByFile {
    $byFile = New-Object System.Collections.Specialized.OrderedDictionary

    foreach ($featureProperty in $script:HooksDoc.features.PSObject.Properties) {
        foreach ($hook in $featureProperty.Value.hooks) {
            $relative = $hook.file.Replace('/', [System.IO.Path]::DirectorySeparatorChar)
            if (-not $byFile.Contains($relative)) {
                $byFile.Add($relative, (New-Object System.Collections.Generic.List[object]))
            }
            $byFile[$relative].Add($hook)
        }
    }

    return $byFile
}

function Get-BackupPath {
    param([string] $ScriptRoot, [string] $Relative)
    return Join-Path (Join-Path (Split-Path -Parent $ScriptRoot) $BackupDirName) $Relative
}

function Invoke-PatchFile {
    param([string] $ScriptRoot, [string] $Relative, $Hooks)

    $target = Join-Path $ScriptRoot $Relative
    if (-not (Test-Path -LiteralPath $target -PathType Leaf)) {
        Write-Problem "missing game file: $Relative"
        return
    }

    $source  = Read-GameText -Path $target
    $backup  = Get-BackupPath -ScriptRoot $ScriptRoot -Relative $Relative
    $haveBackup = Test-Path -LiteralPath $backup -PathType Leaf

    if ($source.Text.Contains($Marker)) {
        # Already carries hooks. Strip our own lines back out to get the pristine
        # file, which keeps whatever the game's own code says *now* - the backup
        # is only a fallback, because it may predate a game update.
        $pristine = Invoke-UnpatchHunks -Text $source.Text -Hooks $Hooks

        if ($null -ne $pristine) {
            $source = @{ Text = $pristine; Newline = $source.Newline }
        } elseif ($haveBackup) {
            # Hooks from some other version of this mod - an upgrade, normally,
            # since a version that edits a hook's text can no longer recognise
            # the lines the previous one left behind. The backup is the way
            # back, and what makes it trustworthy is that it carries no marker
            # of its own: this installer only ever writes a backup from a file
            # it has established is the game's own code. It does not have to
            # reproduce the file in front of us - that test could only pass
            # while a mod's hooks never changed, and a game update, the case it
            # was aimed at, leaves marker-free source that lands in the branch
            # below instead.
            $fromBackup = Read-GameText -Path $backup
            if ($fromBackup.Text.Contains($Marker)) {
                Write-Problem ("$Relative carries hooks this installer doesn't recognise and its backup " +
                               "under $BackupDirName\ is itself patched, so the game's own code can't be " +
                               "recovered from either. Verify the game files through Steam, then install again.")
                return
            }
            $source = $fromBackup
        } else {
            Write-Problem ("$Relative already carries hooks but its backup under $BackupDirName\ is gone, " +
                           "so they can't be refreshed. Verify the game files through Steam to restore it.")
            return
        }

        # Whatever it was patched from, the pristine copy just recovered is the
        # current one; a stale backup from before a game update is replaced.
        if (-not $DryRun) {
            Write-GameText -Path $backup -Text $source.Text -Newline $source.Newline
        }
    } elseif ($haveBackup) {
        # No hooks in the file but a backup beside it: a game update has replaced
        # this file since the last install, so the backup is a copy of the
        # *previous* version of the game's source. Keeping it would mean the next
        # uninstall quietly downgrading one of the game's own files. The file in
        # front of us is the pristine new version, so it becomes the backup.
        if (-not $DryRun) {
            Write-GameText -Path $backup -Text $source.Text -Newline $source.Newline
        }
        Write-Item "refreshed backup after a game update: $Relative"
    }

    $text = $source.Text

    foreach ($hook in $Hooks) {
        $count = Measure-Occurrence -Haystack $text -Needle $hook.anchor
        if ($count -ne 1) {
            # The pristine text recovered above is written back before giving up.
            # Otherwise a file that still held the *previous* version's hooks
            # keeps them, while the mod's own scripts beside it have already been
            # replaced with this version's - so those hooks can call functions
            # that no longer exist, which fails the game's whole script compile
            # at a startup dialog. Vanilla plus a missing feature is the safe way
            # to fail. Matches patch_game_scripts.py.
            if (-not $DryRun -and (Read-GameText -Path $target).Text.Contains($Marker)) {
                Write-GameText -Path $target -Text $text -Newline $source.Newline
            }

            Write-Problem ("${Relative}: expected exactly one match for an anchor, found $count. " +
                           "The game was probably updated; the hook needs re-checking against the new " +
                           "source. The file has been left as the game's own code.")
            return
        }
    }

    $text = Invoke-ApplyHunks -Text $text -Hooks $Hooks

    $plural = 'hooks'
    if ($Hooks.Count -eq 1) { $plural = 'hook' }

    if ($DryRun) {
        Write-Item "would patch: $Relative ($($Hooks.Count) $plural)"
        return
    }

    if (-not $haveBackup) {
        Write-GameText -Path $backup -Text $source.Text -Newline $source.Newline
    }
    Write-GameText -Path $target -Text $text -Newline $source.Newline
    Write-Item "patched: $Relative ($($Hooks.Count) $plural)"
}

# Puts one game file back the way the game shipped it. Prefers undoing this
# version's hooks in place over restoring the backup, for the reason in
# Invoke-UnpatchHunks: the backup can predate a game update, and writing it back
# would quietly revert that update. $Hooks is $null when the caller has no hook
# list to undo with (clearing out a v1.0 install).
function Invoke-RevertFile {
    param([string] $ScriptRoot, [string] $Relative, $Hooks = $null)

    $target = Join-Path $ScriptRoot $Relative
    $backup = Get-BackupPath -ScriptRoot $ScriptRoot -Relative $Relative
    $haveTarget = Test-Path -LiteralPath $target -PathType Leaf
    $haveBackup = Test-Path -LiteralPath $backup -PathType Leaf

    if ($haveTarget -and -not (Read-GameText -Path $target).Text.Contains($Marker)) {
        # Already the game's own file: an update replaced it, or the player
        # verified integrity. Any backup beside it is older than what is there.
        if ($haveBackup) {
            if (-not $DryRun) { Remove-Item -LiteralPath $backup -Force }
            Write-Item "already vanilla (game-updated since install): $Relative"
            Remove-EmptyBackupDirs -ScriptRoot $ScriptRoot -Backup $backup
            return
        }
        Write-Item "not patched: $Relative"
        return
    }

    if ($haveTarget -and $null -ne $Hooks) {
        $source = Read-GameText -Path $target
        $pristine = Invoke-UnpatchHunks -Text $source.Text -Hooks $Hooks
        if ($null -ne $pristine) {
            if ($DryRun) {
                Write-Item "would revert: $Relative"
                return
            }
            Write-GameText -Path $target -Text $pristine -Newline $source.Newline
            if ($haveBackup) { Remove-Item -LiteralPath $backup -Force }
            Write-Item "reverted: $Relative"
            Remove-EmptyBackupDirs -ScriptRoot $ScriptRoot -Backup $backup
            return
        }
    }

    if (-not $haveBackup) {
        if ($haveTarget) {
            Write-Problem ("$Relative is patched but its backup under $BackupDirName\ is gone. " +
                           "Verify the game files through Steam to restore it.")
            return
        }
        Write-Item "not patched: $Relative"
        return
    }

    if ($DryRun) {
        Write-Item "would revert: $Relative"
        return
    }

    $pristine = Read-GameText -Path $backup
    Write-GameText -Path $target -Text $pristine.Text -Newline $pristine.Newline
    Remove-Item -LiteralPath $backup -Force

    Write-Item "reverted from backup: $Relative"
    Remove-EmptyBackupDirs -ScriptRoot $ScriptRoot -Backup $backup
}

# Leave no empty scaffolding behind in the game install.
function Remove-EmptyBackupDirs {
    param([string] $ScriptRoot, [string] $Backup)

    if ($DryRun) { return }

    $backupRoot = Join-Path (Split-Path -Parent $ScriptRoot) $BackupDirName
    $directory = Split-Path -Parent $Backup
    while ($directory -and (Test-Path -LiteralPath $directory)) {
        if ((Get-ChildItem -LiteralPath $directory -Force | Measure-Object).Count -gt 0) { break }
        $parent = Split-Path -Parent $directory
        Remove-Item -LiteralPath $directory -Force
        if ($directory -eq $backupRoot) { break }
        $directory = $parent
    }
}

#--------------------------------------------------------------------------
# The v1.0 layout
#--------------------------------------------------------------------------

# The folder names the one-mod v1.0 release installed directly under
# Hercules\Script\Mods. Everything since installs into a folder named after the
# mod instead, so these are unambiguous: nothing else puts them there.
$LegacyModDirs = @('AutoRun', 'CraftingQuantity', 'HotDeposit', 'PassiveSkills', 'PickupRange', 'Settings')

# Clears out a v1.0 install if one is still in the game, because the two cannot
# share a script tree.
#
# The game compiles every .as file under Hercules\Script at launch, and v1.0
# declares the same classes and namespaces this does - UPickupRangeSubsystem,
# namespace PassiveSkills and eleven more. Two definitions of one name is a
# compile error, and an Angelscript compile error stops the game at a dialog on
# startup, with no mod loaded and nothing to say which mod caused it.
#
# Both halves have to go: the folders, and the hooks v1.0 left in 14 of the
# game's own script files, which call script functions that go away with those
# folders. The backup directory is the only record of which files v1.0 touched,
# so every file in it is restored - the Linux installer does the same thing
# through patch_game_scripts.py --revert-all.
function Clear-LegacyInstall {
    param([string] $ScriptRoot)

    $modsRoot = Join-Path $ScriptRoot 'Mods'
    $found = @($LegacyModDirs | Where-Object { Test-Path -LiteralPath (Join-Path $modsRoot $_) -PathType Container })
    if ($found.Count -eq 0) { return }

    Write-Step "Found an older Witchspire Quality of Life v1.0 install, which cannot be"
    Write-Step "installed alongside this one - both declare the same script classes, and"
    Write-Step "the game refuses to compile either. Clearing it out first:"

    $backupRoot = Join-Path (Split-Path -Parent $ScriptRoot) $BackupDirName
    if (Test-Path -LiteralPath $backupRoot -PathType Container) {
        foreach ($backup in @(Get-ChildItem -LiteralPath $backupRoot -Recurse -File -Filter '*.as')) {
            $relative = $backup.FullName.Substring($backupRoot.Length).TrimStart([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
            Invoke-RevertFile -ScriptRoot $ScriptRoot -Relative $relative
        }
    }

    foreach ($name in $found) {
        if ($DryRun) {
            Write-Item "would remove: Mods\$name"
            continue
        }
        Remove-Item -LiteralPath (Join-Path $modsRoot $name) -Recurse -Force
        Write-Item "removed: Mods\$name"
    }

    Write-Step "  if you also have Witchspire Passive Skill Effects installed, re-run its"
    Write-Step "  installer afterwards - its hooks were restored along with v1.0's."
}

#--------------------------------------------------------------------------
# Mod files
#--------------------------------------------------------------------------

# Only .as files are copied: the game compiles everything it finds under
# Hercules\Script, and there is no reason to leave the mod's own data files
# sitting in the game install.
#
# The target folder is replaced rather than merged, so a file dropped from a
# later version of the mod doesn't linger in the game install and get compiled.
function Copy-ModFiles {
    param([string] $SourceRoot, [string] $ModTarget)

    $sources = @(Get-ChildItem -LiteralPath $SourceRoot -Recurse -File -Filter '*.as')
    if ($sources.Count -eq 0) {
        Write-Problem "no .as files found under $SourceRoot - is this script still next to the mod folder?"
        return
    }

    if (-not $DryRun -and (Test-Path -LiteralPath $ModTarget)) {
        Remove-Item -LiteralPath $ModTarget -Recurse -Force
    }

    foreach ($file in $sources) {
        $relative = $file.FullName.Substring($SourceRoot.Length).TrimStart([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
        $destination = Join-Path $ModTarget $relative
        if ($DryRun) { continue }
        $directory = Split-Path -Parent $destination
        if (-not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
        }
        Copy-Item -LiteralPath $file.FullName -Destination $destination -Force
    }

    $verb = 'Installed'
    if ($DryRun) { $verb = 'Would install' }
    Write-Step "$verb $($sources.Count) mod file(s) to: $ModTarget"
}

#--------------------------------------------------------------------------
# Main
#--------------------------------------------------------------------------

if (-not (Test-Path -LiteralPath $HooksFile -PathType Leaf)) {
    Write-Host "Could not find the mod's hooks.json ($HooksFile)." -ForegroundColor Red
    Write-Host "Extract the whole download and run the script from inside it."
    exit 1
}

$script:HooksDoc = Get-Content -LiteralPath $HooksFile -Raw -Encoding UTF8 | ConvertFrom-Json
$ModId   = $script:HooksDoc.mod.id
$ModName = $script:HooksDoc.mod.name
$ModMenuKey = $script:HooksDoc.mod.menuKey
$ModSourceRoot = Join-Path (Join-Path (Join-Path $ModRoot 'Script') 'Mods') $ModId

if (-not (Test-Path -LiteralPath $ModSourceRoot -PathType Container)) {
    Write-Host "Could not find the mod's scripts at $ModSourceRoot." -ForegroundColor Red
    Write-Host "Extract the whole download and run the script from inside it."
    exit 1
}

if (-not $GamePath) {
    $GamePath = Find-GamePath
    if ($GamePath) { Write-Step "Found Witchspire at: $GamePath" }
}

if (-not $GamePath) {
    Write-Host "Could not find a Witchspire install automatically." -ForegroundColor Red
    Write-Host "Pass the folder that contains 'Hercules', for example:"
    Write-Host '  .\install.ps1 -GamePath "D:\SteamLibrary\steamapps\common\Witchspire"'
    exit 1
}

$ScriptRoot = Join-Path (Join-Path $GamePath 'Hercules') 'Script'
if (-not (Test-Path -LiteralPath $ScriptRoot -PathType Container)) {
    Write-Host "Could not find Hercules\Script under: $GamePath" -ForegroundColor Red
    Write-Host "That should be the Witchspire folder itself, not the Steam library folder."
    exit 1
}

$ModsRoot  = Join-Path $ScriptRoot 'Mods'
$ModTarget = Join-Path $ModsRoot $ModId
$hooksByFile = Get-HooksByFile

if ($DryRun) { Write-Step "Dry run - nothing will be written." }

Clear-LegacyInstall -ScriptRoot $ScriptRoot

if ($Revert) {
    Write-Step "Removing $ModName"
    Write-Step "Hooks in the game's own scripts:"
    foreach ($relative in $hooksByFile.Keys) {
        Invoke-RevertFile -ScriptRoot $ScriptRoot -Relative $relative -Hooks $hooksByFile[$relative]
    }

    if (Test-Path -LiteralPath $ModTarget) {
        if ($DryRun) {
            Write-Step "Would remove: $ModTarget"
        } else {
            Remove-Item -LiteralPath $ModTarget -Recurse -Force
            Write-Step "Removed: $ModTarget"
        }
    } else {
        Write-Step "Nothing installed at: $ModTarget"
    }

    # Leave no empty Mods folder behind once the last mod is gone.
    if (-not $DryRun -and (Test-Path -LiteralPath $ModsRoot) -and
        ((Get-ChildItem -LiteralPath $ModsRoot -Force | Measure-Object).Count -eq 0)) {
        Remove-Item -LiteralPath $ModsRoot -Force
    }
} else {
    Write-Step "Installing $ModName"
    Copy-ModFiles -SourceRoot $ModSourceRoot -ModTarget $ModTarget

    Write-Step "Hooks in the game's own scripts:"
    foreach ($relative in $hooksByFile.Keys) {
        Invoke-PatchFile -ScriptRoot $ScriptRoot -Relative $relative -Hooks $hooksByFile[$relative]
    }

    if (-not $script:Failed -and -not $DryRun) {
        Write-Step "Launch the game normally through Steam. Press $ModMenuKey in game for this mod's settings."
        Write-Step "To remove it again, run Uninstall.bat (or install.ps1 -Revert)."
    }
}

if ($script:Failed) {
    Write-Host ""
    Write-Host "Something above did not apply. The game files it had already written are consistent," -ForegroundColor Yellow
    Write-Host "but a feature may be missing. Verifying the game files through Steam always restores"  -ForegroundColor Yellow
    Write-Host "a clean install if you want to start over."                                            -ForegroundColor Yellow
    exit 1
}

exit 0
