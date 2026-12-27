using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

// Finds the biggest window of the programs in a game's folder, so that Magpie can be told which window to enlarge.
// A game may start a second program, hence the folder and not one process.
public class GameWindow
{
    delegate bool CB(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(CB c, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int max);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(int access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h, int flags, StringBuilder s, ref int size);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint thread, ref GUITHREADINFO info);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int n);
    [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr h);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool AdjustWindowRect(ref RECT r, uint style, bool menu);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int n);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);
    struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)]
    struct GUITHREADINFO { public int Size, Flags; public IntPtr Active, Focus, Capture, MenuOwner, MoveSize, Caret; public RECT CaretRect; }

    public string Path, Class;
    public int Width, Height;
    public int CropLeft, CropTop, CropRight, CropBottom;
    public IntPtr Handle, Stage;
    public string Key { get { return Path + "|" + Class; } }
    public string CropKey { get { return CropLeft + "," + CropTop + "," + CropRight + "," + CropBottom; } }

    public bool IsActive { get { return GetForegroundWindow() == Handle; } }
    public bool IsMaximized { get { return IsZoomed(Handle); } }

    // Magpie refuses a maximized window unless allowScalingMaximized is set.
    // Restoring can shrink the window; keep the picture size it had while maximized.
    public void Restore()
    {
        if (!IsZoomed(Handle)) return;
        RECT client; GetClientRect(Handle, out client);
        ShowWindow(Handle, 9);
        RECT outer = new RECT { L = 0, T = 0, R = client.R, B = client.B };
        AdjustWindowRect(ref outer, (uint)GetWindowLong(Handle, -16), false);
        int w = outer.R - outer.L, h = outer.B - outer.T;
        int x = Math.Max(0, (GetSystemMetrics(0) - w) / 2), y = Math.Max(0, (GetSystemMetrics(1) - h) / 2);
        SetWindowPos(Handle, IntPtr.Zero, x, y, w, h, 0x0004);   // SWP_NOZORDER
        GetClientRect(Handle, out client);
        Width = client.R; Height = client.B;
    }

    // Director 4 starts maximized. Restoring or shrinking the window can freeze a palette fade.
    public void Maximize()
    {
        if (IsZoomed(Handle)) return;
        ShowWindow(Handle, 3);
        RECT client; GetClientRect(Handle, out client);
        Width = client.R; Height = client.B;
    }

    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, CB c, IntPtr l);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h, ref POINT p);
    struct POINT { public int X, Y; }

    IntPtr FindStage()
    {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(Handle, (h, l) =>
        {
            var name = new StringBuilder(256); GetClassName(h, name, 256);
            if (name.ToString().EndsWith("ASISubWndClass", StringComparison.Ordinal)) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    void ReadStage(out RECT client, out RECT stage, out int left, out int top)
    {
        POINT origin = new POINT(), stageOrigin = new POINT();
        GetClientRect(Handle, out client);
        GetClientRect(Stage, out stage);
        ClientToScreen(Handle, ref origin);
        ClientToScreen(Stage, ref stageOrigin);
        left = stageOrigin.X - origin.X;
        top = stageOrigin.Y - origin.Y;
    }

    // Director 4 places the 512x384 stage as if the window were 640x480, and puts it back after a scene change.
    // Restoring, shrinking, or moving the stage can freeze a fade. Leave the window as the game made it, usually
    // maximized, and measure the leftover frame so Magpie can crop it. Do not move the stage.
    public bool MeasureDirector4()
    {
        Stage = FindStage();
        if (Stage == IntPtr.Zero) return false;
        RECT client, stage;
        int left, top;
        ReadStage(out client, out stage, out left, out top);
        CropLeft = Math.Max(0, left);
        CropTop = Math.Max(0, top);
        CropRight = Math.Max(0, client.R - CropLeft - stage.R);
        CropBottom = Math.Max(0, client.B - CropTop - stage.B);
        Width = client.R; Height = client.B;
        return true;
    }

    public bool Director4Clipped()
    {
        Stage = FindStage();
        if (Stage == IntPtr.Zero) return false;
        RECT client, stage;
        int left, top;
        ReadStage(out client, out stage, out left, out top);
        return left < 0 || top < 0 || left + stage.R > client.R || top + stage.B > client.B;
    }

    // Windows only lets the process with the latest input change the active window, hence the ALT tap.
    public void Activate() { keybd_event(0x12, 0, 0, UIntPtr.Zero); SetForegroundWindow(Handle); keybd_event(0x12, 0, 2, UIntPtr.Zero); }

    // Some games capture the mouse for as long as they run. Magpie takes that for dragging and does not pass
    // the movements on, so nothing reacts to the pointer. Real dragging, with a button held down, is left alone.
    public bool FreeMouse()
    {
        for (int button = 1; button <= 4; button++) if (button != 3 && GetAsyncKeyState(button) < 0) return false;
        uint pid; var info = new GUITHREADINFO(); info.Size = Marshal.SizeOf(info);
        if (!GetGUIThreadInfo(GetWindowThreadProcessId(Handle, out pid), ref info) || info.Capture == IntPtr.Zero) return false;
        PostMessage(info.Capture, 0x1F, IntPtr.Zero, IntPtr.Zero);   // WM_CANCELMODE: Windows itself releases the mouse
        return true;
    }

    static string PathOf(uint pid)
    {
        IntPtr h = OpenProcess(0x1000, false, pid);
        if (h == IntPtr.Zero) return "";
        var s = new StringBuilder(1024); int size = s.Capacity;
        bool ok = QueryFullProcessImageName(h, 0, s, ref size);
        CloseHandle(h);
        return ok ? s.ToString() : "";
    }

    static bool IsIn(string path, string dir) { return !string.IsNullOrEmpty(dir) && path.StartsWith(dir.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase); }

    public static bool IsRunning(string dir) { return IsRunning(dir, null); }

    public static bool IsRunning(string dir, string helperDir)
    {
        foreach (Process p in Process.GetProcesses()) using (p) {
            string path = PathOf((uint)p.Id);
            if (IsIn(path, dir) || IsIn(path, helperDir)) return true;
        }
        return false;
    }

    // Windows smaller than 320x240 are message boxes and the like.
    public static GameWindow Find(string dir) { return Find(dir, 240, null); }

    // Some games draw a 320x200 picture. minHeight lets that window through.
    public static GameWindow Find(string dir, int minHeight) { return Find(dir, minHeight, null); }

    // helperDir is winevdm: a 16-bit game window belongs to otvdm.exe, not to the game folder.
    public static GameWindow Find(string dir, int minHeight, string helperDir)
    {
        GameWindow best = null;
        EnumWindows((h, l) =>
        {
            RECT r; uint pid;
            if (!IsWindowVisible(h) || !GetClientRect(h, out r) || r.R < 320 || r.B < minHeight) return true;
            if (best != null && r.R * r.B <= best.Width * best.Height) return true;
            GetWindowThreadProcessId(h, out pid);
            string path = PathOf(pid);
            if (!IsIn(path, dir) && !IsIn(path, helperDir)) return true;
            var name = new StringBuilder(256); GetClassName(h, name, 256);
            best = new GameWindow { Path = path, Class = name.ToString(), Width = r.R, Height = r.B, Handle = h };
            return true;
        }, IntPtr.Zero);
        return best;
    }
}