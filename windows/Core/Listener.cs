using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;

namespace HeyClaude
{
    /// Holds the current utterance as 16 kHz mono and has it transcribed again several times a second while someone talks.
    /// Costs nothing in a quiet room. Sound stays in memory and never leaves the computer.
    public sealed class Listener
    {
        public Action OnChange = () => { };
        public Action<string> OnError = _ => { };
        public Func<float[], string> Transcribe;             // called away from the main thread, one at a time
        public string Text { get; private set; } = "";      // heard since the last reset
        public DateTime LastChange { get; private set; } = DateTime.MinValue;
        public bool Alert;                                   // mid-conversation: check more often
        public double LastPassMs { get; private set; }
        bool keepAll;
        /// Idle keeps only the last few seconds; a request keeps everything.
        public bool KeepAll { get => keepAll; set { keepAll = value; lock (gate) cap = value ? int.MaxValue : 6 * Rate; } }

        const int Rate = 16000;
        readonly Action<Action> post;
        readonly object gate = new object();
        string frozen = "";                                  // settled beginning of a long dictation
        int epoch, coveredVoice, failures;
        bool transcribing, coveredTail;
        DateTime lastPass = DateTime.MinValue;

        // guarded by `gate`: filled from the microphone's own thread
        readonly List<float> samples = new List<float>();
        int voiceEnd, sinceVoice, skip, cap = 6 * Rate, dropped, hot;
        float floor = 0.002f;
        double loud;
        DateTime lastFeed = DateTime.UtcNow;

        public Listener(Action<Action> post) { this.post = post; }

        /// Seconds since anyone was last heard making sound.
        public double Silence { get { lock (gate) return (double)sinceVoice / Rate; } }
        /// Loudness right now, 0...1, for animation.
        public double Level { get { lock (gate) return loud; } }
        /// The beginning of the current remark is no longer in the transcript.
        public bool Trimmed { get { lock (gate) return dropped > 0; } }
        /// Seconds since the microphone last delivered anything.
        public double Age { get { lock (gate) return (DateTime.UtcNow - lastFeed).TotalSeconds; } }
        /// The transcript includes everything said so far.
        public bool Settled { get { int v; lock (gate) v = voiceEnd; return !transcribing && coveredVoice >= v && (coveredTail || v == 0); } }

        public void Reset(double after = 0)
        {
            epoch++;
            Text = ""; frozen = ""; coveredVoice = 0; coveredTail = false; LastChange = DateTime.UtcNow;
            lock (gate) { samples.Clear(); voiceEnd = 0; dropped = 0; hot = 0; skip = (int)(after * Rate); }
        }

        public void Poll()
        {
            if (Transcribe == null || transcribing) return;
            int voice; double silence; lock (gate) { voice = voiceEnd; silence = (double)sinceVoice / Rate; }
            if (voice == 0) return;
            if (!keepAll && silence > 1.5 && Settled) { Reset(); return; }        // that remark is over
            bool tail = !coveredTail && silence > 0.2;                            // one last pass once they pause
            if (!tail && (voice <= coveredVoice || (DateTime.UtcNow - lastPass).TotalSeconds < (Alert ? 0.25 : 0.4))) return;
            float[] audio; lock (gate) audio = samples.ToArray();
            int mine = epoch; bool isTail = silence > 0.2;
            transcribing = true; lastPass = DateTime.UtcNow;
            Task.Run(() =>
            {
                string result = null, error = null; var t0 = DateTime.UtcNow;
                try { result = Transcribe(audio); } catch (Exception e) { error = e.Message; }
                double ms = (DateTime.UtcNow - t0).TotalMilliseconds;
                post(() =>
                {
                    transcribing = false; LastPassMs = ms;
                    if (error != null) { if (++failures == 5) OnError("Speech recognition failed: " + error); return; }
                    failures = 0;
                    if (mine != epoch) return;
                    coveredVoice = voice; coveredTail = isTail;
                    var clean = result.Any(char.IsLetterOrDigit) ? result.Trim() : "";
                    var now = frozen == "" ? clean : clean == "" ? frozen : frozen + " " + clean;
                    if (keepAll) now = Phrases.Restored(now, Text);
                    // Long dictation: settle finished parts so each pass stays fast.
                    if (keepAll && isTail && audio.Length > 15 * Rate)
                    {
                        frozen = now; coveredVoice = 0; coveredTail = false;
                        lock (gate) { samples.RemoveRange(0, Math.Min(audio.Length, samples.Count)); dropped = 0; voiceEnd = sinceVoice < samples.Count ? samples.Count - sinceVoice : 0; }
                    }
                    if (now != Text) { Text = now; LastChange = DateTime.UtcNow; OnChange(); }
                });
            });
        }

        /// 16 kHz mono, -1...1. Safe to call from any thread.
        public void Feed(float[] sound)
        {
            lock (gate)
            {
                lastFeed = DateTime.UtcNow;
                int i = 0;
                if (skip > 0) { i = Math.Min(skip, sound.Length); skip -= i; }
                while (i < sound.Length)                     // judge loudness in 20 ms steps
                {
                    int j = Math.Min(i + 320, sound.Length); float sum = 0;
                    for (int k = i; k < j; k++) sum += sound[k] * sound[k];
                    float rms = (float)Math.Sqrt(sum / (j - i));
                    // Follow the room's background level: down quickly, up slowly.
                    floor = rms < floor ? floor * 0.9f + rms * 0.1f : Math.Min(floor * 1.0025f + 1e-7f, 0.05f);
                    hot = rms > Math.Max(floor * 3, 0.002f) ? hot + 1 : 0;
                    double heard = rms > floor * 2 ? Math.Clamp((Math.Log10(rms) + 2.7) / 1.9, 0, 1) : 0;
                    loud += (heard - loud) * (heard > loud ? 0.5 : 0.12);
                    for (int k = i; k < j; k++) samples.Add(sound[k]);
                    if (hot >= 2) { voiceEnd = dropped + samples.Count; sinceVoice = 0; } else sinceVoice += j - i;
                    i = j;
                }
                if (voiceEnd == 0) { if (samples.Count > Rate / 2) samples.RemoveRange(0, samples.Count - Rate / 2); }      // keep half a second of lead-in
                else if (samples.Count > cap) { int n = samples.Count - cap; dropped += n; samples.RemoveRange(0, n); }
            }
        }
    }
}
