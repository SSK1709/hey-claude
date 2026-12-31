using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace HeyClaude
{
    /// What the user's words mean to the app itself. Mirrors mac/Sources/Phrases.swift and Projects.swift.
    public static class Phrases
    {
        const RegexOptions I = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
        static readonly Regex wake = new Regex(@"\b(?:(?:hey|hay|hi|hello|yo|okay|ok|(?:hey|hi|hello) there|good (?:morning|afternoon|evening)|wake up)[\s,.!]+(?:claude|claud|klaud|klaude)(?:'s)?|(?:hey|hay|yo)[\s,.!]+(?:cloud|clod|clawed|clyde|claw|claudia|clode))\b[\s,.!?:-]*", I);
        static readonly Regex single = new Regex(@"^[\s,.!?]*(?:(claude|claud|klaud|klaude)|(yo))\b(?!['’-])[\s,.!?:]*", I);

        /// The command patterns are slow to build, so keep them all and build them before anyone speaks.
        public static void WarmUp() { Regex.CacheSize = 256; Mode("hello", true); CorrectedName("hello"); ProjectName("hello"); WantsNew("hello"); AfterWake("hello"); AfterSingleWake("hello"); }

        /// Text after the wake phrase, or null when it wasn't said.
        public static string AfterWake(string s) { var m = wake.Match(s); return m.Success ? s.Substring(m.Index + m.Length) : null; }

        public static bool Allows(string w) => Settings.Bool("wake-" + w, true);

        /// Single wake words count only as the first word of a remark: "Claude, …" and "Yo, …".
        public static string AfterSingleWake(string s)
        {
            var m = single.Match(s);
            if (!m.Success) return null;
            bool claude = m.Groups[1].Success;
            if (!Allows(claude ? "claude" : "yo")) return null;
            var rest = s.Substring(m.Length);
            var first = Words(rest).FirstOrDefault();
            if (claude && (first == "code" || first == "coding")) return s.Trim();      // "Claude Code mode" is a command
            return rest;
        }
        static readonly HashSet<string> likeWake = Set("yo,yeah,yea,ya,yes,yep,you,your,oh,no,claude,claud,klaud,klaude,cloud,clod,clawed,clyde,claw,clause,called");
        /// Otherwise the wake word has dropped out of the transcript, and the first word is part of the request.
        public static bool LikeSingleWake(string s) => likeWake.Contains(Words(s).FirstOrDefault() ?? "");

        public static List<string> Words(string s) =>
            Regex.Matches(s.ToLowerInvariant().Replace('’', '\''), @"[\p{L}\p{N}']+").Cast<Match>().Select(m => m.Value).ToList();
        /// Moonshine sometimes begins with a list number nobody said: "7. Set a timer". A number on its own is a real answer.
        public static string WithoutListNumber(string s) => Regex.Replace(s, @"^\s*\d{1,2}\.\s+(?=\p{L})", "");
        /// On long requests a recognizer sometimes leaves out the opening words it had heard before. Puts them back.
        public static string Restored(string now, string old)
        {
            var o = old.Split(' '); var ow = o.Select(Joined).ToArray(); var head = now.Split(' ').Take(4).Select(Joined).ToArray();
            if (head.Length < 4 || ow.Length < 5 || ow.Take(4).SequenceEqual(head)) return now;
            for (int k = 1; k + 4 <= ow.Length; k++) if (ow.Skip(k).Take(4).SequenceEqual(head)) return string.Join(" ", o.Take(k)) + " " + now;
            return now;
        }
        static string Joined(string s) => string.Join(" ", Words(s));
        static HashSet<string> Set(string s) => new HashSet<string>(s.Split(','));
        static List<string[]> List(string s) => s.Split(',').Select(p => p.Split(' ')).ToList();
        static bool Starts(List<string> w, int at, string[] p) { if (w.Count - at < p.Length) return false; for (int i = 0; i < p.Length; i++) if (w[at + i] != p[i]) return false; return true; }

        static readonly HashSet<string> stops = new HashSet<string> { "stop", "cancel", "never mind", "nevermind", "stop it", "stop that", "stop talking", "cancel that", "be quiet", "forget it", "enough", "that's enough", "okay enough", "okay that's enough", "ok that's enough", "all right that's enough", "stop please", "okay thanks that's enough", "okay stop", "quiet", "shush", "shut up" };
        static readonly HashSet<string> holds = new HashSet<string> { "wait", "wait wait", "hold on", "hang on", "pause", "one second", "one sec", "wait a second", "wait a minute", "hold on a second", "no wait", "sorry", "actually", "um", "uh" };
        public static bool IsStop(string s) => stops.Contains(Joined(s));
        /// "Wait": stop talking and listen, but there is nothing to answer yet.
        public static bool IsHold(string s) => holds.Contains(Joined(s));

        // Mute mode. Endings are often misheard ("unmuse", "Claude nude"), the "un" isn't.
        static readonly HashSet<string> mute = Set("mute,mude,muted");
        static readonly HashSet<string> nearMute = Set("mute,mude,muted,nude,mews,mew,muse,mued,mewed,meude,moved,mooed,moot");
        static readonly HashSet<string> names = Set("claude,claud,klaud,klaude,cloud,clod,clawed,clogged,clyde,claw,clode");
        static readonly HashSet<string> unmute = new HashSet<string>(nearMute.Select(m => "un" + m).Concat(new[] { "unmood", "unmused", "unmuted" }));

        /// The whole remark asks for silence: "mute mode", "Claude, mute". Sound-alikes count only right after the name.
        public static bool Mutes(string s)
        {
            var w = Words(s); bool named = false;
            var lead = Set("hey,hi,yo,okay,ok,please");
            while (w.Count > 0 && (names.Contains(w[0]) || lead.Contains(w[0]))) { named |= names.Contains(w[0]); w.RemoveAt(0); }
            while (w.Count > 1 && (names.Contains(w[w.Count - 1]) || w[w.Count - 1] == "please" || w[w.Count - 1] == "now")) w.RemoveAt(w.Count - 1);
            if (Starts(w, 0, new[] { "can", "you" })) w.RemoveRange(0, 2);
            foreach (var p in List("go into,go in,go to,go on,switch to,turn on,enter,start,activate,on")) if (Starts(w, 0, p)) { w.RemoveRange(0, p.Length); break; }
            if (w.Count == 1) return named ? nearMute.Contains(w[0]) : w[0] == "mute";
            if (w.Count == 2) return (named ? nearMute : mute).Contains(w[0]) && (w[1] == "mode" || w[1] == "mood" || w[1] == "yourself");
            return false;
        }
        /// "Claude, unmute", anywhere in what was said. `settled`: they have paused, so weaker matches of the whole remark count too.
        public static bool Unmutes(string s, bool settled)
        {
            var w = Words(s);
            for (int i = 0; i < w.Count - 1; i++)
            {
                if (!names.Contains(w[i])) continue;
                var r = w.Skip(i + 1).SkipWhile(x => x == "please" || x == "you" || x == "can").ToList();
                if (r.Count == 0) continue;
                if (unmute.Contains(r[0])) return true;
                if (r[0] == "un" && r.Count > 1 && nearMute.Contains(r[1])) return true;
                if (settled && i <= 1 && r.Count == 2 && Set("on,and,a,an,i'm").Contains(r[0]) && nearMute.Contains(r[1])) return true;
            }
            return settled && w.Count >= 2 && w.Count <= 3 && unmute.Contains(w[0]) && (names.Contains(w[1]) || w[1] == "mode" || w[1] == "mood");
        }

        /// Separates what the user said from leftovers of Claude's own voice at the start of `heard`.
        public static (int own, List<string> rest) OverTalk(string heard, string saying)
        {
            var w = Words(heard); var said = Words(saying); int best = 0;
            for (int i = 0; i < said.Count; i++)
            {
                int k = 0;
                while (k < w.Count && i + k < said.Count && (w[k] == said[i + k] || (k == w.Count - 1 && said[i + k].StartsWith(w[k], StringComparison.Ordinal)))) k++;
                best = Math.Max(best, k);
            }
            return (best, w.Skip(best).ToList());
        }
        public static string Drop(int n, string s) => n == 0 ? s : string.Join(" ", s.Split((char[])null, StringSplitOptions.RemoveEmptyEntries).Skip(n));

        static readonly HashSet<string> nods = new HashSet<string> { "yeah", "yes", "yep", "yup", "uh", "huh", "um", "mm", "m", "mhm", "hmm", "hm", "eminem", "mmhmm", "aha", "ok", "okay", "right", "wow", "cool", "nice", "oh", "ah", "ha", "haha", "sure", "exactly", "great", "interesting", "really", "i", "see", "good", "got", "it", "alright", "true" };
        static readonly HashSet<string> sharp = new HashSet<string> { "wait", "no", "stop", "actually", "hold", "hang", "pause", "nope", "sorry", "claude", "enough", "quiet", "skip", "cancel", "shush" };
        /// Whether words spoken over a reply are meant to interrupt it, as opposed to "mm-hm" and "oh wow".
        public static bool Interrupts(List<string> rest, bool early = false)
        {
            int real = rest.Count(x => !nods.Contains(x));
            if (early) return real >= 3;
            return real >= 2 || (rest.Count >= 3 && real >= 1) || rest.Any(sharp.Contains);
        }

        public enum Look { None, Expand, Less, Close }
        static readonly HashSet<string> expand = MakeExpand();
        static readonly HashSet<string> less = Set("show less,collapse,collapse it,collapse that,collapse the text,make it smaller,make the bubble smaller,shrink it,shrink that,minimize it,minimize");
        static readonly HashSet<string> close = Set("close,close it,close that,close this,close the text,close the window,close the bubble,hide it,hide that,hide the text");
        static HashSet<string> MakeExpand()
        {
            var e = Set("expand,show all,show it all,show all of it,show me all of it,show more,show the rest,show me the rest,show me the rest of it,show the rest of it,make the bubble bigger,make the window bigger,make the text box bigger,open it up,full text,show full text,show me everything you said,expand it,expand that,expand this");
            foreach (var a in new[] { "the", "your" })
            {
                foreach (var n in "text,response,answer,reply,message,bubble,window,box,text box".Split(',')) e.Add("expand " + a + " " + n);
                foreach (var v in "show,show me,let me see,i want to see,can i see,i'd like to see,display,expand,expand to,open".Split(','))
                    foreach (var w in "whole,full,entire,complete,rest of the".Split(','))
                        foreach (var n in "thing,text,response,answer,reply,message".Split(',')) e.Add(v + " " + a + " " + w + " " + n);
            }
            return e;
        }
        /// Asking to see the whole reply on screen, or to put it away again.
        public static Look Looks(string s)
        {
            var w = Words(s); var lead = Set("okay,ok,please,claude,hey,um,uh,and,now,just");
            while (w.Count > 0 && lead.Contains(w[0])) w.RemoveAt(0);
            foreach (var p in List("hold on,hang on,wait,stop")) if (w.Count > p.Length && Starts(w, 0, p)) w.RemoveRange(0, p.Length);
            if (w.Count > 1 && (w[0] == "can" || w[0] == "could") && w[1] == "you") w.RemoveRange(0, 2);
            if (w.Count > 0 && (w[0] == "please" || w[0] == "just")) w.RemoveAt(0);
            while (w.Count > 0 && (w[w.Count - 1] == "please" || w[w.Count - 1] == "now")) w.RemoveAt(w.Count - 1);
            if (w.Count > 2 && w[w.Count - 2] == "for" && w[w.Count - 1] == "me") w.RemoveRange(w.Count - 2, 2);
            var t = string.Join(" ", w);
            return expand.Contains(t) ? Look.Expand : less.Contains(t) ? Look.Less : close.Contains(t) ? Look.Close : Look.None;
        }

        public enum Bye { None, Clear, Polite }      // "that's it, thanks" / just "thanks"
        static readonly List<string[]>[] kinds = {
            List("thats it,that is it,thats all,that is all,thatll be all,that will be all,that would be all,thats everything,that is everything,thatll do,that will do,thatll do it,thats all i need,thats all i needed,thats all i wanted,thats what i needed,thats exactly what i needed,thats all i have,thats all i got,im good,i am good,were good,we are good,all good,no thanks,no thank you,nothing,nothing else,nothing more,no more questions,i dont need anything else,i dont need anything,dont need anything else,bye,bye bye,goodbye,good bye,good night,goodnight,see you,see ya,see you later,see ya later,talk to you later,talk to you soon,talk later,catch you later,have a good one,have a good day,have a good night,you can go,you can go now,you can close,you can close now,go away,dismissed"),
            List("im done,i am done,were done,we are done,all done,im all set,were all set,all set,im set"),
            List("thanks,thank you,thanks a lot,thanks a bunch,thanks a million,thanks so much,thank you so much,thank you very much,many thanks,cheers,appreciate it,i appreciate it,much appreciated,thanks for that,thank you for that,thanks for your help,thank you for your help,thanks for the help,thank you for the help,thanks for helping,youre the best"),
            List("okay,ok,alright,all right,great,perfect,cool,awesome,amazing,nice,good,wonderful,excellent,sounds good,looks good,got it,right,love it"),
            List("yes,yeah,yep,yup,sure"),
            List("no,nope,nah,claude,now,for now,for today,for tonight,today,then,so,well,oh,um,uh,and,i think,i guess,i think so,just,man,buddy") };

        /// Whether the whole remark is a sign-off. Every word has to fit, so "thanks, now email Sam" doesn't count.
        /// `reply` is what Claude last said: after a question, "great, thanks" is an answer.
        public static Bye Goodbye(string s, string reply = "")
        {
            var w = Words(s).Select(x => x.Replace("'", "")).ToList();
            if (w.Count == 0 || w.Count > 14) return Bye.None;
            int i = 0; var found = new HashSet<int>();
            while (i < w.Count)
            {
                int kind = 0, len = 0;
                for (int k = 0; k < kinds.Length; k++) foreach (var p in kinds[k]) if (p.Length > len && Starts(w, i, p)) { kind = k; len = p.Length; }
                if (len == 0) return Bye.None;
                found.Add(kind); i += len;
            }
            var r = reply.ToLowerInvariant().Replace('’', '\'').Trim();
            var last = r.Length == 0 ? "" : r.Substring(0, r.Length - 1).Split(".!?\n".ToCharArray(), StringSplitOptions.RemoveEmptyEntries).LastOrDefault() ?? "";
            bool asked = (r.EndsWith("?") && !last.Contains("else") && !last.Contains("help"))
                || new[] { "let me know when", "tell me when", "let me know once", "tell me once", "say when" }.Any(r.Contains);
            if (asked && (found.Contains(4) || (!found.Contains(0) && (found.Contains(1) || found.Contains(3))))) return Bye.None;
            return found.Contains(0) || found.Contains(1) ? Bye.Clear : found.Contains(2) ? Bye.Polite : Bye.None;
        }

        /// Only a short, clear answer counts, so passing conversation can't approve anything.
        public static bool? YesNo(string s)
        {
            var w = Words(AfterWake(s) ?? AfterSingleWake(s) ?? s);
            if (w.Count == 0 || w.Count > 5) return null;
            var j = " " + string.Join(" ", w) + " ";
            if (new[] { " no ", " nope ", " don't ", " do not ", " deny ", " stop ", " cancel ", " not ", " never ", " wait " }.Any(j.Contains)) return false;
            if (Set("yes,yeah,yep,yup,approve,approved,allow,sure,confirm").Contains(w[0]) || j == " go ahead " || j == " do it " || j == " okay " || j == " ok ") return true;
            return null;
        }
        /// The sentence sounds unfinished, so give the user longer before acting.
        public static bool Unfinished(string s)
        {
            if (s.EndsWith(",")) return true;
            var last = Words(s).LastOrDefault();
            return last == null || Set("and,or,but,to,the,a,an,of,for,with,in,on,at,from,my,is,that,then,so,because,um,uh,like,about,called,saying,if").Contains(last);
        }

        // Projects

        public static bool WantsNew(string s) =>
            Regex.IsMatch(Joined(s), "^(?:(?:start|create|make|add|open|let's do|let's start|i want) )?(?:(?:a|the|another) )?(?:brand )?new(?: one| project| folder)?(?: please)?$");
        public static string CorrectedName(string s)
        {
            var t = Joined(s);
            var m = Regex.Match(t, "^(?:no |nope |oh |um |uh |sorry |actually |wait |i said |i meant )*(?:(?:call|name) (?:it|this|the project)|rename (?:it|this|the project)(?: to)?|it's called|it should be(?: called)?) ");
            return m.Success ? ProjectName(t.Substring(m.Length)) : null;
        }
        /// "Let's call it Recipe Box." -> "recipe box"; null when it isn't a short name.
        public static string ProjectName(string s)
        {
            var t = Joined(s);
            foreach (var p in new[] { "^(?:um|uh|okay|ok|so|well|maybe) ", "^(?:let's |you can |just |please |how about |the name is |the name should be |it's |i'll |we'll )+",
                "^(?:call|name) (?:it|this|the project) ", "^(?:called|named|call it|name it) ", " (?:please|project)$" }) t = Regex.Replace(t, p, "");
            int n = Words(t).Count;
            return n > 0 && n <= 5 && t.Length > 1 && t.Length <= 50 ? t : null;
        }
        static readonly string[][] numbers = { new[] { "one", "won", "first", "1st" }, new[] { "two", "to", "too", "second", "2nd" }, new[] { "three", "third", "3rd" }, new[] { "four", "for", "fourth", "4th" },
            new[] { "five", "fifth", "5th" }, new[] { "six", "sixth", "6th" }, new[] { "seven", "seventh", "7th" }, new[] { "eight", "ate", "eighth", "8th" }, new[] { "nine", "ninth", "9th" } };
        /// "two", "number 2", "the second one" -> 2
        public static int? Number(string s)
        {
            var skip = Set("the,number,option,project,please,um,uh");
            var w = Words(s).Where(x => !skip.Contains(x)).ToList();
            if (w.Count == 2 && w[1] == "one" && w[0] != "one") w.RemoveAt(1);
            if (w.Count != 1) return null;
            if (int.TryParse(w[0], out var n)) return n;
            int i = Array.FindIndex(numbers, a => a.Contains(w[0]));
            return i < 0 ? (int?)null : i + 1;
        }

        public enum ModeKind { Code, Assistant, Desktop, New }
        public sealed class ModeCommand { public ModeKind Kind; public string Name; public bool Idea; }

        /// "Claude Code mode", "switch to code mode in quokka", "exit code mode"… Only whole-sentence commands count.
        public static ModeCommand Mode(string s, bool coding)
        {
            var t = Joined(s);
            const string code = "(?:(?:claude|cloud|claud|clod|clawed|clock|claw|code) (?:code|coding|coat)(?: mode)?|(?:code|coding) mode)";
            string[] Hit(string p)
            {
                var m = Regex.Match(t, "^(?:please |can you |could you |let's |okay |ok )?" + p + "(?: please)?$");
                return m.Success ? m.Groups.Cast<Group>().Skip(1).Select(g => g.Value).ToArray() : null;
            }
            const string name = "(?:claude|cloud|claud|clod|clawed|clock|claw|quad) (?:code|coat|cold)";
            if (Hit("(?:open|launch|pull|bring|show me|go ahead and open)(?: up)?(?: the| my)? " + name + "(?: up)?(?: (?:desktop )?app(?:lication)?| desktop)?(?: (?:on|in) (?:the |my )?(?:desktop(?: app)?|claude app|computer|pc|laptop))?(?: for me)?") != null) return new ModeCommand { Kind = ModeKind.Desktop };
            if (Hit(".*" + name + " (?:in|on|with|using) (?:the |my |a )?(?:new )?terminal(?: window)?(?: for me)?") != null) return null;
            const string start = "(?:(?:start|create|make|begin|set up|open|build|launch|work on|switch to|go to)(?: me| up)? )?(?:(?:a|another|the|my) )?(?:brand )?new ";
            const string end = "(?: (?:in|with|using) " + code + ")?";
            const string into = code + " (?:in|on|for|with) (?:a |another )?(?:brand )?new (?:project|folder)";
            const string lead = "(?:i want to |i'd like to |i wanna |can we |help me |(?:switch|go) to |open )?";
            foreach (var what in new[] { start + "(?:" + code + " |code |coding )?project" + end, start + "folder (?:in|with|using) " + code, into })
            {
                var g = Hit(lead + what + "(?: and)? (?:called|named|name|call it|name it|titled) (.+?)" + end + "( (?:that|which|where) .+)?");
                if (g != null) return new ModeCommand { Kind = ModeKind.New, Name = g[0], Idea = g[1] != "" };
                g = Hit(lead + what + "( (?:that|which|where|for|to|about) .+)?");
                if (g != null) return new ModeCommand { Kind = ModeKind.New, Idea = g[0] != "" };
            }
            if (coding)
            {
                var g = Hit(lead + start + "(?:[a-z0-9']+ ){1,3}project" + end + "(?:(?: and)? (?:called|named|name|call it|name it) (.+?))?( (?:that|which|where) .+)?");
                if (g != null) return new ModeCommand { Kind = ModeKind.New, Name = g[0] == "" ? null : g[0], Idea = true };
            }
            if (Hit("(?:exit|leave|quit|close|end|stop|turn off|get out of) " + code) != null
                || Hit("(?:(?:switch|go|change)(?: back)? to )?(?:the )?(?:assistant|normal|regular) mode") != null) return new ModeCommand { Kind = ModeKind.Assistant };
            var c = Hit("(?:(?:switch|go|enter|start|open|turn on|activate|use|begin|launch|change)(?: in)?(?: to| into)? )?" + code + "(?: (?:in|on|for|with|to|and)(?: the| my)? (.+?)(?: project| folder)?)?");
            if (c != null) return new ModeCommand { Kind = ModeKind.Code, Name = c[0] == "" ? null : c[0] };
            c = Hit("(?:open|start|use|work on|launch)(?: the| my)? (.+?)(?: project| folder)? (?:in|with|using|and) " + code);
            if (c != null && Project.Match(c[0]) != null) return new ModeCommand { Kind = ModeKind.Code, Name = c[0] };
            if (Hit("(?:(?:switch|go|enter|start|open|use)(?: to| into)? )?(?:claude|cloud|claud|clod|clawed|code) code mod[a-z]+(?: [a-z']+)?") != null) return new ModeCommand { Kind = ModeKind.Code, Name = "" };
            if (coding)
            {
                c = Hit("(?:switch|change|go)(?: over)?(?: projects?)? to(?: the| my)? (.+?)(?: project| folder)?");
                if (c != null && Project.Match(c[0]) != null) return new ModeCommand { Kind = ModeKind.Code, Name = c[0] };
            }
            return null;
        }
    }
}
