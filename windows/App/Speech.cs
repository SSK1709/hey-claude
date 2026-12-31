using System;
using System.IO;
using System.Net.Http;
using System.Security.Cryptography;
using System.Threading.Tasks;
using SherpaOnnx;

namespace HeyClaude
{
    /// The speech recognition model (Moonshine base, MIT licensed). Downloaded once, then everything is transcribed on this PC.
    public static class Model
    {
        const string Source = "https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-base-en-int8/resolve/052b0798ad1bf046a140fdd4efcd9426530fa3f5/";
        static readonly (string name, long size, string sha)[] files = {
            ("preprocess.onnx", 14077290, "ffa630d395c5ccf76f5d4954be5b882df76aaf6491519ec01fd82ea7a3819fb2"),
            ("encode.int8.onnx", 50311494, "7e38770f776f2e5583a53b052936005df2ba5c833d7e09c2a5fd796b94bf73e2"),
            ("uncached_decode.int8.onnx", 122120451, "c01f4b35093bcac20d352d23a75a539e772964579f9d024a90e5e6f09cae9987"),
            ("cached_decode.int8.onnx", 99983837, "2db74e51cedf64a8b1be3c8192e0bb5e4923af0e90bd9e87f8e8771873f8ea03"),
            ("tokens.txt", 436688, "1165c2aeb9f72f457a83be2d459a09054f27490acd9b41bd43794dfd25e296ea") };
        public static string Folder => Environment.GetEnvironmentVariable("HEYCLAUDE_MODEL")
            ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HeyClaude", "moonshine-base-en-1");

        /// Fetches whatever is missing. Each file is checked against a known fingerprint before it is used.
        public static async Task Fetch(Action<double> progress)
        {
            Directory.CreateDirectory(Folder);
            long all = 0, done = 0; foreach (var f in files) all += f.size;
            using var http = new HttpClient();
            foreach (var (name, size, sha) in files)
            {
                var to = Path.Combine(Folder, name);
                if (File.Exists(to) && new FileInfo(to).Length == size) { done += size; continue; }
                var part = to + ".part";
                using (var r = await http.GetAsync(Source + name, HttpCompletionOption.ResponseHeadersRead).ConfigureAwait(false))
                {
                    r.EnsureSuccessStatusCode();
                    using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
                    using (var from = await r.Content.ReadAsStreamAsync().ConfigureAwait(false))
                    using (var file = File.Create(part))
                    {
                        var b = new byte[1 << 17]; int n;
                        while ((n = await from.ReadAsync(b, 0, b.Length).ConfigureAwait(false)) > 0)
                        {
                            hash.AppendData(b, 0, n); await file.WriteAsync(b, 0, n).ConfigureAwait(false);
                            done += n; progress((double)done / all);
                        }
                    }
                    if (Convert.ToHexString(hash.GetHashAndReset()).ToLowerInvariant() != sha) { File.Delete(part); throw new IOException("The speech model didn't download correctly."); }
                }
                File.Move(part, to, true);
            }
        }

        public static Func<float[], string> Load()
        {
            string At(string n) => Path.Combine(Folder, n);
            var c = new OfflineRecognizerConfig();
            c.FeatConfig.SampleRate = 16000; c.FeatConfig.FeatureDim = 80;
            c.ModelConfig.Moonshine.Preprocessor = At("preprocess.onnx");
            c.ModelConfig.Moonshine.Encoder = At("encode.int8.onnx");
            c.ModelConfig.Moonshine.UncachedDecoder = At("uncached_decode.int8.onnx");
            c.ModelConfig.Moonshine.CachedDecoder = At("cached_decode.int8.onnx");
            c.ModelConfig.Tokens = At("tokens.txt");
            c.ModelConfig.NumThreads = Math.Clamp(Environment.ProcessorCount / 2, 1, 4);
            c.ModelConfig.Debug = 0;
            c.DecodingMethod = "greedy_search";
            var r = new OfflineRecognizer(c);
            return audio =>
            {
                using var s = r.CreateStream();
                s.AcceptWaveform(16000, audio); r.Decode(s);
                return Phrases.WithoutListNumber(s.Result.Text);
            };
        }
    }
}
