import AppKit
import AVFoundation

/// Speaks with the voice chosen in System Settings, including Siri voices, which
/// AVSpeechSynthesizer doesn't offer to apps. The next sentence is prepared while
/// the current one plays, so there is no gap between them.
@MainActor
final class SystemVoice: NSObject, NSSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    var onFinish: (() -> Void)?                  // one sentence finished
    var onLog: ((String) -> Void)?

    private final class Item {
        let text: String
        var file: URL?, rendering = false, ready = false, again = false
        init(_ t: String) { text = t }
    }
    private var queue: [Item] = []
    private var playing = false
    private var live: NSSpeechSynthesizer?       // speaks at once when nothing is prepared
    private var renderer: NSSpeechSynthesizer?
    private var renderItem: Item?
    private var player: AVAudioPlayer?

    var silent = false                           // tests: do everything except make sound
    private var loudness: Float { silent ? 0 : volume }
    var volume: Float = 1 { didSet { player?.setVolume(loudness, fadeDuration: 0.12); live?.volume = loudness } }

    /// While held, sentences are prepared but not started.
    var held = false { didSet { if oldValue, !held { pump() } } }
    private var watchdog: Timer?, quiet = 0
    /// If the sound system drops a sentence without telling us, move on to the next one.
    private func watch() {
        guard playing else { quiet = 0; return }
        let going = player?.isPlaying ?? live?.isSpeaking ?? false
        quiet = going ? 0 : quiet + 1
        if quiet >= 3 { quiet = 0; onLog?("recovered"); live?.delegate = nil; player?.delegate = nil; finished() }
    }

    /// How much of the current sentence has been spoken, 0...1. Without a recording it goes by typical speed.
    private var liveSince = Date()
    var fraction: Double {
        guard playing, let i = queue.first else { return 0 }
        if let p = player { return p.duration > 0 ? min(p.currentTime / p.duration, 1) : 0 }
        return min(Date().timeIntervalSince(liveSince) * 15 / Double(max(i.text.count, 1)), 0.98)
    }

    func say(_ s: String) { queue.append(Item(s)); pump() }

    private var warmer: NSSpeechSynthesizer?, warmed = Date.distantPast
    func warm() {
        guard Date().timeIntervalSince(warmed) > 60, queue.isEmpty else { return }
        warmed = Date()
        warmer = NSSpeechSynthesizer(voice: nil)
        warmer?.startSpeaking("Ready.", to: FileManager.default.temporaryDirectory.appendingPathComponent("heyclaude-warm.aiff"))
    }

    func stop() {
        live?.delegate = nil; live?.stopSpeaking(); live = nil
        renderer?.delegate = nil; renderer?.stopSpeaking(); renderer = nil; renderItem = nil
        player?.delegate = nil; player?.stop(); player = nil
        for i in queue { discard(i) }
        queue = []; playing = false; watchdog?.invalidate(); watchdog = nil; quiet = 0
    }

    private func discard(_ i: Item) { if let f = i.file { try? FileManager.default.removeItem(at: f) } }

    private func pump() {
        if watchdog == nil {
            watchdog = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.watch() } }
        }
        if !playing, !held, let i = queue.first, !i.rendering {
            playing = true
            if i.ready, let f = i.file, let p = try? AVAudioPlayer(contentsOf: f) {
                onLog?("prepared: \(i.text)")
                player = p; p.delegate = self; p.volume = loudness
                if !p.play() { finished() }
            } else {
                onLog?("live: \(i.text)")
                let s = NSSpeechSynthesizer(voice: nil)
                liveSince = Date(); live = s; s?.delegate = self; if loudness < 1 { s?.volume = loudness }
                if s?.startSpeaking(i.text) != true { finished() }
            }
        }
        // Prepare the next sentence.
        if renderItem == nil, let n = queue.dropFirst(playing ? 1 : 0).first(where: { !$0.ready && !$0.rendering }) {
            let f = FileManager.default.temporaryDirectory.appendingPathComponent("heyclaude-\(UUID().uuidString).aiff")
            let s = NSSpeechSynthesizer(voice: nil)
            s?.delegate = self
            n.file = f
            if s?.startSpeaking(n.text, to: f) == true { n.rendering = true; renderItem = n; renderer = s }
        }
    }

    /// macOS now and then ends a phrase right after starting it. Say it once more.
    private var cutShort: Bool {
        guard playing, let i = queue.first, !i.again, i.text.count > 15 else { return false }
        return Date().timeIntervalSince(liveSince) < Double(i.text.count) / 17 * 0.35
    }
    private func finished() {
        guard playing, !queue.isEmpty else { return }
        discard(queue.removeFirst())
        playing = false; player = nil; live = nil; quiet = 0
        if queue.isEmpty { watchdog?.invalidate(); watchdog = nil } else { pump() }
        onFinish?()
    }

    nonisolated func speechSynthesizer(_ s: NSSpeechSynthesizer, didFinishSpeaking ok: Bool) {
        let id = ObjectIdentifier(s)
        Task { @MainActor in
            if let r = self.renderer, ObjectIdentifier(r) == id {
                self.renderItem?.rendering = false; self.renderItem?.ready = ok
                self.renderItem = nil; self.renderer = nil
                self.pump()
            } else if let l = self.live, ObjectIdentifier(l) == id {
                if self.cutShort { self.onLog?("again"); self.queue[0].again = true; self.playing = false; self.live = nil; self.pump() } else { self.finished() }
            }
        }
    }
    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully ok: Bool) {
        let id = ObjectIdentifier(p)
        Task { @MainActor in if let c = self.player, ObjectIdentifier(c) == id { self.finished() } }
    }
}
