<#
.SYNOPSIS
  Removes an installed game: its folder (into the Recycle Bin, with any saved games in it), its desktop shortcut and
  the registry entries this tool made for it. The disc image is not touched. Launcher.ps1 uses this.
.EXAMPLE
  .\Uninstall-Game.ps1 -Name "Reksio i UFO"
#>
param([Parameter(Mandatory)][string]$Name)
$ErrorActionPreference = 'Stop'

# Only a folder right next to this one that this tool has installed.
if ($Name -match '[\\/:*?"<>|]' -or $Name.Trim(' .') -eq '') { throw "'$Name' is not the name of a game." }
$gameDir = Join-Path (Split-Path $PSScriptRoot) $Name
$cfgPath = Join-Path $gameDir 'game.json'
if (-not (Test-Path -LiteralPath $cfgPath)) { throw "'$Name' is not installed." }
$cfg = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
. (Join-Path $PSScriptRoot 'src\Common.ps1')
if ($cfg.Bits -eq 16 -and $cfg.Exe) { Remove-Win16Compat (Join-Path $gameDir $cfg.Exe) }
if ($cfg.Engine -eq 'Motivate') { Remove-MotivatePaths }

foreach ($process in Get-Process) {
    $path = try { $process.Path } catch { }
    if ($path -and $path.StartsWith("$gameDir\", 'OrdinalIgnoreCase')) { throw 'Close the game first.' }
}

Write-Host "Removing $Name ..."
Add-Type -AssemblyName Microsoft.VisualBasic
[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($gameDir, 'OnlyErrorDialogs', 'SendToRecycleBin')
if (Test-Path -LiteralPath $gameDir) { throw "The folder could not be removed completely: $gameDir" }

$link = Join-Path ([Environment]::GetFolderPath('Desktop')) "$Name.lnk"
if (Test-Path -LiteralPath $link) {
    # Not a shortcut of the same name that belongs to something else.
    $arguments = (New-Object -ComObject WScript.Shell).CreateShortcut($link).Arguments
    if ($arguments -like '*Start-Game.ps1*') { Remove-Item -LiteralPath $link }
}

# The entry made by the installer, and the settings the game keeps under the same name.
$user = [Microsoft.Win32.Registry]::CurrentUser
foreach ($entry in $cfg.Registry) {
    if (-not $entry.Key -or $entry.Key -notlike '*\*') { continue }
    foreach ($top in 'Software\Classes\VirtualStore\MACHINE\SOFTWARE\WOW6432Node', 'Software') {
        $key = "$top\$($entry.Key)"
        $user.DeleteSubKeyTree($key, $false)
        # Then the levels above it, as long as nothing else is in them.
        while (($key = Split-Path $key) -and $key -ne $top) {
            $open = $user.OpenSubKey($key)
            if (-not $open) { continue }
            $empty = $open.SubKeyCount + $open.ValueCount -eq 0
            $open.Close()
            if (-not $empty) { break }
            $user.DeleteSubKey($key)
        }
    }
}
Write-Host "Removed: $Name"
