using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;

namespace HeyClaude
{
    /// A small settings file in the user's app data folder. Tests keep theirs in memory only.
    public static class Settings
    {
        public static bool InMemory;
        static readonly string file = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "HeyClaude", "settings.json");
        static Dictionary<string, string> data;

        static Dictionary<string, string> Data
        {
            get
            {
                if (data != null) return data;
                data = new Dictionary<string, string>();
                try { if (!InMemory && File.Exists(file)) data = JsonSerializer.Deserialize<Dictionary<string, string>>(File.ReadAllText(file)) ?? data; }
                catch (Exception e) when (e is IOException || e is JsonException || e is UnauthorizedAccessException) { }
                return data;
            }
        }
        public static string Get(string k, string or = null) => Data.TryGetValue(k, out var v) ? v : or;
        public static bool Bool(string k, bool or) => Data.TryGetValue(k, out var v) ? v == "true" : or;
        public static void Set(string k, bool v) => Set(k, v ? "true" : "false");
        public static void Set(string k, string v)
        {
            if (v == null) Data.Remove(k); else Data[k] = v;
            if (InMemory) return;
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(file));
                File.WriteAllText(file + ".new", JsonSerializer.Serialize(Data, new JsonSerializerOptions { WriteIndented = true }));
                File.Move(file + ".new", file, true);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { }
        }
        public static List<string> List(string k) => (Get(k) ?? "").Split('\n').Where(x => x != "").ToList();
        public static void SetList(string k, IEnumerable<string> v) => Set(k, string.Join("\n", v));
    }
}
