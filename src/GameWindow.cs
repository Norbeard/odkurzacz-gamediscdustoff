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
    struct RECT { public int L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)]
    struct GUITHREADINFO { public int Size, Flags; public IntPtr Active, Focus, Capture, MenuOwner, MoveSize, Caret; public RECT CaretRect; }

    public string Path, Class;
    public int Width, Height;
    public IntPtr Handle;
    public string Key { get { return Path + "|" + Class; } }

    public bool IsActive { get { return GetForegroundWindow() == Handle; } }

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

    static bool IsIn(string path, string dir) { return path.StartsWith(dir.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase); }

    public static bool IsRunning(string dir)
    {
        foreach (Process p in Process.GetProcesses()) using (p) if (IsIn(PathOf((uint)p.Id), dir)) return true;
        return false;
    }

    // Windows smaller than 320x240 are message boxes and the like.
    public static GameWindow Find(string dir) { return Find(dir, 240); }

    // Some games draw a 320x200 picture. minHeight lets that window through.
    public static GameWindow Find(string dir, int minHeight)
    {
        GameWindow best = null;
        EnumWindows((h, l) =>
        {
            RECT r; uint pid;
            if (!IsWindowVisible(h) || !GetClientRect(h, out r) || r.R < 320 || r.B < minHeight) return true;
            if (best != null && r.R * r.B <= best.Width * best.Height) return true;
            GetWindowThreadProcessId(h, out pid);
            string path = PathOf(pid);
            if (!IsIn(path, dir)) return true;
            var name = new StringBuilder(256); GetClassName(h, name, 256);
            best = new GameWindow { Path = path, Class = name.ToString(), Width = r.R, Height = r.B, Handle = h };
            return true;
        }, IntPtr.Zero);
        return best;
    }
}