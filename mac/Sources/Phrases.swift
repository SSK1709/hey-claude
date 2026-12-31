import Foundation

enum Phrases {
    private static let wake = try! NSRegularExpression(
        pattern: "\\b(?:(?:hey|hay|hi|hello|yo|okay|ok|(?:hey|hi|hello) there|good (?:morning|afternoon|evening)|wake up)[\\s,.!]+(?:claude|claud|klaud|klaude)(?:'s)?|(?:hey|hay|yo)[\\s,.!]+(?:cloud|clod|clawed|clyde|claw))\\b[\\s,.!?:-]*",
        options: .caseInsensitive)

    /// Text after the wake phrase, or nil when it wasn't said.
    static func afterWake(_ s: String) -> String? {
        guard let m = wake.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) else { return nil }
        return String(s[r.upperBound...])
    }
    /// Single wake words count only as the first word of a remark: "Claude, …" and "Yo, …".
    private static let single = try! NSRegularExpression(
        pattern: "^[\\s,.!?]*(?:(claude|claud|klaud|klaude)|(yo))\\b(?!['’-])[\\s,.!?:]*", options: .caseInsensitive)
    static func allows(_ w: String) -> Bool { prefs.object(forKey: "wake-" + w) as? Bool ?? true }

    static func afterSingleWake(_ s: String) -> String? {
        guard let m = single.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range, in: s) else { return nil }
        let isClaude = m.range(at: 1).location != NSNotFound
        guard allows(isClaude ? "claude" : "yo") else { return nil }
        let rest = String(s[r.upperBound...])
        // "Claude Code mode" is a command, not "Claude" followed by "code mode".
        if isClaude, ["code", "coding"].contains(words(rest).first ?? "") { return s.trimmingCharacters(in: .whitespaces) }
        return rest
    }
    /// Starts with something "Yo" or "Claude" gets mistaken for. Otherwise the wake word has dropped out of the transcript, and the first word is part of the request.
    static func likeSingleWake(_ s: String) -> Bool {
        ["yo", "yeah", "yea", "ya", "yes", "yep", "you", "your", "oh", "eo", "no", "claude", "claud", "klaud", "klaude", "cloud", "clod", "clawed", "clyde", "claw", "clause", "called"].contains(words(s).first ?? "")
    }
    /// On long requests the recognizer sometimes leaves out the opening words it had heard before. Puts them back.
    static func restored(_ new: String, from old: String) -> String {
        let o = old.split(separator: " "), n = new.split(separator: " ")
        let ow = o.map { words(String($0)).joined() }, head = n.prefix(4).map { words(String($0)).joined() }
        guard head.count == 4, ow.count > 4, Array(ow.prefix(4)) != head,
              let k = (1...(ow.count - 4)).first(where: { Array(ow[$0..<$0 + 4]) == head }) else { return new }
        return o.prefix(k).joined(separator: " ") + " " + new
    }
    static func words(_ s: String) -> [String] {
        s.lowercased().replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: CharacterSet.alphanumerics.union(["'"]).inverted).filter { !$0.isEmpty }
    }
    static func isStop(_ s: String) -> Bool {
        ["stop", "cancel", "never mind", "nevermind", "stop it", "stop that", "stop talking", "cancel that", "be quiet", "forget it",
         "enough", "that's enough", "okay enough", "okay that's enough", "ok that's enough", "all right that's enough", "stop please", "okay thanks that's enough", "okay stop", "quiet", "shush", "shut up"]
            .contains(words(s).joined(separator: " "))
    }
    /// "Wait": stop talking and listen, but there is nothing to answer yet.
    static func isHold(_ s: String) -> Bool {
        ["wait", "wait wait", "hold on", "hang on", "pause", "one second", "one sec", "wait a second", "wait a minute", "hold on a second", "no wait", "sorry", "actually", "um", "uh"]
            .contains(words(s).joined(separator: " "))
    }
    // Mute mode. The "un" is always heard; the rest of the word often isn't ("unmuse", "Claude nude").
    private static let mute: Set<String> = ["mute", "mude", "muted"]
    private static let nearMute: Set<String> = ["mute", "mude", "muted", "nude", "mews", "mew", "muse", "mued", "mewed", "meude", "moved", "mooed"]
    private static let names: Set<String> = ["claude", "claud", "klaud", "klaude", "cloud", "clod", "clawed", "clogged", "clyde", "claw"]
    private static let unmute: Set<String> = Set(nearMute.map { "un" + $0 } + ["unmood", "unmused", "unmuted"])

    /// The whole remark asks for silence: "mute mode", "Claude, mute". Sound-alikes count only right after the name.
    static func mutes(_ s: String) -> Bool {
        var w = words(s), named = false
        while let f = w.first, names.contains(f) || ["hey", "hi", "yo", "okay", "ok", "please"].contains(f) { named = named || names.contains(f); w.removeFirst() }
        while let l = w.last, w.count > 1, names.contains(l) || ["please", "now"].contains(l) { w.removeLast() }
        if w.starts(with: ["can", "you"]) { w.removeFirst(2) }
        for p in [["go", "into"], ["go", "in"], ["go", "to"], ["go", "on"], ["switch", "to"], ["turn", "on"], ["enter"], ["start"], ["activate"], ["on"]] where w.starts(with: p) { w.removeFirst(p.count); break }
        guard let f = w.first else { return false }
        switch w.count {
        case 1: return named ? nearMute.contains(f) : f == "mute"
        case 2: return (named ? nearMute : mute).contains(f) && ["mode", "mood", "yourself"].contains(w[1])
        default: return false
        }
    }
    /// "Claude, unmute", anywhere in what was said. `settled`: they have paused, so weaker matches of the whole remark count too.
    static func unmutes(_ s: String, settled: Bool) -> Bool {
        let w = words(s)
        for i in w.indices.dropLast() where names.contains(w[i]) {
            let r = w[(i + 1)...].drop { ["please", "you", "can"].contains($0) }
            guard let f = r.first else { continue }
            if unmute.contains(f) { return true }
            if f == "un", let n = r.dropFirst().first, nearMute.contains(n) { return true }
            if settled, i <= 1, r.count == 2, ["on", "and", "a", "an"].contains(f), nearMute.contains(r.last!) { return true }
        }
        return settled && w.count <= 3 && w.count >= 2 && unmute.contains(w[0]) && (names.contains(w[1]) || ["mode", "mood"].contains(w[1]))
    }
    /// Separates what the user said from leftovers of Claude's own voice at the start of `heard`.
    /// Returns how many leading words are Claude's, and the rest.
    static func overTalk(_ heard: String, saying: String) -> (own: Int, rest: [String]) {
        let w = words(heard), said = words(saying)
        var best = 0
        for i in said.indices {
            var k = 0
            while k < w.count, i + k < said.count, w[k] == said[i + k] || (k == w.count - 1 && said[i + k].hasPrefix(w[k])) { k += 1 }
            best = max(best, k)
        }
        return (best, Array(w.dropFirst(best)))
    }
    static func drop(_ n: Int, from s: String) -> String {
        n == 0 ? s : s.split(whereSeparator: \.isWhitespace).dropFirst(n).joined(separator: " ")
    }
    /// Whether words spoken over a reply are meant to interrupt it, as opposed to "mm-hm" and "oh wow".
    static func interrupts(_ rest: [String], early: Bool = false) -> Bool {
        let nods: Set<String> = ["yeah", "yes", "yep", "yup", "uh", "huh", "um", "mm", "m", "mhm", "hmm", "hm", "eminem", "mmhmm", "aha", "ok", "okay", "right", "wow", "cool", "nice", "oh", "ah", "ha", "haha",
                                 "sure", "exactly", "great", "interesting", "really", "i", "see", "good", "got", "it", "alright", "true"]
        let sharp: Set<String> = ["wait", "no", "stop", "actually", "hold", "hang", "pause", "nope", "sorry", "claude", "enough", "quiet", "skip", "cancel", "shush"]
        let real = rest.filter { !nods.contains($0) }
        // In the first moments a scrap of Claude's own voice can slip through, so ask for more.
        if early { return real.count >= 3 }
        return real.count >= 2 || rest.count >= 3 && real.count >= 1 || rest.contains(where: sharp.contains)
    }
    /// Asking to see the whole reply on screen, or to put it away again.
    enum Look { case expand, less, close }
    private static let looks: [(Look, [[String]])] = {
        var e = ["expand", "show all", "show it all", "show all of it", "show me all of it", "show more", "show the rest", "show me the rest", "show me the rest of it", "show the rest of it",
                 "make the bubble bigger", "make the window bigger", "make the text box bigger", "open it up", "full text", "show full text", "show me everything you said"]
        for o in ["it", "that", "this"] { e.append("expand " + o) }
        for a in ["the", "your"] {
            for n in ["text", "response", "answer", "reply", "message", "bubble", "window", "box", "text box"] { e.append("expand \(a) \(n)") }
            for v in ["show", "show me", "let me see", "i want to see", "can i see", "i'd like to see", "display", "expand", "expand to", "open"] {
                for w in ["whole", "full", "entire", "complete", "rest of the"] {
                    for n in ["thing", "text", "response", "answer", "reply", "message"] { e.append("\(v) \(a) \(w) \(n)") }
                }
            }
        }
        let less = ["show less", "collapse", "collapse it", "collapse that", "collapse the text", "make it smaller", "make the bubble smaller", "shrink it", "shrink that", "minimize it", "minimize"]
        let close = ["close", "close it", "close that", "close this", "close the text", "close the window", "close the bubble", "hide it", "hide that", "hide the text"]
        func split(_ l: [String]) -> [[String]] { l.map { $0.components(separatedBy: " ") } }
        return [(.expand, split(e)), (.less, split(less)), (.close, split(close))]
    }()
    private static func bare(_ s: String) -> [String] {
        var w = words(s)
        while let f = w.first, ["okay", "ok", "please", "claude", "hey", "um", "uh", "and", "now", "just"].contains(f) { w.removeFirst() }
        for p in [["hold", "on"], ["hang", "on"], ["wait"], ["stop"]] where w.count > p.count && w.starts(with: p) { w.removeFirst(p.count) }
        if w.starts(with: ["can", "you"]) || w.starts(with: ["could", "you"]) { w.removeFirst(2) }
        if w.first == "please" || w.first == "just" { w.removeFirst() }
        while w.last == "please" || w.last == "now" { w.removeLast() }
        if w.suffix(2) == ["for", "me"] { w.removeLast(2) }
        return w
    }
    static func look(_ s: String) -> Look? { let w = bare(s); return w.isEmpty ? nil : looks.first { $0.1.contains(w) }?.0 }
    /// It could still become one of those: "show me the…"
    static func maybeLook(_ s: String) -> Bool {
        let w = bare(s)
        // The newest word is often a wrong guess at first ("show me what"), so it doesn't rule anything out yet.
        let sure = w.count > 1 ? Array(w.dropLast()) : w
        return looks.contains { $0.1.contains { $0.starts(with: sure) } }
    }

    enum Goodbye { case clear, polite }     // "that's it, thanks" / just "thanks"

    private static func list(_ s: String) -> [[String]] { s.split(separator: ",").map { $0.split(separator: " ").map(String.init) } }
    private static let clear = list("""
        thats it,that is it,thats all,that is all,thatll be all,that will be all,that would be all,thats everything,that is everything,thatll do,that will do,thatll do it,\
        thats all i need,thats all i needed,thats all i wanted,thats what i needed,thats exactly what i needed,thats all i have,thats all i got,\
        im good,i am good,were good,we are good,all good,no thanks,no thank you,nothing,nothing else,nothing more,no more questions,\
        i dont need anything else,i dont need anything,dont need anything else,bye,bye bye,goodbye,good bye,good night,goodnight,\
        see you,see ya,see you later,see ya later,talk to you later,talk to you soon,talk later,catch you later,have a good one,have a good day,have a good night,\
        you can go,you can go now,you can close,you can close now,go away,dismissed
        """)
    // These could also be answers ("tell me when you're done"), so a pending question matters.
    private static let done = list("im done,i am done,were done,we are done,all done,im all set,were all set,all set,im set")
    private static let polite = list("""
        thanks,thank you,thanks a lot,thanks a bunch,thanks a million,thanks so much,thank you so much,thank you very much,many thanks,cheers,appreciate it,i appreciate it,\
        much appreciated,thanks for that,thank you for that,thanks for your help,thank you for your help,thanks for the help,thank you for the help,thanks for helping,youre the best
        """)
    private static let agree = list("okay,ok,alright,all right,great,perfect,cool,awesome,amazing,nice,good,wonderful,excellent,sounds good,looks good,got it,right,love it")
    private static let yes = list("yes,yeah,yep,yup,sure")
    private static let filler = list("no,nope,nah,claude,now,for now,for today,for tonight,today,then,so,well,oh,um,uh,and,i think,i guess,i think so,just,man,buddy")

    /// Whether the whole remark is a sign-off. Every word has to fit, so "thanks, now email Sam" doesn't count.
    /// `reply` is what Claude last said: after a question, "great, thanks" is an answer.
    static func goodbye(_ s: String, after reply: String = "") -> Goodbye? {
        let w = words(s).map { $0.replacingOccurrences(of: "'", with: "") }
        guard !w.isEmpty, w.count <= 14 else { return nil }
        let kinds = [clear, done, polite, agree, yes, filler]
        var i = 0, found = Set<Int>()
        while i < w.count {
            var best = (0, 0)
            for (k, l) in kinds.enumerated() { for p in l where p.count > best.1 && w[i...].starts(with: p) { best = (k, p.count) } }
            guard best.1 > 0 else { return nil }
            found.insert(best.0); i += best.1
        }
        let r = reply.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        let last = r.dropLast().split(whereSeparator: { ".!?\n".contains($0) }).last.map(String.init) ?? ""
        let asked = r.hasSuffix("?") && !last.contains("else") && !last.contains("help")
            || ["let me know when", "tell me when", "let me know once", "tell me once", "say when"].contains(where: r.contains)
        if asked, found.contains(4) || !found.contains(0) && (found.contains(1) || found.contains(3)) { return nil }
        return found.contains(0) || found.contains(1) ? .clear : found.contains(2) ? .polite : nil
    }
    /// Only a short, clear answer counts, so passing conversation can't approve anything.
    static func yesNo(_ s: String) -> Bool? {
        let w = words(afterWake(s) ?? afterSingleWake(s) ?? s)
        guard !w.isEmpty, w.count <= 5 else { return nil }
        let j = " " + w.joined(separator: " ") + " "
        if [" no ", " nope ", " don't ", " do not ", " deny ", " stop ", " cancel ", " not ", " never ", " wait "].contains(where: j.contains) { return false }
        let yes: Set<String> = ["yes", "yeah", "yep", "yup", "approve", "approved", "allow", "sure", "confirm"]
        if yes.contains(w[0]) || j == " go ahead " || j == " do it " || j == " okay " || j == " ok " { return true }
        return nil
    }
    /// The sentence sounds unfinished, so give the user longer before acting.
    static func unfinished(_ s: String) -> Bool {
        if s.hasSuffix(",") { return true }
        let tail: Set<String> = ["and", "or", "but", "to", "the", "a", "an", "of", "for", "with", "in", "on", "at", "from", "my", "is",
                                 "that", "then", "so", "because", "um", "uh", "like", "about", "called", "saying", "if", "please"]
        guard let w = words(s).last else { return true }
        return w != "please" && tail.contains(w)
    }
}
