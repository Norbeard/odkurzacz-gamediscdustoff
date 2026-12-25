<#
.SYNOPSIS
  Launches an installed game through its launcher, takes screenshots, reports its state, then closes it.
.EXAMPLE
  .\Test-Game.ps1 -Name "Game name" -At 8,20 -Tag Smooth
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Name,
    [int[]]$At = @(8, 20),
    [string]$Tag = 'test'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$gameDir = Join-Path (Split-Path $root) $Name
$cfg = Get-Content -LiteralPath (Join-Path $gameDir 'game.json') -Raw -Encoding UTF8 | ConvertFrom-Json

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -Namespace Dustoff -Name Native -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
'@
[void][Dustoff.Native]::SetProcessDPIAware()

$shots = Join-Path $PSScriptRoot 'screenshots'
New-Item -ItemType Directory -Force $shots | Out-Null
$launcher = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $root 'Start-Game.ps1')`"", '-Name', "`"$Name`"")
$procName = [IO.Path]::GetFileNameWithoutExtension($cfg.Exe)
$p = $null
for ($i = 0; $i -lt 60 -and -not $p; $i++) { Start-Sleep -Milliseconds 250; $p = Get-Process $procName -ErrorAction SilentlyContinue | Select-Object -First 1 }
if (-not $p) { if (-not $launcher.HasExited) { $launcher.Kill() }; throw 'The game process never started.' }
$start = Get-Date
try {
    foreach ($s in ($At | Sort-Object)) {
        $wait = $s - ((Get-Date) - $start).TotalSeconds
        if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]($wait * 1000)) }
        $p.Refresh()
        if ($p.HasExited) { Write-Host "t=${s}s: game has EXITED"; break }
        $b = New-Object Drawing.Rectangle 0, 0, ([Dustoff.Native]::GetSystemMetrics(0)), ([Dustoff.Native]::GetSystemMetrics(1))   # Screen.Bounds caches the old size
        $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
        $g = [Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
        $file = Join-Path $shots ("{0}-{1}-{2}s.png" -f ($Name -replace '\W+', '_'), $Tag, $s)
        $bmp.Save($file); $g.Dispose(); $bmp.Dispose()
        Write-Host "t=${s}s: responding=$($p.Responding) foreground=$([Dustoff.Native]::GetForegroundWindow() -eq $p.MainWindowHandle) $file"
    }
}
finally {
    if (-not $p.HasExited) {
        [void]$p.CloseMainWindow()
        if ($p.WaitForExit(4000)) { Write-Host 'Closed normally.' } else { $p.Kill(); Write-Host 'Closed by force.' }
    }
    [void]$launcher.WaitForExit(10000)
    Write-Host "ISO still mounted: $((Get-DiskImage -ImagePath $cfg.Iso).Attached)"
}
