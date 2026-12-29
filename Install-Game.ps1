<#
.SYNOPSIS
  Installs an old game from an ISO and sets up a better picture for it. Scan-Disc.ps1 finds out which kind of game it is. Launcher.ps1 uses this.
  Games are installed next to the Odkurzacz-GameDiscDustoff folder. Supported so far:
    Piklib / BlooMoo (Aidem Media, "Reksio")   -> cnc-ddraw
    Macromedia Director (Disney, "Kubus"; 16-bit Director 4) -> Magpie
    AIDEM's older games (.ann, no Piklib)      -> cnc-ddraw
    Direct3D 8 games                           -> dgVoodoo2
    Humongous Entertainment (WinG)             -> Magpie
    DreamFactory 5.0                           -> Magpie
    Motivate (Human Code, Mickey Saves the Day) -> dgVoodoo2
.EXAMPLE
  .\Install-Game.ps1 -Iso "D:\game.iso" -Name "Reksio i UFO"
.EXAMPLE
  .\Install-Game.ps1 -Name "Reksio i UFO" -Preset Sharp     # only change the look
.EXAMPLE
  .\Install-Game.ps1 -Iso "D:\game.iso" -Name "x" -Detect   # only show what would be done
#>
[CmdletBinding()]
param(
    [string]$Iso,
    [string]$Name,
    [ValidateSet('AI', 'SmoothAI', 'HD', 'Smooth', 'Sharp', 'Soft', 'Original')][string]$Preset,   # see $looksOf in src\Common.ps1
    [string]$WindowClass = 'ImlWinCls',                                          # Director games only
    [switch]$Detect,
    [switch]$NoShortcut
)
$ErrorActionPreference = 'Stop'

$tools    = $PSScriptRoot
. (Join-Path $tools 'src\Common.ps1')


$Name = Get-PlainName $Name
if (-not $Name) { throw 'Give the game a name with -Name.' }
$gameDir  = Join-Path (Split-Path $tools) $Name
$cfgPath  = Join-Path $gameDir 'game.json'
$sevenZip = & (Join-Path $tools 'Setup-Helpers.ps1')

function Find-PiklibExe([string]$Dir) {
    $ini = Join-Path $Dir 'INSTALL.INI'
    if (Test-Path -LiteralPath $ini) {
        foreach ($line in Get-Content -LiteralPath $ini) {
            if ($line -match '^\s*programexe_name\s*=\s*(\S.*?)\s*$' -and (Test-Path -LiteralPath (Join-Path $Dir $Matches[1]))) { return $Matches[1] }
        }
    }
    $found = @(Get-ChildItem -LiteralPath $Dir -Filter *.exe -File | Where-Object {
        [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($_.FullName)) -match '(?i)(piklib\d*|bloomoo\w*)\.dll'
    })
    if ($found.Count -eq 1) { return $found[0].Name }
    throw "Expected one game EXE in '$Dir', found $($found.Count): $($found.Name -join ', ')"
}

function Set-CncDdraw([string]$Dir, [string]$Look) {
    Copy-Item -Path (Join-Path $tools 'helpers\cnc-ddraw\*') -Destination $Dir -Recurse -Force
    # windowed + fullscreen together mean borderless full screen
    $settings = [ordered]@{ windowed = 'true'; fullscreen = 'true'; maintas = 'true'; renderer = 'opengl'; shader = $shaders[$Look]; savesettings = '0' }
    # A plain window in the game's own size for Magpie, which also takes care of the mouse.
    if ($Look -eq 'AI') { $settings.fullscreen = 'false'; $settings.border = 'false'; $settings.resizable = 'false'; $settings.devmode = 'true' }
    $iniPath = Join-Path $Dir 'ddraw.ini'
    $ini = [IO.File]::ReadAllText($iniPath)
    foreach ($key in $settings.Keys) {
        $rx = [regex]"(?m)^$key=[^\r\n]*"   # first match only: the global [ddraw] section
        if (-not $rx.IsMatch($ini)) { throw "Setting '$key' not found in ddraw.ini" }
        $ini = $rx.Replace($ini, "$key=$($settings[$key])", 1)
    }
    [IO.File]::WriteAllText($iniPath, $ini)
}

function Set-DgVoodoo([string]$Dir, [string]$Look, [string]$Engine) {
    $source = Join-Path $tools 'helpers\dgVoodoo2'
    # Direct3D 8 games load D3D8.dll from the game folder. Motivate games load DirectDraw and Direct3D 7.
    if ($Engine -eq 'Motivate') {
        Copy-Item -LiteralPath (Join-Path $source 'MS\x86\DDraw.dll') -Destination $Dir -Force
        Copy-Item -LiteralPath (Join-Path $source 'MS\x86\D3DImm.dll') -Destination $Dir -Force
    }
    else { Copy-Item -LiteralPath (Join-Path $source 'MS\x86\D3D8.dll') -Destination $Dir -Force }
    # The game keeps its own resolution; dgVoodoo2 draws it with more pixels and keeps the 4:3 shape.
    $settings = [ordered]@{ ScalingMode = 'stretched_ar'; FullscreenAttributes = 'fake'; dgVoodooWatermark = 'false'; DirectXForceVerticalSync = 'true' }
    if ($Look -eq 'HD') { $settings.DirectXResolution = 'max'; $settings.DirectXAntialiasing = '4x'; $settings.Filtering = '16' }
    # Motivate reads the desktop pointer. dgVoodoo otherwise pulls that pointer back into a 640x480 box.
    if ($Engine -eq 'Motivate') { $settings.FreeMouse = 'true' }
    $ini = [IO.File]::ReadAllText((Join-Path $source 'dgVoodoo.conf'))
    $directX = $ini.IndexOf('[DirectX]')
    foreach ($key in $settings.Keys) {
        # These also exist in the [Glide] section, which comes first.
        $name = $key -replace '^DirectX', ''
        $rx = [regex]"(?m)^$name( *)=[^\r\n]*"
        $from = if ($key -eq $name) { 0 } else { $directX }
        if (-not $rx.IsMatch($ini, $from)) { throw "Setting '$name' not found in dgVoodoo.conf" }
        $ini = $rx.Replace($ini, "$name`$1= $($settings[$key])", 1, $from)
    }
    [IO.File]::WriteAllText((Join-Path $Dir 'dgVoodoo.conf'), $ini)
}

# What the game's own setup program would write into the registry. Windows shows old programs these entries
# as if they were in HKEY_LOCAL_MACHINE, so no administrator rights are needed.
function Set-GameRegistry($Entries, [string]$Dir) {
    foreach ($entry in $Entries) {
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey("Software\Classes\VirtualStore\MACHINE\SOFTWARE\WOW6432Node\$($entry.Key)")
        $key.SetValue($entry.Value, $Dir); $key.Close()
    }
}

if ($Iso) {
    if (-not (Test-Path -LiteralPath $Iso)) { throw "ISO not found: $Iso" }
    $Iso = (Resolve-Path -LiteralPath $Iso).ProviderPath
    $layout = & (Join-Path $tools 'Scan-Disc.ps1') -Iso $Iso
    Write-Host "Detected: $($layout.Engine), disc folder '\$($layout.Folder)', EXE $(if ($layout.Exe) { $layout.Exe } else { '(from INSTALL.INI)' })"
    if ($Detect) { return $layout }
    if (-not $layout.Engine) { throw 'Unknown game type: no engine that this tool knows was found on the disc.' }

    if (Test-Path -LiteralPath $gameDir) { Write-Host "'$gameDir' already exists: keeping its files, updating settings only." }
    else { Write-Host "Extracting to $gameDir ..." }
    if ($layout.Engine -eq 'Motivate') {
        # The setup program copies binaries to the game folder, resources beside them, and the INI files into the root.
        # Scene archives stay on the disc, under setup\cd.
        if (-not (Test-Path -LiteralPath $gameDir)) {
            $target = Join-Path $tools '_extract'
            if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
            & $sevenZip x $Iso "-o$target" -y 'setup\hd' | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "7-Zip failed with exit code $LASTEXITCODE" }
            $hd = Join-Path $target 'setup\hd'
            New-Item -ItemType Directory -Force $gameDir | Out-Null
            Copy-Item -Path (Join-Path $hd 'binaries\*') -Destination $gameDir -Recurse -Force
            Copy-Item -Path (Join-Path $hd 'resources') -Destination (Join-Path $gameDir 'resources') -Recurse -Force
            Remove-Item -LiteralPath $target -Recurse -Force
        }
        $ini = Join-Path $gameDir 'resources\universal\ini'
        if (-not (Test-Path -LiteralPath $ini)) { throw 'The Motivate INI files were not found after extracting.' }
        Copy-Item -Path (Join-Path $ini '*') -Destination $gameDir -Force
        if (-not (Test-Path -LiteralPath (Join-Path $gameDir 'Steamboat.exe'))) { throw 'Steamboat.exe was not found after extracting.' }
        if (-not (Test-Path -LiteralPath (Join-Path $gameDir 'engine.ini'))) { throw 'engine.ini was not found after extracting.' }
    }
    elseif ($layout.Files) {
        # A few files only. In an existing folder this adds what is missing.
        & $sevenZip e $Iso "-o$gameDir" -y -aos $layout.Files | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "7-Zip failed with exit code $LASTEXITCODE" }
    }
    elseif (-not (Test-Path -LiteralPath $gameDir)) {
        $target = if ($layout.Folder) { Join-Path $tools '_extract' } else { $gameDir }
        $what = if ($layout.Folder) { $layout.Folder } else { '-x!directX' }
        & $sevenZip x $Iso "-o$target" -y $what | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "7-Zip failed with exit code $LASTEXITCODE" }
        if ($layout.Folder) {
            Move-Item -LiteralPath (Join-Path $target $layout.Folder) -Destination $gameDir
            Remove-Item -LiteralPath $target -Recurse -Force
        }
    }
    Get-ChildItem -LiteralPath $gameDir -Recurse -File | Where-Object IsReadOnly | ForEach-Object { $_.IsReadOnly = $false }
    $cfg = [ordered]@{ Iso = $Iso; Exe = $layout.Exe; Scaler = $layout.Scaler; Preset = $looksOf[$layout.Scaler][0]; Engine = $layout.Engine; Publisher = $layout.Publisher }
    if ($layout.Bits) { $cfg.Bits = $layout.Bits }
    if ($layout.Bits -eq 16) { Set-Win16Compat (Join-Path $gameDir $layout.Exe) }
    if ($layout.Engine -eq 'Director') {
        # Director 8 uses ImlWinCls. Director 4 under winevdm uses ASIMainWndClass.
        $cfg.WindowClass = if ($layout.Bits -eq 16) { 'ASIMainWndClass' } else { $WindowClass }
    }
    if ($layout.Engine -eq 'Piklib') { $cfg.Exe = Find-PiklibExe $gameDir }
    if ($layout.Engine -eq 'HE (WinG)') {
        # The 16-bit launcher cannot start on this Windows. The .W32 is the 32-bit game, under the name Windows will run.
        $engine = Get-ChildItem -LiteralPath $gameDir -Filter *.w32 | Select-Object -First 1
        if (-not $engine) { throw 'The Humongous game program was not found after extracting.' }
        Copy-Item -LiteralPath $engine.FullName -Destination (Join-Path $gameDir $layout.Exe) -Force
        $cfg.Project = [IO.Path]::GetFileNameWithoutExtension($layout.Exe)
        Repair-WinG32 $gameDir
        Repair-HeSameFileCheck (Join-Path $gameDir $layout.Exe)
        $heEngine = Get-HeEnginePath $gameDir $layout.Exe
        Repair-HePalette $heEngine
        Repair-HeWindow $heEngine
        Repair-HeRefresh $heEngine
        Repair-HeSound $heEngine
        Repair-HeVideoWarning $heEngine
        Set-HeGamesIni $gameDir $cfg.Project
        # The window fix already read the size the game shows. Putt-Putt games, and other very small pictures, start with Smooth-AI.
        $picture = Find-HePictureSize ([IO.File]::ReadAllBytes($heEngine))
        $cfg.Preset = Get-SmallPictureLook $picture.Width $picture.Height $Name $cfg.Project
    }
    if ($layout.Registry) { $cfg.Registry = @($layout.Registry) }
    if ($layout.Engine -eq 'Motivate') {
        Set-MotivatePaths $gameDir
        $cfg.Registry = @([pscustomobject]@{ Key = 'MotionFactory\Steamboat'; Value = 'MFDATAPATH' })
    }
    if ($layout.Engine -eq 'DreamFactory 5.0') {
        # The runtime looks for the bootfile and its settings next to the program. On the disc they sit in Assets.
        foreach ($fileName in @('bootfile.boot', [IO.Path]::ChangeExtension($layout.Exe, '.ini'))) {
            $dest = Join-Path $gameDir $fileName
            if (Test-Path -LiteralPath $dest) { continue }
            $src = Get-ChildItem -LiteralPath $gameDir -Recurse -Filter $fileName -File | Where-Object { $_.DirectoryName -ne $gameDir } | Select-Object -First 1
            if ($src) { Copy-Item -LiteralPath $src.FullName -Destination $dest }
        }
        if (-not (Test-Path -LiteralPath (Join-Path $gameDir 'bootfile.boot'))) { throw 'The DreamFactory bootfile was not found after extracting.' }
    }
}
else {
    if (-not (Test-Path -LiteralPath $cfgPath)) { throw "'$Name' is not installed. Pass -Iso to install it." }
    $cfg = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $cfg | Add-Member Scaler (Get-GameScaler $cfg) -Force
    $cfg | Add-Member Preset (Get-GamePreset $cfg $gameDir) -Force
}

if ($Preset) { $cfg.Preset = $Preset }
if ($looksOf[$cfg.Scaler] -notcontains $cfg.Preset) { throw "This game has no look '$($cfg.Preset)'. Choose one of: $($looksOf[$cfg.Scaler] -join ', ')" }
if ($cfg.Scaler -eq 'cnc-ddraw') { Set-CncDdraw $gameDir $cfg.Preset }
if ($cfg.Scaler -eq 'dgVoodoo2') { Set-DgVoodoo $gameDir $cfg.Preset $cfg.Engine }
if ($cfg.Engine -eq 'Motivate') { Set-MotivatePaths $gameDir }
elseif ($cfg.Registry) { Set-GameRegistry $cfg.Registry $gameDir }
$cfg | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $cfgPath -Encoding UTF8

# Corrections for single games: each script knows whether it fits.
foreach ($fix in Get-ChildItem (Join-Path $tools 'fixes') -Filter *.ps1) {
    if (& $fix.FullName -GameDir $gameDir -Check) {
        Write-Host "Applying the fixes for $($fix.BaseName) ..."
        & $fix.FullName -GameDir $gameDir | Write-Host
    }
}

if (-not $NoShortcut) {
    $lnk = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) "$Name.lnk"))
    $lnk.TargetPath = "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe"
    $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$(Join-Path $tools 'Start-Game.ps1')`" -Name `"$Name`""
    $lnk.IconLocation = "$(Join-Path $gameDir $cfg.Exe),0"
    $lnk.WindowStyle = 7
    $lnk.WorkingDirectory = $gameDir
    $lnk.Save()
}
Write-Host "Ready: $Name  [$($cfg.Scaler), preset $($cfg.Preset)]"
