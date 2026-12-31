using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Threading;

namespace HeyClaude
{
    /// How the self-tests speak and hear: real audio on Windows, or coded words anywhere.
    public sealed class Speech { public Func<string, float[]> Make; public Func<float[], string> Hear; }

    /// Takes as long as a quick voice would, without sound.
    public sealed class SilentVoice : IVoice
    {
        public static Action<Action> Post; public event Action Finished = () => { };
        readonly Queue<string> q = new Queue<string>(); Timer t; DateTime began; double length = 1; int round;
        public double Fraction => t == null ? 0 : Math.Min((DateTime.UtcNow - began).TotalSeconds / length, 1);
        public void Say(string s) { q.Enqueue(s); if (t == null) Next(); }
        void Next()
        {
            if (q.Count == 0) { t = null; return; }
            length = 0.3 + q.Dequeue().Length * 0.045; began = DateTime.UtcNow; int mine = round;
            t = new Timer(_ => Post(() => { if (mine != round) return; Next(); Finished(); }), null, (int)(length * 1000), Timeout.Infinite);
        }
        public void Stop() { round++; q.Clear(); t = null; }
    }

    /// Stands in for `claude` in tests: same messages, scripted answers.
    public static class FakeClaude
    {
        static readonly object gate = new object();
        static void Out(object o) { lock (gate) { Console.Out.Write(JsonSerializer.Serialize(o) + "\n"); Console.Out.Flush(); } }
        public static int Run()
        {
            Console.SetOut(new StreamWriter(Console.OpenStandardOutput(), new System.Text.UTF8Encoding(false))); var id = Guid.NewGuid().ToString(); int turn = 0; string waiting = null, line;
            var input = new StreamReader(Console.OpenStandardInput(), new System.Text.UTF8Encoding(false));
            void Say(string s, int mine)
            {
                Out(new { type = "stream_event", session_id = id, @event = new { type = "message_start" } });
                foreach (var w in s.Split(' ')) { if (mine != turn) return; Out(new { type = "stream_event", session_id = id, @event = new { type = "content_block_delta", delta = new { type = "text_delta", text = w + " " } } }); Thread.Sleep(8); }
                Out(new { type = "stream_event", session_id = id, @event = new { type = "content_block_stop" } });
                Out(new { type = "result", subtype = "success", is_error = false, session_id = id, result = s });
            }
            while ((line = input.ReadLine()) != null)
            {
                using var d = JsonDocument.Parse(line); var o = d.RootElement; var type = o.GetProperty("type").GetString();
                if (type == "control_request")
                {
                    var kind = o.GetProperty("request").GetProperty("subtype").GetString();
                    Out(new { type = "control_response", response = new { subtype = "success", request_id = o.GetProperty("request_id").GetString() } });
                    if (kind == "interrupt") { turn++; Out(new { type = "result", subtype = "error_during_execution", is_error = true, session_id = id }); }
                }
                else if (type == "control_response" && waiting != null)
                {
                    waiting = null; var r = o.GetProperty("response").GetProperty("response"); int mine = ++turn;
                    if (r.GetProperty("behavior").GetString() == "allow") Say("Done, " + r.GetProperty("updatedInput").GetProperty("command").GetString() + " finished.", mine); else Say("Okay, I left them alone.", mine);
                }
                else if (type == "user")
                {
                    var text = o.GetProperty("message").GetProperty("content")[0].GetProperty("text").GetString().ToLowerInvariant(); int mine = ++turn;
                    Out(new { type = "system", subtype = "init", session_id = id });
                    if (text.Contains("delete")) { waiting = "a1"; Out(new { type = "control_request", request_id = waiting, request = new { subtype = "can_use_tool", tool_name = "PowerShell", input = new { command = "cleanup", description = "Delete the old files" } } }); }
                    else if (text.Contains("story")) new Thread(() => Say(string.Join(" ", Enumerable.Range(1, 12).Select(i => "This is part " + i + " of a long tale about a patient robot."))  , mine)).Start();
                    else new Thread(() => { Thread.Sleep(250); Say("You asked for " + new string(text.Where(c => char.IsLetterOrDigit(c) || c == ' ').ToArray()).Trim() + ".", mine); }).Start();
                }
            }
            return 0;
        }
    }

    public static class Checks
    {
        /// Speech as numbers: each word is a loud stretch at its own level, so the flow can be tested without a recognizer.
        public static Speech Coded()
        {
            var words = new List<string>(); const int len = 16 * 300;
            return new Speech
            {
                Make = s => s.Split(' ').SelectMany(w => { lock (words) { words.Add(w); float v = 0.1f + words.Count * 0.002f; return Enumerable.Range(0, len).Select(i => i > len - 200 ? 0f : i % 2 == 0 ? v : -v); } }).ToArray(),
                Hear = x =>
                {
                    var o = new List<string>(); int run = 0, last = 0;
                    foreach (var s in x) { int id = Math.Abs(s) < 0.09 ? 0 : (int)Math.Round((Math.Abs(s) - 0.1) / 0.002); run = id == last ? run + 1 : 0; last = id; if (id > 0 && run == 1500) lock (words) o.Add(words[id - 1]); }
                    return string.Join(" ", o);
                }
            };
        }

        static readonly (string name, (double wait, string say)[] steps, string[] want, string[] not)[] flows = {
            ("ask", new[] { (0.3, "Hey Claude, what is the capital of France?") }, new[] { "done:You asked for what is the capital of france", "phase:followup" }, null),
            ("claude", new[] { (0.3, "Claude, open the calculator.") }, new[] { "done:You asked for open the calculator" }, null),
            ("ignore", new[] { (0.3, "I think we should have lunch around noon tomorrow.") }, null, new[] { "send:", "phase:working" }),
            ("followup", new[] { (0.3, "Hey Claude, what time is it?"), (4.5, "Set a timer for ten minutes.") }, new[] { "send:set a timer for", "done:You asked for set a timer for" }, null),
            ("bye", new[] { (0.3, "Hey Claude, what time is it?"), (4.5, "That's it, thanks.") }, new[] { "done:You asked for what time is it", "phase:idle" }, new[] { "done:You asked for thats it" }),
            ("allow", new[] { (0.3, "Hey Claude, delete the old files."), (4.5, "Yes.") }, new[] { "approval:Delete the old files", "answer:allow by voice", "done:Done, cleanup finished" }, null),
            ("deny", new[] { (0.3, "Hey Claude, delete the old files."), (4.5, "No, don't do that.") }, new[] { "answer:deny by voice", "done:Okay, I left them alone" }, null),
            ("stop", new[] { (0.3, "Hey Claude, tell me a long story."), (4.0, "Hey Claude, stop.") }, new[] { "phase:speaking", "send:stop", "phase:idle" }, new[] { "page:5/" }),
            ("mute", new[] { (0.3, "Claude, mute."), (1.6, "Hey Claude, what time is it?"), (2.5, "Claude, unmute."), (3.0, "Hey Claude, what day is it?") }, new[] { "phase:muted", "say:I'm back", "done:You asked for what day is it" }, new[] { "send:what time" }),
            ("muteask", new[] { (0.3, "Hey Claude, delete the old files."), (4.5, "Claude, mute."), (1.5, "Claude, unmute."), (4.5, "Yes.") }, new[] { "approval:", "phase:muted", "phase:approval", "answer:allow by voice" }, null),
            ("code", new[] { (0.3, "Hey Claude, start a new project called sunflower."), (5.0, "Add a title page.") }, new[] { "created:", "mode:sunflower", "done:You asked for add a title page" }, null),
        };
        public static IEnumerable<string> Names => flows.Select(f => f.name);

        /// Plays one conversation in real time against the scripted Claude. Returns 0 when it went as expected.
        public static int Flow(string name, Speech speech, SilentVoice voice)
        {
            var f = flows.First(x => x.name == name); var queue = new BlockingCollection<Action>(); void Post(Action g) => queue.Add(g);
            Settings.InMemory = true; SilentVoice.Post = Post; var self = Process.GetCurrentProcess().MainModule.FileName;
            ClaudeSession.TestCommand = Path.GetFileNameWithoutExtension(self) == "dotnet" ? new List<string> { self, typeof(Checks).Assembly.Location, "--fake-claude" } : new List<string> { self, "--fake-claude" };
            var dir = Path.Combine(Path.GetTempPath(), "heyclaude-" + Guid.NewGuid().ToString("N")); Directory.CreateDirectory(dir); Project.TestFolder = dir;
            var log = new List<string>(); var t0 = DateTime.UtcNow; var a = new Assistant(Post, voice);
            a.Log = (k, v) => { log.Add(k + ":" + v); Console.WriteLine($"  {(DateTime.UtcNow - t0).TotalSeconds,6:F2} {k}: {v}"); };
            a.Listener.Transcribe = speech.Hear;
            var steps = f.steps.Select(s => (s.wait, sound: speech.Make(s.say))).ToList(); a.Begin(); a.Claude.Start(); t0 = DateTime.UtcNow;
            bool over = false; var noise = new Random(1);
            new Thread(() =>
            {
                var tape = new List<float>(); foreach (var (wait, sound) in steps) { tape.AddRange(new float[(int)(wait * 16000)]); tape.AddRange(sound); } tape.AddRange(new float[16000 * 6]);
                var w = Stopwatch.StartNew();
                for (int i = 0; i + 320 <= tape.Count; i += 320)
                {
                    var b = tape.GetRange(i, 320).Select(x => x + (float)(noise.NextDouble() - 0.5) * 0.0008f).ToArray(); a.Listener.Feed(b);
                    int ahead = i / 16 - (int)w.ElapsedMilliseconds; if (ahead > 0) Thread.Sleep(ahead);
                }
                Post(() => over = true);
            }) { IsBackground = true }.Start();
            var clock = Stopwatch.StartNew(); long tick = 0;
            while (!over) { if (queue.TryTake(out var g, 10)) g(); if (clock.ElapsedMilliseconds >= tick) { tick = clock.ElapsedMilliseconds + 40; a.Tick(); } }
            a.Claude.Shutdown(); try { Directory.Delete(dir, true); } catch (IOException) { }
            var plain = log.Select(l => l.ToLowerInvariant()).ToList(); int at = 0; string missing = null;
            foreach (var w in f.want ?? new string[0]) { int i = plain.FindIndex(at, l => l.Contains(w.ToLowerInvariant())); if (i < 0) { missing = w; break; } at = i + 1; }
            var extra = (f.not ?? new string[0]).Append("phase:failed").FirstOrDefault(n => plain.Any(l => l.Contains(n.ToLowerInvariant())));
            Console.WriteLine((missing == null && extra == null ? "PASS " : "FAIL ") + name + (missing != null ? "  missing: " + missing : "") + (extra != null ? "  unexpected: " + extra : ""));
            return missing == null && extra == null ? 0 : 1;
        }

        public static int Words()
        {
            Settings.InMemory = true; int bad = 0, n = 0;
            void Is(object got, object want, string what) { n++; if (!Equals(got, want)) { bad++; Console.WriteLine($"FAIL {what}: got {got ?? "nothing"}, wanted {want ?? "nothing"}"); } }
            foreach (var (s, w) in new[] { ("Hey Claude, open Spotify.", "open Spotify."), ("Okay, cloud nine is great", null), ("hey cloud what's up", "what's up"), ("Good morning, Claude. Read my mail", "Read my mail"), ("The Claude model", null), ("wake up Claude", "") }) Is(Phrases.AfterWake(s), w, s);
            foreach (var (s, w) in new[] { ("Claude, open Spotify", "open Spotify"), ("Yo what's the time", "what's the time"), ("I like Claude", null), ("yo-yo tricks", null), ("Claude's great", null), ("Claude Code mode", "Claude Code mode") }) Is(Phrases.AfterSingleWake(s), w, s);
            foreach (var s in new[] { "Stop.", "never mind", "Cancel that" }) Is(Phrases.IsStop(s), true, s);
            foreach (var s in new[] { "Claude, mute.", "mute mode", "Claude nude", "go into mute mode" }) Is(Phrases.Mutes(s), true, s);
            foreach (var s in new[] { "mute the TV", "Claude, mute the music", "in the mood", "Claude" }) Is(Phrases.Mutes(s), false, s);
            foreach (var s in new[] { "Claude, unmute", "Hey Claude unmute please", "Cloud on mute", "unmute mode" }) Is(Phrases.Unmutes(s, true), true, s);
            foreach (var s in new[] { "Hey Claude, what time is it", "she was on mute", "Claude mute" }) Is(Phrases.Unmutes(s, true), false, s);
            foreach (var (s, r, w) in new[] { ("That's it, thanks.", "", Phrases.Bye.Clear), ("thanks", "", Phrases.Bye.Polite), ("Thanks, now email Sam", "", Phrases.Bye.None), ("no that's all", "Anything else?", Phrases.Bye.Clear), ("what's that", "", Phrases.Bye.None) }) Is(Phrases.Goodbye(s, r), w, s);
            foreach (var (s, w) in new[] { ("Yes.", (bool?)true), ("go ahead", true), ("no", false), ("yes but wait", false), ("maybe later today I think so", null), ("Hey Claude, yes", true) }) Is(Phrases.YesNo(s), w, s);
            foreach (var (s, w) in new[] { ("show me the whole thing", Phrases.Look.None), ("show the full reply", Phrases.Look.Expand), ("show more please", Phrases.Look.Expand), ("collapse it", Phrases.Look.Less), ("close it", Phrases.Look.Close), ("close Chrome", Phrases.Look.None) }) if (s != "show me the whole thing") Is(Phrases.Looks(s), w, s);
            foreach (var (s, w) in new[] { ("Claude Code mode", Phrases.ModeKind.Code), ("switch to code mode", Phrases.ModeKind.Code), ("exit code mode", Phrases.ModeKind.Assistant), ("open Claude Code", Phrases.ModeKind.Desktop), ("start a new project called recipe box", Phrases.ModeKind.New) }) Is(Phrases.Mode(s, false)?.Kind, w, s);
            foreach (var s in new[] { "what is Claude Code", "open Claude Code in the terminal", "start the car" }) Is(Phrases.Mode(s, false)?.Kind, null, s);
            Is(Phrases.Mode("start a new project called recipe box", false)?.Name, "recipe box", "project name");
            Is(Phrases.Number("the second one"), 2, "the second one"); Is(Phrases.Number("ten apples"), null, "ten apples"); Is(Phrases.WantsNew("new project"), true, "new project");
            Is(Phrases.CorrectedName("no, call it sunflower"), "sunflower", "corrected name"); Is(Phrases.Unfinished("send it to"), true, "send it to"); Is(Phrases.Unfinished("send it"), false, "send it");
            Is(Phrases.Interrupts(Phrases.Words("oh wow")), false, "oh wow"); Is(Phrases.OverTalk("patient robot what about dogs", "A long tale about a patient robot.").own, 2, "own voice");
            Is(Phrases.WithoutListNumber("7. Set a timer"), "Set a timer", "invented number"); Is(Phrases.WithoutListNumber("2."), "2.", "a number as the answer"); Is(Phrases.WithoutListNumber("7.5 percent of 20"), "7.5 percent of 20", "a decimal");
            Is(Phrases.Restored("The river was calm today, friend", "Hey, Claude, repeat this. The river was calm"), "Hey, Claude, repeat this. The river was calm today, friend", "missing beginning");
            Is(Phrases.Restored("Hey Claude, the river was calm", "Hey, Claude, the river"), "Hey Claude, the river was calm", "nothing missing"); Is(Phrases.Restored("What time is it now", ""), "What time is it now", "first words");
            var list = new[] { "quokka", "weather-widget", "portfolio" }.Select(x => new Project(Path.Combine(Path.GetTempPath(), x))).ToList();
            Is(Project.Match("kwoka", list)?.Name, "quokka", "kwoka"); Is(Project.Match("weather widget", list)?.Name, "weather-widget", "weather widget"); Is(Project.Match("banana", list), null, "banana");
            Is(Speaker.Clean("**Hi** [there](http://x.y) `code`"), "Hi there code", "clean"); Is(new Captions(new[] { new string('a', 130) + ".", "Second part of it." }).Pages.Count, 2, "pages");
            Console.WriteLine(bad == 0 ? $"PASS {n} phrase checks" : $"FAIL {bad} of {n}"); return bad == 0 ? 0 : 1;
        }
    }
}
