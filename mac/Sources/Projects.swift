import Foundation

/// Tests use their own settings so they never touch the real ones.
let prefs: UserDefaults = CommandLine.arguments.contains("--sim") || CommandLine.arguments.contains("--ui") || CommandLine.arguments.contains("--live") ? UserDefaults(suiteName: "local.heyclaude.test\(getpid())")! : .standard

struct Project: Equatable {
    let url: URL
    var name: String { url.lastPathComponent }
    var isGit: Bool { FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) }

    /// Folders already trusted in Claude Code, plus any chosen from the menu.
    static var all: [Project] {
        if let a = CommandLine.arguments.first(where: { $0.hasPrefix("--projects=") }) {
            let dir = URL(fileURLWithPath: String(a.dropFirst(11)))
            return ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).map(Project.init)
        }
        let home = NSHomeDirectory()
        var paths = prefs.stringArray(forKey: "projects") ?? []
        if let d = try? Data(contentsOf: URL(fileURLWithPath: home + "/.claude.json")),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let p = j["projects"] as? [String: [String: Any]] {
            paths += p.filter { $0.value["hasTrustDialogAccepted"] as? Bool == true }.keys
        }
        return Set(paths).filter { p in
            var dir: ObjCBool = false
            return p != home && !p.contains("/scratch-workspaces/") && !p.contains("/.claude/worktrees/")
                && FileManager.default.fileExists(atPath: p, isDirectory: &dir) && dir.boolValue
        }.map { Project(url: URL(fileURLWithPath: $0)) }.sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    static var last: Project? {
        get { prefs.string(forKey: "lastProject").flatMap { p in all.first { $0.url.path == p } } }
        set { prefs.set(newValue?.url.path, forKey: "lastProject") }
    }
    /// Each project's own conversation, so it picks up where it left off.
    var session: String? {
        get { (prefs.dictionary(forKey: "codeSessions") as? [String: String])?[url.path] }
        nonmutating set {
            var d = prefs.dictionary(forKey: "codeSessions") as? [String: String] ?? [:]
            d[url.path] = newValue; prefs.set(d, forKey: "codeSessions")
        }
    }

    /// Closest project to a spoken name; nil when nothing is clearly closest.
    static func match(_ spoken: String, in list: [Project] = all) -> Project? {
        let scored = list.map { ($0, max(similarity(plain(spoken), plain($0.name)), similarity(sound(spoken), sound($0.name)))) }
            .sorted { $0.1 > $1.1 }
        guard let best = scored.first, best.1 >= 0.6 else { return nil }
        if scored.count > 1, best.1 - scored[1].1 < 0.08 { return nil }
        return best.0
    }
    private static func plain(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }
    /// Rough pronunciation: names often come back spelled differently ("kwoka" for "quokka").
    private static func sound(_ s: String) -> String {
        var t = plain(s)
        for (a, b) in [("ph", "f"), ("ck", "k"), ("q", "k"), ("c", "k"), ("z", "s"), ("v", "w"), ("oo", "u"), ("ou", "u"), ("ee", "i"), ("ie", "i"), ("ai", "e"), ("ey", "i"), ("y", "i"), ("h", "")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.reduce(into: "") { if $0.last != $1 { $0.append($1) } }
    }
    private static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(a), y = Array(b)
        guard !x.isEmpty, !y.isEmpty else { return 0 }
        var row = Array(0...y.count)
        for i in 1...x.count {
            var prev = row[0]; row[0] = i
            for j in 1...y.count {
                let cur = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (x[i - 1] == y[j - 1] ? 0 : 1))
                prev = cur
            }
        }
        return 1 - Double(row[y.count]) / Double(max(x.count, y.count))
    }
}

extension Phrases {
    /// Answers to "which project?" that mean none of the listed ones.
    static func wantsNew(_ s: String) -> Bool {
        let t = words(s).joined(separator: " ")
        return t.range(of: "^(?:(?:start|create|make|add|open|let's do|let's start|i want) )?(?:(?:a|the|another) )?(?:brand )?new(?: one| project| folder)?(?: please)?$", options: .regularExpression) != nil
    }
    /// "No, call it Recipe Box", "rename it to recipe box"
    static func correctedName(_ s: String) -> String? {
        let t = words(s).joined(separator: " ")
        guard let r = t.range(of: "^(?:no |nope |oh |um |uh |sorry |actually |wait |i said |i meant )*(?:(?:call|name) (?:it|this|the project)|rename (?:it|this|the project)(?: to)?|it's called|it should be(?: called)?) ", options: .regularExpression) else { return nil }
        return projectName(String(t[r.upperBound...]))
    }
    /// "Let's call it Recipe Box." -> "recipe box"; nil when it isn't a short name.
    static func projectName(_ s: String) -> String? {
        var t = words(s).joined(separator: " ")
        for p in ["^(?:um|uh|okay|ok|so|well|maybe) ", "^(?:let's |you can |just |please |how about |the name is |the name should be |it's |i'll |we'll )+",
                  "^(?:call|name) (?:it|this|the project) ", "^(?:called|named|call it|name it) ", " (?:please|project)$"] {
            t = t.replacingOccurrences(of: p, with: "", options: .regularExpression)
        }
        let n = words(t).count
        return n > 0 && n <= 5 && t.count > 1 && t.count <= 50 ? t : nil
    }
    /// "two", "number 2", "the second one" -> 2
    static func number(_ s: String) -> Int? {
        let table: [String: Int] = ["one": 1, "won": 1, "first": 1, "1st": 1, "two": 2, "to": 2, "too": 2, "second": 2, "2nd": 2, "three": 3, "third": 3, "3rd": 3,
            "four": 4, "for": 4, "fourth": 4, "4th": 4, "five": 5, "fifth": 5, "5th": 5, "six": 6, "sixth": 6, "6th": 6, "seven": 7, "seventh": 7, "7th": 7,
            "eight": 8, "ate": 8, "eighth": 8, "8th": 8, "nine": 9, "ninth": 9, "9th": 9]
        var w = words(s).filter { !["the", "number", "option", "project", "please", "um", "uh"].contains($0) }
        if w.count == 2, w[1] == "one", w[0] != "one" { w.removeLast() }
        guard w.count == 1 else { return nil }
        return Int(w[0]) ?? table[w[0]]
    }
}

extension Project {
    /// New projects go beside the existing ones: the folder that already holds most of them.
    static var parent: URL {
        if let a = CommandLine.arguments.first(where: { $0.hasPrefix("--projects=") }) { return URL(fileURLWithPath: String(a.dropFirst(11))) }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let counts = Dictionary(grouping: all) { $0.url.deletingLastPathComponent().path }.mapValues(\.count)
        guard let best = counts.max(by: { ($0.value, $0.key == home.path ? 1 : 0) < ($1.value, $1.key == home.path ? 1 : 0) }) else { return home }
        return URL(fileURLWithPath: best.key)
    }
    /// "Recipe Box" -> "recipe-box"
    static func folderName(_ spoken: String) -> String {
        Phrases.words(spoken).map { $0.replacingOccurrences(of: "'", with: "") }.filter { !$0.isEmpty }.joined(separator: "-")
    }
    static func remember(_ p: Project) {
        let old = prefs.stringArray(forKey: "projects") ?? []
        if !old.contains(p.url.path) { prefs.set(old + [p.url.path], forKey: "projects") }
    }
}

enum ModeCommand: Equatable {
    case code(String?), assistant
    case desktop                                 // open the Claude desktop app on Claude Code
    case new(name: String?, idea: Bool)          // idea: they also said what it should do
}

extension Phrases {
    /// "Claude Code mode", "switch to code mode in quokka", "open maple in Claude Code", "exit code mode"…
    /// Only whole-sentence commands count, so talking about code mode doesn't trigger it.
    static func mode(_ s: String, coding: Bool) -> ModeCommand? {
        let t = words(s).joined(separator: " ")
        let code = "(?:(?:claude|cloud|claud|clod|clawed|clock|claw|code) (?:code|coding|coat)(?: mode)?|(?:code|coding) mode)"
        func hit(_ p: String) -> [String]? {
            guard let r = try? NSRegularExpression(pattern: "^(?:please |can you |could you |let's |okay |ok )?" + p + "(?: please)?$"),
                  let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) else { return nil }
            return (1..<max(m.numberOfRanges, 1)).map { Range(m.range(at: $0), in: t).map { String(t[$0]) } ?? "" }
        }
        // "Open Claude Code" means the desktop app; "Claude Code mode" is ours.
        let name = "(?:claude|cloud|claud|clod|clawed|clock|claw|quad) (?:code|coat|cold)"
        if hit("(?:open|launch|pull|bring|show me|go ahead and open)(?: up)?(?: the| my)? " + name + "(?: up)?(?: (?:desktop )?app(?:lication)?| desktop)?(?: (?:on|in) (?:the |my )?(?:desktop(?: app)?|claude app|computer|mac))?(?: for me)?") != nil { return .desktop }
        if hit(".*" + name + " (?:in|on|with|using) (?:the |my |a )?(?:new )?terminal(?: window)?(?: for me)?") != nil { return nil }
        // "start a new project", "make a new project called tracker that logs my runs", "Claude Code mode in a new project"
        let start = "(?:(?:start|create|make|begin|set up|open|build|launch|work on|switch to|go to)(?: me| up)? )?(?:(?:a|another|the|my) )?(?:brand )?new "
        let end = "(?: (?:in|with|using) " + code + ")?"
        let into = code + " (?:in|on|for|with) (?:a |another )?(?:brand )?new (?:project|folder)"
        let lead = "(?:i want to |i'd like to |i wanna |can we |help me |(?:switch|go) to |open )?"
        for what in [start + "(?:" + code + " |code |coding )?project" + end, start + "folder (?:in|with|using) " + code, into] {
            if let g = hit(lead + what + "(?: and)? (?:called|named|name|call it|name it|titled) (.+?)" + end + "( (?:that|which|where) .+)?") { return .new(name: g[0], idea: !g[1].isEmpty) }
            if let g = hit(lead + what + "( (?:that|which|where|for|to|about) .+)?") { return .new(name: nil, idea: !g[0].isEmpty) }
        }
        // "make a new React project": elsewhere this could mean another app's projects ("a new Asana project").
        if coding, let g = hit(lead + start + "(?:[a-z0-9']+ ){1,3}project" + end + "(?:(?: and)? (?:called|named|name|call it|name it) (.+?))?( (?:that|which|where) .+)?") {
            return .new(name: g[0].isEmpty ? nil : g[0], idea: true)
        }
        if hit("(?:exit|leave|quit|close|end|stop|turn off|get out of) " + code) != nil
            || hit("(?:(?:switch|go|change)(?: back)? to )?(?:the )?(?:assistant|normal|regular) mode") != nil { return .assistant }
        if let g = hit("(?:(?:switch|go|enter|start|open|turn on|activate|use|begin|launch|change)(?: in)?(?: to| into)? )?" + code
                       + "(?: (?:in|on|for|with|to|and)(?: the| my)? (.+?)(?: project| folder)?)?") {
            return .code(g[0].isEmpty ? nil : g[0])
        }
        if let g = hit("(?:open|start|use|work on|launch)(?: the| my)? (.+?)(?: project| folder)? (?:in|with|using|and) " + code), Project.match(g[0]) != nil { return .code(g[0]) }
        // "code mode in…" run together with a name ("code modencora"): offer the list.
        if hit("(?:(?:switch|go|enter|start|open|use)(?: to| into)? )?(?:claude|cloud|claud|clod|clawed|code) code mod[a-z]+(?: [a-z']+)?") != nil { return .code("") }
        if coding, let g = hit("(?:switch|change|go)(?: over)?(?: projects?)? to(?: the| my)? (.+?)(?: project| folder)?"),
           Project.match(g[0]) != nil { return .code(g[0]) }
        return nil
    }
}
