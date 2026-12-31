using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace HeyClaude
{
    public enum Phase { Starting, Idle, Capturing, Followup, Working, Speaking, Approval, Paused, Failed, Muted }

    /// The flow of a conversation. Mirrors mac/Sources/Assistant.swift. Everything here runs on the main thread.
    public sealed class Assistant
    {
        Phase phase = Phase.Starting;
        public Phase Phase
        {
            get => phase;
            private set
            {
                if (value == phase) return;
                phase = value; Since = DateTime.UtcNow;
                Listener.KeepAll = phase == Phase.Capturing || phase == Phase.Followup;
                Listener.Alert = phase != Phase.Idle && phase != Phase.Muted;
                Log("phase", phase.ToString().ToLowerInvariant());
                OnPhase(phase);
            }
        }
        public string Heard = "", Reply = "", Activity = "", Problem = "";
        public Captions Captions { get; private set; } = new Captions();
        public int Page { get; private set; }
        public double Progress { get; private set; }
        bool expanded;
        /// The whole reply is on screen. It then stays there until closed.
        public bool Expanded { get => expanded; set { if (value == expanded) return; expanded = value; Log("view", value ? "all" : "passage"); OnPhase(phase); } }
        public List<Approval> Approvals = new List<Approval>();
        public Project Project { get; private set; }
        public List<Project> Choices = new List<Project>();
        public bool Naming { get; private set; }

        public readonly Listener Listener;
        public readonly ClaudeSession Claude;
        public readonly Speaker Speaker;
        public Action<Phase> OnPhase = _ => { };
        public Action<string, string> Log = (_, __) => { };
        public Action<string> Sound = _ => { };                 // "wake", "ask", "mute"
        public Action<string> OpenLink = _ => { };
        public DateTime Since { get; private set; } = DateTime.UtcNow;

        string idea, early, prefix = "", unread = "";
        Project justMade;
        bool askedAgain, woken, single, unsure, acted, bargedIn, turnDone = true, missed;
        int wakeCount = 2, retracted, ownWords;
        DateTime sentAt = DateTime.MinValue;
        // A request goes to Claude at the first pause. Its answer is held back until the user is clearly done, and dropped if they keep talking.
        List<Action> held = new List<Action>();

        /// Any words over a reply interrupt it. Off by default: without headphones the microphone also hears the reply itself.
        public bool TalkOver { get => Settings.Bool("talkOver", false); set => Settings.Set("talkOver", value); }
        public bool FollowUps { get => Settings.Bool("followUps", true); set => Settings.Set("followUps", value); }
        /// Mute mode: reacts only to "Claude, unmute". Kept when the app is reopened.
        public bool Hushed { get => Settings.Bool("hushed", false); private set => Settings.Set("hushed", value); }
        Phase Resting => Hushed ? Phase.Muted : Phase.Idle;
        static double Ago(DateTime t) => (DateTime.UtcNow - t).TotalSeconds;
        static bool Same(string a, string b) => Phrases.Words(a).SequenceEqual(Phrases.Words(b));

        public Assistant(Action<Action> post, IVoice voice)
        {
            Phrases.WarmUp();
            Listener = new Listener(post); Claude = new ClaudeSession(post); Speaker = new Speaker(voice);
            Listener.OnChange = HeardSomething;
            Listener.OnError = Fail;
            Claude.Gate = f => { if (early == null) f(); else held.Add(f); };
            Speaker.OnSentence = () =>
            {
                Captions = new Captions(Speaker.Sentences); Follow();
                if (Speaker.Muted && Captions.Pages.Count > 1) Expanded = true;       // nothing is read out, so show it all
            };
            Claude.OnStart = () => { turnDone = false; if (phase == Phase.Idle || phase == Phase.Followup) Phase = Phase.Working; };
            Claude.OnText = t =>
            {
                Reply += t; Activity = "";
                if (phase == Phase.Capturing && bargedIn) unread += t;
                if (phase != Phase.Working && phase != Phase.Speaking) return;
                Speaker.Stream(t);
                if (Speaker.Speaking) Phase = Phase.Speaking;
            };
            Claude.OnBlockEnd = () =>
            {
                if (phase != Phase.Working && phase != Phase.Speaking) return;
                Speaker.Flush(); if (Speaker.Speaking) Phase = Phase.Speaking;
                if (Reply != "" && !Reply.EndsWith("\n")) Reply += "\n";
            };
            Claude.OnActivity = s => { Activity = s; acted = true; Log("tool", s); };
            Claude.OnApproval = a => { Log("approval", a.Summary); Approvals.Add(a); acted = true; if (Approvals.Count == 1 && !Hushed) AskApproval(); };
            Claude.OnApprovalCancelled = id =>
            {
                bool first = Approvals.Count > 0 && Approvals[0].Id == id;
                Approvals.RemoveAll(a => a.Id == id);
                if (first && !Hushed) NextApproval();
            };
            Claude.OnDone = err =>
            {
                if (Hushed && !turnDone && acted) missed = true;       // a plain answer that was silenced isn't news
                turnDone = true; Activity = ""; Approvals.Clear();
                Log("done", err ?? Reply.Trim().Replace("\n", " "));
                if (err != null) { Reply = err; if (phase != Phase.Capturing && !Hushed) Speaker.Say(err); }
                if (phase != Phase.Working && phase != Phase.Speaking && phase != Phase.Approval) return;
                if (Speaker.Speaking) Phase = Phase.Speaking; else FinishTurn();
            };
            Speaker.OnIdle = () =>
            {
                if (phase == Phase.Approval) { Listener.Reset(0.25); Since = DateTime.UtcNow; return; }
                if (phase != Phase.Speaking) return;
                if (turnDone) FinishTurn(); else { Phase = Phase.Working; Listener.Reset(0.25); }
            };
        }

        /// Call once speech recognition is ready.
        public void Begin() { Problem = ""; Listener.Reset(); Phase = Resting; }
        public void Fail(string s) { Problem = s; Phase = Phase.Failed; }

        void FinishTurn()
        {
            if (phase == Phase.Speaking) Listener.Reset(0.25);         // only sound that may contain our own voice is thrown away
            woken = false; prefix = ""; ownWords = 0; Heard = phase == Phase.Speaking ? "" : Listener.Text;
            Phase = FollowUps || Naming || Choices.Count > 0 ? Phase.Followup : Phase.Idle;
        }
        void AskApproval()
        {
            if (Approvals.Count == 0) return;
            Speaker.Flush(); Listener.Reset();
            Phase = Phase.Approval;
            Sound("ask");
            Speaker.Say("I need your OK. " + Approvals[0].Summary + ". Yes or no?");
            if (!Speaker.Speaking) Listener.Reset();
        }
        void NextApproval()
        {
            if (Approvals.Count > 0) { AskApproval(); return; }
            Listener.Reset(0.1);
            if (phase == Phase.Approval) Phase = Phase.Working;
        }
        public void Resolve(bool allow, string by = "button")
        {
            if (Approvals.Count == 0) return;
            var a = Approvals[0]; Approvals.RemoveAt(0);
            Log("answer", (allow ? "allow" : "deny") + " by " + by);
            Speaker.Stop(); Claude.Answer(a, allow); NextApproval();
        }

        // hearing

        /// Words that only the app acts on, or that depend on what is on screen, never go out early.
        void SendEarly(string text)
        {
            if (early != null || retracted >= 2 || Naming || Choices.Count > 0 || Approvals.Count > 0 || Claude.Busy || !turnDone
                || (justMade != null && Phrases.CorrectedName(text) != null) || Phrases.IsStop(text) || Phrases.Mutes(text) || Phrases.Mutes(Listener.Text) || Phrases.Unmutes("Claude " + text, true)
                || Phrases.Goodbye(text) != Phrases.Bye.None || Look(text) != Phrases.Look.None || Phrases.Mode(text, Project != null) != null) return;
            Log("early", text);
            early = text; held.Clear(); Claude.Send(text);
        }
        void DropEarly()
        {
            if (early == null) return;
            Log("early-drop", ""); early = null; held.Clear(); retracted++; Claude.Interrupt();
        }
        Phrases.Look Look(string text)
        {
            if (Reply == "" || Naming || Choices.Count > 0) return Phrases.Look.None;
            var l = Phrases.Looks(text);
            return l == Phrases.Look.Expand || expanded ? l : Phrases.Look.None;
        }
        void Show(Phrases.Look l)
        {
            DropEarly();
            var rest = bargedIn ? unread : "";
            Listener.Reset(); Heard = ""; woken = false; prefix = ""; ownWords = 0; unsure = false; bargedIn = false; unread = ""; retracted = 0;
            Expanded = l == Phrases.Look.Expand;
            if (rest.Any(char.IsLetterOrDigit) && l != Phrases.Look.Close)        // carry on reading
            {
                Phase = Phase.Speaking;
                Speaker.Stream(rest); if (turnDone) Speaker.Flush();
                if (!Speaker.Speaking) Phase = Phase.Working;
            }
            else if (!turnDone) Phase = Phase.Working;
            else if (l == Phrases.Look.Close) ToIdle();
            else { Phase = FollowUps ? Phase.Followup : Phase.Idle; Since = DateTime.UtcNow; }
        }
        /// Keeps the passage on screen in step with the voice.
        void Follow()
        {
            double at = Speaker.Position; int p = Captions.PageAt(at);
            if (p >= Captions.Pages.Count) { Page = 0; return; }
            if (p != Page) { Page = p; Log("page", (p + 1) + "/" + Captions.Pages.Count); }
            Progress = at / Math.Max(Speaker.Length, 1);
        }
        /// Short commands that can't be the start of something longer are acted on at once.
        bool Definite(string text)
        {
            if (Phrases.Goodbye(text, Reply) == Phrases.Bye.Clear || Look(text) != Phrases.Look.None) return true;
            if (Naming) return false;
            if (Phrases.IsStop(text)) return true;
            if (Choices.Count > 0) return Phrases.Number(text) != null;
            var m = Phrases.Mode(text, Project != null);
            return m != null && (m.Kind == Phrases.ModeKind.Assistant || m.Kind == Phrases.ModeKind.Desktop || (m.Kind == Phrases.ModeKind.Code && m.Name != null && Project.Match(m.Name) != null));
        }

        /// What follows the wake phrase, or null if there isn't one.
        (string rest, bool single)? Wake(string t)
        {
            var r = Phrases.AfterWake(t);
            if (r != null) return (r, false);
            // While Claude talks, its own "you…" could pass for "yo", so only full phrases count then.
            if (phase == Phase.Speaking || Listener.Trimmed) return null;
            r = Phrases.AfterSingleWake(t);
            // First guesses at short words are often wrong: wait for a few more words or a pause.
            if (r == null || (Phrases.Words(r).Count < 3 && !(Listener.Silence > 0.25 && Listener.Settled))) return null;
            return (r, true);
        }
        void Woke(string t, (string rest, bool single) w)
        {
            single = w.single; unsure = w.single && Listener.Silence < 0.25;
            wakeCount = Math.Max(1, Phrases.Words(t).Count - Phrases.Words(w.rest).Count);
            woken = true; prefix = ""; Heard = w.rest;
        }

        void HeardSomething()
        {
            var t = Listener.Text;
            Log("hear", t);
            if (phase == Phase.Muted) { if (Phrases.Unmutes(t, false)) Unmute(); return; }
            Understand(t);
            if (early != null && !Same(early, Heard)) DropEarly();
        }
        void Understand(string t)
        {
            var w = Wake(t);
            switch (phase)
            {
                case Phase.Idle: case Phase.Followup: case Phase.Working: case Phase.Speaking:
                    bool ownVoice = phase == Phase.Speaking && Phrases.AfterWake(Speaker.Recent) != null;
                    if (!ownVoice && w != null)
                    {
                        bargedIn = phase == Phase.Speaking;
                        unread = bargedIn ? Speaker.TakeRest() : "";
                        Speaker.Stop(); Woke(t, w.Value); Phase = Phase.Capturing; Sound("wake");
                    }
                    else if (phase == Phase.Followup && t != "") { Heard = Phrases.Drop(ownWords, t); Since = DateTime.UtcNow; }
                    else if (phase == Phase.Working && !turnDone && !acted && t != "" && !Phrases.IsStop(t) && Ago(sentAt) < 2.5)
                    {
                        // They were only pausing: take the request back and keep listening.
                        prefix = Heard; bargedIn = true; woken = false;
                        Phase = Phase.Capturing; Heard = prefix + " " + t;
                    }
                    else if (phase == Phase.Speaking || phase == Phase.Working)
                    {
                        var words = Phrases.Words(t); var last = string.Join(" ", words.Skip(Math.Max(0, words.Count - 3)));
                        if (!Phrases.Words(Speaker.Recent).Contains("stop") && (last == "stop" || last.EndsWith(" stop")) && (words.Count <= 3 || phase == Phase.Speaking)) StopEverything();
                        else if (phase == Phase.Speaking && TalkOver) TalkedOver(t);
                    }
                    break;
                case Phase.Capturing:
                    if (!woken && w != null) { Woke(t, w.Value); return; }
                    if (woken) Heard = (single ? Phrases.AfterSingleWake(t) : Phrases.AfterWake(t)) ?? (single && !Phrases.LikeSingleWake(t) ? t : Phrases.Drop(wakeCount, t));
                    else Heard = (prefix + " " + Phrases.Drop(ownWords, t)).Trim();
                    break;
            }
        }
        /// The user is saying something over the reply.
        void TalkedOver(string t)
        {
            var (own, rest) = Phrases.OverTalk(t, Speaker.Recent);
            bool soon = Ago(Since) < 1.3;
            if (!Phrases.Interrupts(rest, soon) && (soon || Phrases.Goodbye(string.Join(" ", rest)) == Phrases.Bye.None)) return;
            Log("interrupted", t);
            ownWords = own >= 2 ? own : 0;               // one matching word is more likely the user's
            unread = Speaker.TakeRest();
            woken = false; prefix = ""; bargedIn = true;
            Phase = Phase.Capturing; Heard = Phrases.Drop(ownWords, t);
        }

        /// Called about 25 times a second.
        public void Tick()
        {
            Listener.Poll();
            if (phase == Phase.Speaking) Follow();
            double silence = Listener.Silence, quiet = Ago(Listener.LastChange), since = Ago(Since);
            // No later than the approval check below, which throws away anything that isn't a yes or no.
            if (silence > 0.4 && Listener.Settled && Listener.Text != "")
            {
                if (phase == Phase.Muted) { if (Phrases.Unmutes(Listener.Text, true)) Unmute(); return; }
                if (phase != Phase.Starting && phase != Phase.Paused && phase != Phase.Failed && !(Speaker.Speaking && Phrases.Words(Speaker.Recent).Contains("mute")))
                {
                    int own = phase == Phase.Speaking ? Phrases.OverTalk(Listener.Text, Speaker.Recent).own : ownWords;
                    if (Phrases.Mutes(Listener.Text) || Phrases.Mutes(Phrases.Drop(own, Listener.Text))) { Hush(); return; }
                }
            }
            // A wake word said on its own is recognized once the pause after it is certain.
            if ((phase == Phase.Idle || phase == Phase.Working || phase == Phase.Followup) && silence > 0.25 && Listener.Settled && Listener.Text != "" && Wake(Listener.Text) != null) HeardSomething();
            if (phase == Phase.Capturing || phase == Phase.Followup)
            {
                int n = Phrases.Words(Heard).Count;
                if (n == 0)
                {
                    if (since > (Naming || Choices.Count > 0 ? 15 : phase == Phase.Capturing ? 8 : 6) && (silence > 0.5 || quiet > 3)) ToIdle();
                    return;
                }
                // Quick commands go out fast; longer dictation earns longer pauses.
                double need = Phrases.Unfinished(Heard) ? 1.8 : n < 14 ? 0.7 : n < 30 ? 1.1 : 1.5;
                var text = Heard.Trim();
                if (silence > 0.3 && Listener.Settled)
                {
                    if (unsure)
                    {
                        if (Phrases.AfterSingleWake(Listener.Text) == null) { Log("mistaken", Listener.Text); ToIdle(); return; }
                        unsure = false;
                    }
                    if (Definite(text)) { Submit(text); return; }
                    if (!Phrases.Unfinished(text) && silence > need - 0.8) SendEarly(text);
                }
                // Normally wait for real silence; in a noisy room rely on the words having stopped.
                if ((silence > need && Listener.Settled) || quiet > need + 1.5) Submit(text);
            }
            else if (phase == Phase.Approval && !Speaker.Speaking)
            {
                if (((silence > 0.4 && Listener.Settled) || quiet > 1.5) && Listener.Text != "")
                {
                    var yes = Phrases.YesNo(Listener.Text);
                    if (yes != null) Resolve(yes.Value, "voice"); else Listener.Reset();
                }
                else if (since > 120) Resolve(false, "timeout");
            }
        }

        void Submit(string text)
        {
            Log("send", text);
            if (Phrases.IsStop(text)) { StopEverything(); return; }
            if (Phrases.Mutes(text)) { Hush(); return; }
            if (Phrases.Unmutes("Claude " + text, true)) { Announce("I'm not muted."); return; }
            var l = Look(text); if (l != Phrases.Look.None) { Show(l); return; }
            if (bargedIn && Phrases.IsHold(text)) { Listener.Reset(); Heard = ""; ownWords = 0; Since = DateTime.UtcNow; return; }
            bool choosing = Choices.Count > 0, bye = Phrases.Goodbye(text, Reply) != Phrases.Bye.None;
            if (Naming)
            {
                if (bye) { ToIdle(); return; }
                if (Phrases.Mode(text, false) == null)
                {
                    var n = Phrases.ProjectName(text);
                    if (n != null) Create(n); else AskName("Sorry, I need a short name. What should I call it?");
                    return;
                }
                Naming = false; idea = null;
            }
            if (choosing)
            {
                var list = Choices;
                if (Phrases.WantsNew(text)) { NewProject(); return; }
                var n = Phrases.Number(text);
                if (n != null && n >= 1 && n <= list.Count) { SetProject(list[n.Value - 1]); return; }
                var p = Project.Match(text, list); if (p != null) { SetProject(p); return; }
                if (Phrases.Words(text).Count <= 3 && !askedAgain && !bye && Phrases.Mode(text, true) == null)
                {
                    askedAgain = true; Announce("Sorry, which number? Or say new project."); Choices = list; return;
                }
                Choices = new List<Project>();
            }
            if (justMade != null && justMade.Equals(Project) && turnDone) { var n = Phrases.CorrectedName(text); if (n != null) { Rename(justMade, n); return; } }
            var m = Phrases.Mode(text, Project != null || choosing);
            if (m != null)
            {
                switch (m.Kind)
                {
                    case Phrases.ModeKind.Assistant: SetProject(null); return;
                    case Phrases.ModeKind.Desktop: OpenLink("claude://code/new"); Announce("Opening Claude Code."); return;
                    case Phrases.ModeKind.New: NewProject(m.Name, m.Idea ? text : null); return;
                    default:
                        var p = m.Name != null ? Project.Match(m.Name) : Project ?? Project.Last;
                        if (p != null) SetProject(p); else Choose();
                        return;
                }
            }
            if (bye)
            {
                // Mid-answer there is nothing left to wait for; work that has already started carries on.
                if (turnDone || acted) ToIdle(); else StopEverything();
                Expanded = false; return;
            }
            Request(text);
        }

        public void Request(string text, string note = "")
        {
            bool sent = early != null && note == "" && Same(early, text);
            if (!sent) DropEarly();
            Heard = text; Reply = ""; Activity = ""; Problem = ""; unread = ""; Expanded = false; Progress = 0;
            Speaker.Stop(); Speaker.Begin(); Listener.Reset();
            woken = false; prefix = ""; ownWords = 0; acted = false; turnDone = false; sentAt = DateTime.UtcNow; Speaker.Quick = true;
            if (Approvals.Count > 0) { Claude.Answer(Approvals[0], false); Approvals.Clear(); }      // a new request replaces the pending question
            Phase = Phase.Working;
            if (bargedIn && !sent) Claude.Interrupt();           // drop the rest of the old answer
            bargedIn = false; retracted = 0;
            if (sent) { var waiting = held; early = null; held = new List<Action>(); waiting.ForEach(f => f()); }     // the answer may already be on its way
            else Claude.Send(text + note);
        }

        // projects

        /// Start a new project, asking for a name if none was given.
        public void NewProject(string name = null, string what = null)
        {
            if (RefuseIfBusy()) return;
            idea = what;
            var n = name == null ? null : Phrases.ProjectName(name);
            if (n != null) Create(n); else AskName("What should I call the new project?");
        }
        void AskName(string s)
        {
            var keep = idea; Announce(s); Naming = !Hushed; idea = keep;
            if (phase == Phase.Idle) Phase = Phase.Followup;
        }
        void Create(string name)
        {
            var folder = Project.FolderName(name); var path = Path.Combine(Project.Parent, folder);
            if (Directory.Exists(path) || File.Exists(path) || Project.All.Any(p => p.Name.ToLowerInvariant() == folder))
            { Log("exists", path); AskName("You already have something called " + name + ". What else should I call it?"); return; }
            try { Directory.CreateDirectory(path); }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { Naming = false; idea = null; Announce("I couldn't create that folder. " + e.Message); return; }
            Log("created", path);
            var made = new Project(path); Project.Remember(made);
            var what = idea; justMade = made;
            SetProject(made, "Created " + name + ". What should we build?");
            if (what != null) { Speaker.Stop(); Request(what, "\n\n(The app has already created this project's empty folder, \"" + made.Name + "\", and you are in it. Build it here.)"); }
        }
        /// Only while the new folder is still empty.
        void Rename(Project p, string name)
        {
            var to = Path.Combine(Path.GetDirectoryName(p.Path), Project.FolderName(name));
            if (Directory.EnumerateFileSystemEntries(p.Path).Any()) { justMade = null; Request("Rename this project to " + name + "."); return; }
            if (Directory.Exists(to) || File.Exists(to)) { Announce("There's already a folder called " + name + ". Tell me another name."); return; }
            Claude.Shutdown();                                   // Windows won't move a folder that a program is working in
            try { for (int i = 0; ; i++) { try { Directory.Move(p.Path, to); break; } catch (IOException) when (i < 10) { System.Threading.Thread.Sleep(50); } } }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { Claude.Start(); Announce("I couldn't rename it. " + e.Message); return; }
            Project.Forget(p); Log("renamed", to);
            var made = new Project(to); Project.Remember(made); justMade = made;
            SetProject(made, "Okay, it's called " + name + ". What should we build?");
        }
        bool RefuseIfBusy()
        {
            if (!Claude.Busy || turnDone) return false;
            Announce("I'm still working in " + (Project?.Name ?? "assistant mode") + ". Say stop first, or wait until I finish.");
            return true;
        }
        public void Choose()
        {
            var list = Project.All.Take(9).ToList();
            if (list.Count == 0) { NewProject(); return; }
            askedAgain = false; Announce("Which project? Say its number, or new project.");
            if (Hushed) return;
            Choices = list;
            if (phase == Phase.Idle) Phase = Phase.Followup;
        }
        /// The on-screen slider.
        public void SetCoding(bool on)
        {
            if (phase == Phase.Approval) return;
            if (!on) SetProject(null); else if (Project.Last != null) SetProject(Project.Last); else Choose();
        }
        /// Enter Claude Code mode in a project, or return to the assistant with null.
        public void SetProject(Project p, string line = null)
        {
            if (RefuseIfBusy()) return;
            if (!Equals(p, Project)) { Project = p; if (p != null) Project.Last = p; Claude.Open(p); }
            Log("mode", p?.Name ?? "assistant");
            Announce(line ?? (p == null ? "Back to assistant mode." : "Claude Code mode, in " + p.Name + "."));
        }

        /// Say something of our own, without Claude.
        public void Announce(string s)
        {
            Choices = new List<Project>(); Naming = false; idea = null;
            if (Hushed) { Log("unsaid", s); return; }
            Log("say", s);
            DropEarly(); retracted = 0; unsure = false; ownWords = 0; unread = ""; Expanded = false; Progress = 0;
            Speaker.Stop(); Speaker.Begin(); Listener.Reset();
            woken = false; prefix = ""; bargedIn = false; Heard = ""; Reply = s + (turnDone ? "" : "\n");
            Phase = Phase.Speaking;
            Speaker.Say(s);
            if (!Speaker.Speaking) { if (turnDone) FinishTurn(); else Phase = Phase.Working; }
        }
        void ToIdle()
        {
            DropEarly(); retracted = 0; unsure = false;
            Choices = new List<Project>(); Naming = false; idea = null; Listener.Reset(); woken = false; prefix = ""; bargedIn = false;
            Phase = turnDone ? Phase.Idle : Phase.Working;
        }
        public void StopEverything()
        {
            if (!Speaker.Speaking && turnDone && unread == "") Expanded = false;       // a first "stop" only ends the reading
            DropEarly(); retracted = 0; unsure = false;
            Speaker.Stop();
            foreach (var a in Approvals) Claude.Answer(a, false);
            Choices = new List<Project>(); Naming = false; idea = null; Approvals.Clear(); prefix = ""; bargedIn = false;
            Claude.Interrupt();
            turnDone = true; Activity = ""; woken = false;
            Listener.Reset();
            Phase = Resting;
        }
        /// Say nothing and react to nothing until "Claude, unmute". Work that has already started carries on quietly.
        public void Hush()
        {
            if (Hushed) return;
            Hushed = true; missed = false; Expanded = false;
            if (turnDone) { StopEverything(); Reply = ""; }
            else
            {
                DropEarly(); retracted = 0; unsure = false; Choices = new List<Project>(); Naming = false; idea = null;
                woken = false; prefix = ""; bargedIn = false; unread = ""; ownWords = 0;
                Speaker.Stop(); Listener.Reset(); Phase = Phase.Muted;
            }
            Heard = ""; Sound("mute");
        }
        public void Unmute()
        {
            if (!Hushed) return;
            Hushed = false; Listener.Reset(0.1);
            var news = missed ? Reply.Trim() : ""; missed = false;
            if (Approvals.Count > 0) { AskApproval(); return; }
            Announce(!turnDone ? "I'm back, and still working on it." : news == "" ? "I'm back." : "I'm back. I finished while I was muted. " + news);
        }
        /// Hotkey: start listening, or stop whatever is happening.
        public void Toggle()
        {
            switch (phase)
            {
                case Phase.Idle: Listener.Reset(); woken = false; unsure = false; Heard = ""; Reply = ""; Phase = Phase.Capturing; Sound("wake"); break;
                case Phase.Capturing: case Phase.Followup: ToIdle(); break;
                case Phase.Working: case Phase.Speaking: case Phase.Approval: StopEverything(); break;
                case Phase.Muted: Unmute(); break;
            }
        }
        /// The microphone is off while paused; whoever calls this turns it off and on.
        public void SetPaused(bool p) { if (p) { StopEverything(); Phase = Phase.Paused; } else { Listener.Reset(); Phase = Resting; } }
        public void NewConversation() { StopEverything(); Reply = ""; Heard = ""; Claude.Restart(true); }
        public void Reconfigure() { StopEverything(); Claude.Restart(false); }

        /// Puts the window into a state without a microphone or Claude, to look at the design.
        public void Preview(Phase p, string heard = "", string reply = "", string activity = "", Project project = null, List<Project> choices = null, Approval approval = null, string problem = "")
        {
            Heard = heard; Reply = reply; Activity = activity; Project = project; Choices = choices ?? new List<Project>(); Problem = problem;
            Approvals = approval == null ? new List<Approval>() : new List<Approval> { approval };
            Captions = new Captions(reply == "" ? null : new[] { reply }); Page = 0; expanded = false; Phase = p;
        }
    }
}
