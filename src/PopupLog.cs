using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;

// Notices message boxes of the game (script errors, "insert the CD" and so on), so their text ends up in the log.
public class PopupLog
{
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc c, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h, EnumProc c, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, StringBuilder l, uint flags, uint ms, out IntPtr result);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int i);

    readonly uint pid;
    readonly HashSet<IntPtr> seen = new HashSet<IntPtr>();
    public bool Open;                  // a message box is on screen now

    public PopupLog(uint processId) { pid = processId; }

    static string Text(IntPtr h)
    {
        var s = new StringBuilder(4096);
        IntPtr result;
        SendMessageTimeout(h, 0x000D, (IntPtr)s.Capacity, s, 2, 500, out result);   // WM_GETTEXT, give up if it hangs
        return s.ToString().Replace("\r", " ").Replace("\n", " ").Trim();
    }

    // Returns the text of a message box that was not there before, otherwise null.
    public string Check()
    {
        var found = new List<IntPtr>();
        EnumWindows((h, l) =>
        {
            uint p;
            GetWindowThreadProcessId(h, out p);
            if (p != pid || !IsWindowVisible(h)) return true;
            var name = new StringBuilder(64);
            GetClassName(h, name, name.Capacity);
            if (name.ToString() == "#32770") found.Add(h);
            return true;
        }, IntPtr.Zero);
        Open = found.Count > 0;
        seen.IntersectWith(found);
        foreach (IntPtr h in found)
        {
            if (!seen.Add(h)) continue;
            var parts = new List<string>();
            parts.Add("[" + Text(h) + "]");
            EnumChildWindows(h, (c, l) => { string t = Text(c); if (t != "") parts.Add(t); return true; }, IntPtr.Zero);
            return string.Join(" | ", parts.ToArray());
        }
        return null;
    }

    public static void Screenshot(string path)
    {
        using (var b = new Bitmap(GetSystemMetrics(0), GetSystemMetrics(1)))
        {
            using (var g = Graphics.FromImage(b)) g.CopyFromScreen(0, 0, 0, 0, b.Size);
            b.Save(path, ImageFormat.Png);
        }
    }
}
