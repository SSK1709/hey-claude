using System;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Interop;
using System.Windows.Threading;
using WF = System.Windows.Forms;

namespace HeyClaude
{
    public static class Program
    {
        [STAThread]
        public static int Main(string[] args)
        {
            // For a small see-through window this takes less than half the work of going through the graphics card's path.
            System.Windows.Media.RenderOptions.ProcessRenderMode = RenderMode.SoftwareOnly;
            if (args.Contains("--fake-claude")) return FakeClaude.Run();
            if (args.Contains("--check")) return Checks.Words();
            int flow = Array.IndexOf(args, "--flow"); if (flow >= 0) return Checks.Flow(args[flow + 1], Checks.Coded(), new SilentVoice());
            int voice = Array.IndexOf(args, "--voice-check"); if (voice >= 0) return VoiceCheck.Run(args[voice + 1]);
            int shoot = Array.IndexOf(args, "--shoot"); if (shoot >= 0) return Gallery.Run(args[shoot + 1]);
            if (args.Contains("--load")) return Gallery.Load();
            using var once = new Mutex(true, "HeyClaude.single", out bool first);
            if (!first) return 0;
            return new Tray().Run();
        }
    }

    sealed class Tray
    {
        readonly System.Windows.Application app = new System.Windows.Application { ShutdownMode = System.Windows.ShutdownMode.OnExplicitShutdown };
        readonly WF.NotifyIcon icon = new WF.NotifyIcon(); readonly Microphone mic = new Microphone();
        readonly Assistant a; readonly Overlay overlay; bool ready, hotkey; DateTime retry = DateTime.MinValue; HwndSource keys;
        [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h, int id, uint mods, uint key);

        public Tray()
        {
            var ui = app.Dispatcher; Action<Action> post = f => ui.BeginInvoke(f);
            Captions.Fits = Overlay.Fits;
            a = new Assistant(post, new WindowsVoice(post)); overlay = new Overlay(a); a.OnPhase = overlay.Update; a.Sound = Chime.Play; a.OpenLink = Open;
            a.Claude.Model = Settings.Get("model", "opus"); a.Claude.Mode = Settings.Get("mode", "auto"); a.Speaker.Muted = Settings.Bool("quiet", false);
            mic.OnSound = a.Listener.Feed; mic.OnStop = _ => post(() => retry = DateTime.UtcNow);
            icon.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath); icon.Text = "Hey Claude"; icon.Visible = true;
            icon.ContextMenuStrip = new WF.ContextMenuStrip(); icon.ContextMenuStrip.Opening += (_, e) => { Fill(icon.ContextMenuStrip.Items); e.Cancel = false; };
            icon.MouseClick += (_, e) => { if (e.Button == WF.MouseButtons.Left && ready) a.Toggle(); };
        }
        static void Open(string link) { try { Process.Start(new ProcessStartInfo(link) { UseShellExecute = true }); } catch (System.ComponentModel.Win32Exception) { } }

        public int Run()
        {
            keys = new HwndSource(new HwndSourceParameters("Hey Claude keys") { ParentWindow = new IntPtr(-3), WindowStyle = 0 });
            keys.AddHook((IntPtr h, int m, IntPtr w, IntPtr l, ref bool done) => { if (m == 0x0312 && ready) { a.Toggle(); done = true; } return IntPtr.Zero; });
            hotkey = RegisterHotKey(keys.Handle, 1, 0x4003, 0x20);          // Ctrl+Alt+Space
            var tick = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(40) }; tick.Tick += (_, __) => { if (ready) { a.Tick(); Watch(); } }; tick.Start();
            app.Startup += async (_, __) => await Prepare();
            app.Exit += (_, __) => { icon.Visible = false; mic.Dispose(); a.Claude.Shutdown(); };
            return app.Run();
        }
        async Task Prepare()
        {
            try
            {
                var shown = DateTime.MinValue; var ui = app.Dispatcher;
                await Task.Run(() => Model.Fetch(p => { if ((DateTime.UtcNow - shown).TotalSeconds < 0.3) return; shown = DateTime.UtcNow; ui.BeginInvoke(new Action(() => overlay.Preparing($"Downloading speech recognition, once only: {p:P0} of 290 MB. After this, your voice is transcribed on this PC."))); }));
                a.Listener.Transcribe = await Task.Run(() => { var f = Model.Load(); f(new float[16000]); return f; });
            }
            catch (Exception e) { Fail("Speech recognition isn't ready. " + e.Message + " Choose Try Again in the tray menu."); return; }
            if (!StartMic()) { Fail("I can't use the microphone. Check that one is connected, and that desktop apps may use it in Windows Settings, Privacy, Microphone."); return; }
            bool first = !Settings.Bool("welcomed", false); ready = true; a.Begin(); a.Claude.Start();
            if (first && a.Phase != Phase.Failed) { Settings.Set("welcomed", true); if (ClaudeSession.FindCli() != null) a.Announce("I'm ready. Say Hey Claude, then whatever you need."); }
        }
        void Fail(string s) { ready = false; a.Fail(s); }
        bool StartMic() { try { mic.Start(); return true; } catch (Exception e) when (e is COMException || e is InvalidOperationException || e is UnauthorizedAccessException || e is ArgumentException || e is NotSupportedException) { return false; } }
        /// Microphones come and go (headsets, sleep): start again with whichever is the default now.
        void Watch()
        {
            if (a.Phase == Phase.Paused || a.Listener.Age < 3 || (DateTime.UtcNow - retry).TotalSeconds < 3) return;
            retry = DateTime.UtcNow; StartMic();
        }

        void Fill(WF.ToolStripItemCollection m)
        {
            m.Clear();
            WF.ToolStripMenuItem Add(string t, Action f, bool on = false, WF.ToolStripItemCollection to = null) { var i = new WF.ToolStripMenuItem(t.Replace("&", "&&")) { Checked = on, Enabled = f != null }; if (f != null) i.Click += (_, __) => f(); (to ?? m).Add(i); return i; }
            WF.ToolStripItemCollection Sub(string t) { var i = new WF.ToolStripMenuItem(t.Replace("&", "&&")); m.Add(i); return i.DropDownItems; }
            void Line(WF.ToolStripItemCollection to = null) => (to ?? m).Add(new WF.ToolStripSeparator());
            var names = new[] { "“Hey Claude”", Phrases.Allows("claude") ? "“Claude”" : null, Phrases.Allows("yo") ? "“Yo”" : null }.Where(x => x != null);
            Add(a.Phase == Phase.Failed ? "Not listening" : a.Phase == Phase.Paused ? "Paused, microphone off" : a.Phase == Phase.Muted ? "Muted. Say “Claude, unmute”" : a.Phase == Phase.Starting ? "Starting…" : "Say " + string.Join(", ", names) + (hotkey ? " or press Ctrl+Alt+Space" : ""), null);
            Line();
            if (a.Phase == Phase.Failed) { Add("Try Again", () => _ = Prepare()); Line(); }
            else if (ready)
            {
                bool paused = a.Phase == Phase.Paused;
                Add(paused ? "Resume Listening" : "Pause Listening (Mic Off)", () => { if (paused) StartMic(); else mic.Dispose(); a.SetPaused(!paused); });
                if (!paused) Add("Mute Mode", () => { if (a.Hushed) a.Unmute(); else a.Hush(); }, a.Hushed);
                Add("New Conversation", a.NewConversation); Line();
                var code = Sub(a.Project == null ? "Claude Code Mode" : "Claude Code Mode: " + a.Project.Name);
                Add("Off (Assistant)", () => a.SetProject(null), a.Project == null, code); Line(code);
                foreach (var p in Project.All) Add(p.Name, () => a.SetProject(p), p.Equals(a.Project), code);
                Line(code); Add("New Project", () => a.NewProject(), false, code); Add("Other Folder…", Pick, false, code);
            }
            var wake = Sub("Wake Words"); Add("“Hey Claude”, “Hi Claude”, “Yo Claude”, “Good morning Claude”…", null, false, wake);
            foreach (var (t, w) in new[] { ("“Claude” on its own", "claude"), ("“Yo” on its own", "yo") }) Add(t, () => Settings.Set("wake-" + w, !Phrases.Allows(w)), Phrases.Allows(w), wake);
            var model = Sub("Model"); foreach (var (t, v) in new[] { ("Opus (best)", "opus"), ("Sonnet", "sonnet"), ("Haiku (lightest)", "haiku") }) Add(t, () => { a.Claude.Model = v; Settings.Set("model", v); a.Reconfigure(); }, a.Claude.Model == v, model);
            var mode = Sub("Permissions"); foreach (var (t, v) in new[] { ("Auto: ask about risky actions", "auto"), ("Ask before every change", "manual") }) Add(t, () => { a.Claude.Mode = v; Settings.Set("mode", v); a.Reconfigure(); }, a.Claude.Mode == v, mode);
            var voice = Sub("Voice"); Add("Windows Default", () => Try(null), Settings.Get("voice") == null, voice); Line(voice);
            foreach (var v in WindowsVoice.Voices.Take(30)) Add(v, () => Try(v), Settings.Get("voice") == v, voice);
            Line(voice); Add("Add Voices…", () => Open("ms-settings:speech"), false, voice);
            Add("Speak Replies", () => { a.Speaker.Muted = !a.Speaker.Muted; Settings.Set("quiet", a.Speaker.Muted); }, !a.Speaker.Muted);
            Add("Keep Listening After Replies", () => a.FollowUps = !a.FollowUps, a.FollowUps);
            Add("Interrupt by Talking (Use Headphones)", () => a.TalkOver = !a.TalkOver, a.TalkOver);
            Add("Open at Login", () => Login(!LoginOn), LoginOn);
            Line(); Add("Quit Hey Claude", () => app.Shutdown());
        }
        void Try(string v) { Settings.Set("voice", v); if (a.Phase == Phase.Idle) a.Announce("Hi, this is how I sound."); }
        void Pick()
        {
            using var d = new WF.FolderBrowserDialog { Description = "Choose a folder you trust. Claude Code will be able to run and edit what's in it.", UseDescriptionForTitle = true };
            if (d.ShowDialog() != WF.DialogResult.OK) return;
            var p = new Project(d.SelectedPath); Project.Remember(p); a.SetProject(p);
        }
        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        static bool LoginOn { get { using var k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(RunKey); return k?.GetValue("HeyClaude") != null; } }
        static void Login(bool on) { using var k = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(RunKey); if (on) k.SetValue("HeyClaude", "\"" + Environment.ProcessPath + "\""); else k.DeleteValue("HeyClaude", false); }
    }

    /// Pictures of every state, for checking the design.
    static class Gallery
    {
        public static int Run(string folder)
        {
            Settings.InMemory = true; Directory.CreateDirectory(folder); Captions.Fits = Overlay.Fits;
            var a = new Assistant(f => f(), new SilentVoice()); var o = new Overlay(a); string At(string n) => Path.Combine(folder, n + ".png");
            Project P(string n) => new Project(Path.Combine(Path.GetTempPath(), n));
            void One(string n, Phase p, double at, bool mini = false) => o.Shoot(At(n), p, mini, at);
            a.Preview(Phase.Capturing, "What's on my calendar tomorrow, and do I need an umbrella?"); One("1-listening", Phase.Capturing, 1000);
            a.Preview(Phase.Working, "Find the biggest files in my Downloads folder", activity: "Run a command"); One("2-working", Phase.Working, 1006);
            a.Preview(Phase.Speaking, "", "Three files take up most of it. The largest is a screen recording from March, at four gigabytes. The other two are installers you already used, so they are safe to remove. Do you want me to move all three to the Recycle Bin?"); One("3-speaking", Phase.Speaking, 1022);
            a.Expanded = true; One("4-expanded", Phase.Speaking, 1033);
            a.Preview(Phase.Approval, "Yes, clean them up", approval: new Approval { Id = "x", Tool = "Bash", Summary = "Move three files to the Recycle Bin", Detail = "Remove-ItemSafely -Path \"$HOME\\Downloads\\*.exe\"", InputJson = "{}" }); One("5-approval", Phase.Approval, 1044);
            a.Preview(Phase.Followup, "", "Which project? Say its number, or new project.", choices: new[] { "recipe-box", "weather-widget", "portfolio" }.Select(P).ToList()); One("6-projects", Phase.Followup, 1055);
            a.Preview(Phase.Working, project: P("recipe-box"), activity: "Edit app.js"); One("7-pill", Phase.Working, 1066, true);
            a.Preview(Phase.Muted); One("8-muted", Phase.Muted, 1072);
            Console.WriteLine("ok"); return 0;
        }

        /// Shows the real window for a while and reports how much of one processor core it needs.
        public static int Load()
        {
            Settings.InMemory = true; Captions.Fits = Overlay.Fits; var app = new System.Windows.Application(); SilentVoice.Post = f => app.Dispatcher.BeginInvoke(f);
            var a = new Assistant(SilentVoice.Post, new SilentVoice()); var o = new Overlay(a); a.OnPhase = o.Update;
            a.Preview(Phase.Capturing, "What's on my calendar tomorrow, and do I need an umbrella?"); var me = Process.GetCurrentProcess(); TimeSpan from = default; var w = new Stopwatch();
            async void Go() { await Task.Delay(2000); me.Refresh(); from = me.TotalProcessorTime; double own = o.Spent; w.Start(); await Task.Delay(8000); me.Refresh(); Console.WriteLine($"window up: {(me.TotalProcessorTime - from).TotalSeconds / w.Elapsed.TotalSeconds:P0} of a core, {(o.Spent - own) / w.Elapsed.TotalSeconds:P0} of it our own drawing, the rest shown by {(System.Windows.Media.RenderCapability.Tier >> 16 > 0 ? "graphics card" : "processor")}, visible {o.IsVisible}"); app.Shutdown(); }
            app.Startup += (_, __) => Go(); return app.Run();
        }
    }

    /// The same conversations with sound: Windows voices speak, the real recognizer listens.
    static class VoiceCheck
    {
        public static int Run(string which)
        {
            Model.Fetch(_ => { }).Wait(); var hear = Model.Load(); double ms = 0; int n = 0;
            var speech = new Speech
            {
                Make = s =>
                {
                    var r = new NAudio.Wave.WaveFileReader(new MemoryStream(WindowsVoice.Render(s, Settings.Get("voice")).Result)); var p = NAudio.Wave.WaveExtensionMethods.ToSampleProvider(r);
                    var x = new System.Collections.Generic.List<float>(); var b = new float[4096]; int k; while ((k = p.Read(b, 0, b.Length)) > 0) for (int i = 0; i < k; i += p.WaveFormat.Channels) x.Add(b[i] * 0.5f);
                    x.AddRange(new float[r.WaveFormat.SampleRate / 10]); return new Resampler(r.WaveFormat.SampleRate).Feed(x);
                },
                Hear = x => { var w = Stopwatch.StartNew(); var t = hear(x); ms += w.Elapsed.TotalMilliseconds; n++; return t; }
            };
            int bad = Checks.Flow(which, speech, new SilentVoice()); Console.WriteLine($"recognizer: {n} passes, {ms / Math.Max(n, 1):F0} ms each"); return bad;
        }
    }
}
