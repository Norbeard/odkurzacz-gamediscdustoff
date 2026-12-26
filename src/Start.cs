using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

// Starts the window. A .cmd file cannot show its own icon, so this program carries the disc icon.
static class Start {
    [STAThread]
    static void Main() {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(dir, "Launcher.ps1");
        if (!File.Exists(script)) {
            MessageBox.Show("Launcher.ps1 was not found next to this program.", "Odkurzacz-GameDiscDustoff");
            return;
        }
        ProcessStartInfo start = new ProcessStartInfo();
        start.FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
        start.Arguments = "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"";
        start.WorkingDirectory = dir;
        start.UseShellExecute = false;
        Process.Start(start);
    }
}
