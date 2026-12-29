<#
.SYNOPSIS
  Mounts the game's ISO, runs the game (with Magpie upscaling if game.json asks for it), and cleans up afterwards.
#>
param([Parameter(Mandatory)][string]$Name, [switch]$Steam)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'src\Common.ps1')
$magpieDir = Join-Path $PSScriptRoot 'helpers\Magpie'
$mounted = $false
$magpie = $null
$pointerSpeed = 0
$mappedDrives = @()
$desktopSize = $null

function Write-MagpieConfig($Exe, $WindowClass, $Preset, [switch]$HalfPixels, $Crop, [int]$CaptureMethod = 0, [switch]$AllowScalingMaximized) {
    # scalingType 1 = fit to screen. Effects without it have a fixed factor, so a "fit" step follows them.
    $fit = @{ name = 'Bicubic'; scalingType = 1; scale = @{ x = 1.0; y = 1.0 } }
    $effects = switch ($Preset) {
        'AI'       { @{ name = 'Anime4K\Anime4K_Upscale_GAN_x3_L' }, $fit }
        'AI16bit'  { @{ name = 'Anime4K\Anime4K_Upscale_Denoise_L' }, $fit }   # the GAN filter makes dots from the grain of 16-bit pictures
        'Smooth'   { @{ name = 'xBRZ\xBRZ_3x' }, $fit }
        'SmoothAI' { @{ name = 'xBRZ\xBRZ_3x' }, @{ name = 'Anime4K\Anime4K_Restore_L' }, $fit }   # Smooth first, then a same-size pass that keeps more of the drawing
        'Sharp'    { @{ name = 'Anime4K\Anime4K_Upscale_L' }, $fit }
        'Soft'     { , $fit }
        'Original' { , @{ name = 'Nearest'; scalingType = 1; scale = @{ x = 1.0; y = 1.0 } } }
        default    { throw "Unknown Magpie preset '$Preset'" }
    }
    # Some games draw each picture pixel as a 2x2 block. Undo that first, so the look works on the real pixels.
    if ($HalfPixels) { $effects = @(@{ name = 'Nearest'; scalingType = 0; scale = @{ x = 0.5; y = 0.5 } }) + @($effects) }
    $common = @{ scalingMode = 0; captureMethod = $CaptureMethod; fullscreenInitialToolbarState = 0; adjustCursorSpeed = $true; cursorScaling = 6; cursorInterpolationMode = 1 }
    $gameProfile = $common + @{ name = 'Game'; packaged = $false; pathRule = $Exe; classNameRule = $WindowClass; autoScale = 1; launcherPath = ''; launchParameters = '' }
    # Director 4 leaves a white frame around the 512x384 stage. Magpie enlarges only the stage.
    if ($Crop -and ($Crop.Left -or $Crop.Top -or $Crop.Right -or $Crop.Bottom)) {
        $gameProfile.croppingEnabled = $true
        $gameProfile.cropping = @{ left = [double]$Crop.Left; top = [double]$Crop.Top; right = [double]$Crop.Right; bottom = [double]$Crop.Bottom }
    }
    $config = @{
        language = 'en-us'; showNotifyIcon = $true; autoCheckForUpdates = $false
        scalingModes = @(@{ name = $Preset; effects = @($effects) })
        profiles = @(
            $common,
            $gameProfile
        )
    }
    # Magpie 0.13 refuses a maximized window unless this is set. Director 4 starts that way, and restoring it can freeze a fade.
    if ($AllowScalingMaximized) { $config.allowScalingMaximized = $true }
    $dir = Join-Path $magpieDir 'config'
    New-Item -ItemType Directory -Force $dir | Out-Null
    # Without a byte order mark: Magpie's JSON parser does not expect one.
    [IO.File]::WriteAllText((Join-Path $dir 'config.json'), ($config | ConvertTo-Json -Depth 8))
}

function Test-DoubledPicture($Window) {
    # True when the window is the game's picture drawn at double size: every 2x2 block is one colour.
    if ($Window.Width -lt 2 -or $Window.Height -lt 2 -or ($Window.Width % 2) -or ($Window.Height % 2)) { return $false }
    Add-Type -AssemblyName System.Drawing
    if (-not ('Dustoff.Picture' -as [type])) {
        Add-Type -Namespace Dustoff -Name Picture -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr window, IntPtr dc, uint flags);
'@
    }
    $bmp = New-Object Drawing.Bitmap $Window.Width, $Window.Height
    $g = [Drawing.Graphics]::FromImage($bmp)
    $dc = $g.GetHdc()
    $printed = [Dustoff.Picture]::PrintWindow($Window.Handle, $dc, 3)
    $g.ReleaseHdc($dc)
    $g.Dispose()
    if (-not $printed) { $bmp.Dispose(); return $false }
    $colours = @{}
    $doubled = $true
    for ($y = 0; $y -lt $bmp.Height -and $doubled; $y += 2) {
        for ($x = 0; $x -lt $bmp.Width; $x += 2) {
            $a = $bmp.GetPixel($x, $y)
            if ($a.ToArgb() -ne $bmp.GetPixel($x + 1, $y).ToArgb() -or $a.ToArgb() -ne $bmp.GetPixel($x, $y + 1).ToArgb() -or $a.ToArgb() -ne $bmp.GetPixel($x + 1, $y + 1).ToArgb()) { $doubled = $false; break }
            $colours[$a.ToArgb()] = $true
        }
    }
    $bmp.Dispose()
    # A blank capture is one colour too. The game picture uses many.
    return $doubled -and $colours.Count -gt 16
}

function Stop-Magpie($Process) {
    if (-not $Process -or $Process.HasExited) { return }
    Add-Type -Namespace Dustoff -Name Msg -MemberDefinition @'
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern uint RegisterWindowMessage(string s);
[DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
'@
    $quit = [Dustoff.Msg]::RegisterWindowMessage('WM_MAGPIE_QUIT')
    [void][Dustoff.Msg]::PostMessage([IntPtr]0xFFFF, $quit, [IntPtr]::Zero, [IntPtr]::Zero)
    if (-not $Process.WaitForExit(4000)) { $Process.Kill() }
}

$pointerSpeed = Get-PointerSpeed

try {
    $found = Find-LaunchGame $Name -Steam:$Steam
    if (-not $found) { throw "'$Name' is not installed." }
    $gameDir = $found.Dir
    $cfg = $found.Config
    $exe = Join-Path $gameDir $cfg.Exe
    $discRoot = $null
    if ($cfg.Iso) {
        if (-not (Test-Path -LiteralPath $cfg.Iso)) { throw "The game disc image was not found:`n$($cfg.Iso)" }
        if (-not (Get-DiskImage -ImagePath $cfg.Iso).Attached) {
            Mount-DiskImage -ImagePath $cfg.Iso | Out-Null
            $mounted = $true
            for ($i = 0; $i -lt 20 -and -not (Get-DiskImage -ImagePath $cfg.Iso | Get-Volume -ErrorAction SilentlyContinue).DriveLetter; $i++) {
                Start-Sleep -Milliseconds 250
            }
        }
        $discRoot = (Get-DiskImage -ImagePath $cfg.Iso | Get-Volume -ErrorAction SilentlyContinue).DriveLetter
        if ($discRoot) { $discRoot = "${discRoot}:\" }
    }
    if (($cfg.Scaler -eq 'Magpie' -or $cfg.Preset -eq 'AI') -and (Get-Process Magpie -ErrorAction SilentlyContinue)) { throw 'Magpie is already running. Close it first, then start the game again.' }
    if ($cfg.Engine -eq 'Motivate') { Set-MotivatePaths $gameDir }
    if ($cfg.Engine -eq 'HE (WinG)') {
        Repair-WinG32 $gameDir
        Repair-HeSameFileCheck $exe
        $heEngine = Get-HeEnginePath $gameDir $cfg.Exe
        Repair-HePalette $heEngine; Repair-HeWindow $heEngine; Repair-HeRefresh $heEngine; Repair-HeSound $heEngine
        Repair-HeVideoWarning $heEngine
        Set-HeGamesIni $gameDir $cfg.Project
    }
    # 16-bit Windows programs cannot start on 64-bit Windows. winevdm runs the original program.
    $runner = $exe; $runArgs = $null
    $bits = if ($cfg.Bits) { [int]$cfg.Bits } elseif (Test-Path -LiteralPath $exe) { Get-ExeBits $exe } else { $null }
    if ($bits -eq 16 -and [Environment]::Is64BitOperatingSystem) {
        $null = & (Join-Path $PSScriptRoot 'Setup-Helpers.ps1')
        $runner = Find-Otvdm
        if (-not $runner) { throw 'winevdm is missing. It is needed to start this 16-bit game.' }
        $runArgs = "`"$exe`""
        Set-OtvdmPalette   # Director 4 refuses to start unless Windows reports 256 colours
        Set-Win16Compat $exe
        $driveRoot = if ($discRoot) { $discRoot } else { $gameDir }
        $mappedDrives = @(Connect-GameDrives $exe $driveRoot)
    }
    $helperDir = if ($runArgs) { Split-Path $runner } else { $null }
    # winevdm prefixes the window class, so Magpie reads it from the live window.
    $knownClass = if ($bits -eq 16) { $null } else { $cfg.WindowClass }
    $steamConfig = $null
    if ($cfg.Engine -eq 'HE (ScummVM)') {
        $logsDir = Join-Path $PSScriptRoot 'logs'
        New-Item -ItemType Directory -Force $logsDir | Out-Null
        $steamConfig = Join-Path $logsDir 'scummvm.ini'
        Write-SteamScummConfig $found $steamConfig
    }
    if ($cfg.Scaler -eq 'Magpie' -and $knownClass) {
        Write-MagpieConfig $exe $knownClass $cfg.Preset
        $magpie = Start-Process -FilePath (Join-Path $magpieDir 'Magpie.exe') -ArgumentList '-t' -PassThru
        Start-Sleep -Seconds 1
    }
    # Keep the logs of earlier sessions.
    $logs = Join-Path $PSScriptRoot 'logs'
    New-Item -ItemType Directory -Force $logs | Out-Null
    $log = Join-Path $logs 'launcher.log'
    if (Test-Path $log) { Move-Item $log (Join-Path $logs ("launcher-{0:yyyyMMdd-HHmmss}.log" -f (Get-Item $log).LastWriteTime)) -Force }
    $freed = 0
    # Some games switch the monitor to 640x480 and leave it there. Remember the desktop and put it back.
    Add-Type -Namespace Dustoff -Name Disp -MemberDefinition @'
[DllImport("user32.dll")] static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
[DllImport("user32.dll")] static extern int ChangeDisplaySettings(IntPtr mode, int flags);
[DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
public static void Init() { SetProcessDPIAware(); }
public static string Size() { return GetSystemMetrics(0) + "x" + GetSystemMetrics(1); }
public static int Restore() { return ChangeDisplaySettings(IntPtr.Zero, 0); }
delegate bool CB(IntPtr h, IntPtr l);
[DllImport("user32.dll")] static extern bool EnumWindows(CB c, IntPtr l);
[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
[DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
struct RECT { public int L, T, R, B; }
public static void Activate(uint pid) {
    IntPtr best = IntPtr.Zero; long area = 0;
    EnumWindows((h, l) => { uint p; RECT r; GetWindowThreadProcessId(h, out p);
        if (p == pid && IsWindowVisible(h) && GetWindowRect(h, out r)) { long a = (long)(r.R - r.L) * (r.B - r.T); if (a > area) { area = a; best = h; } }
        return true; }, IntPtr.Zero);
    if (best == IntPtr.Zero) return;
    // Windows only lets the process with the latest input change the active window, hence the ALT tap.
    keybd_event(0x12, 0, 0, UIntPtr.Zero); SetForegroundWindow(best); keybd_event(0x12, 0, 2, UIntPtr.Zero);
}
public static uint ForegroundPid() { uint p; GetWindowThreadProcessId(GetForegroundWindow(), out p); return p; }
'@
    [Dustoff.Disp]::Init()
    $desktopSize = [Dustoff.Disp]::Size()
    $displayRestores = 0
    if ($cfg.Scaler -ne 'Magpie' -or -not $knownClass) {
        $started = Get-Date
        "$(Get-Date -Format s) $Name, $(Get-GameScaler $cfg), preset $(Get-GamePreset $cfg $gameDir)" | Set-Content $log
        if ($cfg.Preset -ne 'AI' -and $cfg.Scaler -ne 'Magpie') {
            # also waits for programs the game starts
            if ($runArgs) { $game = Start-Process -FilePath $runner -WorkingDirectory $gameDir -ArgumentList $runArgs -PassThru }
            else { $game = Start-Process -FilePath $runner -WorkingDirectory $gameDir -PassThru }
            while (-not $game.WaitForExit(20)) {
                if ([Dustoff.Disp]::Size() -ne $desktopSize -and $displayRestores -lt 10) {
                    $changed = [Dustoff.Disp]::Size()
                    $result = [Dustoff.Disp]::Restore()
                    $displayRestores++
                    "$(Get-Date -Format s) game set $changed, restore result $result, now $([Dustoff.Disp]::Size())" | Add-Content $log
                }
            }
        }
        else {
            # cnc-ddraw keeps the game in a small window. Magpie starts when that window is there, because it has to know its name.
            Add-Type -Path (Join-Path $PSScriptRoot 'src\GameWindow.cs')
            $dream = $cfg.Engine -eq 'DreamFactory 5.0'
            if ($dream) {
                Add-Type -Namespace Dustoff -Name Dpi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
                [void][Dustoff.Dpi]::SetProcessDPIAware()
                Add-Type -ReferencedAssemblies System.Drawing -Path (Join-Path $PSScriptRoot 'src\DreamFactory.cs')
            }
            if ($steamConfig) {
                # Paths can contain spaces. ScummVM needs each path in quotes.
                $arguments = "--config=`"$steamConfig`" --no-fullscreen --gfx-mode=1x --no-filtering --no-aspect-ratio $($cfg.GameId)"
                $game = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -ArgumentList $arguments -PassThru
            }
            elseif ($runArgs) { $game = Start-Process -FilePath $runner -WorkingDirectory $gameDir -ArgumentList $runArgs -PassThru }
            else { $game = Start-Process -FilePath $exe -WorkingDirectory $gameDir -PassThru }
            $current = ''; $seen = ''; $starts = 0; $activations = 0; $freed = 0; $cropKey = ''
            $minHeight = if ($cfg.Engine -eq 'HE (ScummVM)') { 200 } else { 240 }
            while (-not $game.WaitForExit(300) -or [GameWindow]::IsRunning($gameDir, $helperDir)) {
                if ($game.HasExited) { Start-Sleep -Milliseconds 300 }
                if ([Dustoff.Disp]::Size() -ne $desktopSize -and $displayRestores -lt 10) {
                    $changed = [Dustoff.Disp]::Size()
                    $result = [Dustoff.Disp]::Restore()
                    $displayRestores++
                    "$(Get-Date -Format s) game set $changed, restore result $result, now $([Dustoff.Disp]::Size())" | Add-Content $log
                }
                # DreamFactory asks to run in a small window. Answer that before Magpie covers the box.
                if ($dream -and [DreamFactory]::AcceptWindowPrompt($gameDir)) { "$(Get-Date -Format s) answered the 640x480 prompt" | Add-Content $log }
                $window = [GameWindow]::Find($gameDir, $minHeight, $helperDir)
                if (-not $window) { continue }
                if ($window.Key -eq $current) {
                    # DreamFactory keeps the pointer for its own cursor. Releasing that capture stops clicks and keys.
                    if (-not $dream -and $window.FreeMouse()) { if (-not $freed) { "$(Get-Date -Format s) the game held the mouse, released" | Add-Content $log }; $freed++ }
                    # Shrinking a DreamFactory window turns the picture black. Measure again only after Magpie is down,
                    # because a running Magpie covers the source window.
                    if ($dream -and -not $window.IsMaximized) {
                        Stop-Magpie $magpie
                        $window.Maximize()
                        Start-Sleep -Milliseconds 200
                        $window.Activate()
                        Start-Sleep -Milliseconds 200
                        $cropText = [DreamFactory]::MeasurePicture($window.Handle)
                        if ($cropText) {
                            $parts = $cropText.Split(',')
                            $crop = @{ Left = [int]$parts[0]; Top = [int]$parts[1]; Right = [int]$parts[2]; Bottom = [int]$parts[3] }
                            Write-MagpieConfig $window.Path $window.Class $cfg.Preset -Crop $crop -AllowScalingMaximized
                            $magpie = Start-Process -FilePath (Join-Path $magpieDir 'Magpie.exe') -ArgumentList '-t' -WindowStyle Hidden -PassThru
                            $cropKey = $cropText
                            "$(Get-Date -Format s) DreamFactory window $($window.Width)x$($window.Height), crop $cropText" | Add-Content $log
                        }
                        else { $current = '' }
                    }
                    # Director 4 can put the stage back after a scene change. Recrop; do not restore or shrink the window.
                    if ($bits -eq 16) {
                        if (-not $window.IsMaximized) { $window.Maximize(); Start-Sleep -Milliseconds 200 }
                        if (-not $window.MeasureDirector4()) { continue }
                        if ($window.CropKey -ne $cropKey) {
                            Stop-Magpie $magpie
                            $crop = @{ Left = $window.CropLeft; Top = $window.CropTop; Right = $window.CropRight; Bottom = $window.CropBottom }
                            Write-MagpieConfig $window.Path $window.Class $(if ($cfg.Scaler -eq 'Magpie') { $cfg.Preset } else { 'AI16bit' }) -Crop $crop -CaptureMethod 2 -AllowScalingMaximized
                            $magpie = Start-Process -FilePath (Join-Path $magpieDir 'Magpie.exe') -ArgumentList '-t' -WindowStyle Hidden -PassThru
                            $cropKey = $window.CropKey
                            "$(Get-Date -Format s) Director 4 window $($window.Width)x$($window.Height), crop $($window.CropKey)" | Add-Content $log
                        }
                    }
                    # Magpie only enlarges the active window. Stop as soon as the game has been active once.
                    if ($activations -lt 20) {
                        if ($window.IsActive) { $activations = 20; "$(Get-Date -Format s) game is active" | Add-Content $log }
                        else { $activations++; $window.Activate() }
                    }
                    continue
                }
                if ($window.Key -ne $seen) { $seen = $window.Key; continue }   # wait until it stays
                if ($starts -ge 5) { continue }
                if ($bits -eq 16 -or $dream) {
                    # Leave the maximized window. Restoring it freezes a Director 4 fade, and turns a DreamFactory picture black.
                    if (-not $window.IsMaximized) { $window.Maximize() }
                }
                else { $window.Restore() }   # Magpie will not scale a maximized window
                Start-Sleep -Milliseconds 200
                $window = [GameWindow]::Find($gameDir, $minHeight, $helperDir)
                if (-not $window) { continue }
                if ($bits -eq 16 -and -not $window.MeasureDirector4()) { continue }
                $dreamCrop = $null
                if ($dream) {
                    # Measure only while the game is in front. Another window on top makes the picture look larger.
                    for ($wait = 0; $wait -lt 20 -and -not $window.IsActive; $wait++) {
                        $window.Activate()
                        Start-Sleep -Milliseconds 100
                    }
                    if (-not $window.IsActive) { continue }
                    Start-Sleep -Milliseconds 200
                    $cropText = [DreamFactory]::MeasurePicture($window.Handle)
                    if (-not $cropText) { continue }
                    $parts = $cropText.Split(',')
                    $dreamCrop = @{ Left = [int]$parts[0]; Top = [int]$parts[1]; Right = [int]$parts[2]; Bottom = [int]$parts[3] }
                }
                Stop-Magpie $magpie
                $half = $false
                if ($cfg.Engine -eq 'HE (WinG)' -or $cfg.Engine -eq 'HE (ScummVM)') {
                    # The first painted frame can still be blank. Try a few times before deciding.
                    for ($try = 0; $try -lt 8 -and -not $half; $try++) {
                        $half = Test-DoubledPicture $window
                        if (-not $half) { Start-Sleep -Milliseconds 250 }
                    }
                }
                $crop = if ($dream) { $dreamCrop } elseif ($bits -eq 16) { @{ Left = $window.CropLeft; Top = $window.CropTop; Right = $window.CropRight; Bottom = $window.CropBottom } } else { $null }
                # Graphics Capture can stall a 16-bit Director fade. GDI reads the same picture those games draw.
                $capture = if ($bits -eq 16) { 2 } else { 0 }
                Write-MagpieConfig $window.Path $window.Class $(if ($cfg.Scaler -eq 'Magpie') { $cfg.Preset } else { 'AI16bit' }) -HalfPixels:$half -Crop $crop -CaptureMethod $capture -AllowScalingMaximized:($bits -eq 16 -or $dream)
                # Hidden: otherwise its own window sometimes covers the game.
                $magpie = Start-Process -FilePath (Join-Path $magpieDir 'Magpie.exe') -ArgumentList '-t' -WindowStyle Hidden -PassThru
                $current = $window.Key; $starts++; $activations = 0
                if ($bits -eq 16) { $cropKey = $window.CropKey }
                if ($dream) { $cropKey = $cropText }
                "$(Get-Date -Format s) window '$($window.Class)' $($window.Width)x$($window.Height) of $(Split-Path $window.Path -Leaf), Magpie started$(if ($half) { ', picture pixels doubled' } elseif ($cfg.Engine -eq 'HE (WinG)' -or $cfg.Engine -eq 'HE (ScummVM)') { ', picture pixels not doubled' })$(if ($bits -eq 16) { ", crop $($window.CropKey)" })$(if ($dream) { ", crop $cropText" })" | Add-Content $log
            }
        }
        if ([Dustoff.Disp]::Size() -ne $desktopSize) {
            $result = [Dustoff.Disp]::Restore()
            "$(Get-Date -Format s) desktop restored, result $result, now $([Dustoff.Disp]::Size())" | Add-Content $log
        }
        "$(Get-Date -Format s) game closed$(if ($freed) { ", mouse released $freed times" })" | Add-Content $log
        # 1000: a program crashed, 1002: it stopped responding.
        foreach ($e in Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000, 1002; StartTime = $started } -ErrorAction SilentlyContinue) {
            if ($e.Message -like "*$gameDir*") { "$($e.TimeCreated.ToString('s')) CRASH: $($e.Message)" | Add-Content $log -Encoding UTF8 }
        }
    }
    else {
        # These games switch the monitor to 640x480. Undo that, so the game is a small window that Magpie can enlarge.
        Add-Type -ReferencedAssemblies System.Drawing -Path (Join-Path $PSScriptRoot 'src\FadeFix.cs')
        Add-Type -ReferencedAssemblies System.Drawing, System.Core -Path (Join-Path $PSScriptRoot 'src\PopupLog.cs')
        Add-Type -Path (Join-Path $PSScriptRoot 'src\SceneName.cs')
        $size = $desktopSize
        "$(Get-Date -Format s) $Name, preset $($cfg.Preset), desktop $size" | Set-Content $log
        if ($runArgs) { $game = Start-Process -FilePath $runner -WorkingDirectory $gameDir -ArgumentList $runArgs -PassThru }
        else { $game = Start-Process -FilePath $exe -WorkingDirectory $gameDir -PassThru }
        $restores = 0; $activations = 0
        $fade = New-Object FadeFix ([uint32]$game.Id)   # repairs scenes that stay black, see FadeFix.cs
        $popup = New-Object PopupLog ([uint32]$game.Id)
        while (-not $game.WaitForExit(100)) {
            $message = $popup.Check()
            if ($message) {
                "$(Get-Date -Format s) POP-UP: $message" | Add-Content $log -Encoding UTF8
                try { [PopupLog]::Screenshot((Join-Path $logs ("popup-{0:yyyyMMdd-HHmmss}.png" -f (Get-Date)))) } catch { "$(Get-Date -Format s) no screenshot: $_" | Add-Content $log }
            }
            $note = if (-not $popup.Open) { $fade.Tick() }   # leave the picture alone behind a message box
            if ($note) { "$(Get-Date -Format s) [$([SceneName]::Get($gameDir))] $note" | Add-Content $log }
            if ([Dustoff.Disp]::Size() -ne $size -and $restores -lt 10) {
                $changed = [Dustoff.Disp]::Size()
                $result = [Dustoff.Disp]::Restore()
                $restores++
                "$(Get-Date -Format s) game set $changed, restore result $result, now $([Dustoff.Disp]::Size())" | Add-Content $log
            }
            elseif ($restores -gt 0 -and $activations -lt 20) {
                # Magpie only enlarges the active window. Stop as soon as the game has been active once.
                if ([Dustoff.Disp]::ForegroundPid() -eq $game.Id) { $activations = 20; "$(Get-Date -Format s) game is active" | Add-Content $log }
                else { $activations++; [Dustoff.Disp]::Activate([uint32]$game.Id) }
            }
        }
        "$(Get-Date -Format s) game closed, repaints: $($fade.Repaints), tests: $($fade.Tests), visible test dots: $($fade.VisibleDots)" | Add-Content $log
        if ([Dustoff.Disp]::Size() -ne $size) { [void][Dustoff.Disp]::Restore() }
    }
}
catch {
    Add-Type -AssemblyName System.Windows.Forms
    [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, $Name)
}
finally {
    if ($desktopSize -and ('Dustoff.Disp' -as [type]) -and [Dustoff.Disp]::Size() -ne $desktopSize) { [void][Dustoff.Disp]::Restore() }
    Stop-Magpie $magpie
    # Magpie lowers the pointer speed while it enlarges the game, and puts it back only if it exits normally.
    if ($pointerSpeed -ge 1 -and $pointerSpeed -le 20 -and (Get-PointerSpeed) -ne $pointerSpeed) { [Dustoff.Pointer]::Set($pointerSpeed) }
    Disconnect-GameDrives $mappedDrives
    if ($mounted) { Dismount-DiskImage -ImagePath $cfg.Iso | Out-Null }
}
