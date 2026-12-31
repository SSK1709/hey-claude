using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace HeyClaude
{
    /// Floats at the top of the screen without taking the keyboard from other apps. Clicks outside the bubble pass through.
    public sealed class Overlay : Window
    {
        const double Wide = 460, High = 640, Inner = 372, TextWidth = 318;
        static readonly FontFamily font = new FontFamily("Segoe UI Variable Text, Segoe UI"), mono = new FontFamily("Cascadia Mono, Consolas");
        readonly Assistant a;
        readonly Stopwatch clock = Stopwatch.StartNew(); readonly double epoch = DateTime.UtcNow.TimeOfDay.TotalSeconds;
        readonly DispatcherTimer frames;

        readonly Canvas stage = new Canvas(), bubble = new Canvas();
        readonly LavaView lava = new LavaView(); readonly CharacterView character = new CharacterView(); readonly RimView rim = new RimView(); readonly Border shade = new Border();
        readonly StackPanel content = new StackPanel(), choices = new StackPanel(); readonly DockPanel head = new DockPanel { Height = 30, LastChildFill = true };
        readonly StatusView status = new StatusView(); readonly ModeSlider slider = new ModeSlider();
        readonly TextBlock title, heard, passage, full, note, summary, detail;
        readonly Button stop, project, arrow; readonly ScrollViewer scroll; readonly StackPanel approval; readonly Grid reply = new Grid();
        List<Project> listed = new List<Project>();

        sealed class Spring { public double X, V, To; public void Step(double dt, double k = 210, double c = 21) { for (int i = 0; i < 4; i++) { V += ((To - X) * k - V * c) * dt / 4; X += V * dt / 4; } } }
        readonly Spring present = new Spring(), open = new Spring(), width = new Spring { X = 30, To = 30 }, height = new Spring { X = 30, To = 30 }, small = new Spring();
        bool mini, shown; double closeAt = double.MaxValue, miniAt = double.MaxValue, openAt = double.MaxValue, last, lastLava;
        double Now => epoch + clock.Elapsed.TotalSeconds;

        public Overlay(Assistant assistant)
        {
            a = assistant;
            WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = null; Topmost = true; ShowInTaskbar = false; ShowActivated = false; ResizeMode = ResizeMode.NoResize;
            Title = "Hey Claude"; Width = Wide; Height = High; FontFamily = font; UseLayoutRounding = true;
            TextBlock Text(double size, double opacity = 1, bool bold = false) => new TextBlock { FontSize = size, Foreground = Ink.White(opacity), FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal, TextWrapping = TextWrapping.Wrap };
            title = Text(14, 1, true); title.TextWrapping = TextWrapping.NoWrap; title.TextTrimming = TextTrimming.CharacterEllipsis; title.VerticalAlignment = VerticalAlignment.Center; title.Margin = new Thickness(9, 0, 8, 1);
            heard = Text(15); heard.MaxHeight = 82; passage = Text(13.5); full = Text(13.5); note = Text(13); summary = Text(13.5, 1, true); detail = Text(11.5); detail.FontFamily = mono; detail.Margin = new Thickness(9);
            passage.Width = full.Width = TextWidth; passage.LineHeight = full.LineHeight = 19;
            stop = Pill("■", 10, () => a.StopEverything(), 28, 28); stop.ToolTip = "Stop"; Name(stop, "Stop");
            project = Pill("", 11.5, () => a.Choose(), double.NaN, 24); project.ToolTip = "Change project"; project.MaxWidth = 130;
            arrow = Pill("", 8, () => a.Expanded = !a.Expanded, 20, 20); arrow.HorizontalAlignment = HorizontalAlignment.Right; arrow.VerticalAlignment = VerticalAlignment.Bottom; arrow.Margin = new Thickness(0, 0, -3, -1);
            slider.Chosen = a.SetCoding; System.Windows.Automation.AutomationProperties.SetName(slider, "Mode");
            foreach (var (e, dock) in new (FrameworkElement, Dock)[] { (status, Dock.Left), (slider, Dock.Right), (stop, Dock.Right), (project, Dock.Right) }) { DockPanel.SetDock(e, dock); e.VerticalAlignment = VerticalAlignment.Center; head.Children.Add(e); }
            stop.Margin = project.Margin = new Thickness(0, 0, 8, 0); head.Children.Add(title);
            scroll = new ScrollViewer { Content = full, MaxHeight = 330, VerticalScrollBarVisibility = ScrollBarVisibility.Hidden };
            passage.HorizontalAlignment = scroll.HorizontalAlignment = HorizontalAlignment.Left;
            reply.Children.Add(passage); reply.Children.Add(scroll); reply.Children.Add(arrow);
            var yes = Pill("Allow", 12.5, () => a.Resolve(true), double.NaN, 28, true); var no = Pill("Don't allow", 12.5, () => a.Resolve(false), double.NaN, 28); yes.Margin = new Thickness(8, 0, 0, 0);
            var row = new DockPanel { Margin = new Thickness(0, 8, 0, 0) }; DockPanel.SetDock(yes, Dock.Right); DockPanel.SetDock(no, Dock.Right); row.Children.Add(yes); row.Children.Add(no);
            var hint = Text(12, 0.8); hint.Text = "Say yes or no"; hint.VerticalAlignment = VerticalAlignment.Center; row.Children.Add(hint);
            approval = new StackPanel(); approval.Children.Add(summary);
            approval.Children.Add(new Border { Background = Ink.Solid(Ink.Night, 0.5), CornerRadius = new CornerRadius(14), Margin = new Thickness(0, 8, 0, 0), Child = new ScrollViewer { Content = detail, MaxHeight = 120, VerticalScrollBarVisibility = ScrollBarVisibility.Auto } }); approval.Children.Add(row);
            content.Margin = new Thickness(16, 9, 9, 9); content.Width = Inner - 25; content.Children.Add(head);
            foreach (var e in new FrameworkElement[] { note, heard, approval, reply, choices }) { e.Margin = new Thickness(0, 7, 7, 3); content.Children.Add(e); }

            // The shadow sits on a plain shape behind the glass, so moving colors don't redraw it.
            shade.Background = Ink.Solid(Ink.Night); shade.Effect = new DropShadowEffect { Color = Ink.Night, Opacity = 0.55, BlurRadius = 26, ShadowDepth = 7, Direction = 270 }; shade.CacheMode = new BitmapCache();
            bubble.Children.Add(lava); bubble.Children.Add(content); bubble.Background = Ink.Solid(Ink.Night, 0.01);
            bubble.MouseLeftButtonUp += (_, __) => { if (mini) { mini = false; miniAt = double.MaxValue; } };
            stage.Children.Add(shade); stage.Children.Add(bubble); stage.Children.Add(rim); stage.Children.Add(character); Content = stage;
            frames = new DispatcherTimer(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(40) }; frames.Tick += (_, __) => Frame();
        }
        static void Name(DependencyObject b, string s) => System.Windows.Automation.AutomationProperties.SetName(b, s);

        static Button Pill(string text, double size, Action click, double w, double h, bool bright = false)
        {
            var face = new FrameworkElementFactory(typeof(Border), "face");
            face.SetValue(Border.CornerRadiusProperty, new CornerRadius(h / 2)); face.SetValue(Border.BackgroundProperty, bright ? new LinearGradientBrush(Ink.Hex(0xFFE3B8), Ink.Gold, 90) : (Brush)Ink.Solid(Ink.Hex(0x3A2F52), 0.62));
            face.SetValue(Border.BorderThicknessProperty, new Thickness(0.8)); face.SetValue(Border.BorderBrushProperty, new LinearGradientBrush(Ink.Hex(0xFFFFFF, 0.55), Ink.Hex(0xFFFFFF, 0.08), 90));
            var c = new FrameworkElementFactory(typeof(ContentPresenter)); c.SetValue(HorizontalAlignmentProperty, HorizontalAlignment.Center); c.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
            c.SetValue(MarginProperty, new Thickness(double.IsNaN(w) ? (h < 26 ? 10 : 14) : 0, 0, double.IsNaN(w) ? (h < 26 ? 10 : 14) : 0, 1)); face.AppendChild(c);
            var t = new ControlTemplate(typeof(Button)) { VisualTree = face };
            var over = new Trigger { Property = IsMouseOverProperty, Value = true }; over.Setters.Add(new Setter(OpacityProperty, 0.85, "face")); t.Triggers.Add(over);
            var b = new Button { Template = t, Content = text, FontSize = size, FontWeight = FontWeights.SemiBold, Foreground = bright ? Ink.Solid(Ink.Night) : Brushes.White, Height = h, Focusable = false, Cursor = Cursors.Hand };
            if (!double.IsNaN(w)) b.Width = w;
            b.Click += (_, __) => click(); return b;
        }

        /// Three lines at the size used for passages.
        public static bool Fits(string s)
        {
            var f = new FormattedText(s, CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface(font, FontStyles.Normal, FontWeights.Normal, FontStretches.Normal), 13.5, Brushes.White, 1.0) { MaxTextWidth = TextWidth - 14, LineHeight = 19 };
            return f.Height < 19 * 3.5;
        }

        public void Update(Phase p)
        {
            closeAt = miniAt = double.MaxValue; double now = Now;
            switch (p)
            {
                case Phase.Idle: if (shown && !a.Expanded) closeAt = now + 1.5; break;
                case Phase.Paused: closeAt = now; break;
                case Phase.Starting: if (a.Problem != "") Reveal(); break;
                case Phase.Muted: mini = false; Reveal(); closeAt = now + 2.4; break;
                default:
                    mini = false; Reveal();
                    if (p == Phase.Working && a.Project != null && !a.Expanded) miniAt = now + 8;      // coding can take minutes: shrink out of the way
                    break;
            }
        }
        /// Progress of the one-time download, before listening starts.
        public void Preparing(string s) { a.Problem = s; if (!shown) Reveal(); }

        void Reveal()
        {
            if (!shown)
            {
                shown = true; var r = SystemParameters.WorkArea; Left = r.Left + (r.Width - Wide) / 2; Top = r.Top + 6;
                present.X = present.V = open.X = open.V = 0; width.X = height.X = 30; openAt = Now + 0.16; last = Now; lastLava = 0; Topmost = true; Show(); frames.Start();
            }
            else if (open.To == 0) openAt = Now;
            present.To = 1;
        }
        protected override void OnSourceInitialized(EventArgs e)
        {
            base.OnSourceInitialized(e); var h = new WindowInteropHelper(this).Handle;
            SetWindowLongPtr(h, -20, new IntPtr(GetWindowLongPtr(h, -20).ToInt64() | 0x08000000 | 0x80));       // never activate, not in Alt+Tab
        }
        [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] static extern IntPtr GetWindowLongPtr(IntPtr h, int i);
        [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] static extern IntPtr SetWindowLongPtr(IntPtr h, int i, IntPtr v);

        /// Seconds this app itself has spent on drawing.
        public double Spent { get; private set; }
        void Frame() { double from = clock.Elapsed.TotalSeconds; Step(); Spent += clock.Elapsed.TotalSeconds - from; }
        void Step()
        {
            double now = Now, dt = Math.Min(now - last, 0.05); last = now;
            if (now >= openAt) { open.To = 1; openAt = double.MaxValue; }
            if (now >= miniAt) { mini = true; miniAt = double.MaxValue; }
            if (now >= closeAt) { open.To = 0; if (now >= closeAt + 0.22) present.To = 0; if (now >= closeAt + 0.75) { frames.Stop(); Hide(); shown = mini = false; closeAt = double.MaxValue; return; } }
            Fill(); Place(now, dt);
        }

        Mood Mood
        {
            get
            {
                switch (a.Phase)
                {
                    case Phase.Capturing: return Mood.Listening;
                    case Phase.Followup: return a.Heard == "" ? Mood.Idle : Mood.Listening;
                    case Phase.Working: case Phase.Starting: return Mood.Working;
                    case Phase.Speaking: return Mood.Speaking;
                    case Phase.Approval: return Mood.Asking;
                    case Phase.Failed: return Mood.Sad;
                    default: return Mood.Idle;
                }
            }
        }
        string Heading
        {
            get
            {
                switch (a.Phase)
                {
                    case Phase.Starting: return "Getting ready";
                    case Phase.Capturing: return "Listening";
                    case Phase.Followup: return a.Naming ? "Name your project" : a.Choices.Count > 0 ? "Choose a project" : a.Heard == "" ? "Anything else?" : "Listening";
                    case Phase.Working: return a.Activity != "" ? a.Activity : a.Project != null ? "Working in " + a.Project.Name : "Working on it";
                    case Phase.Speaking: return a.Project?.Name ?? "Claude";
                    case Phase.Approval: return "Needs your OK";
                    case Phase.Failed: return "Hey Claude can't listen";
                    case Phase.Muted: return "Muted";
                    default: return "Hey Claude";
                }
            }
        }
        static void Show(UIElement e, bool on) { var v = on ? Visibility.Visible : Visibility.Collapsed; if (e.Visibility != v) e.Visibility = v; }
        static void Put(TextBlock t, string s) { if (t.Text != s) t.Text = s; }

        void Fill()
        {
            var p = a.Phase; bool busy = p == Phase.Working || p == Phase.Speaking, live = p == Phase.Capturing || p == Phase.Followup, plain = p == Phase.Muted || p == Phase.Failed || p == Phase.Starting;
            Put(title, Heading); Show(stop, busy && !mini); slider.Coding = a.Project != null || a.Choices.Count > 0 || a.Naming;
            Show(slider, !plain && p != Phase.Approval && !mini); Show(project, a.Project != null && !busy && !plain && p != Phase.Approval && a.Choices.Count == 0 && !a.Naming && !mini);
            if (a.Project != null && !Equals(project.Content, a.Project.Name)) project.Content = a.Project.Name;
            Show(note, plain && !mini); if (plain) Put(note, p == Phase.Muted ? "Say “Claude, unmute” when you need me." : a.Problem);
            Show(heard, !mini && !plain && a.Heard != "" && (live || p == Phase.Approval || a.Captions.Pages.Count == 0 || a.Expanded));
            Put(heard, a.Heard.Length > 170 ? "…" + a.Heard.Substring(a.Heard.Length - 170) : a.Heard); heard.FontSize = live ? 15 : 12.5; heard.Opacity = live ? 1 : 0.75;
            bool asking = p == Phase.Approval && a.Approvals.Count > 0; Show(approval, asking && !mini);
            if (asking) { Put(summary, a.Approvals[0].Summary); Put(detail, a.Approvals[0].Detail); }
            var pages = a.Captions.Pages; bool words = !mini && !plain && !asking && a.Reply != "" && (a.Expanded || pages.Count > 0); Show(reply, words);
            if (words)
            {
                Show(scroll, a.Expanded); Show(passage, !a.Expanded);
                if (a.Expanded)
                {
                    Put(full, Speaker.Display(a.Reply));
                    if (p == Phase.Speaking && scroll.ScrollableHeight > 0 && !scroll.IsMouseOver) scroll.ScrollToVerticalOffset(scroll.VerticalOffset + (a.Progress * scroll.ExtentHeight - scroll.ViewportHeight / 2 - scroll.VerticalOffset) * 0.1);
                }
                else
                {
                    var now = pages[Math.Min(a.Page, pages.Count - 1)];
                    if (passage.Text != now)
                    {
                        // The old passage is gone before the new one arrives. A passage still being written just grows.
                        bool grows = passage.Text != "" && now.StartsWith(passage.Text, StringComparison.Ordinal); passage.Text = now;
                        if (!grows) passage.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromSeconds(0.4)) { BeginTime = TimeSpan.FromSeconds(0.06), FillBehavior = FillBehavior.Stop });
                    }
                }
                Show(arrow, pages.Count > 1 || a.Expanded); var mark = !a.Expanded ? "▼" : p == Phase.Idle ? "✕" : "▲";
                if (!Equals(arrow.Content, mark)) { arrow.Content = mark; Name(arrow, a.Expanded ? "Put the full reply away" : "Show the full reply"); }
            }
            Show(choices, a.Choices.Count > 0 && !mini);
            if (!ReferenceEquals(listed, a.Choices))
            {
                listed = a.Choices; choices.Children.Clear(); int i = 0;
                foreach (var c in listed) { var q = c; choices.Children.Add(Row((++i).ToString(), c.Name, () => a.SetProject(q))); }
                if (listed.Count > 0) choices.Children.Add(Row("+", "New project", () => a.NewProject()));
            }
        }
        static Button Row(string mark, string name, Action click)
        {
            var b = Pill("", 14, click, Inner - 32, 30); b.Margin = new Thickness(0, 0, 0, 4);
            var row = new DockPanel { Width = Inner - 50 };
            row.Children.Add(new Border { Width = 22, Height = 22, CornerRadius = new CornerRadius(11), Background = Ink.Solid(Ink.Gold), Child = new TextBlock { Text = mark, FontSize = 12, FontWeight = FontWeights.Bold, Foreground = Ink.Solid(Ink.Night), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center } });
            row.Children.Add(new TextBlock { Text = name, Margin = new Thickness(10, 0, 0, 1), VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis }); b.Content = row; return b;
        }

        void Place(double now, double dt)
        {
            double level = Math.Min(a.Listener.Level, 1); var mood = Mood; small.To = mini ? 1 : 0;
            foreach (var s in new[] { present, open, small }) s.Step(dt);
            content.Measure(new Size(Inner, double.PositiveInfinity));
            title.Measure(new Size(double.PositiveInfinity, 40));
            width.To = open.To == 0 ? 30 : mini ? Math.Min(title.DesiredSize.Width + 72, 290) : Inner; height.To = open.To == 0 ? 30 : mini ? 40 : Math.Max(content.DesiredSize.Height, 48);
            width.Step(dt); height.Step(dt);
            double w = Math.Max(width.X, 8), h = Math.Max(height.X, 8), x = (Wide - w) / 2, y = 21 + 26, r = Math.Min(mini ? 20 : 24, h / 2), show = Math.Clamp(present.X, 0, 1);
            character.Update(mood, now, level); double size = Math.Max(present.X, 0.01) * (1 - 0.15 * small.X);
            character.RenderTransform = new ScaleTransform(size, size, 42, 49); character.Opacity = show; Canvas.SetLeft(character, (Wide - 84) / 2); Canvas.SetTop(character, y - 50 - 31 * (1 - present.X));
            foreach (var e in new FrameworkElement[] { shade, bubble, rim }) { e.Width = w; e.Height = h; Canvas.SetLeft(e, x); Canvas.SetTop(e, y); e.Opacity = show; }
            shade.CornerRadius = new CornerRadius(r); shade.Margin = new Thickness(1); shade.Width = Math.Max(w - 2, 1); shade.Height = Math.Max(h - 2, 1); shade.Opacity = show * 0.9;
            bubble.Clip = new RectangleGeometry(new Rect(0, 0, w, h), r, r); lava.Width = w; lava.Height = h;
            if (now - lastLava > (mini ? 0.08 : 0.04)) { lastLava = now; lava.Update(now, mood == Mood.Listening ? Math.Min(level * 1.3, 1) : 0, new Size(w, h)); }
            Canvas.SetLeft(content, mini ? 0 : (w - Inner) / 2); Canvas.SetTop(content, mini ? -4 : 0); content.Opacity = Math.Clamp(open.X * 1.4 - 0.4, 0, 1);
            rim.Update(now, r); if (!mini) slider.Update(now, dt); status.Update(mood, now, level);
        }

        /// Draws a state to an image file, without a screen (design checks).
        public void Shoot(string file, Phase p, bool isMini = false, double at = 1000)
        {
            mini = isMini; present.X = present.To = open.X = open.To = 1; small.X = isMini ? 1 : 0; slider.Coding = a.Project != null || a.Choices.Count > 0;
            for (int i = 0; i < 90; i++) { Fill(); lastLava = 0; if (i < 88) lastLava = double.MaxValue; stage.Measure(new Size(Wide, High)); stage.Arrange(new Rect(0, 0, Wide, High)); stage.UpdateLayout(); Place(at + i * 0.033, 0.033); }
            passage.BeginAnimation(OpacityProperty, null); stage.Measure(new Size(Wide, High)); stage.Arrange(new Rect(0, 0, Wide, High)); stage.UpdateLayout();
            var back = new DrawingVisual(); using (var d = back.RenderOpen()) { d.DrawRectangle(new LinearGradientBrush(Ink.Hex(0x9FB6C9), Ink.Hex(0xE8DCCB), 60), null, new Rect(0, 0, Wide, High)); d.DrawRectangle(new VisualBrush(stage) { Stretch = Stretch.None, AlignmentX = AlignmentX.Left, AlignmentY = AlignmentY.Top, ViewboxUnits = BrushMappingMode.Absolute, Viewbox = new Rect(0, 0, Wide, High) }, null, new Rect(0, 0, Wide, High)); }
            var img = new RenderTargetBitmap((int)Wide * 2, (int)High * 2, 192, 192, PixelFormats.Pbgra32); img.Render(back);
            var png = new PngBitmapEncoder(); png.Frames.Add(BitmapFrame.Create(img)); using var f = File.Create(file); png.Save(f);
        }
    }

    /// Light catching the edge of the bubble: bright on top, warm below.
    sealed class RimView : FrameworkElement
    {
        double t, r; public RimView() { IsHitTestVisible = false; }
        public void Update(double now, double radius) { t = now; r = radius; InvalidateVisual(); }
        protected override void OnRender(DrawingContext d)
        {
            var b = new LinearGradientBrush(new GradientStopCollection { new GradientStop(Ink.Hex(0xFFFFFF, 0.65), 0), new GradientStop(Ink.Hex(0xFFFFFF, 0.10), 0.35), new GradientStop(Tide.At(t, 3, 0.7, 1, 0.4), 0.75), new GradientStop(Tide.At(t, 4, 0.8, 1, 0.85), 1) }, new Point(0, 0), new Point(1, 1));
            double w = ActualWidth, h = ActualHeight; if (w < 4 || h < 4) return;
            d.DrawRoundedRectangle(null, new Pen(b, 1), new Rect(0.5, 0.5, w - 1, h - 1), r - 0.5, r - 0.5);
            foreach (var (inset, a) in new[] { (1.5, 0.20), (2.5, 0.12), (3.5, 0.06) }) d.DrawRoundedRectangle(null, new Pen(new LinearGradientBrush(new GradientStopCollection { new GradientStop(Ink.Hex(0xFFFFFF, a), 0), new GradientStop(Ink.Hex(0xFFFFFF, 0), 0.5) }, 90), 1), new Rect(inset, inset, w - 2 * inset, h - 2 * inset), Math.Max(r - inset, 1), Math.Max(r - inset, 1));
        }
    }
}
