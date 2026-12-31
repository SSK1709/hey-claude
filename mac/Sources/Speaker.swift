import AVFoundation

/// Reads replies aloud sentence by sentence while they are still being written.
@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    var onIdle: (() -> Void)?
    var muted = false
    private let synth = AVSpeechSynthesizer()
    private var buffer = ""
    private var queued = 0
    private(set) var recent = ""     // what we said, to tell our own voice from the user's
    var speaking: Bool { queued > 0 }

    let system = SystemVoice()
    /// Unless a specific voice was picked, follow the one set in System Settings (Siri voices included).
    static var usesSystem: Bool { (prefs.string(forKey: "voice") ?? "system") == "system" }

    override init() {
        super.init(); synth.delegate = self
        system.onFinish = { [weak self] in self?.finishedOne() }
    }
    private func finishedOne() {
        guard queued > 0 else { return }
        queued -= 1; spoken += 1; word = 0
        if queued == 0 { onIdle?() }
    }

    static var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice) && !$0.identifier.contains("eloquence") }
            .sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
    }
    static var voice: AVSpeechSynthesisVoice? {
        if let id = prefs.string(forKey: "voice"), let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        let all = voices
        if let best = all.first, best.quality != .default { return best }
        return all.first { $0.name == "Samantha" } ?? all.first ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    func begin() { recent = ""; sentences = []; spoken = 0; word = 0; onSentence?() }
    // Everything given to the voice for this reply, and how far it has got.
    private(set) var sentences: [String] = []
    private var spoken = 0, word = 0.0
    var onSentence: (() -> Void)?
    /// Characters spoken so far.
    var position: Double {
        let past = sentences.prefix(spoken).reduce(0) { $0 + $1.count }
        guard queued > 0, sentences.indices.contains(spoken) else { return Double(past) }
        return Double(past) + (Self.usesSystem ? system.fraction : word) * Double(sentences[spoken].count)
    }
    var length: Int { sentences.reduce(0) { $0 + $1.count } }
    /// Takes back what hasn't been read yet, from the start of the current sentence.
    func takeRest() -> String {
        guard queued > 0 else { return "" }
        let rest = (sentences.dropFirst(spoken) + [buffer]).joined(separator: " ")
        stop()
        sentences = Array(sentences.prefix(spoken))
        return rest
    }
    /// The first use of a voice after a while is slower; get that over with before there's something to say.
    func warm() { if !muted, Self.usesSystem { system.warm() } }
    var quick = false                // nothing said yet: begin at the first natural break

    func stream(_ t: String) {
        buffer += t
        // A sentence is ready once its end is followed by a space or newline.
        while let r = buffer.range(of: "[.!?:][\"')]*\\s+|\\n+", options: .regularExpression) {
            let s = String(buffer[..<r.upperBound])
            let abbreviation = s.range(of: "\\b(Mr|Mrs|Ms|Dr|St|vs|e\\.g|i\\.e|[A-Z])\\.\\s+$", options: .regularExpression) != nil
            if abbreviation { break }
            buffer.removeSubrange(..<r.upperBound)
            say(s)
        }
        // Start on a long first sentence at its first comma instead of waiting for the end.
        if quick, let r = buffer.range(of: "^\\s*(?:\\S+\\s+){4,}?\\S+(?:[,;:]| [—–-])\\s+", options: .regularExpression) {
            let s = String(buffer[r]); buffer.removeSubrange(r); say(s)
        }
    }
    func flush() { let s = buffer; buffer = ""; say(s) }

    func say(_ raw: String) {
        let s = Self.clean(raw)
        guard s.rangeOfCharacter(from: .alphanumerics) != nil else { return }
        recent += " " + s; quick = false
        sentences.append(s); onSentence?()
        if muted { return }
        if Self.usesSystem { queued += 1; system.say(s); return }
        let u = AVSpeechUtterance(string: s)
        u.voice = Self.voice
        u.rate = 0.53
        queued += 1
        synth.speak(u)
    }

    /// Quieter while the user seems to be starting to say something.
    var ducked = false { didSet { if ducked != oldValue { system.volume = ducked ? 0.25 : 1 } } }

    func stop() { ducked = false; buffer = ""; system.stop(); if queued > 0 { synth.stopSpeaking(at: .immediate) }; queued = 0 }

    /// For reading on screen: only the markup goes.
    static func display(_ s: String) -> String {
        var t = s
        for (p, r) in [("\\[([^\\]]+)\\]\\([^)]*\\)", "$1"), ("(?m)^\\s*```.*$\\n?", ""), ("(?m)^\\s*[-*]\\s+", "• "), ("(?m)^\\s*#+\\s+", ""), ("\\*\\*|`", "")] {
            t = t.replacingOccurrences(of: p, with: r, options: .regularExpression)
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func clean(_ s: String) -> String {
        var t = s
        for (p, r) in [("```[\\s\\S]*?```", " "), ("\\[([^\\]]+)\\]\\([^)]*\\)", "$1"), ("https?://\\S+", "a link"),
                       ("(?m)^\\s*([-*•]|#+)\\s+", ""), ("[*`_#]+", "")] {
            t = t.replacingOccurrences(of: p, with: r, options: .regularExpression)
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance u: AVSpeechUtterance) {
        let f = Double(r.location) / Double(max(u.speechString.utf16.count, 1))
        Task { @MainActor in self.word = f }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in
            self.finishedOne()
        }
    }
}
