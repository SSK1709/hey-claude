using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace HeyClaude
{
    /// Reads sentences aloud, one after another.
    public interface IVoice
    {
        void Say(string s);
        void Stop();
        double Fraction { get; }                 // how far into the current sentence
        event Action Finished;                   // one sentence is done (raised on the main thread)
    }

    /// Splits a reply into sentences while it is still being written, and keeps track of what has been read.
    public sealed class Speaker
    {
        public Action OnIdle = () => { }, OnSentence = () => { };
        public bool Muted, Quick;                // Quick: nothing said yet, so begin at the first natural break
        public string Recent { get; private set; } = "";     // what we said, to tell our own voice from the user's
        public List<string> Sentences { get; private set; } = new List<string>();
        public bool Speaking => queued > 0;
        readonly IVoice voice;
        string buffer = "";
        int queued, spoken;

        public Speaker(IVoice v)
        {
            voice = v;
            v.Finished += () => { if (queued == 0) return; queued--; spoken++; if (queued == 0) OnIdle(); };
        }
        public void Begin() { Recent = ""; Sentences = new List<string>(); spoken = 0; OnSentence(); }
        /// Characters spoken so far.
        public double Position
        {
            get
            {
                double past = Sentences.Take(spoken).Sum(s => s.Length);
                return queued > 0 && spoken < Sentences.Count ? past + voice.Fraction * Sentences[spoken].Length : past;
            }
        }
        public int Length => Sentences.Sum(s => s.Length);
        /// Takes back what hasn't been read yet, from the start of the current sentence.
        public string TakeRest()
        {
            if (queued == 0) return "";
            var rest = string.Join(" ", Sentences.Skip(spoken).Append(buffer));
            Stop();
            Sentences = Sentences.Take(spoken).ToList();
            return rest;
        }
        public void Stream(string t)
        {
            buffer += t;
            // A sentence is ready once its end is followed by a space or newline.
            while (true)
            {
                var m = Regex.Match(buffer, "[.!?:][\"')]*\\s+|\\n+");
                if (!m.Success) break;
                var s = buffer.Substring(0, m.Index + m.Length);
                if (Regex.IsMatch(s, @"\b(Mr|Mrs|Ms|Dr|St|vs|e\.g|i\.e|[A-Z])\.\s+$")) break;
                buffer = buffer.Substring(s.Length);
                Say(s);
            }
            // Start on a long first sentence at its first comma instead of waiting for the end.
            if (Quick)
            {
                var m = Regex.Match(buffer, @"^\s*(?:\S+\s+){4,}?\S+(?:[,;:]| [—–-])\s+");
                if (m.Success) { buffer = buffer.Substring(m.Length); Say(m.Value); }
            }
        }
        public void Flush() { var s = buffer; buffer = ""; Say(s); }
        public void Say(string raw)
        {
            var s = Clean(raw);
            if (!s.Any(char.IsLetterOrDigit)) return;
            Recent += " " + s; Quick = false;
            Sentences.Add(s); OnSentence();
            if (Muted) return;
            queued++; voice.Say(s);
        }
        public void Stop() { buffer = ""; queued = 0; voice.Stop(); }

        static string All(string s, params (string, string)[] rules) { foreach (var (p, r) in rules) s = Regex.Replace(s, p, r, RegexOptions.Multiline); return s.Trim(); }
        /// For reading on screen: only the markup goes.
        public static string Display(string s) => All(s, (@"\[([^\]]+)\]\([^)]*\)", "$1"), (@"^\s*```.*$\n?", ""), (@"^\s*[-*]\s+", "• "), (@"^\s*#+\s+", ""), (@"\*\*|`", ""));
        public static string Clean(string s) => All(s, (@"```[\s\S]*?```", " "), (@"\[([^\]]+)\]\([^)]*\)", "$1"), (@"https?://\S+", "a link"), (@"^\s*([-*•]|#+)\s+", ""), (@"[*`_#]+", ""));
    }

    /// A long reply is shown a passage at a time, in step with the voice.
    public sealed class Captions
    {
        public static Func<string, bool> Fits = s => s.Length <= 135;        // the window measures real text
        public readonly List<string> Pages = new List<string>();
        readonly List<int> starts = new List<int>();         // where each page begins, counted in spoken characters

        public Captions(IEnumerable<string> sentences = null)
        {
            string page = ""; int start = 0, at = 0, end = 0;
            void Turn() { if (page != "") { Pages.Add(page); starts.Add(start); } page = ""; start = at; }
            foreach (var s in sentences ?? Enumerable.Empty<string>())
            {
                end += s.Length;
                if (page != "" && !Fits(page + " " + s)) Turn();
                if (Fits(page == "" ? s : page + " " + s)) { page += (page == "" ? "" : " ") + s; at += s.Length; continue; }
                foreach (var w in s.Split((char[])null, StringSplitOptions.RemoveEmptyEntries))      // one very long sentence
                {
                    if (page != "" && !Fits(page + " " + w)) Turn();
                    page += (page == "" ? "" : " ") + w; at += w.Length + 1;
                }
                at = end;
            }
            Turn();
        }
        public int PageAt(double position) => Math.Max(0, starts.FindLastIndex(x => x <= position + 0.5));
    }
}
