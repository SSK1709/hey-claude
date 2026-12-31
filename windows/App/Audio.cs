using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using NAudio.CoreAudioApi;
using NAudio.Wave;
using Windows.Media.SpeechSynthesis;

namespace HeyClaude
{
    /// Turns sound at any rate into 16 kHz mono.
    public sealed class Resampler
    {
        readonly double ratio, reach, cut; readonly List<float> buf = new List<float>(); double pos;
        public Resampler(int rate) { ratio = rate / 16000.0; cut = Math.Min(1, 1 / ratio) * 0.92; reach = 10 / cut; pos = reach; buf.AddRange(new float[(int)reach + 1]); }
        public float[] Feed(IEnumerable<float> x)
        {
            buf.AddRange(x);
            var o = new List<float>();
            while (pos + reach + 1 < buf.Count)
            {
                double sum = 0; int a = (int)Math.Ceiling(pos - reach), b = (int)(pos + reach);
                for (int i = Math.Max(a, 0); i <= b; i++)
                {
                    double d = i - pos, k = Math.PI * d * cut, w = 0.5 + 0.5 * Math.Cos(Math.PI * d / reach);
                    sum += buf[i] * w * cut * (Math.Abs(k) < 1e-6 ? 1 : Math.Sin(k) / k);
                }
                o.Add((float)sum); pos += ratio;
            }
            int drop = (int)(pos - reach) - 1;
            if (drop > 0) { buf.RemoveRange(0, drop); pos -= drop; }
            return o.ToArray();
        }
    }

    public sealed class Microphone : IDisposable
    {
        WasapiCapture capture;
        public Action<float[]> OnSound = _ => { };
        public Action<string> OnStop = _ => { };

        public void Start()
        {
            Dispose();
            using var devices = new MMDeviceEnumerator();
            var c = new WasapiCapture(devices.GetDefaultAudioEndpoint(DataFlow.Capture, Role.Communications), true, 40);
            var f = c.WaveFormat; int ch = f.Channels, bytes = f.BitsPerSample / 8; bool real = bytes == 4 && !(f is WaveFormatExtensible x && x.SubFormat == NAudio.Dmo.AudioMediaSubtypes.MEDIASUBTYPE_PCM);
            var rs = new Resampler(f.SampleRate);
            c.DataAvailable += (_, e) =>
            {
                int n = e.BytesRecorded / (bytes * ch); var mono = new float[n];
                for (int i = 0; i < n; i++)
                {
                    float s = 0;
                    for (int k = 0; k < ch; k++)
                    {
                        int at = (i * ch + k) * bytes;
                        s += real ? BitConverter.ToSingle(e.Buffer, at) : bytes == 2 ? BitConverter.ToInt16(e.Buffer, at) / 32768f
                            : bytes == 3 ? ((e.Buffer[at] | e.Buffer[at + 1] << 8 | (sbyte)e.Buffer[at + 2] << 16) / 8388608f) : BitConverter.ToInt32(e.Buffer, at) / 2147483648f;
                    }
                    mono[i] = s / ch;
                }
                OnSound(rs.Feed(mono));
            };
            c.RecordingStopped += (_, e) => { if (ReferenceEquals(c, capture) && e.Exception != null) OnStop(e.Exception.Message); };
            capture = c; c.StartRecording();
        }
        public void Dispose() { var c = capture; capture = null; if (c == null) return; try { c.StopRecording(); c.Dispose(); } catch (Exception e) when (e is System.Runtime.InteropServices.COMException || e is InvalidOperationException) { } }
    }

    /// The voices built into Windows. The next sentences are prepared while one plays, so there are no gaps.
    public sealed class WindowsVoice : IVoice
    {
        public event Action Finished = () => { };
        readonly Action<Action> post;
        readonly Queue<Task<byte[]>> queue = new Queue<Task<byte[]>>();
        WaveOutEvent player; WaveFileReader reader; bool playing; int round;
        public WindowsVoice(Action<Action> post) { this.post = post; }

        public static List<string> Voices => SpeechSynthesizer.AllVoices.OrderByDescending(v => v.Language.StartsWith("en")).Select(v => v.DisplayName).ToList();
        public double Fraction { get { var r = reader; try { return r == null || r.Length == 0 ? 0 : Math.Clamp((double)r.Position / r.Length, 0, 1); } catch (ObjectDisposedException) { return 0; } } }

        /// One sentence as a WAV file in memory.
        public static async Task<byte[]> Render(string s, string voice)
        {
            using var synth = new SpeechSynthesizer();
            var v = SpeechSynthesizer.AllVoices.FirstOrDefault(x => x.DisplayName == voice); if (v != null) synth.Voice = v;
            synth.Options.SpeakingRate = 1.08; synth.Options.AppendedSilence = SpeechAppendedSilence.Min;
            using var stream = await synth.SynthesizeTextToStreamAsync(s);
            using var m = new MemoryStream(); await stream.AsStreamForRead().CopyToAsync(m).ConfigureAwait(false);
            return m.ToArray();
        }
        public void Say(string s) { var v = Settings.Get("voice"); queue.Enqueue(Task.Run(() => Render(s, v))); if (!playing) Next(); }
        void Next()
        {
            if (queue.Count == 0) { playing = false; return; }
            playing = true; int mine = round;
            queue.Dequeue().ContinueWith(t => post(() =>
            {
                if (mine != round) return;
                if (t.IsFaulted) { Done(mine); return; }        // skip what can't be spoken; it is still on screen
                try
                {
                    var r = new WaveFileReader(new MemoryStream(t.Result)); var p = new WaveOutEvent { DesiredLatency = 120 };
                    reader = r; player = p;
                    p.PlaybackStopped += (_, __) => post(() => { if (mine == round && ReferenceEquals(p, player)) Done(mine); });
                    p.Init(r); p.Play();
                }
                catch (Exception e) when (e is NAudio.MmException || e is FormatException || e is InvalidOperationException) { Done(mine); }     // no speakers
            }));
        }
        void Done(int mine) { Close(); Next(); Finished(); }
        void Close() { var p = player; player = null; p?.Dispose(); reader?.Dispose(); reader = null; }
        public void Stop() { round++; queue.Clear(); playing = false; Close(); }
    }

    /// Short soft sounds: heard you, need an answer, muted.
    public static class Chime
    {
        public static void Play(string kind)
        {
            var notes = kind == "wake" ? new[] { 660.0, 990 } : kind == "ask" ? new[] { 784.0, 784 } : new[] { 660.0, 440 };
            Task.Run(() =>
            {
                try
                {
                    var pcm = new List<byte>();
                    foreach (var hz in notes) for (int i = 0; i < 2600; i++) { double e = Math.Min(i / 150.0, 1) * Math.Exp(-i / 900.0); pcm.AddRange(BitConverter.GetBytes((short)(Math.Sin(i * hz * 2 * Math.PI / 24000) * e * 5000))); }
                    using var p = new WaveOutEvent { DesiredLatency = 100 };
                    p.Init(new RawSourceWaveStream(new MemoryStream(pcm.ToArray()), new WaveFormat(24000, 16, 1))); p.Play();
                    while (p.PlaybackState == PlaybackState.Playing) System.Threading.Thread.Sleep(20);
                }
                catch (NAudio.MmException) { }
            });
        }
    }
}
