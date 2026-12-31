using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;

namespace HeyClaude
{
    /// A folder to work on in Claude Code mode.
    public sealed class Project : IEquatable<Project>
    {
        public static string TestFolder;             // tests list this folder's subfolders instead of the user's projects
        public readonly string Path;
        public Project(string path) { Path = System.IO.Path.GetFullPath(path); }
        public string Name => System.IO.Path.GetFileName(Path.TrimEnd('/', '\\'));
        public bool IsGit => Directory.Exists(System.IO.Path.Combine(Path, ".git"));
        public bool Equals(Project o) => o != null && string.Equals(Path, o.Path, StringComparison.OrdinalIgnoreCase);
        public override bool Equals(object o) => Equals(o as Project);
        public override int GetHashCode() => StringComparer.OrdinalIgnoreCase.GetHashCode(Path);

        static string Home => Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);

        /// Folders already trusted in Claude Code, plus any chosen from the menu.
        public static List<Project> All
        {
            get
            {
                IEnumerable<string> paths;
                if (TestFolder != null) paths = Directory.GetDirectories(TestFolder);
                else
                {
                    var found = Settings.List("projects");
                    try
                    {
                        using var d = JsonDocument.Parse(File.ReadAllText(System.IO.Path.Combine(Home, ".claude.json")));
                        if (d.RootElement.TryGetProperty("projects", out var ps))
                            foreach (var p in ps.EnumerateObject())
                                if (p.Value.ValueKind == JsonValueKind.Object && p.Value.TryGetProperty("hasTrustDialogAccepted", out var t) && t.ValueKind == JsonValueKind.True) found.Add(p.Name);
                    }
                    catch (Exception e) when (e is IOException || e is JsonException || e is UnauthorizedAccessException) { }
                    paths = found.Where(p => Directory.Exists(p) && !p.Replace('\\', '/').Contains("/.claude/worktrees/"));
                }
                return paths.Select(p => new Project(p)).Where(p => p.Name != "" && !p.Equals(new Project(Home))).Distinct().OrderBy(p => p.Name, StringComparer.OrdinalIgnoreCase).ToList();
            }
        }
        public static Project Last
        {
            get { var l = Settings.Get("lastProject"); return l == null ? null : All.FirstOrDefault(p => p.Path == l); }
            set => Settings.Set("lastProject", value?.Path);
        }
        /// Each project's own conversation, so it picks up where it left off.
        public string Session { get => Settings.Get("session:" + Path); set => Settings.Set("session:" + Path, value); }

        /// New projects go beside the existing ones: the folder that already holds most of them.
        public static string Parent => TestFolder ?? All.GroupBy(p => System.IO.Path.GetDirectoryName(p.Path)).OrderByDescending(g => g.Count()).FirstOrDefault()?.Key ?? Home;
        public static string FolderName(string spoken) => string.Join("-", Phrases.Words(spoken).Select(w => w.Replace("'", "")).Where(w => w != ""));
        public static void Remember(Project p) { var l = Settings.List("projects"); if (!l.Contains(p.Path)) { l.Add(p.Path); Settings.SetList("projects", l); } }
        public static void Forget(Project p) => Settings.SetList("projects", Settings.List("projects").Where(x => x != p.Path));

        /// Closest project to a spoken name; null when nothing is clearly closest.
        public static Project Match(string spoken, List<Project> list = null)
        {
            var scored = (list ?? All).Select(p => (p, s: Math.Max(Similarity(Plain(spoken), Plain(p.Name)), Similarity(Sound(spoken), Sound(p.Name))))).OrderByDescending(x => x.s).ToList();
            if (scored.Count == 0 || scored[0].s < 0.6 || (scored.Count > 1 && scored[0].s - scored[1].s < 0.08)) return null;
            return scored[0].p;
        }
        static string Plain(string s) => new string(s.ToLowerInvariant().Where(char.IsLetterOrDigit).ToArray());
        /// Rough pronunciation: names often come back spelled differently ("kwoka" for "quokka").
        static string Sound(string s)
        {
            var t = Plain(s);
            foreach (var (a, b) in new[] { ("ph", "f"), ("ck", "k"), ("q", "k"), ("c", "k"), ("z", "s"), ("v", "w"), ("oo", "u"), ("ou", "u"), ("ee", "i"), ("ie", "i"), ("ai", "e"), ("ey", "i"), ("y", "i"), ("h", "") }) t = t.Replace(a, b);
            var o = new StringBuilder();
            foreach (var c in t) if (o.Length == 0 || o[o.Length - 1] != c) o.Append(c);
            return o.ToString();
        }
        static double Similarity(string a, string b)
        {
            if (a == "" || b == "") return 0;
            var row = Enumerable.Range(0, b.Length + 1).ToArray();
            for (int i = 1; i <= a.Length; i++)
            {
                int prev = row[0]; row[0] = i;
                for (int j = 1; j <= b.Length; j++) { int cur = row[j]; row[j] = Math.Min(Math.Min(row[j] + 1, row[j - 1] + 1), prev + (a[i - 1] == b[j - 1] ? 0 : 1)); prev = cur; }
            }
            return 1 - (double)row[b.Length] / Math.Max(a.Length, b.Length);
        }
    }
}
