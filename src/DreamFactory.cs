using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Text;

// DreamFactory 5.0 draws a small picture in the middle of a maximized window.
// PLAY answers the 640x480 prompt, then measures that picture so Magpie can crop to it.
public class DreamFactory
{
    delegate bool CB(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(CB c, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr parent, CB c, IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int max);
    [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(int access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool QueryFullProcessImageName(IntPtr h, int flags, StringBuilder s, ref int size);
    struct RECT { public int L, T, R, B; }
    struct POINT { public int X, Y; }

    static string PathOf(uint pid)
    {
        IntPtr h = OpenProcess(0x1000, false, pid);
        if (h == IntPtr.Zero) return "";
        var s = new StringBuilder(1024); int size = s.Capacity;
        bool ok = QueryFullProcessImageName(h, 0, s, ref size);
        CloseHandle(h);
        return ok ? s.ToString() : "";
    }

    static bool IsIn(string path, string dir)
    {
        return !string.IsNullOrEmpty(dir) && path.StartsWith(dir.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase);
    }

    // The runtime asks to run in a small window when the desktop is not 640x480. Yes is button 6.
    // Other Yes/No boxes, such as a scripting error, are left for the player.
    public static bool AcceptWindowPrompt(string dir)
    {
        bool clicked = false;
        EnumWindows((h, l) =>
        {
            uint pid;
            if (!IsWindowVisible(h)) return true;
            GetWindowThreadProcessId(h, out pid);
            if (!IsIn(PathOf(pid), dir)) return true;
            var cls = new StringBuilder(64); GetClassName(h, cls, 64);
            if (cls.ToString() != "#32770") return true;
            bool prompt = false;
            IntPtr yes = IntPtr.Zero;
            EnumChildWindows(h, (child, x) =>
            {
                var text = new StringBuilder(512); GetWindowText(child, text, 512);
                if (text.ToString().IndexOf("640x480", StringComparison.OrdinalIgnoreCase) >= 0) prompt = true;
                if (GetDlgCtrlID(child) == 6) yes = child;
                return true;
            }, IntPtr.Zero);
            if (prompt && yes != IntPtr.Zero)
            {
                SendMessage(yes, 0x00F5, IntPtr.Zero, IntPtr.Zero);   // BM_CLICK
                clicked = true;
            }
            return true;
        }, IntPtr.Zero);
        return clicked;
    }

    static IntPtr FindMdi(IntPtr parent)
    {
        IntPtr found = IntPtr.Zero;
        EnumChildWindows(parent, (h, l) =>
        {
            var name = new StringBuilder(64); GetClassName(h, name, 64);
            if (name.ToString() == "MDIClient") { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    // The picture sits on the black MDI client, above the status bar. Returns client-relative crop, or null.
    public static string MeasurePicture(IntPtr window)
    {
        IntPtr mdi = FindMdi(window);
        if (mdi == IntPtr.Zero) return null;
        RECT client, mdiRect;
        POINT origin = new POINT();
        if (!GetClientRect(window, out client) || !GetWindowRect(mdi, out mdiRect) || !ClientToScreen(window, ref origin)) return null;
        int width = mdiRect.R - mdiRect.L, height = mdiRect.B - mdiRect.T;
        if (width < 320 || height < 240) return null;
        using (Bitmap bmp = new Bitmap(width, height, PixelFormat.Format32bppArgb))
        using (Graphics g = Graphics.FromImage(bmp))
        {
            g.CopyFromScreen(mdiRect.L, mdiRect.T, 0, 0, bmp.Size);
            BitmapData data = bmp.LockBits(new Rectangle(0, 0, width, height), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            byte[] pixels = new byte[data.Stride * height];
            Marshal.Copy(data.Scan0, pixels, 0, pixels.Length);
            bmp.UnlockBits(data);
            int minX = width, minY = height, maxX = -1, maxY = -1;
            for (int y = 0; y < height; y++)
            {
                int row = y * data.Stride;
                for (int x = 0; x < width; x++)
                {
                    int i = row + x * 4;
                    if (pixels[i] > 8 || pixels[i + 1] > 8 || pixels[i + 2] > 8)
                    {
                        if (x < minX) minX = x;
                        if (x > maxX) maxX = x;
                        if (y < minY) minY = y;
                        if (y > maxY) maxY = y;
                    }
                }
            }
            int picW = maxX - minX + 1, picH = maxY - minY + 1;
            // A covered or blank window is not a picture. The game's own picture is at least this big.
            if (maxX < 0 || picW < 320 || picH < 200 || picW > width - 8 || picH > height - 8) return null;
            // Another window on top of the game stretches the bright area. The real picture sits on black.
            if (!MarginIsBlack(pixels, data.Stride, width, height, minX, minY, maxX, maxY)) return null;
            int left = (mdiRect.L + minX) - origin.X;
            int top = (mdiRect.T + minY) - origin.Y;
            int right = client.R - left - picW;
            int bottom = client.B - top - picH;
            if (left < 0 || top < 0 || right < 0 || bottom < 0) return null;
            return left + "," + top + "," + right + "," + bottom;
        }
    }

    static bool MarginIsBlack(byte[] pixels, int stride, int width, int height, int minX, int minY, int maxX, int maxY)
    {
        if (minX < 2 || minY < 2 || maxX > width - 3 || maxY > height - 3) return false;
        for (int x = minX; x <= maxX; x++)
        {
            if (!IsBlack(pixels, stride, x, minY - 2) || !IsBlack(pixels, stride, x, maxY + 2)) return false;
        }
        for (int y = minY; y <= maxY; y++)
        {
            if (!IsBlack(pixels, stride, minX - 2, y) || !IsBlack(pixels, stride, maxX + 2, y)) return false;
        }
        return true;
    }

    static bool IsBlack(byte[] pixels, int stride, int x, int y)
    {
        int i = y * stride + x * 4;
        return pixels[i] <= 8 && pixels[i + 1] <= 8 && pixels[i + 2] <= 8;
    }
}
