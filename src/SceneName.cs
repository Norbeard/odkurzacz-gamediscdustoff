using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

// Tells which scene file (.dxr in a subfolder) the game has open, for the log. Asks the Windows Restart Manager,
// which does not open or lock the files.
public static class SceneName
{
    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)] static extern int RmStartSession(out uint s, int flags, StringBuilder key);
    [DllImport("rstrtmgr.dll")] static extern int RmEndSession(uint s);
    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)] static extern int RmRegisterResources(uint s, uint n, string[] files, uint a, IntPtr p, uint b, IntPtr v);
    [DllImport("rstrtmgr.dll")] static extern int RmGetList(uint s, out uint needed, ref uint n, IntPtr info, out uint reasons);

    public static string Get(string gameDir)
    {
        try
        {
            string names = "";
            foreach (string dir in Directory.GetDirectories(gameDir))
                foreach (string file in Directory.GetFiles(dir, "*.dxr"))
                    if (file.EndsWith(".dxr", StringComparison.OrdinalIgnoreCase) && InUse(file)) names += (names == "" ? "" : "+") + Path.GetFileNameWithoutExtension(file).ToUpper();
            return names == "" ? "?" : names;
        }
        catch (Exception) { return "?"; }
    }

    static bool InUse(string file)
    {
        uint s, needed, n = 0, reasons;
        if (RmStartSession(out s, 0, new StringBuilder(64)) != 0) return false;
        try { return RmRegisterResources(s, 1, new[] { file }, 0, IntPtr.Zero, 0, IntPtr.Zero) == 0 && (RmGetList(s, out needed, ref n, IntPtr.Zero, out reasons) == 234 || needed > 0); }
        finally { RmEndSession(s); }
    }
}