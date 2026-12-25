<#
.SYNOPSIS
  Mounts the game's ISO, runs the game (with Magpie upscaling if game.json asks for it), and cleans up afterwards.
#>
param([Parameter(Mandatory)][string]$Name)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'src\Common.ps1')
$magpieDir = Join-Path $PSScriptRoot 'helpers\Magpie'
$mounted = $false
$magpie = $null

function Write-MagpieConfig($Exe, $WindowClass, $Preset) {
    # scalingType 1 = fit to screen. Effects without it have a fixed factor, so a "fit" step follows them.
    $fit = @{ name = 'Bicubic'; scalingType = 1; scale = @{ x = 1.0; y = 1.0 } }
    $effects = switch ($Preset) {
        'AI'       { @{ name = 'Anime4K\Anime4K_Upscale_GAN_x3_L' }, $fit }
        'AI16bit'  { @{ name = 'Anime4K\Anime4K_Upscale_Denoise_L' }, $fit }   # the GAN filter makes dots from the grain of 16-bit pictures
        'Smooth'   { @{ name = 'xBRZ\xBRZ_3x' }, $fit }
        'Sharp'    { @{ name = 'Anime4K\Anime4K_Upscale_L' }, $fit }
        'Soft'     { , $fit }
        'Original' { , @{ name = 'Nearest'; scalingType = 1; scale = @{ x = 1.0; y = 1.0 } } }
        default    { throw "Unknown Magpie preset '$Preset'" }
    }
    $common = @{ scalingMode = 0; captureMethod = 0; fullscreenInitialToolbarState = 0; adjustCursorSpeed = $true; cursorScaling = 6; cursorInterpolationMode = 1 }
    $config = @{
        language = 'en-us'; showNotifyIcon = $true; autoCheckForUpdates = $false
        scalingModes = @(@{ name = $Preset; effects = @($effects) })
        profiles = @(
            $common,
            ($common + @{ name = 'Game'; packaged = $false; pathRule = $Exe; classNameRule = $WindowClass; autoScale = 1; launcherPath = ''; launchParameters = '' })
        )
    }
    $dir = Join-Path $magpieDir 'config'
    New-Item -ItemType Directory -Force $dir | Out-Null
    # Without a byte order mark: Magpie's JSON parser does not expect one.
    [IO.File]::WriteAllText((Join-Path $dir 'config.json'), ($config | ConvertTo-Json -Depth 8))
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

try {
    $gameDir = Join-Path (Split-Path $PSScriptRoot) $Name
    $cfg = Get-Content -LiteralPath (Join-Path $gameDir 'game.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $exe = Join-Path $gameDir $cfg.Exe
    if (-not (Test-Path -LiteralPath $cfg.Iso)) { throw "The game disc image was not found:`n$($cfg.Iso)" }
    if (-not (Get-DiskImage -ImagePath $cfg.Iso).Attached) {
        Mount-DiskImage -ImagePath $cfg.Iso | Out-Null
        $mounted = $true
        for ($i = 0; $i -lt 20 -and -not (Get-DiskImage -ImagePath $cfg.Iso | Get-Volume -ErrorAction SilentlyContinue).DriveLetter; $i++) {
            Start-Sleep -Milliseconds 250
        }
    }
    if (($cfg.Scaler -eq 'Magpie' -or $cfg.Preset -eq 'AI') -and (Get-Process Magpie -ErrorAction SilentlyContinue)) { throw 'Magpie is already running. Close it first, then start the game again.' }
    if ($cfg.Scaler -eq 'Magpie') {
        Write-MagpieConfig $exe $cfg.WindowClass $cfg.Preset
        $magpie = Start-Process -FilePath (Join-Path $magpieDir 'Magpie.exe') -ArgumentList '-t' -PassThru
        Start-Sleep -Seconds 1
    }
    # Keep the logs of earlier sessions.
    $logs = Join-Path $PSScriptRoot 'logs'
    New-Item -ItemType Directory -Force $logs | Out-Null
    $log = Join-Path $logs 'launcher.log'
    if (Test-Path $log) { Move-Item $log (Join-Path $logs ("launcher-{0:yyyyMMdd-HHmmss}.log" -f (Get-Item $log).LastWriteTime)) -Force }
    $freed = 0
    if ($cfg.Scaler -ne 'Magpie') {
        $started = Get-Date
        "$(Get-Date -Format s) $Name, $(Get-GameScaler $cfg), preset $(Get-GamePreset $cfg $gameDir)" | Set-Content $log
        if ($cfg.Preset -ne 'AI') { Start-Process -FilePath $exe -WorkingDirectory $gameDir -Wait }   # also waits for programs the game starts
        else {
            # cnc-ddraw keeps the game in a small window. Magpie starts when that window is there, because it has to know its name.
            Add-Type -Path (Join-Path $PSScriptRoot 'src\GameWindow.cs')
            $game = Start-Process -FilePath $exe -WorkingDirectory $gameDir -PassThru
            $current = ''; $seen = ''; $starts = 0; $activations = 0; $freed = 0
            while (-not $game.WaitForExit(300) -or [GameWindow]::IsRunning($gameDir)) {
                if ($game.HasExited) { Start-Sleep -Milliseconds 300 }
                $window = [GameWindow]::Find($gameDir)
                if (-not $window) { continue }
                if ($window.Key -eq $current) {
                    if ($window.FreeMouse()) { if (-not $freed) { "$(Get-Date -Format s) the game held the mouse, released" | Add-Content $log }; $freed++ }
                    # Magpie only enlarges the active window. Stop as soon as the game has been active once.
                    if ($activations -lt 20) {
                        if ($window.IsActive) { $activations = 20; "$(Get-Date -Format s) game is active" | Add-Content $log }
                        else { $activations++; $window.Activate() }
                    }
                    continue
                }
                if ($window.Key -ne $seen) { $seen = $window.Key; continue }   # wait until it stays
                if ($starts -ge 5) { continue }
                Stop-Magpie $magpie
                Write-MagpieConfig $window.Path $window.Class 'AI16bit'
                # Hidden: otherwise its own window sometimes covers the game.
                $magpie = Start-Process -FilePath (Join-Path $magpieDir 'Magpie.exe') -ArgumentList '-t' -WindowStyle Hidden -PassThru
                $current = $window.Key; $starts++; $activations = 0
                "$(Get-Date -Format s) window '$($window.Class)' $($window.Width)x$($window.Height) of $(Split-Path $window.Path -Leaf), Magpie started" | Add-Content $log
            }
        }
        "$(Get-Date -Format s) game closed$(if ($freed) { ", mouse released $freed times" })" | Add-Content $log
        # 1000: a program crashed, 1002: it stopped responding.
        foreach ($e in Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000, 1002; StartTime = $started } -ErrorAction SilentlyContinue) {
            if ($e.Message -like "*$gameDir*") { "$($e.TimeCreated.ToString('s')) CRASH: $($e.Message)" | Add-Content $log -Encoding UTF8 }
        }
    }
    else {
        # These games switch the monitor to 640x480. Undo that, so the game is a small window that Magpie can enlarge.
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
        Add-Type -ReferencedAssemblies System.Drawing -Path (Join-Path $PSScriptRoot 'src\FadeFix.cs')
        Add-Type -ReferencedAssemblies System.Drawing, System.Core -Path (Join-Path $PSScriptRoot 'src\PopupLog.cs')
        Add-Type -Path (Join-Path $PSScriptRoot 'src\SceneName.cs')
        [Dustoff.Disp]::Init()
        $size = [Dustoff.Disp]::Size()
        "$(Get-Date -Format s) $Name, preset $($cfg.Preset), desktop $size" | Set-Content $log
        $game = Start-Process -FilePath $exe -WorkingDirectory $gameDir -PassThru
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
    Stop-Magpie $magpie
    if ($mounted) { Dismount-DiskImage -ImagePath $cfg.Iso | Out-Null }
}
