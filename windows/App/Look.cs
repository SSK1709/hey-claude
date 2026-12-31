using System;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace HeyClaude
{
    struct V3 { public double X, Y, Z; public V3(double x, double y, double z) { X = x; Y = y; Z = z; }
        public static V3 operator +(V3 a, V3 b) => new V3(a.X + b.X, a.Y + b.Y, a.Z + b.Z);
        public static V3 operator -(V3 a, V3 b) => new V3(a.X - b.X, a.Y - b.Y, a.Z - b.Z);
        public static V3 operator *(V3 a, double k) => new V3(a.X * k, a.Y * k, a.Z * k); }

    /// Thirteen palettes, dark to light, that flow into one another. Mixed in OKLab. Same as mac/Sources/Tide.swift.
    static class Tide
    {
        static readonly int[][] palettes = {
            new[] { 0x140A2E, 0x4A1A8A, 0xC2308F, 0xFF6B4A, 0xFFD08A }, new[] { 0x5B2A86, 0xE0567A, 0xFF9A3D, 0xFFCF5C, 0xFFF3C4 },
            new[] { 0x3D0A12, 0xC92A1E, 0xFF6A2B, 0xFFB26B, 0xFFF1DC }, new[] { 0x2A140B, 0x7A4524, 0xC68F4E, 0xF5D98C, 0xFFF6D6 },
            new[] { 0x063B44, 0x117C82, 0x7CC4B0, 0xFFC58F, 0xF2603A }, new[] { 0x04140F, 0x0B4534, 0x0F7D55, 0x5ED6A0, 0xDCFBE9 },
            new[] { 0x0B3A52, 0x1A8C9C, 0x4CCFC0, 0xA9F0DC, 0xEEFFF9 }, new[] { 0x0A1F6B, 0x1B55C4, 0x4FA9A6, 0xC8E06C, 0xF3F8B8 },
            new[] { 0x1546C8, 0x5C9DF5, 0xC4DAF0, 0xFFC08A, 0xFF6B2C }, new[] { 0x101B3A, 0x35427F, 0x7D5BA8, 0xF09AA8, 0xFFE0C7 },
            new[] { 0x111A5E, 0x3E63F0, 0x9A8CFF, 0xDDA8FF, 0xFBE8FF }, new[] { 0x0B0620, 0x2B1480, 0x5B2BFF, 0xA67BFF, 0xEBDDFF },
            new[] { 0x1C0A26, 0x53205F, 0x9A4794, 0xDDA3CB, 0xF9E6F2 } };
        const double Seconds = 5.5;
        static readonly V3[][] lab = palettes.Select(p => p.Select(ToLab).ToArray()).ToArray();
        static readonly double[][] richer = Enumerable.Range(0, lab.Length).Select(p => Enumerable.Range(0, 81).Select(i => Search(p, i / 20.0)).ToArray()).ToArray();

        static V3 ToLab(int v)
        {
            double Lin(int i) { double c = (i & 255) / 255.0; return c <= 0.04045 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4); }
            double r = Lin(v >> 16), g = Lin(v >> 8), b = Lin(v);
            double l = Math.Cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b), m = Math.Cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b), s = Math.Cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
            return new V3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s);
        }
        static V3 Linear(V3 c)
        {
            double l = Math.Pow(c.X + 0.3963377774 * c.Y + 0.2158037573 * c.Z, 3), m = Math.Pow(c.X - 0.1055613458 * c.Y - 0.0638541728 * c.Z, 3), s = Math.Pow(c.X - 0.0894841775 * c.Y - 1.2914855480 * c.Z, 3);
            double C(double v) => Math.Clamp(v, 0, 1);
            return new V3(C(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s), C(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s), C(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s));
        }
        static V3 Mix(V3 a, V3 b, double f) => a + (b - a) * f;
        static V3 Tone(int p, double x) { x = Math.Clamp(x, 0, 4); int i = Math.Min((int)x, 3); return Mix(lab[p][i], lab[p][i + 1], x - i); }
        static double Strong(int p, double x) { double k = Math.Clamp(x, 0, 4) * 20; int i = Math.Min((int)k, 79); return richer[p][i] + (richer[p][i + 1] - richer[p][i]) * (k - i); }
        /// Pale shades turn muddy when darkened, so step to the nearest richer one.
        static double Search(int p, double x)
        {
            for (int d = 0; d <= 40; d++)
                foreach (var y in new[] { x - d * 0.1, x + d * 0.1 })
                    if (y >= 0 && y <= 4) { var c = Tone(p, y); if (c.X <= 0.79 && (y < 0.6 || c.Y * c.Y + c.Z * c.Z > 0.0064)) return y; }
            return x;
        }
        /// Linear red, green, blue at brightness step x (0 dark ... 4 light), with lightness kept between lo and hi so text stays readable.
        public static V3 Rgb(double t, double x, double lag = 0, double lo = 0, double hi = 1, bool vivid = false)
        {
            int n = lab.Length; double q = t / Seconds - lag, whole = Math.Floor(q); int a = (int)(((long)whole % n + n) % n), b = (a + 1) % n;
            double f = Math.Clamp((q - whole - 0.35) / 0.65, 0, 1), e = f * f * (3 - 2 * f);
            var c = vivid ? Mix(Tone(a, Strong(a, x)), Tone(b, Strong(b, x)), e) : Mix(Tone(a, x), Tone(b, x), e);
            double l = Math.Clamp(c.X, lo, hi);
            if (l < c.X) { double k = Math.Max(l / c.X, 0.8) * 1.12; c.Y *= k; c.Z *= k; }
            c.X = l; return Linear(c);
        }
        public static Color At(double t, double x, double lo = 0, double hi = 1, double alpha = 1) { var c = Rgb(t, x, 0, lo, hi); return Color.FromScRgb((float)alpha, (float)c.X, (float)c.Y, (float)c.Z); }
    }

    /// A few long rivers of lava and round bubbles in one smooth liquid, lit from above like glass. Same as mac/Sources/Lava.swift.
    sealed class LavaView : FrameworkElement
    {
        static readonly double[][][] wide = {
            new[] { new[] { -0.08, 0.20 }, new[] { 0.30, -0.10 }, new[] { 0.62, 1.10 }, new[] { 1.08, 0.62 } },
            new[] { new[] { 0.10, 1.30 }, new[] { 0.16, 0.10 }, new[] { 0.42, 0.25 }, new[] { 0.46, 1.30 } },
            new[] { new[] { 0.66, -0.30 }, new[] { 0.72, 0.55 }, new[] { 0.95, 0.60 }, new[] { 1.08, 0.02 } } };
        static readonly double[][][] tall = {
            new[] { new[] { -0.10, 0.10 }, new[] { 0.45, 0.02 }, new[] { 0.50, 0.42 }, new[] { 1.10, 0.26 } },
            new[] { new[] { -0.10, 0.36 }, new[] { 0.85, 0.34 }, new[] { 0.80, 0.72 }, new[] { -0.10, 0.66 } },
            new[] { new[] { 1.10, 0.48 }, new[] { 0.62, 0.62 }, new[] { 0.95, 0.88 }, new[] { 0.52, 1.08 } },
            new[] { new[] { 0.12, 1.08 }, new[] { 0.10, 0.84 }, new[] { 0.34, 0.80 }, new[] { 0.40, 1.08 } } };
        static readonly byte[] gamma = Enumerable.Range(0, 1024).Select(i => { double c = i / 1023.0; return (byte)Math.Round(255 * (c <= 0.0031308 ? c * 12.92 : 1.055 * Math.Pow(c, 1 / 2.4) - 0.055)); }).ToArray();
        BitmapSource image;
        public LavaView() { RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.HighQuality); }
        public void Update(double now, double voice, Size size) { image = Paint(size, now, voice); InvalidateVisual(); }
        protected override void OnRender(DrawingContext d) { if (image != null) d.DrawImage(image, new Rect(RenderSize)); }

        static BitmapSource Paint(Size size, double now, double v)
        {
            if (size.Width < 5 || size.Height < 5) return null;
            bool big = size.Height > 200; double step = big ? 3 : 2, W = size.Width, H = size.Height, t = now % 100000;
            int w = (int)Math.Ceiling(W / step), h = (int)Math.Ceiling(H / step);
            double Wave(double speed, double phase) => Math.Sin(t * speed + phase);
            double scale = Math.Clamp(H / 110, 0.5, 1.35);
            const int shades = 48, lags = 32;
            var deep = new V3[shades * lags]; var lava = new V3[shades * lags];
            for (int l = 0; l < lags; l++) for (int s = 0; s < shades; s++)
            {
                double x = s / (shades - 1.0) * 4, lag = 0.42 * l / (lags - 1);
                deep[l * shades + s] = Tide.Rgb(now, x, lag, 0.16, 0.34, true); lava[l * shades + s] = Tide.Rgb(now, x, lag, 0.42, 0.505, true);
            }
            var paths = big ? tall : H < 60 ? wide.Take(1).ToArray() : wide;
            var px = new double[paths.Length][]; var py = new double[paths.Length][]; var pr = new double[paths.Length][];
            for (int n = 0; n < paths.Length; n++)
            {
                double k = n * 1.9; var qx = new double[4]; var qy = new double[4];
                for (int i = 0; i < 4; i++) { double j = k + i * 1.3, m = i == 0 || i == 3 ? 0.5 : 1; qx[i] = paths[n][i][0] * W + 20 * Wave(0.17, j) * m; qy[i] = paths[n][i][1] * H + Math.Min(20, H * 0.15) * Wave(0.21, j * 1.7) * m; }
                px[n] = new double[17]; py[n] = new double[17]; pr[n] = new double[17];
                for (int i = 0; i <= 16; i++)
                {
                    double s = i / 16.0, u = 1 - s, a = u * u * u, b = 3 * u * u * s, c = 3 * u * s * s, d = s * s * s;
                    px[n][i] = qx[0] * a + qx[1] * b + qx[2] * c + qx[3] * d; py[n][i] = qy[0] * a + qy[1] * b + qy[2] * c + qy[3] * d;
                    pr[n][i] = scale * (n == 0 ? 13 : 10.5) * (1 + 0.2 * Math.Sin(s * 8 - t * 0.9 + k) + 0.15 * v);
                }
            }
            int count = big ? 4 : 3; var bx = new double[count]; var by = new double[count]; var br = new double[count];
            for (int i = 0; i < count; i++) { bx[i] = W * (i + 0.55) / count + 22 * Wave(0.10, i * 1.9 + 0.6); by[i] = H * (0.5 + 0.5 * Wave(0.20 + 0.03 * i, i * 2.4)); br[i] = scale * (11.5 + 2 * Wave(0.27, i * 2.7) + 2 * v); }

            // Distance to the liquid's surface (negative inside), worked out at every third pixel and filled in smoothly.
            double melt = 5 * scale, sx = W / w, sy = H / h; const int skip = 3;
            int gw = w + 2, gh = h + 2, cw = (gw - 1) / skip + 2, ch = (gh - 1) / skip + 2;
            var coarse = new double[cw * ch];
            for (int j = 0; j < ch; j++) for (int i = 0; i < cw; i++)
            {
                double x = (i * skip - 0.5) * sx, y = (j * skip - 0.5) * sy, sum = 1e-12;
                for (int n = 0; n < px.Length; n++)
                {
                    double best = 1e9;
                    for (int s = 0; s < 16; s++)
                    {
                        double ax = px[n][s], ay = py[n][s], dx = px[n][s + 1] - ax, dy = py[n][s + 1] - ay;
                        double f = Math.Clamp(((x - ax) * dx + (y - ay) * dy) / Math.Max(dx * dx + dy * dy, 0.01), 0, 1), ex = x - ax - dx * f, ey = y - ay - dy * f;
                        best = Math.Min(best, Math.Sqrt(ex * ex + ey * ey) - (pr[n][s] + (pr[n][s + 1] - pr[n][s]) * f));
                    }
                    sum += Math.Exp(-best / melt);
                }
                for (int b = 0; b < count; b++) { double ex = x - bx[b], ey = y - by[b]; sum += Math.Exp(-(Math.Sqrt(ex * ex + ey * ey) - br[b]) / melt); }
                coarse[j * cw + i] = -melt * Math.Log(sum);
            }
            var fit = Enumerable.Range(0, skip).Select(k => { double f = (double)k / skip, g = f * f, q = g * f; return new[] { (1 - 3 * f + 3 * g - q) / 6, (4 - 6 * g + 3 * q) / 6, (1 + 3 * f + 3 * g - 3 * q) / 6, q / 6 }; }).ToArray();
            var across = new double[gw * ch]; var dist = new double[gw * gh];
            for (int j = 0; j < ch; j++) for (int i = 0; i < gw; i++)
            { int c = i / skip, o = j * cw; var m = fit[i % skip]; across[j * gw + i] = m[0] * coarse[o + Math.Max(c - 1, 0)] + m[1] * coarse[o + c] + m[2] * coarse[o + Math.Min(c + 1, cw - 1)] + m[3] * coarse[o + Math.Min(c + 2, cw - 1)]; }
            for (int j = 0; j < gh; j++)
            {
                int c = j / skip, a = Math.Max(c - 1, 0) * gw, b = c * gw, d = Math.Min(c + 1, ch - 1) * gw, e = Math.Min(c + 2, ch - 1) * gw; var m = fit[j % skip];
                for (int i = 0; i < gw; i++) dist[j * gw + i] = m[0] * across[a + i] + m[1] * across[b + i] + m[2] * across[d + i] + m[3] * across[e + i];
            }
            var o_ = new byte[w * h * 4]; double lx = -0.4472, ly = -0.8944, lip = 3.2 * Math.Max(scale, 0.7); var white = new V3(1, 1, 1);
            for (int j = 0; j < h; j++) for (int i = 0; i < w; i++)
            {
                int at = (j + 1) * gw + i + 1; double d = dist[at];
                double facing = (dist[at + 1] - dist[at - 1]) / (2 * sx) * lx + (dist[at + gw] - dist[at - gw]) / (2 * sy) * ly;
                double u = (i + 0.5) / w, z = (j + 0.5) / h; int row = (int)((0.55 * (1 - u) + 0.45 * (1 - z)) * (lags - 1) + 0.5) * shades;
                int Pick(double s) => row + (int)(Math.Clamp(s / 4, 0, 1) * (shades - 1) + 0.5);
                double glow = Math.Exp(-Math.Max(d, 0) / (9 * scale)), core = Math.Clamp(-d / (11 * scale), 0, 1);
                var water = deep[Pick(0.2 + 0.7 * z + 1.1 * glow)]; var c = lava[Pick(1.7 + 1.5 * core + 0.35 * facing * (1 - core))];
                double edge = Math.Exp(-(d + lip) * (d + lip) / (lip * lip * 0.5));
                c = Mix(c, white, 0.22 * edge * Math.Max(facing, 0)) * (1 - 0.30 * edge * Math.Max(-facing, 0));
                double a = Math.Clamp(0.5 - d / 2.4, 0, 1); c = Mix(water, c, a * a * (3 - 2 * a));
                c = Mix(c, white, 0.03 * Math.Max(1 - 2 * z, 0));
                int o = (j * w + i) * 4; byte G(double q) => gamma[(int)(Math.Clamp(q, 0, 1) * 1023)];
                o_[o] = G(c.Z); o_[o + 1] = G(c.Y); o_[o + 2] = G(c.X); o_[o + 3] = 255;
            }
            var img = BitmapSource.Create(w, h, 96, 96, PixelFormats.Bgr32, null, o_, w * 4); img.Freeze(); return img;
        }
        static V3 Mix(V3 a, V3 b, double f) => a + (b - a) * f;
    }

    enum Mood { Idle, Listening, Working, Speaking, Asking, Sad }

    struct Pose
    {
        public double Hop, Sx, Sy, Lean, ArmL, ArmR, TurnL, TurnR, Eye, LookX, LookY, Laptop, Waves, Mark;
        void Stretch(double s) { Sy = s; Sx = 1 + (1 - s) * 0.7; }
        static double Mod(double x, double m) => (x % m + m) % m;
        static double Now(double t, double every, double length, double at = 0) { double x = Mod(t + at, every); return x < length ? x / length : 0; }
        static double Blink(double t) => 1 - Math.Max(Math.Sin(Now(t, 3.4, 0.17) * Math.PI), Math.Sin(Now(t, 8.3, 0.17, 2.1) * Math.PI));
        void Leap(double q, double height)
        {
            if (q <= 0) return;
            if (q < 0.22) Stretch(1 - 0.16 * Math.Sin(q / 0.22 * Math.PI / 2));
            else if (q < 0.72) { double a = (q - 0.22) / 0.5; Hop = height * 4 * a * (1 - a); Stretch(1 + 0.1 * Math.Cos(a * Math.PI * 2) * (a < 0.25 || a > 0.75 ? 1 : 0.3)); ArmL = ArmR = 0.9 * Math.Sin(a * Math.PI); }
            else { double a = (q - 0.72) / 0.28; Stretch(1 - 0.17 * Math.Exp(-3 * a) * Math.Cos(a * 9)); }
        }
        public static Pose Of(Mood m, double t, double level)
        {
            var p = new Pose { Sx = 1, Sy = 1, Eye = 1 };
            double S(double x) => Math.Sin(x);
            switch (m)
            {
                case Mood.Idle:
                    p.Stretch(1 + 0.022 * S(t * 2.3)); p.ArmL = p.ArmR = 0.12 * S(t * 2.3 - 0.6); p.Eye = Blink(t);
                    double look = Now(t, 6.5, 2.2, 1); p.LookX = look == 0 ? 0 : 0.55 * (look < 0.5 ? -1 : 1) * Math.Min(1, 6 * Math.Min(Math.Abs(look - 0.5), Math.Min(look, 1 - look)));
                    double wave = Now(t, 9, 1.5, 4); if (wave > 0) { double e = S(wave * Math.PI); p.ArmR += 1.5 * Math.Min(e * 1.6, 1); p.TurnR = Math.Min(e * 1.6, 1) * (0.55 + 0.3 * S(wave * 26)); }
                    p.Leap(Now(t, 9, 0.85), 11); break;
                case Mood.Listening:
                    double v = Math.Min(level * 1.4, 1);
                    p.Stretch(1.02 + 0.02 * S(t * 3) + 0.09 * v); p.Lean = 0.045 + 0.02 * S(t * 1.7);
                    p.Eye = 0.2 + 1.05 * Blink(t); p.LookY = 0.15; p.LookX = 0.35 + 0.2 * S(t * 1.7);
                    p.ArmL = -0.25 + 0.15 * S(t * 3); p.TurnL = -0.12; p.ArmR = 1.55 + 0.3 * v; p.TurnR = 0.62 + 0.08 * S(t * 3); p.Waves = 1; break;
                case Mood.Working:
                    p.Stretch(0.985 + 0.018 * Math.Abs(S(t * 9))); p.Laptop = 1;
                    p.ArmL = -0.75 + 0.42 * Math.Max(0, S(t * 19)); p.ArmR = -0.75 + 0.42 * Math.Max(0, -S(t * 19)); p.TurnL = p.TurnR = -0.22;
                    p.LookY = -0.42; p.LookX = 0.5 * (Mod(t * 0.8, 1) * 2 - 1); p.Eye = 0.85 * Blink(t);
                    double up = Now(t, 5.2, 0.9); if (up > 0) { double e = Math.Min(S(up * Math.PI) * 2, 1); p.LookY += 0.75 * e; p.LookX *= 1 - e; p.Eye += 0.2 * e; }
                    break;
                case Mood.Speaking:
                    double s = Math.Abs(S(t * 7.3)) * (0.55 + 0.45 * S(t * 2.9));
                    p.Stretch(1 + 0.055 * s); p.Hop = 2.2 * Math.Max(s, 0); p.Lean = 0.035 * S(t * 2.1);
                    p.ArmL = 0.55 + 0.75 * S(t * 3.1); p.ArmR = 0.55 - 0.75 * S(t * 3.1); p.TurnL = 0.22 * S(t * 3.1); p.TurnR = -p.TurnL; p.Eye = Blink(t); p.LookX = 0.2 * S(t * 1.3); break;
                case Mood.Asking:
                    p.Stretch(1.02 + 0.02 * S(t * 4)); p.Lean = -0.05; p.ArmR = 1.9; p.TurnR = 0.75 + 0.22 * S(t * 7); p.Eye = 0.1 + 1.1 * Blink(t); p.Mark = 1 + 0.12 * S(t * 5); break;
                default:
                    p.Stretch(0.93 + 0.012 * S(t * 1.4)); p.ArmL = p.ArmR = -0.9; p.TurnL = p.TurnR = -0.35; p.Eye = 0.28; p.LookY = -0.35; break;
            }
            return p;
        }
        public Pose Mixed(Pose b, double k)
        {
            if (k >= 1) return b;
            double M(double x, double y) => x + (y - x) * k;
            return new Pose { Hop = M(Hop, b.Hop) + 7 * Math.Sin(k * Math.PI), Sx = M(Sx, b.Sx), Sy = M(Sy, b.Sy), Lean = M(Lean, b.Lean), ArmL = M(ArmL, b.ArmL), ArmR = M(ArmR, b.ArmR), TurnL = M(TurnL, b.TurnL), TurnR = M(TurnR, b.TurnR),
                Eye = M(Eye, b.Eye), LookX = M(LookX, b.LookX), LookY = M(LookY, b.LookY), Laptop = M(Laptop, b.Laptop), Waves = M(Waves, b.Waves), Mark = M(Mark, b.Mark) };
        }
    }

    static class Ink
    {
        public static Color Hex(int v, double a = 1) => Color.FromArgb((byte)(a * 255), (byte)(v >> 16), (byte)(v >> 8), (byte)v);
        public static readonly Color Night = Hex(0x140A2E), Violet = Hex(0x4A1A8A), VioletLight = Hex(0x7A3FC4), Magenta = Hex(0xC2308F), Ember = Hex(0xFF6B4A), Gold = Hex(0xFFD08A), Coral = Hex(0xD97757);
        public static SolidColorBrush Solid(Color c, double a = 1) { var b = new SolidColorBrush(Color.FromArgb((byte)(c.A * Math.Clamp(a, 0, 1)), c.R, c.G, c.B)); b.Freeze(); return b; }
        public static SolidColorBrush White(double a) => Solid(Colors.White, a);
        /// Claude's character as a small symbol on its 12 x 8 grid, eyes cut out.
        public static Geometry Symbol()
        {
            var g = Geometry.Parse("F0 M2,0 L10,0 10,2 12,2 12,4 10,4 10,8 9,8 9,6 8,6 8,8 7,8 7,6 5,6 5,8 4,8 4,6 3,6 3,8 2,8 2,4 0,4 0,2 2,2 Z M3,1 L4,1 4,2 3,2 Z M8,1 L9,1 9,2 8,2 Z"); g.Freeze(); return g;
        }
        public static Geometry Spark()
        {
            var g = new GeometryGroup { FillRule = FillRule.Nonzero };
            var rays = new[] { (-92, 1.0), (-62, .93), (-33, 1), (-4, .92), (24, .98), (52, .9), (83, 1), (113, .92), (142, 1), (174, .95), (205, .98), (237, .92) };
            foreach (var (deg, len) in rays) g.Children.Add(new PathGeometry(new[] { new PathFigure(new Point(0, -.08), new PathSegment[] { new LineSegment(new Point(len - .125, -.125), false), new ArcSegment(new Point(len - .125, .125), new Size(.125, .125), 0, false, SweepDirection.Clockwise, false), new LineSegment(new Point(0, .08), false) }, true) }) { Transform = new RotateTransform(deg) });
            g.Children.Add(new EllipseGeometry(new Point(), .2, .2)); g.Freeze(); return g;
        }
    }

    /// The Claude character. Every mood is a pose computed from the clock, so moods blend. Same as mac/Sources/Clawd.swift.
    sealed class CharacterView : FrameworkElement
    {
        Mood old, mood; double changed = -10, now, level;
        public CharacterView() { Width = 84; Height = 52; IsHitTestVisible = false; }
        public void Update(Mood m, double t, double l) { if (m != mood) { old = mood; mood = m; changed = t; } now = t; level = l; InvalidateVisual(); }
        protected override void OnRender(DrawingContext d)
        {
            double k = Math.Clamp((now - changed) / 0.32, 0, 1), t = now; k = k * k * (3 - 2 * k);
            var p = Pose.Of(old, t, level).Mixed(Pose.Of(mood, t, level), k);
            const double u = 7, ground = 98, cx = 84;
            void R(double x, double y, double w, double h, Brush b, double r = 0) => d.DrawRoundedRectangle(b, null, new Rect(x, y, w, h), r, r);
            d.PushTransform(new ScaleTransform(0.5, 0.5));
            double sw = 72 * p.Sx * (1 - Math.Min(p.Hop / 40, 0.5));
            d.DrawEllipse(new RadialGradientBrush(Color.FromArgb(150, 20, 10, 46), Color.FromArgb(0, 20, 10, 46)), null, new Point(cx, ground + 0.5), sw / 2, 5);
            var sparks = new[] { Ink.Gold, Ink.Ember, Ink.Magenta };
            if (p.Waves > 0.01) for (int i = 0; i < 3; i++)
            {
                double q = 1 - (t * 0.9 + i / 3.0) % 1, x = 50 + q * 28, h = 5 + (6 + 24 * level) * (0.35 + 0.65 * q), a = Math.Sin(q * Math.PI) * p.Waves * (0.5 + 0.5 * Math.Min(level * 1.6, 1));
                foreach (var s in new[] { -1, 1 }) R(cx + s * x - 2, ground - 4.6 * u - h / 2, 4, h, Ink.Solid(sparks[i], a), 1);
            }
            d.PushTransform(new TranslateTransform(cx, ground - p.Hop)); d.PushTransform(new RotateTransform(p.Lean * 180 / Math.PI)); d.PushTransform(new ScaleTransform(u * p.Sx, u * p.Sy));
            var coral = Ink.Solid(Ink.Coral);
            R(-4, -8, 8, 6.02, coral); foreach (var x in new[] { -4.0, -2, 1, 3 }) R(x, -2.5, 1, 2.5, coral);
            foreach (var (side, arm, turn) in new[] { (-1.0, p.ArmL, p.TurnL), (1.0, p.ArmR, p.TurnR) })
            {
                d.PushTransform(new TranslateTransform(0, -5 - arm)); d.PushTransform(new RotateTransform(-side * turn * 180 / Math.PI, side * 4, 0));
                R(side < 0 ? -6 : 3.4, -1, 2.6, 2, coral); d.Pop(); d.Pop();
            }
            foreach (var x in new[] { -2.5, 2.5 }) { double h = Math.Max(p.Eye, 0.14), w = p.Eye < 0.3 ? 1.25 : 1; R(x - w / 2 + p.LookX, -6.5 - h / 2 - p.LookY, w, h, Ink.Solid(Ink.Night)); }
            d.Pop(); d.Pop(); d.Pop();
            if (p.Laptop > 0.01)
            {
                double f = p.Laptop; var c = new[] { Ink.Gold, Ink.Ember, Ink.Magenta, Ink.Gold, Ink.Ember };
                for (int i = 0; i < 5; i++)
                {
                    double q = (t * 0.55 + i * 0.2) % 1, side = i % 2 == 0 ? 1 : -1, x = cx + side * (46 + 12 * q + 4 * Math.Sin(q * 7 + i)), y = ground - 20 - 58 * q, s = 4.5 * (1 - q * 0.5);
                    R(x - s / 2, y - s / 2, s, s, Ink.Solid(c[i], Math.Sin(q * Math.PI) * f));
                }
                d.PushOpacity(f); d.PushTransform(new TranslateTransform(cx, ground + (1 - f) * 10));
                d.DrawRoundedRectangle(new LinearGradientBrush(Ink.VioletLight, Ink.Violet, 90), new Pen(Ink.White(0.28), 0.8), new Rect(-3.4 * u, -4 * u, 6.8 * u, 3.6 * u), 2.5, 2.5);
                R(-4.3 * u, -0.65 * u, 8.6 * u, 0.75 * u, Ink.Solid(Ink.Hex(0xDBCCF2)), 2); R(-0.5 * u, -2.7 * u, u, u, Ink.Solid(Ink.Gold, 0.65 + 0.35 * Math.Sin(t * 4)));
                d.Pop(); d.Pop();
            }
            if (p.Mark > 0.01)
            {
                d.PushTransform(new TranslateTransform(cx + 9.3 * u, ground - 5.6 * u - p.Hop)); d.PushTransform(new ScaleTransform(u * p.Mark, u * p.Mark));
                R(-0.5, -2, 1, 2.4, Ink.Solid(Ink.Gold)); R(-0.5, 0.9, 1, 1, Ink.Solid(Ink.Gold)); d.Pop(); d.Pop();
            }
            d.Pop();
        }
    }

    /// Outline of several bubbles on one line, joined with surface tension where they come close.
    static class Droplets
    {
        public struct Blob { public double X, Half, R; public Blob(double x, double half, double r) { X = x; Half = half; R = r; } }
        public static Geometry Path(Blob[] all, double midY, double pull)
        {
            var blobs = all.Where(b => b.R > 0.3).ToArray(); var g = new StreamGeometry(); if (blobs.Length == 0) return g;
            double Field(double x, double y) { double d = 1e6; foreach (var b in blobs) { double ex = Math.Max(Math.Abs(x - b.X) - b.Half, 0), e = Math.Sqrt(ex * ex + y * y) - b.R, h = Math.Max(pull - Math.Abs(d - e), 0) / pull; d = Math.Min(d, e) - h * h * pull / 4; } return d; }
            double Root(double i, double o, Func<double, double> f) { for (int n = 0; n < 14; n++) { double m = (i + o) / 2; if (f(m) < 0) i = m; else o = m; } return i; }
            double lo = blobs.Min(b => b.X - b.Half - b.R) - pull, hi = blobs.Max(b => b.X + b.Half + b.R) + pull, top = pull + blobs.Max(b => b.R) * 1.5; double? start = null;
            using (var c = g.Open())
                for (double x = lo; x <= hi; x++)
                {
                    bool inside = Field(x, 0) < 0;
                    if (inside && start == null) { start = Root(x, x - 1, q => Field(q, 0)); continue; }
                    if (inside || start == null) continue;
                    double a = start.Value, b = Root(x - 1, x, q => Field(q, 0)); start = null; const int n = 28;
                    var pts = Enumerable.Range(1, n - 1).Select(i => { double z = a + (b - a) * (1 - Math.Cos((double)i / n * Math.PI)) / 2; return new Point(z, Root(0, top, y => Field(z, y))); }).ToList();
                    c.BeginFigure(new Point(a, midY), true, true);
                    foreach (var q in pts) c.LineTo(new Point(q.X, midY - q.Y), false, true);
                    c.LineTo(new Point(b, midY), false, true);
                    foreach (var q in Enumerable.Reverse(pts)) c.LineTo(new Point(q.X, midY + q.Y), false, true);
                }
            g.Freeze(); return g;
        }
    }

    /// Three small bubbles beside the title: they follow the voice, or flow together while working.
    sealed class StatusView : FrameworkElement
    {
        Mood mood; double t, l;
        public StatusView() { Width = 32; Height = 18; }
        public void Update(Mood m, double now, double level) { mood = m; t = now; l = Math.Min(level * 1.5, 1); InvalidateVisual(); }
        protected override void OnRender(DrawingContext d)
        {
            var b = Enumerable.Range(-1, 3).Select(i => mood == Mood.Working ? new Droplets.Blob(16 + 9.5 * Math.Sin(t * 2.6 + i * 1.15), 0, 3.6 + 1.1 * Math.Cos(t * 2.6 + i * 1.15))
                : mood == Mood.Listening ? new Droplets.Blob(16 + i * (8.5 - 1.5 * l), 0, 2.7 + 4.2 * l * (0.6 + 0.4 * Math.Sin(t * 11 + i * 2)) + 0.4 * Math.Sin(t * 3 + i))
                : new Droplets.Blob(16 + i * (6.8 + 1.7 * Math.Sin(t * 1.6)), 0, 3.2 + 0.5 * Math.Sin(t * 2.2 + i * 1.4))).ToArray();
            d.DrawGeometry(new LinearGradientBrush(new GradientStopCollection { new GradientStop(Tide.At(t, 2, 0.72), 0), new GradientStop(Tide.At(t, 3, 0.72), 0.5), new GradientStop(Tide.At(t, 4, 0.72), 1) }, 0), null, Droplets.Path(b, 9, 6));
        }
    }

    /// Assistant or Claude Code: the left bubble drains through a droplet into the right one.
    sealed class ModeSlider : FrameworkElement
    {
        public bool Coding; public Action<bool> Chosen = _ => { };
        double p = double.NaN, speed, t; static readonly Geometry spark = Ink.Spark(), symbol = Ink.Symbol();
        const double W = 92, H = 30, Split = 43, Inset = 3;
        public ModeSlider() { Width = W; Height = H; Cursor = System.Windows.Input.Cursors.Hand; MouseLeftButtonUp += (_, e) => { bool want = e.GetPosition(this).X > Split + Inset; if (want != Coding) Chosen(want); }; }
        public void Update(double now, double dt)
        {
            t = now; double to = Coding ? 1 : 0; if (double.IsNaN(p)) p = to;
            speed += ((to - p) * 55 - speed * 10.4) * dt; p += speed * dt; InvalidateVisual();
        }
        protected override void OnRender(DrawingContext d)
        {
            d.DrawRoundedRectangle(Ink.Solid(Ink.Night, 0.42), new Pen(new LinearGradientBrush(Ink.Hex(0, 0.35), Ink.Hex(0xFFFFFF, 0.22), 90), 1), new Rect(0.5, 0.5, W - 1, H - 1), H / 2, H / 2);
            double w = W - 2 * Inset, R = (H - 2 * Inset) / 2, q = Math.Clamp(p, 0, 1), over = Math.Max(p - 1, 0) - Math.Max(-p, 0);
            double S(double a, double b) { double x = Math.Clamp((q - a) / (b - a), 0, 1); return x * x * (3 - 2 * x); }
            double lc = Split / 2, lh = Split / 2 - R, rc = (Split + w) / 2, rh = (w - Split) / 2 - R, sin = Math.Sin(q * Math.PI);
            var thumb = Droplets.Path(new[] { new Droplets.Blob(lc + lh * 0.55 * S(0, 0.6), lh * (1 - S(0, 0.55)), R * Math.Sqrt(1 - S(0.12, 0.8))), new Droplets.Blob(lc + (rc - lc) * S(0.08, 0.92), Math.Min(9, lh) * sin, R * 0.7 * sin),
                new Droplets.Blob(rc - rh * 0.55 * (1 - S(0.4, 1)), rh * S(0.45, 1), R * Math.Sqrt(S(0.2, 0.88))) }, R, Math.Min(20, Split * 0.32)).Clone();
            if (over != 0) { double c = 1 - Math.Min(Math.Abs(over), 0.25) * 0.5; thumb.Transform = new ScaleTransform(c, c, over > 0 ? rc : lc, R); }
            d.PushTransform(new TranslateTransform(Inset, Inset));
            void Symbols(Brush a, Brush b)
            {
                d.PushTransform(new TranslateTransform(lc, R)); d.PushTransform(new ScaleTransform(8, 8)); d.DrawGeometry(a, null, spark); d.Pop(); d.Pop();
                d.PushTransform(new TranslateTransform(rc - 9, R - 6)); d.PushTransform(new ScaleTransform(1.5, 1.5)); d.DrawGeometry(b, null, symbol); d.Pop(); d.Pop();
            }
            Symbols(Ink.White(0.75), Ink.White(0.75));
            d.PushClip(thumb);
            d.DrawRectangle(new LinearGradientBrush(new GradientStopCollection { new GradientStop(Tide.At(t, 1.3, 0.42, 0.56), 0), new GradientStop(Tide.At(t, 2, 0.5, 0.6), 0.44), new GradientStop(Tide.At(t, 3, 0.72), 0.6), new GradientStop(Tide.At(t, 4, 0.8), 1) }, 0), null, new Rect(-3, -3, w + 6, 30));
            d.DrawRectangle(new LinearGradientBrush(Ink.Hex(0xFFFFFF, 0.34), Ink.Hex(0xFFFFFF, 0), 90), null, new Rect(-3, 0, w + 6, 13));
            Symbols(Brushes.White, Ink.Solid(Ink.Night)); d.Pop();
            d.DrawGeometry(null, new Pen(new LinearGradientBrush(Ink.Hex(0xFFFFFF, 0.7), Ink.Hex(0xFFFFFF, 0.08), 90), 0.8), thumb); d.Pop();
        }
    }
}
