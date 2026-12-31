import AVFoundation
import CoreMedia
import Speech

/// Microphone -> speech detection -> Apple's on-device transcriber. Audio never leaves the Mac.
///
/// The whole current utterance is re-transcribed several times a second while someone talks.
/// It takes well under 100 ms, is more accurate than incremental streaming, and costs nothing in a quiet room.
@MainActor
final class Listener {
    var onChange: (() -> Void)?
    var onError: ((String) -> Void)?
    var onPass: ((Double, Double) -> Void)?      // audio seconds, time taken (diagnostics)

    private(set) var text = ""                   // heard since the last reset
    /// The same words starting with "Yo", when the recognizer took a lone first word for "Yeah" or "You" but had "Yo" as its next guess.
    private(set) var yoText: String?
    private var yoHeard = false
    private(set) var lastChange = Date.distantPast
    /// Idle keeps only the last few seconds; a request keeps everything.
    var keepAll = false { didSet { mic.limit(keepAll ? nil : 6) } }

    var alert = false                            // mid-conversation: check more often

    private var frozen = ""                      // settled beginning of a long dictation
    private var epoch = 0
    private var transcribing = false
    private var coveredVoice = 0, coveredTail = false
    private var lastPass = Date.distantPast
    private var locale = Locale(identifier: "en_US")
    private var format: AVAudioFormat!
    private let mic = Capture()
    private var engine: AVAudioEngine?
    private var running = false
    private var observer: NSObjectProtocol?
    private var failures = 0

    /// Seconds since anyone was last heard making sound.
    var silence: Double { mic.silence }
    /// Loudness right now, 0...1, for animation.
    var testLevel: (() -> Double)?
    var level: Double { testLevel?() ?? mic.level }
    /// The beginning of the current remark is no longer in the transcript.
    var trimmed: Bool { mic.trimmed }
    /// The transcript includes everything said so far.
    var settled: Bool { let s = mic.state; return !transcribing && coveredVoice >= s.voiceEnd && (coveredTail || s.voiceEnd == 0) }

    func prepare() async throws {
        let id = Locale.current.language.languageCode?.identifier == "en" ? Locale.current.identifier : "en_US"
        locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)) ?? locale
        let t = SpeechTranscriber(locale: locale, preset: .transcription)
        if let r = try await AssetInventory.assetInstallationRequest(supporting: [t]) { try await r.downloadAndInstall() }
        guard let f = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]) else {
            throw NSError(domain: "HeyClaude", code: 1, userInfo: [NSLocalizedDescriptionKey: "Speech recognition isn't available on this Mac"])
        }
        format = f
        _ = try? await Self.transcribe([Float](repeating: 0, count: 8000), locale, f)   // load the model now
    }

    func reset(after: Double = 0) {
        epoch += 1
        text = ""; yoText = nil; yoHeard = false; frozen = ""; coveredVoice = 0; coveredTail = false; lastChange = Date()
        mic.clear(skip: after)
    }

    /// Called about 12 times a second.
    func poll() {
        if running, engine != nil, !switching, mic.age > 3 { restartMic() }     // sound stopped arriving
        guard format != nil, !transcribing else { return }
        let s = mic.state
        guard s.voiceEnd > 0 else { return }
        if !keepAll, s.silence > 1.5, settled { reset(); return }      // that remark is over
        let newSpeech = s.voiceEnd > coveredVoice
        let tail = !coveredTail && s.silence > 0.2                    // one last pass once they pause
        guard tail || newSpeech, Date().timeIntervalSince(lastPass) > (alert ? 0.2 : 0.35) || tail else { return }
        let audio = mic.snapshot(), mine = epoch, f = format!, loc = locale
        let isTail = s.silence > 0.2
        transcribing = true; lastPass = Date()
        Task {
            let t0 = Date()
            var result: (text: String, yo: String?)?
            do { result = try await Self.transcribe(audio, loc, f); failures = 0 }
            catch { failures += 1; if failures == 5 { onError?("Speech recognition failed: \(error.localizedDescription)") } }
            transcribing = false
            onPass?(Double(audio.count) / 16000, Date().timeIntervalSince(t0))
            guard mine == epoch, let result else { return }
            coveredVoice = s.voiceEnd; coveredTail = isTail
            let clean = result.text.rangeOfCharacter(from: .alphanumerics) == nil ? "" : result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            // Mid-word it often hears "Yo" and then settles on "Yeah", so remember that while there is nothing but that one word.
            let w = Phrases.words(clean), lone = frozen.isEmpty && (w.count == 1 && ["yo", "yeah", "you", "your", "oh", "eo"].contains(w[0]) || w == ["e", "o"])
            if lone, result.yo != nil { yoHeard = true }
            yoText = !frozen.isEmpty ? nil : lone && yoHeard ? "Yo." : result.yo
            var new = frozen.isEmpty ? clean : clean.isEmpty ? frozen : frozen + " " + clean
            if keepAll { new = Phrases.restored(new, from: text) }
            // Long dictation: settle finished parts so each pass stays fast.
            if keepAll, isTail, audio.count > 20 * 16000 { frozen = new; mic.drop(audio.count); coveredVoice = 0; coveredTail = false }
            if new != text { text = new; lastChange = Date(); onChange?() }
        }
    }

    nonisolated static func transcribe(_ samples: [Float], _ locale: Locale, _ format: AVAudioFormat) async throws -> (text: String, yo: String?) {
        let pad = (0..<4800).map { _ in Float.random(in: -0.0004...0.0004) }
        let all = pad + samples + pad
        let src = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        let a = AVAudioPCMBuffer(pcmFormat: src, frameCapacity: AVAudioFrameCount(all.count))!
        a.frameLength = AVAudioFrameCount(all.count)
        all.withUnsafeBufferPointer { a.floatChannelData![0].update(from: $0.baseAddress!, count: all.count) }
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(all.count) * format.sampleRate / 16000) + 64)!
        var given = false, err: NSError?
        AVAudioConverter(from: src, to: format)!.convert(to: b, error: &err) { _, st in
            if given { st.pointee = .endOfStream; return nil }
            given = true; st.pointee = .haveData; return a
        }
        if let err { throw err }
        let t = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.alternativeTranscriptions], attributeOptions: [])
        let an = SpeechAnalyzer(modules: [t], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        let collect = Task {
            var s = "", yo: String?
            for try await r in t.results {
                let part = String(r.text.characters)
                if let y = yo { yo = y + part }
                else if Phrases.words(s).isEmpty, Phrases.words(part).count == 1 || Phrases.words(part) == ["e", "o"], r.alternatives.contains(where: { Phrases.words(String($0.characters)) == ["yo"] }) { yo = "Yo. " }
                s += part
            }
            return (s, yo)
        }
        let (stream, k) = AsyncStream<AnalyzerInput>.makeStream()
        k.yield(AnalyzerInput(buffer: b)); k.finish()
        if let end = try await an.analyzeSequence(stream) { try await an.finalizeAndFinish(through: end) }
        else { await an.cancelAndFinishNow() }
        return try await collect.value
    }

    // MARK: microphone

    /// With echo cancelling on, the app's own voice (and anything else from the speakers) is removed from what it hears,
    /// so the user can talk over it. It's on only during a conversation, because it makes other sound quieter.
    private(set) var echo = false

    // The audio engine and the main thread must never wait for each other: macOS announces changes from the engine's
    // own thread, and closing an engine waits for that thread. So notices are only passed on, never waited for,
    // and engines are opened and closed away from the main thread.

    func startMic() throws {
        running = true
        wanted += 1; switching = false
        let e = try Self.open(echo, mic)         // a fresh engine picks up the current input device
        adopt(e)
    }
    private func adopt(_ e: AVAudioEngine) {
        let old = engine
        engine = e
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: nil) { [weak self] _ in
            DispatchQueue.main.async { self?.configurationChanged() }
        }
        mic.use(e)
        echoSince = echo ? Date() : .distantFuture
        if let old { Self.close(old) }
    }
    /// The sound setup changed (headphones, or our own switch). Restart only if audio really stopped arriving.
    private var checking = false
    private func configurationChanged() {
        guard running, !checking else { return }
        checking = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self else { return }
            checking = false
            guard running else { return }
            if switching { configurationChanged() } else if mic.age > 0.5 { restartMic() }
        }
    }

    /// Switch without missing a word: the new input takes over only once it is delivering sound.
    func setEcho(_ on: Bool) {
        guard on != echo else { return }
        echo = on
        if !on { echoSince = .distantFuture }
        guard running else { if on { echoSince = Date() }; return }     // tests feed audio directly
        replace { [weak self] in                 // it didn't work: keep what does
            guard let self else { return }
            if engine == nil { restartMic() } else { echo = !on }
        }
    }

    /// Opens a new engine in the background and changes over to it. Gives up if macOS doesn't deliver one in time.
    private func replace(orElse failed: @escaping () -> Void) {
        let mic = mic, on = echo
        wanted += 1
        let mine = wanted
        switching = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, mine == wanted, switching else { return }
            wanted += 1; switching = false
            failed()
        }
        Task {
            let e = await Task.detached { Fresh(engine: try? Self.open(on, mic)) }.value.engine
            var up = false
            if let e {
                for _ in 0..<100 where mine == wanted && !up {
                    up = mic.ready(e)
                    if !up { try? await Task.sleep(for: .milliseconds(30)) }
                }
            }
            guard mine == wanted, running else { if let e { Self.close(e) }; return }     // superseded
            if let e, up { adopt(e); switching = false } else {
                if let e { Self.close(e) }
                wanted += 1; switching = false
                failed()
            }
        }
    }
    private struct Fresh: @unchecked Sendable { let engine: AVAudioEngine? }
    private var wanted = 0
    /// Changing the microphone mode can cut off sound that is already playing, so speech waits for it.
    private(set) var switching = false { didSet { if switching != oldValue { onSwitching?(switching) } } }
    var onSwitching: ((Bool) -> Void)?
    /// When echo cancelling actually took over.
    private(set) var echoSince = Date.distantFuture

    nonisolated private static func open(_ echo: Bool, _ mic: Capture) throws -> AVAudioEngine {
        let e = AVAudioEngine(), n = e.inputNode
        if echo {
            try n.setVoiceProcessingEnabled(true)
            n.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        }
        let f = n.outputFormat(forBus: 0)
        guard f.sampleRate > 0, f.channelCount > 0 else {
            throw NSError(domain: "HeyClaude", code: 2, userInfo: [NSLocalizedDescriptionKey: "No microphone found"])
        }
        tap(n, f, mic, ObjectIdentifier(e))
        e.prepare()
        do { try e.start() } catch { n.removeTap(onBus: 0); throw error }
        return e
    }
    nonisolated private static let closer = DispatchQueue(label: "close microphone", attributes: .concurrent)
    nonisolated private static func close(_ e: AVAudioEngine) {
        let old = Fresh(engine: e)
        closer.async { old.engine?.inputNode.removeTap(onBus: 0); old.engine?.stop() }
    }

    // Built outside the main actor because the tap runs on the audio thread.
    nonisolated private static func tap(_ node: AVAudioInputNode, _ f: AVAudioFormat, _ mic: Capture, _ id: ObjectIdentifier) {
        node.installTap(onBus: 0, bufferSize: 1024, format: f) { b, _ in mic.feed(b, from: id) }
    }

    func stopMic() {
        running = false; wanted += 1; switching = false
        if let engine { Self.close(engine) }
        engine = nil
        reset()
    }

    func restartMic(attempt: Int = 0) {
        guard running else { return }
        if let engine { Self.close(engine) }
        engine = nil
        replace { [weak self] in
            guard let self else { return }
            guard attempt < 10 else { onError?("Microphone unavailable. Check that one is connected."); return }
            if echo, attempt > 2 { echo = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if self.engine == nil, !self.switching { self.restartMic(attempt: attempt + 1) } }
        }
    }
    var peak = 0.0                               // diagnostics
    func takeGap() -> Double { mic.takeGap() }
    var hearing: Bool { mic.age < 0.5 }
    func stressRestart() { configurationChanged(); restartMic() }

    func feedForTesting(_ b: AVAudioPCMBuffer) { mic.feed(b) }
}

/// Holds the current utterance as 16 kHz mono and notices when someone is speaking.
final class Capture: @unchecked Sendable {
    private let lock = NSLock()
    private let out = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
    private var converter: AVAudioConverter?
    private var samples: [Float] = []
    private var voiceEnd = 0                     // sample index after the last sound; 0 = none yet
    private var sinceVoice = 0
    private var skip = 0
    private var cap: Int?  = 6 * 16000
    private var base = 0                         // samples already dropped from the front
    private var floor: Float = 0.002
    private var hot = 0
    private var loud = 0.0

    var level: Double { lock.lock(); defer { lock.unlock() }; return loud }
    var silence: Double { lock.lock(); defer { lock.unlock() }; return Double(sinceVoice) / 16000 }
    var state: (voiceEnd: Int, silence: Double) { lock.lock(); defer { lock.unlock() }; return (voiceEnd, Double(sinceVoice) / 16000) }
    var trimmed: Bool { lock.lock(); defer { lock.unlock() }; return base > 0 }
    func snapshot() -> [Float] { lock.lock(); defer { lock.unlock() }; return samples }
    func limit(_ s: Double?) { lock.lock(); cap = s.map { Int($0 * 16000) }; lock.unlock() }
    func clear(skip s: Double) {
        lock.lock(); samples = []; voiceEnd = 0; base = 0; hot = 0; skip = Int(s * 16000); lock.unlock()
    }
    func drop(_ n: Int) {
        lock.lock(); defer { lock.unlock() }
        samples.removeFirst(min(n, samples.count)); base = 0
        voiceEnd = sinceVoice < samples.count ? samples.count - sinceVoice : 0
    }

    // Two inputs overlap briefly while switching; only the chosen one is heard.
    private var source: ObjectIdentifier?
    private var alive: Set<ObjectIdentifier> = []
    private var lastFeed = 0.0, gap = 0.0
    func use(_ e: AVAudioEngine) { lock.lock(); source = ObjectIdentifier(e); alive.remove(ObjectIdentifier(e)); lastFeed = ProcessInfo.processInfo.systemUptime; lock.unlock() }
    func ready(_ e: AVAudioEngine) -> Bool { lock.lock(); defer { lock.unlock() }; return alive.contains(ObjectIdentifier(e)) }
    var age: Double { lock.lock(); defer { lock.unlock() }; return ProcessInfo.processInfo.systemUptime - lastFeed }
    func takeGap() -> Double { lock.lock(); defer { lock.unlock() }; let g = gap; gap = 0; return g }

    func feed(_ b: AVAudioPCMBuffer, from id: ObjectIdentifier? = nil) {
        lock.lock(); defer { lock.unlock() }
        if let id, id != source {
            if b.frameLength > 0, let x = b.floatChannelData?[0], (0..<Int(b.frameLength)).contains(where: { x[$0] != 0 }) { alive.insert(id) }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if lastFeed > 0 { gap = max(gap, now - lastFeed) }
        lastFeed = now
        var b = b
        if b.format.channelCount > 1, let from = b.floatChannelData, !b.format.isInterleaved,     // the first channel is the cleaned-up voice
           let one = AVAudioFormat(standardFormatWithSampleRate: b.format.sampleRate, channels: 1),
           let m = AVAudioPCMBuffer(pcmFormat: one, frameCapacity: max(b.frameLength, 1)) {
            m.frameLength = b.frameLength
            m.floatChannelData![0].update(from: from[0], count: Int(b.frameLength))
            b = m
        }
        if converter == nil || converter!.inputFormat != b.format {
            converter = AVAudioConverter(from: b.format, to: out)
        }
        guard b.frameLength > 0, let converter,
              let o = AVAudioPCMBuffer(pcmFormat: out, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * 16000 / b.format.sampleRate) + 64) else { return }
        var given = false, err: NSError?
        converter.convert(to: o, error: &err) { _, st in
            if given { st.pointee = .noDataNow; return nil }
            given = true; st.pointee = .haveData; return b
        }
        guard err == nil, o.frameLength > 0 else { return }
        var new = Array(UnsafeBufferPointer(start: o.floatChannelData![0], count: Int(o.frameLength)))
        if skip > 0 { let n = min(skip, new.count); skip -= n; new.removeFirst(n); if new.isEmpty { return } }

        var i = 0
        while i < new.count {                    // judge loudness in 20 ms steps
            let j = min(i + 320, new.count)
            var sum: Float = 0
            for k in i..<j { sum += new[k] * new[k] }
            let rms = (sum / Float(j - i)).squareRoot()
            // Follow the room's background level: down quickly, up slowly.
            floor = rms < floor ? floor * 0.9 + rms * 0.1 : min(floor * 1.0025 + 1e-7, 0.05)
            hot = rms > max(floor * 3, 0.002) ? hot + 1 : 0
            let heard = rms > floor * 2 ? min(max((log10(Double(rms)) + 2.7) / 1.9, 0), 1) : 0     // about -54...-16 dB
            loud += (heard - loud) * (heard > loud ? 0.5 : 0.12)
            samples.append(contentsOf: new[i..<j])
            if hot >= 2 { voiceEnd = base + samples.count; sinceVoice = 0 } else { sinceVoice += j - i }
            i = j
        }
        if voiceEnd == 0, samples.count > 8000 {  // keep half a second of lead-in
            samples.removeFirst(samples.count - 8000)
        } else if let cap, samples.count > cap {
            base += samples.count - cap; samples.removeFirst(samples.count - cap)
        }
    }
}
