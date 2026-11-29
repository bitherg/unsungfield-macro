# Helper for unsungfield_macro.ahk: Windows OCR, screenshots and Discord uploads.
# Keep it next to the macro. It stays loaded (loading Windows OCR is slow), takes
# one request at a time from <Dir>\req.txt and answers in <Dir>\out.txt.
# Exits when the macro's process is gone.
#
# Requests (one line, fields separated by TAB):
#   ocr  <x> <y> <w> <h> <mode> [scale] mode: dark = light text on a dark background
#                                           light = dark text on a light background
#                                     scale: upscale before reading (default 2)
#        -> one line per OCR line: text|x|y|w|h   (screen px)
#   shot <x> <y> <w> <h> <path> [gamma] -> OK | ERROR <msg>  (.jpg path = JPEG, else PNG;
#                                      gamma > 1 darkens: Discord shots under Auto HDR)
#   (Discord uploads are done by the macro itself, with curl.exe.)
#   nodes <x> <y> <w> <h>              skill nodes of the tech tree in that rectangle
#        -> one line per node: x|y|w|h|purple|gray   (its dark level box, screen px;
#           purple = 1 for the Ascension node, gray = 1 for a skill not bought yet)
#   lv <x> <y> <w> <h>                 the game's pixel-font text there ("LV 1/5")
#   popup <x> <y> <w> <h>              an open skill popup there -> x|y|green or x|y|gray
#                                      (its button's centre, screen px), or nothing
#   counts <x> <y> <w> <h> [scale]     the REBIRTHS / ASCENSIONS panel there
#        -> "REBIRTHS a/b" / "ASCENSIONS a/b" (numbers read with the pixel font),
#           then a line with all the OCR text
#   chart <data txt path> <png path>   the rebirth / ascension rate chart -> OK | ERROR <msg>
#   hotbar <x> <y> <w> <h> <row y>     hotbar slots right of the MENU button, along screen row y
#        -> one line per slot: slot|x|y|state|name   (state 1 = equipped, 0 = not, -1 = unsure)
#
# One-shot test mode:
#   -ImagePath file.png [-X -Y -W -H crop] -Mode dark|light [-Debug out.png]
#   -ImagePath file.png -Nodes [-X -Y -W -H area]
#   -ImagePath file.png -Pixel -X -Y -W -H          (pixel-font reader)
#   -ImagePath file.png -Popup -X -Y -W -H          (skill popup finder)
#   -ImagePath file.png -Row <y> [-X -Y -W -H]      (hotbar slots along that row)
#   -ImagePath file.png -Counts -X -Y -W -H [-Scale] (rebirths / ascensions panel)
param(
    [switch]$Server,
    [string]$Dir = "",
    [int]$ParentPid = 0,
    [string]$ImagePath = "",
    [int]$X = 0, [int]$Y = 0, [int]$W = 0, [int]$H = 0,
    [string]$Mode = "dark",
    [int]$Scale = 2,
    [string]$Debug = "",
    [switch]$Nodes,
    [switch]$Pixel,
    [switch]$Popup,
    [int]$Row = -1,
    [switch]$Counts
)
$ErrorActionPreference = "Stop"

Add-Type -TypeDefinition @"
using System.Runtime.InteropServices;
public static class UfDpi {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("winmm.dll")] public static extern uint timeBeginPeriod(uint ms);
}
"@
[UfDpi]::SetProcessDPIAware() | Out-Null
[UfDpi]::timeBeginPeriod(1) | Out-Null
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Runtime.WindowsRuntime

# Finds the skill nodes of the tech tree. Every node is a cyan (bought), grey
# (not bought) or purple (Ascension) hexagon with a dark level box ("1/5",
# "MAX") near its bottom. The box is the anchor: a small solid dark rectangle
# with node colour (or the node's white name) right above it and beside it.
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Imaging;
public static class UfNodes {
    // With Windows Auto HDR boosting the game, captures come out brighter: the
    // cyan 76DAEF turns 63FFFF, the purple C973EA a pale pink (FFE7FF) and the grey
    // of a skill not bought yet white. Both sets are accepted.
    static bool Purple(int r, int g, int b) {
        if (Math.Abs(r-201) <= 40 && Math.Abs(g-115) <= 40 && Math.Abs(b-234) <= 40) return true;
        return r >= 235 && b >= 235 && g >= 190 && g <= 242 && r - g >= 12 && b - g >= 12;   // (HDR)
    }
    static bool Cyan(int r, int g, int b) {
        if (Math.Abs(r-118) <= 40 && Math.Abs(g-218) <= 35 && Math.Abs(b-239) <= 30) return true;
        return r >= 60 && r <= 170 && g >= 235 && b >= 235;                                    // (HDR)
    }
    static bool Grey(int r, int g, int b) { return Math.Abs(r-201) <= 20 && Math.Abs(g-197) <= 20 && Math.Abs(b-188) <= 20; }
    // Returns {x, y, w, h, purple, gray} per level box, in bitmap coordinates.
    public static List<int[]> Find(Bitmap bmp) {
        var res = new List<int[]>();
        int W = bmp.Width, H = bmp.Height;
        var d = bmp.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        int stride = d.Stride; byte[] px = new byte[stride * H];
        System.Runtime.InteropServices.Marshal.Copy(d.Scan0, px, 0, px.Length);
        bmp.UnlockBits(d);
        var dark = new bool[W * H]; var fill = new byte[W * H];   // 1 cyan, 2 purple, 3 white text, 4 grey
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            int o = y * stride + x * 4; int b = px[o], g = px[o+1], r = px[o+2];
            dark[y*W+x] = Math.Max(r, Math.Max(g, b)) < 70;
            if (Purple(r, g, b)) fill[y*W+x] = 2;
            else if (Cyan(r, g, b)) fill[y*W+x] = 1;
            else if (Grey(r, g, b)) fill[y*W+x] = 4;
            else if (r >= 215 && g >= 215 && b >= 215) fill[y*W+x] = 3;
        }
        var seen = new bool[W * H]; var st = new Stack<int>();
        for (int k = 0; k < W * H; k++) {
            if (!dark[k] || seen[k]) continue;
            int minx = int.MaxValue, miny = int.MaxValue, maxx = 0, maxy = 0, n = 0; bool tooBig = false;
            seen[k] = true; st.Push(k);
            while (st.Count > 0) {
                int c = st.Pop(); int cx = c % W, cy = c / W; n++;
                if (cx < minx) minx = cx; if (cx > maxx) maxx = cx; if (cy < miny) miny = cy; if (cy > maxy) maxy = cy;
                if (maxx - minx > 140 || maxy - miny > 50) tooBig = true;
                if (cx > 0 && dark[c-1] && !seen[c-1]) { seen[c-1] = true; st.Push(c-1); }
                if (cx < W-1 && dark[c+1] && !seen[c+1]) { seen[c+1] = true; st.Push(c+1); }
                if (cy > 0 && dark[c-W] && !seen[c-W]) { seen[c-W] = true; st.Push(c-W); }
                if (cy < H-1 && dark[c+W] && !seen[c+W]) { seen[c+W] = true; st.Push(c+W); }
            }
            if (tooBig) continue;
            int bw = maxx - minx + 1, bh = maxy - miny + 1;
            if (bw < 18 || bh < 7 || bw < bh * 1.8 || bw > 140) continue;
            if (n < bw * bh * 0.6) continue;
            int above = 0, aboveFill = 0, purple = 0, cyan = 0, grey = 0, white = 0;
            for (int t = 0; t <= 8; t++) {
                int sx = minx + bw * t / 8;
                for (int dy = 6; dy <= 14; dy += 4) {
                    int sy = miny - dy; if (sy < 0) continue; above++;
                    byte f = fill[sy*W+sx]; if (f > 0) aboveFill++; if (f == 2) purple++; if (f == 1) cyan++; if (f == 4) grey++; if (f == 3) white++;
                }
            }
            if (above == 0 || aboveFill < above * 0.5) continue;
            int sideFill = 0;
            foreach (int sx in new[] { minx - 4, maxx + 4 }) {
                if (sx < 0 || sx >= W) continue;
                if (fill[(miny + bh/2)*W + sx] > 0) sideFill++;
            }
            if (sideFill < 1) continue;
            // (not bought: grey - or white, boosted by HDR; a bought skill's white name
            // sits higher up, so white doesn't outweigh its cyan here)
            bool isPurple = purple > aboveFill / 2;     // (the Ascension node: the old rule, its white label not counted)
            res.Add(new int[] { minx, miny, bw, bh, isPurple ? 1 : 0, (isPurple ? grey : grey + white) > cyan ? 1 : 0 });
        }
        return res;
    }
}
"@

# Finds an open skill popup: a teal title bar with the popup's button ~200 px
# below it. The button can be green ("Upgrade"), or grey ("MAXED" / "Need 1
# rebirth"), darker while the mouse is on it, and every colour shifts a little
# under the game's red rebirth / bleed tint - so colours are judged by family.
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Drawing; using System.Drawing.Imaging;
public static class UfPopup {
    // The title bar's teal 61AFBF; under the red tint it turns 82ABBD (light tint)
    // to 889AAA (strong), fading to grey-blue on the left. Capped on green / blue
    // so the tree's cyan skills (76DAEF) never pass.
    static bool Teal(int r, int g, int b, int v) {
        if (Math.Abs(r-0x61) <= v && Math.Abs(g-0xAF) <= v && Math.Abs(b-0xBF) <= v) return true;
        return r >= 0x50 && r <= 0x9A && g >= 0x90 && g <= 0xC4 && b >= 0xA4 && b <= 0xD0
            && g - r >= 0x10 && b - r >= 0x20 && b >= g + 4;
    }
    // 1 = green button, 2 = grey button, 0 = neither (grey C9C5BC; tinted C7AEA6
    // to C5918C: red on top, spread up to 0x40)
    public static int Kind(int r, int g, int b) {
        if (g - Math.Max(r, b) >= 25 && g >= 80) return 1;
        int mx = Math.Max(r, Math.Max(g, b)), mn = Math.Min(r, Math.Min(g, b));
        if ((mx - mn <= 40 || (r == mx && mx - mn <= 0x40 && g >= b - 4)) && r >= 120 && r <= 235) return 2;
        return 0;
    }
    // {x, y, kind} of the button's centre in bitmap coordinates, or null.
    public static int[] Find(Bitmap bmp) {
        int W = bmp.Width, H = bmp.Height;
        var d = bmp.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        int stride = d.Stride; byte[] px = new byte[stride * H];
        System.Runtime.InteropServices.Marshal.Copy(d.Scan0, px, 0, px.Length);
        bmp.UnlockBits(d);
        Func<int, int, int> K = (x, y) => { int o = y * stride + x * 4; return Kind(px[o+2], px[o+1], px[o]); };
        Func<int, int, int, bool> T = (x, y, v) => {
            if (x < 0 || y < 0 || x >= W || y >= H) return false;
            int o = y * stride + x * 4; return Teal(px[o+2], px[o+1], px[o], v); };
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x += 2) {
            if (!T(x, y, 22)) continue;
            // a title bar is a wide band, not a stray pixel
            if (!T(x, y + 12, 45) || !(T(x + 30, y + 6, 45) || T(x - 30, y + 6, 45))) continue;
            // straight down: the button is a run of >= 25 rows of one button colour
            int kind = 0, run = 0, start = -1, bKind = 0, bStart = -1, bRun = 0;
            for (int yy = y + 120; yy <= Math.Min(H - 1, y + 300); yy++) {
                int k = K(x, yy);
                if (k != 0 && k == kind) run++;
                else { kind = k; run = k != 0 ? 1 : 0; start = yy; }
                if (run >= 25) { bKind = kind; bStart = start; bRun = run; }
                else if (bRun > 0) break;
            }
            if (bRun == 0) continue;
            // its width, along a row near its top (above the button's text)
            int ry = bStart + 3, l = x, r = x;
            while (l > 0 && K(l - 1, ry) == bKind) l--;
            while (r < W - 1 && K(r + 1, ry) == bKind) r++;
            if (r - l < 200 || r - l > 420) continue;
            return new int[] { (l + r) / 2, bStart + bRun / 2, bKind };
        }
        return null;
    }
}
"@

# Reads the game's small pixel-font labels ("LV 1/5", "2/3", "MAX"). Windows OCR
# can't read that font, so each glyph is matched against templates rendered from
# the font file Roblox ships (PressStart2P-Regular.ttf).
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Drawing2D;
using System.Drawing.Imaging; using System.Drawing.Text; using System.Text;
public static class UfDigits {
    const int GW = 8, GH = 8;
    static Dictionary<char, double[]> T;
    public static void Init(string fontPath) {
        var pfc = new PrivateFontCollection(); pfc.AddFontFile(fontPath);
        var t = new Dictionary<char, double[]>();
        using (var f = new Font(pfc.Families[0], 64, GraphicsUnit.Pixel))
        foreach (char ch in "0123456789/LVMAXSC") {
            using (var bmp = new Bitmap(120, 120)) {
                using (var g = Graphics.FromImage(bmp)) {
                    g.Clear(Color.Black); g.TextRenderingHint = TextRenderingHint.SingleBitPerPixelGridFit;
                    g.DrawString(ch.ToString(), f, Brushes.White, 10, 10);
                }
                var on = new bool[120, 120];
                for (int y = 0; y < 120; y++) for (int x = 0; x < 120; x++) on[x, y] = bmp.GetPixel(x, y).R > 128;
                t[ch] = Norm(on, 0, 0, 120, 120);
            }
        }
        T = t;
    }
    // bounding box of on-pixels inside the rect, resampled to a GW x GH grid of coverage
    static double[] Norm(bool[,] on, int x0, int y0, int w, int h) {
        int minx = int.MaxValue, miny = int.MaxValue, maxx = -1, maxy = -1;
        for (int y = y0; y < y0 + h; y++) for (int x = x0; x < x0 + w; x++) if (on[x, y]) {
            if (x < minx) minx = x; if (x > maxx) maxx = x; if (y < miny) miny = y; if (y > maxy) maxy = y; }
        var r = new double[GW * GH + 1];
        if (maxx < 0) return r;
        int bw = maxx - minx + 1, bh = maxy - miny + 1;
        for (int gy = 0; gy < GH; gy++) for (int gx = 0; gx < GW; gx++) {
            int sx0 = minx + gx * bw / GW, sx1 = Math.Max(sx0 + 1, minx + (gx + 1) * bw / GW);
            int sy0 = miny + gy * bh / GH, sy1 = Math.Max(sy0 + 1, miny + (gy + 1) * bh / GH);
            int n = 0, c = 0;
            for (int y = sy0; y < sy1; y++) for (int x = sx0; x < sx1; x++) { n++; if (on[x, y]) c++; }
            r[gy * GW + gx] = n > 0 ? (double)c / n : 0;
        }
        r[GW * GH] = (double)bw / bh;        // aspect, so "1" and "/" differ
        return r;
    }
    public static string Read(Bitmap bmp, int thr) { return Read(bmp, thr, null); }
    // allow: only these characters can come out (null = any template)
    public static string Read(Bitmap bmp, int thr, string allow) {
        if (T == null) return "";
        int W = bmp.Width, H = bmp.Height;
        var on = new bool[W, H];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) { var c = bmp.GetPixel(x, y); on[x, y] = Math.Max(c.R, Math.Max(c.G, c.B)) >= thr; }
        // 8-connected pieces; specks (< 3 px) dropped; pieces overlapping in x merged into one glyph
        var lab = new int[W, H]; var boxes = new List<int[]>();   // minx, maxx, label
        var st = new Stack<int>();
        for (int y0 = 0; y0 < H; y0++) for (int x0 = 0; x0 < W; x0++) {
            if (!on[x0, y0] || lab[x0, y0] != 0) continue;
            int id = boxes.Count + 1, n = 0, mn = x0, mx = x0, my0 = y0, my1 = y0;
            lab[x0, y0] = id; st.Push(y0 * W + x0);
            while (st.Count > 0) {
                int c = st.Pop(), cx = c % W, cy = c / W; n++;
                if (cx < mn) mn = cx; if (cx > mx) mx = cx; if (cy < my0) my0 = cy; if (cy > my1) my1 = cy;
                for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) {
                    int nx = cx + dx, ny = cy + dy;
                    if (nx < 0 || ny < 0 || nx >= W || ny >= H || !on[nx, ny] || lab[nx, ny] != 0) continue;
                    lab[nx, ny] = id; st.Push(ny * W + nx);
                }
            }
            boxes.Add(new int[] { mn, mx, id, n, my0, my1 });
        }
        var glyphs = new List<int[]>();                         // minx, maxx, then label ids
        boxes.Sort((a, b) => a[0].CompareTo(b[0]));
        var members = new List<List<int>>();
        foreach (var b in boxes) {
            if (b[3] < 3) continue;
            bool merged = false;
            for (int i = 0; i < glyphs.Count && !merged; i++) {
                var g = glyphs[i];
                int ov = Math.Min(g[1], b[1]) - Math.Max(g[0], b[0]) + 1;
                int narrow = Math.Min(g[1] - g[0], b[1] - b[0]) + 1;
                // same column span (a glyph broken across rows), or a diagonal stroke
                // continuing right next to it without sharing any row ("/")
                bool stacked = ov >= Math.Max(1, narrow * 0.4);
                bool diagonal = ov >= -1 && (b[5] < g[2] || b[4] > g[3]);
                if (stacked || diagonal) {
                    g[0] = Math.Min(g[0], b[0]); g[1] = Math.Max(g[1], b[1]);
                    g[2] = Math.Min(g[2], b[4]); g[3] = Math.Max(g[3], b[5]);
                    members[i].Add(b[2]); merged = true;
                }
            }
            if (!merged) { glyphs.Add(new int[] { b[0], b[1], b[4], b[5] }); members.Add(new List<int> { b[2] }); }
        }
        var sb = new StringBuilder(); int prev = -100;
        for (int i = 0; i < glyphs.Count; i++) {
            var g = glyphs[i];
            var mask = new bool[W, H];
            for (int y = 0; y < H; y++) for (int x = g[0]; x <= g[1]; x++) if (lab[x, y] != 0 && members[i].Contains(lab[x, y])) mask[x, y] = true;
            if (sb.Length > 0 && g[0] - prev >= 5) sb.Append(' ');
            sb.Append(Best(Norm(mask, g[0], 0, g[1] - g[0] + 1, H), allow));
            prev = g[1];
        }
        return sb.ToString();
    }
    // One line of text whose glyphs never touch (the counts panel): each run of
    // columns holding text is one glyph. Text = brighter than halfway between the
    // darkest and brightest pixel. allow: the characters that can come out.
    public static string ReadColumns(Bitmap bmp, string allow) {
        if (T == null) return "";
        int W = bmp.Width, H = bmp.Height, lo = 255, hi = 0;
        var v = new int[W, H];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            var c = bmp.GetPixel(x, y);
            v[x, y] = Math.Max(c.R, Math.Max(c.G, c.B));
            lo = Math.Min(lo, v[x, y]); hi = Math.Max(hi, v[x, y]);
        }
        if (hi - lo < 60) return "";
        int thr = (lo + hi) / 2;
        var on = new bool[W, H]; var col = new bool[W];
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) if (v[x, y] >= thr) { on[x, y] = true; col[x] = true; }
        // column runs: {start, end, top, bottom}
        var runs = new List<int[]>(); int tall = 0;
        for (int x = 0; x < W; ) {
            if (!col[x]) { x++; continue; }
            int s = x, t = H, b = -1, n = 0;
            for (; x < W && col[x]; x++) for (int y = 0; y < H; y++) if (on[x, y]) { n++; t = Math.Min(t, y); b = Math.Max(b, y); }
            if (n < 3) continue;                                  // a speck
            runs.Add(new int[] { s, x - 1, t, b }); tall = Math.Max(tall, b - t + 1);
        }
        // two glyphs touching make one run about twice as wide as a digit (the font
        // is monospaced): cut it at the emptiest column near each expected edge
        var widths = new List<int>();
        foreach (var r in runs) if (r[3] - r[2] + 1 >= tall * 0.75) widths.Add(r[1] - r[0] + 1);
        widths.Sort();
        int tw = widths.Count > 0 ? widths[widths.Count / 2] : 0;
        if (tw >= 4) {
            var cut = new List<int[]>();
            foreach (var r in runs) {
                int w = r[1] - r[0] + 1, k = (int)Math.Round(w / (tw + 1.5));
                if (w < tw * 1.6 || k < 2) { cut.Add(r); continue; }
                int s = r[0];
                for (int part = 1; part < k; part++) {
                    int want = r[0] + w * part / k, best = want, bn = int.MaxValue;
                    for (int xx = Math.Max(s + 2, want - 2); xx <= Math.Min(r[1] - 2, want + 2); xx++) {
                        int n = 0; for (int y = 0; y < H; y++) if (on[xx, y]) n++;
                        if (n < bn) { bn = n; best = xx; }
                    }
                    cut.Add(new int[] { s, best - 1, r[2], r[3] }); s = best + 1;
                }
                cut.Add(new int[] { s, r[1], r[2], r[3] });
            }
            runs = cut;
            // each part's own top and bottom
            foreach (var r in runs) {
                int t = H, b = -1;
                for (int xx = r[0]; xx <= r[1]; xx++) for (int y = 0; y < H; y++) if (on[xx, y]) { t = Math.Min(t, y); b = Math.Max(b, y); }
                r[2] = t; r[3] = b;
            }
        }
        // every digit fills the text's height; pieces that don't are bits of a "/"
        // that came apart where its diagonal is faint: put them back together
        var glyphs = new List<int[]>();
        foreach (var r in runs) {
            if (r[3] < 0) continue;
            bool piece = r[3] - r[2] + 1 < tall * 0.75;
            var g = glyphs.Count > 0 ? glyphs[glyphs.Count - 1] : null;
            if (piece && g != null && g[4] == 1 && r[0] - g[1] <= 3) { g[1] = r[1]; g[2] = Math.Min(g[2], r[2]); g[3] = Math.Max(g[3], r[3]); g[4] = g[3] - g[2] + 1 < tall * 0.75 ? 1 : 2; }
            else glyphs.Add(new int[] { r[0], r[1], r[2], r[3], piece ? 1 : 0 });
        }
        var sb = new StringBuilder();
        foreach (var g in glyphs) sb.Append(Best(Norm(on, g[0], 0, g[1] - g[0] + 1, H), allow));
        return sb.ToString();
    }
    static char Best(double[] v, string allow) {
        char best = '?'; double bd = double.MaxValue;
        foreach (var kv in T) {
            if (allow != null && allow.IndexOf(kv.Key) < 0) continue;
            double d = 0;
            for (int i = 0; i < GW * GH; i++) d += Math.Abs(kv.Value[i] - v[i]);
            d += 6 * Math.Abs(kv.Value[GW * GH] - v[GW * GH]);
            if (d < bd) { bd = d; best = kv.Key; }
        }
        return best;
    }
}
"@
$pixelFont = Get-ChildItem (Join-Path $env:LOCALAPPDATA "Roblox\Versions") -Recurse -Filter "PressStart2P-Regular.ttf" -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($pixelFont) { try { [UfDigits]::Init($pixelFont.FullName) } catch { } }

function Find-Nodes($src, [int]$ox, [int]$oy) {
    foreach ($b in [UfNodes]::Find($src)) { "{0}|{1}|{2}|{3}|{4}|{5}" -f ($ox + $b[0]), ($oy + $b[1]), $b[2], $b[3], $b[4], $b[5] }
}

$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.IRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
$null = [Windows.Globalization.Language, Windows.Globalization, ContentType = WindowsRuntime]

$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Await($op, [Type]$type) {
    $t = $asTaskGeneric.MakeGenericMethod($type).Invoke($null, @($op))
    $t.Wait(-1) | Out-Null
    $t.Result
}

$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage(
    (New-Object Windows.Globalization.Language "en-US"))
if (-not $engine) { $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages() }

function New-Attr([double]$k, [double]$o) {
    # out = o + k * gray on every channel (GDI clamps to 0..1)
    $cm = New-Object System.Drawing.Imaging.ColorMatrix
    $cm.Matrix00 = 0.299 * $k; $cm.Matrix01 = 0.299 * $k; $cm.Matrix02 = 0.299 * $k
    $cm.Matrix10 = 0.587 * $k; $cm.Matrix11 = 0.587 * $k; $cm.Matrix12 = 0.587 * $k
    $cm.Matrix20 = 0.114 * $k; $cm.Matrix21 = 0.114 * $k; $cm.Matrix22 = 0.114 * $k
    $cm.Matrix33 = 1.0
    $cm.Matrix40 = $o; $cm.Matrix41 = $o; $cm.Matrix42 = $o
    $ia = New-Object System.Drawing.Imaging.ImageAttributes
    $ia.SetColorMatrix($cm)
    $ia
}
# dark:  gray >= 0.42 -> black text, gray <= 0.25 -> white page  (orange/white text on the dark panel)
# light: plain high-contrast grayscale (dark text on the light popup)
$attrs = @{ dark = (New-Attr -6.0 2.5); light = (New-Attr 2.0 -0.6) }

function Read-Lines($src, [int]$ox, [int]$oy, [string]$mode, [int]$SCALE, [string]$debugPng, [switch]$Words) {
    if ($SCALE -lt 1) { $SCALE = 1 }
    $ia = $attrs[$mode]; if (-not $ia) { $ia = $attrs["dark"] }
    $dst = New-Object System.Drawing.Bitmap ($src.Width * $SCALE), ($src.Height * $SCALE)
    $g = [System.Drawing.Graphics]::FromImage($dst)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $rect = New-Object System.Drawing.Rectangle 0, 0, $dst.Width, $dst.Height
    $g.DrawImage($src, $rect, 0, 0, $src.Width, $src.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
    $g.Dispose()
    if ($debugPng) { $dst.Save($debugPng, [System.Drawing.Imaging.ImageFormat]::Png) }
    # Handed to the OCR in memory as a BMP (no file, no compressing): the same
    # pixels a PNG on disk would give it, only quicker.
    $ms = New-Object System.IO.MemoryStream
    $dst.Save($ms, [System.Drawing.Imaging.ImageFormat]::Bmp)
    $dst.Dispose()
    $ms.Position = 0
    $stream  = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($ms)
    try {
        $decoder = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        $bitmap  = Await ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        $result  = Await ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
        $bitmap.Dispose()
    } finally { $stream.Dispose(); $ms.Dispose() }

    if ($Words) {
        foreach ($line in $result.Lines) {
            foreach ($word in $line.Words) {
                $r = $word.BoundingRect
                "{0}|{1}|{2}|{3}|{4}" -f ($word.Text -replace '\|', '/'),
                    [int]($ox + $r.X / $SCALE), [int]($oy + $r.Y / $SCALE), [int]($r.Width / $SCALE), [int]($r.Height / $SCALE)
            }
        }
        return
    }
    foreach ($line in $result.Lines) {
        $x1 = [double]::MaxValue; $y1 = [double]::MaxValue; $x2 = 0.0; $y2 = 0.0
        foreach ($word in $line.Words) {
            $r = $word.BoundingRect
            $x1 = [Math]::Min($x1, $r.X); $y1 = [Math]::Min($y1, $r.Y)
            $x2 = [Math]::Max($x2, $r.X + $r.Width); $y2 = [Math]::Max($y2, $r.Y + $r.Height)
        }
        "{0}|{1}|{2}|{3}|{4}" -f ($line.Text -replace '\|', '/'),
            [int]($ox + $x1 / $SCALE), [int]($oy + $y1 / $SCALE),
            [int](($x2 - $x1) / $SCALE), [int](($y2 - $y1) / $SCALE)
    }
}

# The counts panel ("REBIRTHS 82/2500  ASCENSIONS 36/100"). Windows OCR reads it
# well except that this pixel font's 8 looks like an S (82 came out "S2" = 52) and
# 5 does too. So each number is also read glyph by glyph against the font, and
# that reading settles the characters OCR saw as S / B / 5 / 8; the rest stay OCR's.
# Output: "REBIRTHS 82/2500" / "ASCENSIONS 36/100" for each number settled that
# way, then all the OCR text (the fallback, and how the macro spots the player list).
function Read-Counts($src, [int]$scale) {
    $words = @(Read-Lines $src 0 0 "dark" $scale "" -Words | ForEach-Object {
        $f = $_ -split '\|'
        [pscustomobject]@{ t = $f[0]; x = [int]$f[1]; y = [int]$f[2]; w = [int]$f[3]; h = [int]$f[4] }
    })
    for ($i = 0; $i -lt $words.Count; $i++) {
        $lbl = $words[$i]
        if ($lbl.t -notmatch '^(?i)(REB|ASC)\w*$') { continue }
        # the number: the next word(s) on the same row
        $x1 = $null; $y1 = 0; $x2 = 0; $y2 = 0; $prevR = $lbl.x + $lbl.w; $ocr = ""
        for ($j = $i + 1; $j -lt $words.Count -and $j -le $i + 3; $j++) {
            $n = $words[$j]
            if ($n.t -notmatch '^[0-9OoIl|SsBZz/\\,.:;'']+$' -or [Math]::Abs($n.y - $lbl.y) -gt $lbl.h -or $n.x - $prevR -gt 3 * $lbl.h) { break }
            if ($null -eq $x1) { $x1 = $n.x; $y1 = $n.y; $x2 = $n.x + $n.w; $y2 = $n.y + $n.h }
            else { $x1 = [Math]::Min($x1, $n.x); $y1 = [Math]::Min($y1, $n.y); $x2 = [Math]::Max($x2, $n.x + $n.w); $y2 = [Math]::Max($y2, $n.y + $n.h) }
            $prevR = $n.x + $n.w; $ocr += $n.t
        }
        $ocrOk = $null -ne $x1 -and $ocr -match '^([^/\\,.:;'']+)[/\\,.:;'']+([^/\\,.:;'']+)$'
        if (-not $ocrOk) {
            # OCR mangled the number ("358,vasoo" under Auto HDR's brightening): read it
            # from the pixel font alone, starting at the first bright column after the label
            # (all of it from the font then: no OCR characters to keep)
            $x1 = $null; $y1 = [Math]::Max(0, $lbl.y - 2); $y2 = [Math]::Min($src.Height, $lbl.y + $lbl.h + 2)
            for ($x = $lbl.x + $lbl.w + 2; $x -lt [Math]::Min($src.Width, $lbl.x + $lbl.w + 4 * $lbl.h) -and $null -eq $x1; $x++) {
                for ($y = $y1; $y -lt $y2; $y++) {
                    $c = $src.GetPixel($x, $y)
                    if ([Math]::Max($c.R, [Math]::Max($c.G, $c.B)) -ge 150) { $x1 = $x; break }
                }
            }
            if ($null -eq $x1) { continue }
            $x2 = $x1 + 1; $j = $i + 1
        }
        # never past the next word on the row ("ASCENSIONS")
        $stopX = $src.Width - 1
        if ($j -lt $words.Count -and [Math]::Abs($words[$j].y - $lbl.y) -le $lbl.h -and $words[$j].x -gt $x2) { $stopX = $words[$j].x - 2 }
        if ($ocrOk) { $oa = $Matches[1]; $ob = $Matches[2] } else { $oa = $null; $ob = $null }
        $x1 = [Math]::Max(0, $x1 - 3); $y1 = [Math]::Max(0, $y1 - 2); $y2 = [Math]::Min($src.Height, $y2 + 2)
        if ($y2 - $y1 -lt 4) { continue }
        # OCR's box can stop short of the last digits (or run past them): from the
        # number's start, take text up to the first gap wider than half its height
        $last = $x1 + 3; $gap = [Math]::Max(3, [int](($y2 - $y1) / 2))
        for ($x = $x1 + 3; $x -le $stopX -and $x - $last -le $gap; $x++) {
            for ($y = $y1; $y -lt $y2; $y++) {
                $c = $src.GetPixel($x, $y)
                if ([Math]::Max($c.R, [Math]::Max($c.G, $c.B)) -ge 150) { $last = $x; break }
            }
        }
        $x2 = [Math]::Min($src.Width, $last + 3)
        if ($x2 - $x1 -lt 6) { continue }
        $num = $src.Clone((New-Object System.Drawing.Rectangle $x1, $y1, ($x2 - $x1), ($y2 - $y1)), $src.PixelFormat)
        try { $read = [UfDigits]::ReadColumns($num, "0123456789/") } finally { $num.Dispose() }
        if ($read -notmatch '^(\d+)/(\d+)$') { continue }
        $pa = $Matches[1]; $pb = $Matches[2]
        if (-not $ocrOk) {
            $(if ($lbl.t -match '^(?i)REB') { "REBIRTHS " } else { "ASCENSIONS " }) + $pa + "/" + $pb
            continue
        }
        if ($pa.Length -ne $oa.Length -or $pb.Length -ne $ob.Length) { continue }
        $fix = {
            param($o, $p)
            -join (0..($o.Length - 1) | ForEach-Object { if ('SsB58'.Contains([string]$o[$_]) -and '58'.Contains([string]$p[$_])) { $p[$_] } else { $o[$_] } })
        }
        $(if ($lbl.t -match '^(?i)REB') { "REBIRTHS " } else { "ASCENSIONS " }) + (& $fix $oa $pa) + "/" + (& $fix $ob $pb)
    }
    ($words | ForEach-Object { $_.t }) -join ' '
}

# Saves a screenshot: JPEG (quality 85) for a .jpg path, which is what Discord
# gets (much smaller than a PNG), else PNG (debug\ shots: the pixel-colour
# checks are tested on those, so they keep every pixel exact).
#   gamma: > 1 darkens (1.6 for Discord shots while Windows Auto HDR boosts the game,
#   which makes plain captures washed out); 1 = as captured.
function Save-Shot($bmp, [string]$path, [double]$gamma = 1.0) {
    if ($gamma -ne 1.0) {
        $dark = New-Object System.Drawing.Bitmap $bmp.Width, $bmp.Height
        $g = [System.Drawing.Graphics]::FromImage($dark)
        $ia = New-Object System.Drawing.Imaging.ImageAttributes
        try {
            $ia.SetGamma($gamma)
            $g.DrawImage($bmp, (New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height), 0, 0, $bmp.Width, $bmp.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
        } finally { $g.Dispose(); $ia.Dispose() }
        try { Save-Shot $dark $path } finally { $dark.Dispose() }
        return
    }
    if ($path -match '\.jpe?g$') {
        $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq "image/jpeg" }
        $ep = New-Object System.Drawing.Imaging.EncoderParameters 1
        $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), ([long]85)
        try { $bmp.Save($path, $codec, $ep) } finally { $ep.Dispose() }
    } else { $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png) }
}

function Grab([int]$gx, [int]$gy, [int]$gw, [int]$gh) {
    $bmp = New-Object System.Drawing.Bitmap $gw, $gh
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($gx, $gy, 0, 0, $bmp.Size)
    $g.Dispose()
    $bmp
}

# The hotbar: slots are boxes with a 1 px grey line just inside a bevelled frame
# (white top/left, dark bottom/right). The equipped slot's frame is flipped
# (dark left, white right). Walking a row through the slots, two boxes meet
# at a short run of frame pixels with a grey line on its left.
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.Drawing;
public static class UfHotbar {
    // 1 = light frame, 2 = dark frame, 3 = the grey line, 0 = anything else
    // (loose enough for the pinkish-red tint the game sometimes puts on the screen:
    // the grey line C9C5BC turns C9B8AF there, so allow red above green above blue,
    // but not the slots' purple C09EB7 or red CC9A93 backgrounds)
    public static int Cls(Color c) {
        int mx = Math.Max(c.R, Math.Max(c.G, c.B)), mn = Math.Min(c.R, Math.Min(c.G, c.B));
        if (mn >= 228) return 1;
        if (mx - mn <= 20 && mx >= 0xB0 && mx <= 0xE2) return 3;
        if (c.R == mx && c.R >= 0xB0 && c.R <= 0xE2 && c.R - c.G <= 0x1C && c.R - c.B <= 0x2C && c.G >= c.B - 4) return 3;
        if (mx - mn <= 0x30 && mx >= 0x40 && mx <= 0x9A) return 2;
        return 0;
    }
    // Boxes along row y, left to right: {left, right, top, bottom, state}
    // (inner grey-line edges; state 1 = equipped, 0 = not, -1 = can't tell).
    // The part before the first meeting point (the MENU button) is left out.
    public static List<int[]> Find(Bitmap bmp, int y) {
        int W = bmp.Width, H = bmp.Height;
        var runs = new List<int[]>();                 // {start, end, first class, last class}
        int x = 1;
        while (x < W) {
            int k = Cls(bmp.GetPixel(x, y));
            if ((k == 1 || k == 2) && Cls(bmp.GetPixel(x - 1, y)) == 3) {
                int s = x;
                while (x < W && (Cls(bmp.GetPixel(x, y)) == 1 || Cls(bmp.GetPixel(x, y)) == 2)) x++;
                int len = x - s;
                // two frames side by side, with the next box's grey line right after
                if (len >= 3 && len <= 14 && x < W && Cls(bmp.GetPixel(x, y)) == 3)
                    runs.Add(new int[] { s, x - 1, Cls(bmp.GetPixel(s, y)), Cls(bmp.GetPixel(x - 1, y)) });
            } else x++;
        }
        var boxes = new List<int[]>();
        int w0 = 0;
        for (int i = 0, j = 1; j < runs.Count; j++) {
            int l = runs[i][1] + 1, r = runs[j][0] - 1, w = r - l + 1;
            if (w < 20 || (w0 > 0 && w < w0 * 3 / 4)) continue;   // something drawn inside the slot: look further
            if (w0 == 0) w0 = w;
            else if (w > w0 * 5 / 4) break;                       // not a slot any more: the hotbar ended
            int leftEnd = runs[i][3], rightStart = runs[j][2];
            i = j;
            int state = leftEnd == 2 && rightStart == 1 ? 1 : leftEnd == 1 && rightStart == 2 ? 0 : -1;
            // top and bottom: follow the grey line on the box's left edge
            int t = y, b = y;
            while (t > 0 && Cls(bmp.GetPixel(l, t - 1)) == 3) t--;
            while (b < H - 1 && Cls(bmp.GetPixel(l, b + 1)) == 3) b++;
            boxes.Add(new int[] { l, r, t, b, state });
        }
        return boxes;
    }
    // Keeps only near-white pixels (the slot names' letters) as black on white, for OCR.
    public static Bitmap WhiteText(Bitmap src, int th) {
        var o = new Bitmap(src.Width, src.Height);
        for (int yy = 0; yy < src.Height; yy++)
            for (int xx = 0; xx < src.Width; xx++) {
                Color c = src.GetPixel(xx, yy);
                o.SetPixel(xx, yy, Math.Min(c.R, Math.Min(c.G, c.B)) >= th ? Color.Black : Color.White);
            }
        return o;
    }
}
"@

# Hotbar slots in $src along row $row: "slot|x|y|state|name text" per slot (screen px,
# the slot's centre; state 1 = equipped, 0 = not, -1 = unsure).
function Read-Hotbar($src, [int]$ox, [int]$oy, [int]$row) {
    $boxes = [UfHotbar]::Find($src, $row)
    if ($boxes.Count -eq 0) { return }
    $top = $boxes[0][2]; $bot = $boxes[0][3]; $h = $bot - $top
    $sx = $boxes[0][0]; $sw = $boxes[$boxes.Count - 1][1] - $sx
    $sy = $top + [int]($h * 0.69); $sh = [Math]::Min($src.Height - $sy, [int]($h * 0.31))
    $words = @()
    if ($h -ge 30 -and $sw -gt 0 -and $sh -gt 4) {
        $strip = $src.Clone((New-Object System.Drawing.Rectangle $sx, $sy, $sw, $sh), $src.PixelFormat)
        $mask = [UfHotbar]::WhiteText($strip, 190)
        $strip.Dispose()
        $scale = if ($h -lt 110) { 3 } else { 2 }
        try { $words = @(Read-Lines $mask $sx $sy "light" $scale "" -Words) } finally { $mask.Dispose() }
    }
    for ($i = 0; $i -lt $boxes.Count; $i++) {
        $b = $boxes[$i]
        $text = (@($words | ForEach-Object {
            $f = $_ -split '\|'
            $cx = [int]$f[1] + [int]$f[3] / 2
            if ($cx -ge $b[0] -and $cx -le $b[1]) { $f[0] }
        }) -join ' ')
        "{0}|{1}|{2}|{3}|{4}" -f ($i + 1), ($ox + [int](($b[0] + $b[1]) / 2)), ($oy + $row), $b[4], $text
    }
}

# Rate chart for the Discord message: rebirths per minute over the run (bars, with
# the ascensions marked) and ascensions so far (a step line).
# Data file lines: "end <sec>", "r <sec> <rebirths earned so far>", "a <sec> <ascensions so far>".
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @"
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Drawing2D;
using System.Drawing.Imaging; using System.Drawing.Text; using System.Globalization; using System.IO;
public static class UfChart {
    static readonly CultureInfo CI = CultureInfo.InvariantCulture;
    static double[] T, V;
    // rebirths earned by time t (s): a straight line between readings
    static double At(double t) {
        if (t <= T[0]) return V[0];
        int n = T.Length;
        if (t >= T[n-1]) return V[n-1];
        int lo = 0, hi = n - 1;
        while (hi - lo > 1) { int m = (lo + hi) / 2; if (T[m] <= t) lo = m; else hi = m; }
        double span = T[hi] - T[lo];
        return span <= 0 ? V[hi] : V[lo] + (V[hi] - V[lo]) * (t - T[lo]) / span;
    }
    static string Num(double v) { return v >= 100 ? v.ToString("0", CI) : v >= 10 ? v.ToString("0.0", CI) : v.ToString("0.##", CI); }
    static string Clock(double min) {
        int m = (int)Math.Round(min);
        if (m < 60) return m + "m";
        return m % 60 == 0 ? (m / 60) + "h" : (m / 60) + "h" + (m % 60).ToString("00");
    }
    static double Pick(double span, int most, double[] steps) {
        foreach (double s in steps) if (span / s <= most) return s;
        return steps[steps.Length - 1];
    }
    // a round number >= v for the top of an axis
    static double NiceTop(double v) {
        if (v <= 0) return 1;
        double p = Math.Pow(10, Math.Floor(Math.Log10(v)));
        foreach (double k in new double[] { 1, 1.2, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10 }) if (k * p >= v) return k * p;
        return 10 * p;
    }
    static Color C(int rgb) { return Color.FromArgb(255, (rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255); }

    public static string Draw(string data, string png) {
        double end = 0;
        var rt = new List<double>(); var rv = new List<double>(); var at = new List<double>(); var av = new List<double>();
        foreach (string line in File.ReadAllLines(data)) {
            string[] f = line.Trim().Split(' ');
            if (f.Length < 2) continue;
            double a = double.Parse(f[1], CI);
            if (f[0] == "end") end = a;
            else if (f.Length >= 3 && f[0] == "r") { rt.Add(a); rv.Add(double.Parse(f[2], CI)); }
            else if (f.Length >= 3 && f[0] == "a") { at.Add(a); av.Add(double.Parse(f[2], CI)); }
        }
        if (end < 60 || rt.Count < 2) return "ERROR not enough data yet";
        T = rt.ToArray(); V = rv.ToArray();
        double mins = end / 60.0, rebs = V[V.Length - 1], ascs = av.Count > 0 ? av[av.Count - 1] : 0;

        // bars: rebirths per minute in each slice of the run
        double slice = Pick(mins, 30, new double[] { 1, 2, 5, 10, 15, 30, 60, 120, 240, 480 });
        var bars = new List<double[]>();
        for (double s = 0; s < mins - 1e-9; s += slice) {
            double e = Math.Min(mins, s + slice);
            if (e - s < slice * 0.25 && bars.Count > 0) break;     // too short a tail to mean much
            bars.Add(new double[] { s, e, Math.Max(0, (At(e * 60) - At(s * 60)) / (e - s)) });
        }
        double peak = 0; foreach (var b in bars) peak = Math.Max(peak, b[2]);
        double avg = rebs / mins;

        int W = 1000, H = 540, L = 64, R = 24;
        Color bg = C(0x2B2D31), grid = C(0x3F4147), text = C(0xDBDEE1), dim = C(0x949BA4);
        Color green = C(0x57F287), purple = C(0xB57BFF);
        using (var bmp = new Bitmap(W, H))
        using (var g = Graphics.FromImage(bmp))
        using (var fBig = new Font("Segoe UI Semibold", 17f, GraphicsUnit.Pixel))
        using (var fMid = new Font("Segoe UI Semibold", 13f, GraphicsUnit.Pixel))
        using (var fSmall = new Font("Segoe UI", 12f, GraphicsUnit.Pixel))
        using (var bText = new SolidBrush(text)) using (var bDim = new SolidBrush(dim))
        using (var bGreen = new SolidBrush(green)) using (var bPurple = new SolidBrush(purple))
        using (var pGrid = new Pen(grid, 1f)) using (var pAvg = new Pen(Color.FromArgb(200, text), 1.5f))
        using (var pAsc = new Pen(Color.FromArgb(150, purple), 1.5f)) using (var pLine = new Pen(purple, 2.5f)) {
            g.Clear(bg);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            pAvg.DashStyle = DashStyle.Dash; pAsc.DashStyle = DashStyle.Dot;
            float x0 = L, x1 = W - R;
            Func<double, float> X = m => (float)(x0 + (x1 - x0) * m / mins);
            var right = new StringFormat { Alignment = StringAlignment.Far, LineAlignment = StringAlignment.Center };
            var centre = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Near };

            // headline
            g.DrawString("Rebirths  " + Num(avg) + "/min  ·  " + Num(avg * 60) + "/h", fBig, bGreen, L - 4, 14);
            g.DrawString("Ascensions  " + Num(ascs / mins) + "/min  ·  " + Num(ascs / mins * 60) + "/h", fBig, bPurple, 500, 14);
            g.DrawString("+" + rebs.ToString("0", CI) + " rebirths and +" + ascs.ToString("0", CI) + " ascensions in " + Clock(mins), fSmall, bDim, L - 2, 42);

            // panel 1: rebirths per minute
            float t1 = 96, b1 = 348;
            g.DrawString("REBIRTHS PER MINUTE  (each bar = " + Clock(slice) + ")", fMid, bDim, L - 2, 70);
            double top1 = NiceTop(Math.Max(peak, avg) * 1.1);
            for (int i = 0; i <= 4; i++) {
                float y = b1 - (b1 - t1) * i / 4f;
                g.DrawLine(pGrid, x0, y, x1, y);
                g.DrawString((top1 * i / 4).ToString("0.##", CI), fSmall, bDim, new RectangleF(0, y - 9, L - 8, 18), right);
            }
            g.SmoothingMode = SmoothingMode.None;
            foreach (var b in bars) {
                float bx0 = X(b[0]) + 2, bx1 = X(b[1]) - 2, h = (float)((b1 - t1) * b[2] / top1);
                if (bx1 - bx0 < 1) bx1 = bx0 + 1;
                if (h > 0) g.FillRectangle(bGreen, bx0, b1 - h, bx1 - bx0, h);
            }
            g.SmoothingMode = SmoothingMode.AntiAlias;
            foreach (double s in at) g.DrawLine(pAsc, X(s / 60), t1, X(s / 60), b1);
            float ya = (float)(b1 - (b1 - t1) * avg / top1);
            g.DrawLine(pAvg, x0, ya, x1, ya);
            string lbl = "avg " + Num(avg) + "/min";
            SizeF sz = g.MeasureString(lbl, fSmall);
            using (var bBg = new SolidBrush(bg)) g.FillRectangle(bBg, x1 - sz.Width - 8, ya - sz.Height / 2 - 1, sz.Width + 8, sz.Height + 2);
            g.DrawString(lbl, fSmall, bText, x1 - sz.Width - 4, ya - sz.Height / 2);

            // panel 2: ascensions so far
            float t2 = 398, b2 = 498;
            g.DrawString("ASCENSIONS THIS RUN", fMid, bDim, L - 2, 372);
            double step2 = Math.Max(1, Math.Ceiling(ascs / 4.0));     // whole ascensions per grid line
            int rows = (int)Math.Max(1, Math.Ceiling(ascs / step2));
            double top2 = rows * step2;
            for (int i = 0; i <= rows; i++) {
                float y = b2 - (b2 - t2) * i / rows;
                g.DrawLine(pGrid, x0, y, x1, y);
                g.DrawString((step2 * i).ToString("0", CI), fSmall, bDim, new RectangleF(0, y - 9, L - 8, 18), right);
            }
            var pts = new List<PointF> { new PointF(x0, b2) };
            double prev = 0;
            for (int i = 0; i < at.Count; i++) {
                float x = X(at[i] / 60);
                pts.Add(new PointF(x, (float)(b2 - (b2 - t2) * prev / top2)));
                prev = av[i];
                pts.Add(new PointF(x, (float)(b2 - (b2 - t2) * prev / top2)));
            }
            pts.Add(new PointF(x1, (float)(b2 - (b2 - t2) * prev / top2)));
            g.DrawLines(pLine, pts.ToArray());
            for (int i = 0; i < at.Count; i++) {
                float x = X(at[i] / 60), y = (float)(b2 - (b2 - t2) * av[i] / top2);
                g.FillEllipse(bPurple, x - 4, y - 4, 8, 8);
            }
            if (at.Count == 0) g.DrawString("no ascensions yet", fSmall, bDim, x0 + 8, b2 - 22);

            // time axis
            double tick = Pick(mins, 8, new double[] { 1, 2, 5, 10, 15, 30, 60, 120, 180, 240, 360, 480, 720 });
            for (double m = 0; m <= mins + 1e-9; m += tick) {
                float x = X(m);
                g.DrawLine(pGrid, x, b2, x, b2 + 5);
                g.DrawString(Clock(m), fSmall, bDim, new RectangleF(x - 40, b2 + 8, 80, 18), centre);
            }
            bmp.Save(png, ImageFormat.Png);
        }
        return "OK";
    }
}
"@

# "x|y|green" / "x|y|gray" (screen px) for UfPopup's answer, or nothing.
function Format-Popup($r, [int]$ox, [int]$oy) {
    if ($r) { "{0}|{1}|{2}" -f ($ox + $r[0]), ($oy + $r[1]), $(if ($r[2] -eq 1) { "green" } else { "gray" }) }
}

function Handle([string]$text) {
    $p = $text.Trim() -split "`t"
    switch ($p[0]) {
        "ocr" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            $sc = if ($p.Count -gt 6) { [int]$p[6] } else { 2 }
            try { @(Read-Lines $src ([int]$p[1]) ([int]$p[2]) $p[5] $sc "") } finally { $src.Dispose() }
        }
        "shot" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            $gamma = if ($p.Count -gt 6) { [double]::Parse($p[6], [Globalization.CultureInfo]::InvariantCulture) } else { 1.0 }
            try { Save-Shot $src $p[5] $gamma; "OK" } finally { $src.Dispose() }
        }
        "nodes" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            try { @(Find-Nodes $src ([int]$p[1]) ([int]$p[2])) } finally { $src.Dispose() }
        }
        "lv" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            try { [UfDigits]::Read($src, 110) } finally { $src.Dispose() }
        }
        "popup" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            try { Format-Popup ([UfPopup]::Find($src)) ([int]$p[1]) ([int]$p[2]) } finally { $src.Dispose() }
        }
        "counts" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            $sc = if ($p.Count -gt 5) { [int]$p[5] } else { 2 }
            try { @(Read-Counts $src $sc) } finally { $src.Dispose() }
        }
        "chart" { [UfChart]::Draw($p[1], $p[2]) }
        "hotbar" {
            $src = Grab ([int]$p[1]) ([int]$p[2]) ([int]$p[3]) ([int]$p[4])
            try { @(Read-Hotbar $src ([int]$p[1]) ([int]$p[2]) ([int]$p[5] - [int]$p[2])) } finally { $src.Dispose() }
        }
        default { "ERROR unknown request" }
    }
}

if ($Server) {
    $req = Join-Path $Dir "req.txt"
    $outFile = Join-Path $Dir "out.txt"
    $outTmp = Join-Path $Dir "out.tmp"
    $parent = $null
    if ($ParentPid) { try { $parent = Get-Process -Id $ParentPid } catch { exit } }
    $n = 0
    while ($true) {
        if ([System.IO.File]::Exists($req)) {
            $text = $null
            try { $text = [System.IO.File]::ReadAllText($req); [System.IO.File]::Delete($req) } catch { }
            if ($text) {
                # "<id>`t<request>": the answer starts with "#<id>" so the macro
                # never mistakes a late answer to an old request for a new one.
                $id = ""
                $cut = $text.IndexOf("`t")
                if ($cut -gt 0 -and $text.Substring(0, $cut) -match '^\d+$') { $id = $text.Substring(0, $cut); $text = $text.Substring($cut + 1) }
                $lines = @()
                try { $lines = @(Handle $text) } catch { $lines = @("ERROR " + $_.Exception.Message) }
                $lines = @("#" + $id) + $lines
                [System.IO.File]::WriteAllLines($outTmp, [string[]]$lines)
                if ([System.IO.File]::Exists($outFile)) { [System.IO.File]::Delete($outFile) }
                [System.IO.File]::Move($outTmp, $outFile)
            }
            continue
        }
        [System.Threading.Thread]::Sleep(5)
        if ((++$n % 200) -eq 0 -and $parent -and $parent.HasExited) { break }
    }
    exit
}

if ($ImagePath) {
    $full = [System.Drawing.Bitmap]::FromFile((Resolve-Path $ImagePath))
    if ($W -gt 0) {
        $src = $full.Clone((New-Object System.Drawing.Rectangle $X, $Y, $W, $H), $full.PixelFormat)
        $full.Dispose()
    } else { $src = $full; $X = 0; $Y = 0 }
    if ($Nodes) { Find-Nodes $src $X $Y }
    elseif ($Pixel) { [UfDigits]::Read($src, 110) }
    elseif ($Popup) { Format-Popup ([UfPopup]::Find($src)) $X $Y }
    elseif ($Row -ge 0) { Read-Hotbar $src $X $Y ($Row - $Y) }
    elseif ($Counts) { Read-Counts $src $Scale }
    else { Read-Lines $src $X $Y $Mode $Scale $Debug }
    $src.Dispose()
}
