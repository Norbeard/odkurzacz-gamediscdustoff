<#
.SYNOPSIS
  Launches a game EXE, lists its windows and DLLs, takes screenshots, then closes it. For finding startup problems.
  Must run in 32-bit PowerShell to see the DLLs of these old games:
  C:\Windows\SysWOW64\WindowsPowerShell\v1.0\powershell.exe -ExecutionPolicy Bypass -File Debug-Game.ps1 -Exe <path>
  Mount the game's ISO first if it needs its disc.
.PARAMETER Compat
  Windows compatibility layers for this launch only, e.g. "256COLOR 640X480 WIN98".
#>
param([Parameter(Mandatory)][string]$Exe, [string]$At = '8', [string]$Compat, [string]$Tag = 'debug')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class WinList {
  delegate bool CB(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool RedrawWindow(IntPtr h, IntPtr r, IntPtr rgn, uint f);
  public static void Repaint(uint pid) { EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && IsWindowVisible(h)) RedrawWindow(h,IntPtr.Zero,IntPtr.Zero,0x185); return true; },IntPtr.Zero); }
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  // Brings the largest visible window of the process to the front. The ALT tap lifts Windows' focus-stealing block.
  public static void Activate(uint pid) { IntPtr best = IntPtr.Zero; long area = 0;
    EnumWindows((h,l)=>{ uint p; RECT r; GetWindowThreadProcessId(h,out p); if(p==pid && IsWindowVisible(h) && GetWindowRect(h,out r)){ long a=(long)(r.R-r.L)*(r.B-r.T); if(a>area){ area=a; best=h; } } return true; },IntPtr.Zero);
    if(best!=IntPtr.Zero){ keybd_event(0x12,0,0,UIntPtr.Zero); SetForegroundWindow(best); keybd_event(0x12,0,2,UIntPtr.Zero); } }
  [DllImport("user32.dll")] static extern bool EnumWindows(CB c, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, CB c, IntPtr l);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  public struct RECT { public int L, T, R, B; }
  static string D(IntPtr h) { var t = new StringBuilder(512); var c = new StringBuilder(256); RECT r; GetWindowText(h,t,512); GetClassName(h,c,256); GetWindowRect(h,out r);
    return "class='"+c+"' text='"+t+"' visible="+IsWindowVisible(h)+" rect="+r.L+","+r.T+" "+(r.R-r.L)+"x"+(r.B-r.T); }
  public static List<string> Get(uint pid) { var o = new List<string>();
    EnumWindows((h,l)=>{ uint p; GetWindowThreadProcessId(h,out p); if(p==pid && IsWindowVisible(h)){ o.Add(D(h)); EnumChildWindows(h,(k,m)=>{ o.Add("   child "+D(k)); return true; },IntPtr.Zero);} return true; },IntPtr.Zero); return o; }
}
'@
[void][WinList]::SetProcessDPIAware()
$shots = Join-Path $PSScriptRoot 'screenshots'
New-Item -ItemType Directory -Force $shots | Out-Null
if ($Compat) { $env:__COMPAT_LAYER = $Compat }
$start = Get-Date
$p = Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $Exe) -PassThru
$env:__COMPAT_LAYER = $null
try {
    foreach ($s in ($At -split ',' | ForEach-Object { [int]$_ } | Sort-Object)) {
        $wait = $s - ((Get-Date) - $start).TotalSeconds
        if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]($wait * 1000)) }
        $p.Refresh()
        if ($p.HasExited) { "t=${s}s: EXITED, code $($p.ExitCode)"; break }
        $b = New-Object Drawing.Rectangle 0, 0, ([WinList]::GetSystemMetrics(0)), ([WinList]::GetSystemMetrics(1))   # Screen.Bounds caches the old size
        "t=${s}s: responding=$($p.Responding) cpu=$([math]::Round($p.TotalProcessorTime.TotalSeconds, 1))s screen=$($b.Width)x$($b.Height)"
        [WinList]::Get([uint32]$p.Id)
        [WinList]::Activate([uint32]$p.Id); Start-Sleep -Milliseconds 700
        $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
        $g = [Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
        $bmp.Save((Join-Path $shots "$Tag-${s}s.png")); $g.Dispose(); $bmp.Dispose()
    }
    if (-not $p.HasExited) {
        # Forced repaint: shows whether a black picture is only a missed repaint.
        [WinList]::Repaint([uint32]$p.Id); Start-Sleep 1
        $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height; $g = [Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
        $bmp.Save((Join-Path $shots "$Tag-repaint.png")); $g.Dispose(); $bmp.Dispose()
        '--- game and graphics/sound DLLs'
        $p.Modules | Where-Object { $_.FileName -notlike "$env:windir\*" -or $_.ModuleName -match 'ddraw|dsound|dinput|opengl|d3d|apphelp|aclayers' } | ForEach-Object FileName
    }
}
finally {
    if (-not $p.HasExited) {
        [void]$p.CloseMainWindow()
        if ($p.WaitForExit(4000)) { 'Closed normally.' } else { $p.Kill(); 'Closed by force.' }
    }
}
Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Application Error'; StartTime = $start } -ErrorAction SilentlyContinue |
    ForEach-Object { "CRASH: $($_.Message)" }
