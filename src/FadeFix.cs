using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

// Old 256-colour Director games fade scenes in by animating the palette. Modern Windows does not show that,
// so a scene stays black (or stops half way, too dark) until something repaints the window.
//
// Repainting is only safe where nothing else draws: videos and some animations are drawn straight onto the
// window, and a repaint shows the background over them for a moment. So the window is handled in small tiles:
//   - tiles that changed recently are left alone
//   - in the others a few single pixels are repainted, compared and put back
//   - only tiles that prove to be a darker copy of the real scene, all by the same factor, are repainted
public class FadeFix
{
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc c, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool RedrawWindow(IntPtr h, IntPtr r, IntPtr rgn, uint flags);
    [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
    [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
    [DllImport("gdi32.dll")] static extern bool BitBlt(IntPtr d, int x, int y, int w, int h, IntPtr s, int sx, int sy, uint op);
    struct RECT { public int L, T, R, B; }

    [DllImport("gdi32.dll")] static extern IntPtr CreateRectRgn(int l, int t, int r, int b);
    [DllImport("gdi32.dll")] static extern int CombineRgn(IntPtr d, IntPtr a, IntPtr b, int mode);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
    [DllImport("gdi32.dll")] static extern bool SetPixelV(IntPtr dc, int x, int y, uint c);

    [DllImport("gdi32.dll")] static extern bool GdiFlush();

    const int Tile = 20;
    const int SteadyMs = 1000;         // the background behind the opening logo lasts about 800
    const int FullBlackMs = 1200;      // earlier than this, scenes are still being set up
    const int QuietMs = 500;
    const int BlackQuietMs = 200;
    const int OursMs = 2500;
    const int BlackTestMs = 5000;      // later than this, black that appears is part of an animation
    const int ArmedMs = 5000;          // how long after a scene change to look for damage
    const uint InvalidateAllNow = 0x1 | 0x80 | 0x100;

    readonly uint pid;
    readonly int started = Environment.TickCount;
    static int width;
    int[] previous;                    // picture at the end of the last tick
    int[] beforePaint, quietSince, paintedAt;
    bool[] banned;                     // tiles with an animation, not to be tested again in this scene
    int stillSince, armedAt, videoAt, pendingSince, pendingPick, lastFew;
    int[] stage;                       // how often a tile was found fine since the game last drew it
    int[] again;                       // how often we repainted a tile that did not stay right
    int[] reverts;                     // how often the game painted over our repaint
    int fadeAt, bigAt;                 // last repair, last big change of the picture
    bool pendingWhole, sceneDone;
    int clean;
    public int Repaints, Reverted, Tests, LateDots, VisibleDots;
    public FadeFix(uint processId) { pid = processId; }

    public static IntPtr FindWindow(uint pid)
    {
        IntPtr found = IntPtr.Zero;
        EnumWindows((h, l) =>
        {
            uint p; RECT r;
            GetWindowThreadProcessId(h, out p);
            if (p == pid && IsWindowVisible(h) && GetClientRect(h, out r) && r.R >= 320) found = h;
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static int[] Grab(IntPtr h)
    {
        RECT r;
        if (!GetClientRect(h, out r) || r.R < 1 || r.B < 1) return new int[0];
        using (var b = new Bitmap(r.R, r.B, PixelFormat.Format32bppRgb))
        {
            using (var g = Graphics.FromImage(b))
            {
                IntPtr d = g.GetHdc(), s = GetDC(h);
                BitBlt(d, 0, 0, r.R, r.B, s, 0, 0, 0xCC0020);
                ReleaseDC(h, s);
                g.ReleaseHdc(d);
            }
            var data = b.LockBits(new Rectangle(0, 0, b.Width, b.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppRgb);
            var pixels = new int[b.Width * b.Height];
            Marshal.Copy(data.Scan0, pixels, 0, pixels.Length);
            b.UnlockBits(data);
            return pixels;
        }
    }

    // Percentage of pixels that are black, allowing for the first, barely visible step of a fade.
    public static int Black(int[] a)
    {
        if (a.Length == 0) return 0;
        int n = 0;
        foreach (int c in a) if ((c & 0xFF) < 12 && ((c >> 8) & 0xFF) < 12 && ((c >> 16) & 0xFF) < 12) n++;
        return (int)(n * 100L / a.Length);
    }

    public static int Changed(int[] a, int[] b)
    {
        if (a == null || b == null || a.Length != b.Length || a.Length == 0) return 100;
        int n = 0;
        for (int i = 0; i < a.Length; i++)
        {
            int p = a[i], q = b[i];
            // Differences too small to see do not count.
            if (Math.Abs((p & 0xFF) - (q & 0xFF)) > 8 || Math.Abs(((p >> 8) & 0xFF) - ((q >> 8) & 0xFF)) > 8
                || Math.Abs(((p >> 16) & 0xFF) - ((q >> 16) & 0xFF)) > 8) n++;
        }
        return (int)(n * 100L / a.Length);
    }

    static bool Near(int p, int q, int tol)
    {
        return Math.Abs((p & 0xFF) - (q & 0xFF)) <= tol && Math.Abs(((p >> 8) & 0xFF) - ((q >> 8) & 0xFF)) <= tol
            && Math.Abs(((p >> 16) & 0xFF) - ((q >> 16) & 0xFF)) <= tol;
    }
    static int Sum(int p) { return (p & 0xFF) + ((p >> 8) & 0xFF) + ((p >> 16) & 0xFF); }
    static int Scale(int p, double k)
    {
        return (int)((p & 0xFF) * k) | (int)(((p >> 8) & 0xFF) * k) << 8 | (int)(((p >> 16) & 0xFF) * k) << 16;
    }

    void Paint(IntPtr h, System.Collections.Generic.List<Rectangle> rects)
    {
        IntPtr all = CreateRectRgn(0, 0, 0, 0);
        foreach (var r in rects)
        {
            IntPtr one = CreateRectRgn(r.Left, r.Top, r.Right, r.Bottom);
            CombineRgn(all, all, one, 2);
            DeleteObject(one);
        }
        RedrawWindow(h, IntPtr.Zero, all, InvalidateAllNow);
        DeleteObject(all);
    }

    // Puts pixels back that a test replaced.
    static void PutBack(IntPtr h, int[] pixels, System.Collections.Generic.List<Rectangle> rects)
    {
        IntPtr dc = GetDC(h);
        foreach (var r in rects)
            for (int y = r.Top; y < r.Bottom; y++) for (int x = r.Left; x < r.Right; x++)
            {
                int p = pixels[y * width + x];
                SetPixelV(dc, x, y, (uint)((p & 0xFF) << 16 | (p & 0xFF00) | (p >> 16) & 0xFF));
            }
        GdiFlush();
        ReleaseDC(h, dc);
    }

    // Repaints single pixels, reads them and puts the old ones back. The game sometimes paints them once more,
    // a moment later, so make sure they are really gone.
    int[] Test(IntPtr h, int[] now, System.Collections.Generic.List<Rectangle> dots)
    {
        Tests++;
        Paint(h, dots);
        int[] test = Grab(h);
        PutBack(h, now, dots);
        for (int attempt = 0; attempt < 4 && test.Length == now.Length; attempt++)
        {
            System.Threading.Thread.Sleep(8);
            int[] check = Grab(h);
            if (check.Length != now.Length) break;
            var left = new System.Collections.Generic.List<Rectangle>();
            foreach (var d in dots)
            {
                int n = d.Y * width + d.X;
                // Only our own dot: if the pixel next to it changed too, the game drew something new here.
                if (!Near(check[n], now[n], 8) && Near(check[n + 1], now[n + 1], 8) && Near(check[n - 1], now[n - 1], 8)) left.Add(d);
            }
            if (left.Count == 0) { if (attempt > 0) break; else continue; }
            LateDots += left.Count;
            PutBack(h, now, left);
        }
        return test;
    }

    // Call about ten times a second. Returns a log line when it did something, otherwise null.
    public string Tick()
    {
        IntPtr h = FindWindow(pid);
        if (h == IntPtr.Zero) return null;
        RECT size;
        if (!GetClientRect(h, out size)) return null;
        int time = Environment.TickCount;
        int[] now = Grab(h);
        if (now.Length == 0 || now.Length != size.R * size.B) return null;
        width = size.R;
        int cols = size.R / Tile, rows = size.B / Tile, count = cols * rows;
        if (previous == null || previous.Length != now.Length || quietSince == null || quietSince.Length != count)
        {
            previous = now; quietSince = new int[count]; paintedAt = new int[count];
            for (int i = 0; i < count; i++) quietSince[i] = time;
            beforePaint = (int[])now.Clone(); stillSince = armedAt = time; videoAt = fadeAt = time - 5000; bigAt = time; banned = new bool[count]; reverts = new int[count]; again = new int[count]; stage = new int[count];
            return null;
        }

        int changed = Changed(previous, now), black = Black(now), reverted = 0;
        if (changed > 5) stillSince = time;
        if (changed > 25 || black >= 70) bigAt = time;
        var hit = new System.Collections.Generic.List<int>();
        for (int i = 0; i < count; i++)
        {
            int x0 = i % cols * Tile, y0 = i / cols * Tile, moved = 0, back = 0;
            for (int y = y0; y < y0 + Tile; y += 2) for (int x = x0; x < x0 + Tile; x += 2)
            {
                int n = y * width + x;
                if (Near(previous[n], now[n], 8)) continue;
                moved++;
                if (Near(beforePaint[n], now[n], 8)) back++;
            }
            if (moved < 3) continue;
            quietSince[i] = time;
            stage[i] = 0;
            // The game painted over our repaint with what was there before: that was visible as a flash.
            if (paintedAt[i] != 0 && time - paintedAt[i] < 700 && back * 2 > moved) { reverted++; if (++reverts[i] >= 2 || time - bigAt > BlackTestMs) hit.Add(i); }
            paintedAt[i] = 0;
        }
        foreach (int i in hit) BanAround(i, cols, count);
        int[] before = previous;
        previous = now;
        Reverted += reverted;
        string note = reverted > 0 ? "flash: " + reverted + " tiles were painted over again. " : null;

        // A test dot on top of an animation is visible, so test only shortly after the scene changed,
        // first with a handful of pixels, and never again in a tile where an animation was found.
        // A difficulty change blanks half the picture, but it is still the same scene: count only what turned into a new picture.
        if (black >= 70 || changed > 40 && ChangedLit(before, now) > 40)
        {
            Array.Clear(banned, 0, count); Array.Clear(reverts, 0, count); Array.Clear(again, 0, count); Array.Clear(stage, 0, count);
            sceneDone = false; clean = 0;
        }
        else if (!sceneDone && time - stillSince > 4000 && time - armedAt > ArmedMs && armedAt - videoAt > 0) sceneDone = true;   // not in a video
        if (changed > 25 && time - videoAt > 1500) armedAt = time;
        if (black < 70) pendingSince = 0;
        if (sceneDone) return Settled(h, now, count, cols, black, time, note);
        if (black < 70 && time - armedAt > ArmedMs) return note;
        if (black >= 70 && time - stillSince < FullBlackMs) return note;

        var tiles = new System.Collections.Generic.List<int>();
        var dots = new System.Collections.Generic.List<Rectangle>();
        for (int i = 0; i < count; i++)
        {
            if (banned[i] || time - quietSince[i] < QuietMs) continue;
            tiles.Add(i);
            int x0 = i % cols * Tile, y0 = i / cols * Tile;
            for (int d = 0; d < 4; d++) dots.Add(new Rectangle(x0 + Tile / 4 + d % 2 * Tile / 2, y0 + Tile / 4 + d / 2 * Tile / 2, 1, 1));
        }
        if (tiles.Count == 0) return note;

        {
            // Behind the opening logo the next background is ready long before it is meant to be seen.
            int wait = !pendingWhole ? 500 : black >= 96 || time - started > 30000 ? SteadyMs : 3000;
            if (black >= 70 && pendingSince != 0 && time - pendingSince < wait) return note;
            if (black < 70 && time - lastFew < 500) return note;
            lastFew = time;
            var few = new System.Collections.Generic.List<Rectangle>();
            var fewTiles = new System.Collections.Generic.List<int>();
            int pick = pendingSince != 0 ? pendingPick : Tests;   // look at the same spots again to confirm
            for (int j = pick % 27; j < tiles.Count; j += 27) { few.Add(dots[j * 4 + pick % 4]); fewTiles.Add(tiles[j]); }
            if (few.Count == 0) return note;
            int[] look = Test(h, now, few);
            if (look.Length != now.Length) return note;
            var fewRatios = new System.Collections.Generic.List<double>();
            foreach (var d in few)
            {
                int n = d.Y * width + d.X;
                if (!Near(now[n], look[n], 8) && Sum(look[n]) > Sum(now[n]) + 24) fewRatios.Add(Sum(now[n]) / (double)Sum(look[n]));
            }
            fewRatios.Sort();
            double f = fewRatios.Count > 0 ? fewRatios[fewRatios.Count / 2] : 1;
            int fits = 0, other = 0;
            for (int j = 0; j < few.Count; j++)
            {
                int n = few[j].Y * width + few[j].X;
                if (Near(now[n], look[n], 8)) continue;
                VisibleDots++;
                if (fewRatios.Count > 1 && Near(now[n], Scale(look[n], f), 16)) fits++;
                else { other++; if (black < 70) banned[fewTiles[j]] = true; }
            }
            if (black >= 70)
            {
                if (fits + other == 0) { pendingSince = 0; return note; }
                // Games set up a background and clear it again between scenes. Show a black scene only if it stays.
                bool whole = fits * 2 > few.Count;
                if (pendingSince == 0 || whole != pendingWhole)
                {
                    pendingSince = time; pendingWhole = whole; pendingPick = pick;
                    return note;
                }
                pendingSince = 0;
                // Still the same new scene: show all of it, including where something from the old one is left.
                if (whole) return Repair(h, now, tiles, count, cols, f, black, time, note);
                // Only something small, like a logo: test around it, not all over the black screen.
                var near = new System.Collections.Generic.List<int>();
                var nearDots = new System.Collections.Generic.List<Rectangle>();
                for (int j = 0; j < tiles.Count; j++)
                    for (int m = 0; m < few.Count; m++)
                    {
                        int n = few[m].Y * width + few[m].X, u = tiles[j], v = fewTiles[m];
                        if (Near(now[n], look[n], 8) || Math.Abs(u % cols - v % cols) > 5 || Math.Abs(u / cols - v / cols) > 5) continue;
                        near.Add(u); nearDots.AddRange(dots.GetRange(j * 4, 4));
                        break;
                    }
                tiles = near; dots = nearDots;
            }
            else
            {
                // Three clean looks: nothing to repair in this scene.
                if (fits + other > 0) clean = 0;
                else if (++clean >= 3) { sceneDone = true; armedAt = time - ArmedMs - 1; return note; }
                // Mostly another picture: a video is playing. Stay away until the next scene.
                if (other * 3 > few.Count) { videoAt = time; armedAt = time - ArmedMs - 1; return note; }
                if (fits < 2 || other * 2 > fits) return note;
            }
        }

        int[] test = Test(h, now, dots);
        if (test.Length != now.Length) return note;
        // How much darker is the window than the real scene? The same factor must hold everywhere.
        var ratios = new System.Collections.Generic.List<double>();
        int different = 0;
        foreach (var d in dots)
        {
            int n = d.Y * width + d.X;
            if (Near(now[n], test[n], 8)) continue;
            different++;
            if (Sum(test[n]) > Sum(now[n]) + 24) ratios.Add(Sum(now[n]) / (double)Sum(test[n]));
        }
        if (ratios.Count < 12 || ratios.Count * 10 < different * 6) return note;
        ratios.Sort();
        double k = ratios[ratios.Count / 2];
        if (k > 0.95) return note;

        var repaired = new System.Collections.Generic.List<int>();
        int agree = 0, disagree = 0;
        for (int j = 0; j < tiles.Count; j++)
        {
            int stale = 0, conflict = 0;
            for (int d = 0; d < 4; d++)
            {
                var r = dots[j * 4 + d];
                int n = r.Y * width + r.X;
                if (Near(now[n], test[n], 8)) continue;
                if (Near(now[n], Scale(test[n], k), 16)) stale++; else conflict++;
            }
            agree += stale; disagree += conflict;
            VisibleDots += conflict;
            if (conflict > 0 && black < 70) banned[tiles[j]] = true;
            if (stale == 0 || conflict > 0) continue;
            repaired.Add(tiles[j]);
        }
        // Not one common factor: this is another picture (a video), not a dark copy of the scene.
        if (repaired.Count == 0 || disagree > agree) return note;
        if (black >= 70)
        {
            // A small logo on a black screen: the four dots of a tile can all fall between its letters. Take the whole
            // block around what was found, or squares are missing in the text.
            int left = cols, right = 0, top = count, bottom = 0;
            foreach (int i in repaired) { left = Math.Min(left, i % cols); right = Math.Max(right, i % cols); top = Math.Min(top, i / cols); bottom = Math.Max(bottom, i / cols); }
            for (int round = 0; round < 12; round++)
            {
                left = Math.Max(0, left - 1); right = Math.Min(cols - 1, right + 1); top = Math.Max(0, top - 1); bottom = Math.Min(count / cols - 1, bottom + 1);
                repaired.Clear();
                var block = new System.Collections.Generic.List<Rectangle>();
                for (int i = 0; i < count; i++)
                {
                    int c = i % cols, r = i / cols;
                    if (c < left || c > right || r < top || r > bottom || banned[i] || time - quietSince[i] < QuietMs) continue;
                    repaired.Add(i); block.Add(new Rectangle(c * Tile, r * Tile, Tile, Tile));
                }
                if (repaired.Count == 0) return note;
                Paint(h, block);
                int[] shown = Grab(h);
                if (shown.Length != now.Length) return note;
                // Go on while the picture reaches the edge of the block.
                bool l = false, rt = false, t = false, b = false;
                foreach (int i in repaired)
                {
                    int c = i % cols, r = i / cols;
                    if (c != left && c != right && r != top && r != bottom) continue;
                    bool lit = false;
                    for (int y = r * Tile; y < r * Tile + Tile && !lit; y++) for (int x = c * Tile; x < c * Tile + Tile; x++) if (Sum(shown[y * width + x]) > 72) { lit = true; break; }
                    if (!lit) continue;
                    if (c == left && c > 0) l = true;
                    if (c == right && c < cols - 1) rt = true;
                    if (r == top && r > 0) t = true;
                    if (r == bottom && r < count / cols - 1) b = true;
                }
                if (!l && !rt && !t && !b) break;
            }
        }

        return Repair(h, now, repaired, count, cols, k, black, time, note);
    }

    static int ChangedLit(int[] a, int[] b)
    {
        int n = 0;
        for (int i = 0; i < b.Length; i++) if (Sum(b[i]) > 72 && !Near(a[i], b[i], 8)) n++;
        return (int)(n * 100L / b.Length);
    }

    // The window shows the same colour as the real scene, only darker.
    static bool Darker(int now, int real)
    {
        int a = Sum(now), b = Sum(real);
        return b > a + 24 && !Near(now, real, 8) && Near(now, Scale(real, a / (double)b), 16);
    }

    // The scene is on screen. From here on only tiles the game draws again need a look, for example after a change
    // of difficulty: whatever is drawn while the colours are still faded out stays black or dim.
    //   - black tiles are tested for a while after a big change: a test dot on real black is invisible
    //   - tiles we repainted are tested for a while, because the fade may still go on
    //   - other redrawn tiles are tested as a group with a few dots, shortly after the change and again after the fade
    string Settled(IntPtr h, int[] now, int count, int cols, int black, int time, string note)
    {
        var dots = new System.Collections.Generic.List<Rectangle>();
        var owner = new System.Collections.Generic.List<int>();
        var kind = new System.Collections.Generic.List<int>();       // 0 black, 1 ours, 2 and up: group number + 2
        var bright = new Rectangle[count];
        var todo = new bool[count];
        for (int i = 0; i < count; i++)
        {
            int quiet = time - quietSince[i];
            if (banned[i] || quiet < BlackQuietMs) continue;
            int x0 = i % cols * Tile, y0 = i / cols * Tile, dark = 0, best = -1;
            var at = new Rectangle();
            for (int y = y0 + 1; y < y0 + Tile; y += 2) for (int x = x0 + 1; x < x0 + Tile - 1; x += 2)
            {
                int c = Sum(now[y * width + x]);
                if (c <= 24) { dark++; at = new Rectangle(x, y, 1, 1); }
                if (c > best) { best = c; bright[i] = new Rectangle(x, y, 1, 1); }
            }
            if (dark >= 30 && time - bigAt < BlackTestMs) { dots.Add(at); owner.Add(i); kind.Add(0); }
            if (paintedAt[i] != 0 && time - paintedAt[i] < OursMs) { dots.Add(bright[i]); owner.Add(i); kind.Add(1); }
            else if (stage[i] == 0 && quiet >= QuietMs || stage[i] == 1 && quiet >= 1500 && time - fadeAt >= 1200) todo[i] = true;
        }

        var groups = new System.Collections.Generic.List<System.Collections.Generic.List<int>>();
        for (int i = 0; i < count; i++)
        {
            if (!todo[i]) continue;
            var g = new System.Collections.Generic.List<int>();
            g.Add(i); todo[i] = false;
            for (int j = 0; j < g.Count; j++)
            {
                int u = g[j], c = u % cols;
                if (c > 0 && todo[u - 1]) { todo[u - 1] = false; g.Add(u - 1); }
                if (c < cols - 1 && todo[u + 1]) { todo[u + 1] = false; g.Add(u + 1); }
                if (u >= cols && todo[u - cols]) { todo[u - cols] = false; g.Add(u - cols); }
                if (u + cols < count && todo[u + cols]) { todo[u + cols] = false; g.Add(u + cols); }
            }
            int samples = Math.Min(g.Count, Math.Max(3, g.Count / 27));
            for (int j = 0; j < samples; j++)
            {
                int u = g[j * g.Count / samples];
                dots.Add(bright[u]); owner.Add(u); kind.Add(groups.Count + 2);
            }
            groups.Add(g);
        }
        if (dots.Count == 0) return note;

        int[] test = Test(h, now, dots);
        if (test.Length != now.Length) return note;
        var pick = new bool[count];
        var fewDark = new bool[count];
        var fits = new int[groups.Count];
        var other = new int[groups.Count];
        double k = 1;
        for (int j = 0; j < dots.Count; j++)
        {
            int n = dots[j].Y * width + dots[j].X;
            if (Near(now[n], test[n], 8)) continue;
            bool darker = Darker(now[n], test[n]);
            if (kind[j] == 0) { if (Sum(test[n]) > 48) { pick[owner[j]] = true; k = 0; } }
            else if (kind[j] == 1) { if (darker && ++again[owner[j]] > 10) banned[owner[j]] = true; else if (darker) { pick[owner[j]] = true; k = Math.Min(k, Sum(now[n]) / (double)Sum(test[n])); } }
            else
            {
                VisibleDots++;
                if (darker) { fits[kind[j] - 2]++; fewDark[owner[j]] = true; } else other[kind[j] - 2]++;
            }
        }

        for (int m = 0; m < groups.Count; m++)
        {
            var g = groups[m];
            if (fits[m] + other[m] == 0) { foreach (int u in g) stage[u]++; continue; }
            if (fits[m] < other[m])
            {
                // Something drawn on top of the scene, like a character in a dialog. Never touch it again.
                foreach (int u in g) if (g.Count <= 150) banned[u] = true; else stage[u]++;
                continue;
            }
            var more = new System.Collections.Generic.List<Rectangle>();
            foreach (int u in g)
                for (int d = 0; d < 4; d++)
                    more.Add(new Rectangle(u % cols * Tile + Tile / 4 + d % 2 * Tile / 2, u / cols * Tile + Tile / 4 + d / 2 * Tile / 2, 1, 1));
            int[] full = Test(h, now, more);
            if (full.Length != now.Length) return note;
            var good = new System.Collections.Generic.List<int>();
            int bad = 0;
            for (int j = 0; j < g.Count; j++)
            {
                int stale = 0, conflict = 0;
                for (int d = 0; d < 4; d++)
                {
                    int n = more[j * 4 + d].Y * width + more[j * 4 + d].X;
                    if (Near(now[n], full[n], 8)) continue;
                    if (Darker(now[n], full[n])) { stale++; k = Math.Min(k, Sum(now[n]) / (double)Sum(full[n])); } else conflict++;
                }
                if (stale == 0 && conflict == 0 && fewDark[g[j]]) stale = 1;   // only its brightest pixel gave it away
                stage[g[j]] = stale > 0 ? 1 : 2;                                // found fine: do not test it over and over
                if (conflict > 0) { bad++; VisibleDots += conflict; banned[g[j]] = true; }
                else if (stale > 0) good.Add(g[j]);
            }
            if (bad > good.Count) foreach (int u in g) banned[u] = true;
            else foreach (int u in good) pick[u] = true;
        }

        var repaired = new System.Collections.Generic.List<int>();
        for (int i = 0; i < count; i++) if (pick[i] && !banned[i]) repaired.Add(i);
        if (repaired.Count == 0) return note;
        // Real damage is large, or left over from a repair a moment ago. A few tiles on their own are a character with
        // black parts, drawn on top of the scene (the raccoon on the exit screen).
        if (repaired.Count < 8 && time - fadeAt > 1500) { foreach (int i in repaired) BanAround(i, cols, count); return note; }
        return Repair(h, now, repaired, count, cols, k, black, time, note);
    }

    // An animation: leave it alone, and also what is around it, because it moves.
    void BanAround(int i, int cols, int count)
    {
        for (int dy = -3; dy <= 3; dy++) for (int dx = -3; dx <= 3; dx++)
        {
            int c = i % cols + dx, u = i + dy * cols + dx;
            if (c >= 0 && c < cols && u >= 0 && u < count) banned[u] = true;
        }
    }

    string Repair(IntPtr h, int[] now, System.Collections.Generic.List<int> repaired, int count, int cols, double k, int black, int time, string note)
    {
        if (k < 0.05 && black < 70)
        {
            // A black patch rarely ends exactly at a tile border: take quiet neighbours with some black in them too.
            var chosen = new bool[count];
            foreach (int i in repaired) chosen[i] = true;
            foreach (int i in repaired.ToArray())
                for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++)
                {
                    int c = i % cols + dx, u = i + dy * cols + dx;
                    if (c < 0 || c >= cols || u < 0 || u >= count || chosen[u] || banned[u] || time - quietSince[u] < BlackQuietMs) continue;
                    int dark = 0;
                    for (int y = u / cols * Tile; y < u / cols * Tile + Tile; y++) for (int x = c * Tile; x < c * Tile + Tile; x += 4)
                        if (Sum(now[y * width + x]) <= 24) dark++;
                    if (dark < 5) continue;            // one full line is 5
                    chosen[u] = true; repaired.Add(u);
                }
        }
        var repair = new System.Collections.Generic.List<Rectangle>();
        foreach (int i in repaired) repair.Add(new Rectangle(i % cols * Tile, i / cols * Tile, Tile, Tile));
        foreach (int i in repaired)
        {
            paintedAt[i] = time == 0 ? 1 : time;
            int x0 = i % cols * Tile, y0 = i / cols * Tile;
            for (int y = y0; y < y0 + Tile; y++) Array.Copy(now, y * width + x0, beforePaint, y * width + x0, Tile);
        }
        Paint(h, repair);
        previous = Grab(h);
        Repaints++;
        // The colours may still be changing: look at everything else once more when that is over.
        fadeAt = time;
        for (int i = 0; i < count; i++) if (stage[i] > 1) stage[i] = 1;
        sceneDone = true;
        return note + "repair: " + repaired.Count * 100 / count + "% of the picture, was at " + (int)(k * 100) + "% brightness, black " + black + "% -> " + Black(previous) + "%";
    }
}