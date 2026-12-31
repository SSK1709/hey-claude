import AppKit
import AVFoundation
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let a = Assistant()
    var overlay: Overlay!
    var item: NSStatusItem!
    var hotKey: EventHotKeyRef?

    func applicationDidFinishLaunching(_ n: Notification) {
        let d = prefs
        a.claude.model = d.string(forKey: "model") ?? "opus"
        a.claude.mode = d.string(forKey: "mode") ?? "auto"
        a.claude.screen = d.bool(forKey: "screen")
        a.speaker.muted = d.bool(forKey: "muted")
        overlay = Overlay(a)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu(); menu.delegate = self; item.menu = menu
        a.onPhase = { [weak self] p in self?.overlay.update(p); self?.icon(p) }
        icon(.starting)
        registerHotKey()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.a.listener.restartMic() }
        }
        Task { await a.start(mic: true) }
        tidyChats()
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tidyChats() } }
        RunLoop.main.add(t, forMode: .common)
    }
    func tidyChats() {
        let f = Chat.folder, keep = Set([a.claude.assistantChat].compactMap { $0 })
        Task.detached { Chat.tidy(f, keep: keep) }
    }
    func applicationWillTerminate(_ n: Notification) { a.claude.shutdown() }

    func icon(_ p: Phase) {
        let s = switch p {
        case .capturing, .followup: "waveform.circle.fill"
        case .working, .speaking: "ellipsis.circle.fill"
        case .approval, .failed: "exclamationmark.circle.fill"
        case .paused: "mic.slash"
        case .hushed: "speaker.slash.fill"
        default: "waveform"
        }
        item.button?.image = NSImage(systemSymbolName: s, accessibilityDescription: "Effie, \(p.rawValue)")
    }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, ctx in
            let me = Unmanaged<AppDelegate>.fromOpaque(ctx!).takeUnretainedValue()
            MainActor.assumeIsolated { me.a.toggle() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x48434C44, id: 1),
                            GetApplicationEventTarget(), 0, &hotKey)
    }

    // MARK: menu

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ t: String, _ s: Selector, on: Bool = false, value: String? = nil, to: NSMenu? = nil) {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: ""); i.target = self
            i.state = on ? .on : .off; i.representedObject = value; (to ?? m).addItem(i)
        }
        func sub(_ t: String) -> NSMenu { let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""); let s = NSMenu(); i.submenu = s; m.addItem(i); return s }
        let status = a.phase == .failed ? a.problem : a.phase == .paused ? "Paused, microphone off"
            : a.phase == .hushed ? "Muted. Say “Claude, unmute”"
            : a.phase == .starting ? "Starting…" : "Say \(["“Hey Claude”", Phrases.allows("claude") ? "“Claude”" : nil, Phrases.allows("yo") ? "“Yo”" : nil].compactMap { $0 }.joined(separator: ", ")) or press ⌃⌥Space"
        m.addItem(NSMenuItem(title: status, action: nil, keyEquivalent: ""))
        m.addItem(.separator())
        if a.phase != .failed && a.phase != .starting {
            add(a.phase == .paused ? "Resume Listening" : "Pause Listening (Mic Off)", #selector(pause))
        }
        if a.phase != .paused { add("Mute Mode", #selector(hush), on: a.hushed) }
        add("New Conversation", #selector(fresh))
        add("Past Conversations…", #selector(chats))
        m.addItem(.separator())
        let code = sub(a.project.map { "Claude Code Mode: \($0.name)" } ?? "Claude Code Mode")
        add("Off (Assistant)", #selector(setProject), on: a.project == nil, value: "", to: code)
        code.addItem(.separator())
        for p in Project.all { add(p.name, #selector(setProject), on: a.project == p, value: p.url.path, to: code) }
        code.addItem(.separator())
        add("New Project…", #selector(createProject), to: code)
        add("Other Folder…", #selector(pickProject), to: code)
        let wake = sub("Wake Words")
        wake.addItem(NSMenuItem(title: "“Hey Claude”, “Hi Claude”, “Yo Claude”, “Good morning Claude”…", action: nil, keyEquivalent: ""))
        add("“Claude” on its own", #selector(toggleWake), on: Phrases.allows("claude"), value: "claude", to: wake)
        add("“Yo” on its own", #selector(toggleWake), on: Phrases.allows("yo"), value: "yo", to: wake)
        let model = sub("Model")
        for (t, v) in [("Opus (best)", "opus"), ("Sonnet", "sonnet"), ("Haiku (lightest)", "haiku")] { add(t, #selector(setModel), on: a.claude.model == v, value: v, to: model) }
        let mode = sub("Permissions")
        for (t, v) in [("Auto: ask about risky actions", "auto"), ("Ask before every change", "manual")] { add(t, #selector(setMode), on: a.claude.mode == v, value: v, to: mode) }
        add("Use the Screen When Needed", #selector(useScreen), on: a.claude.screen)
        if a.claude.screen, !Screen.permitted { add("Allow Screen Access…", #selector(allowScreen)) }
        let voice = sub("Voice")
        add("System Voice (Siri, if selected)", #selector(setVoice), on: Speaker.usesSystem, value: "system", to: voice)
        voice.addItem(.separator())
        for v in Speaker.voices.prefix(30) {
            let q = v.quality == .premium ? " (Premium)" : v.quality == .enhanced ? " (Enhanced)" : ""
            add(v.name + q, #selector(setVoice), on: !Speaker.usesSystem && v.identifier == Speaker.voice?.identifier, value: v.identifier, to: voice)
        }
        voice.addItem(.separator())
        add("Change System Voice…", #selector(voices), to: voice)
        let colors = sub("Colors")
        add("Lava Rivers", #selector(setLook), on: !Fluid.swirls, value: "lava", to: colors)
        add("Swirls", #selector(setLook), on: Fluid.swirls, value: "swirls", to: colors)
        add("Speak Replies", #selector(mute), on: !a.speaker.muted)
        add("Keep Listening After Replies", #selector(follow), on: a.followUps)
        add("Interrupt by Talking", #selector(talkOver), on: a.talkOver)
        add("Open at Login", #selector(login), on: SMAppService.mainApp.status == .enabled)
        m.addItem(.separator())
        add("Quit Effie", #selector(quit))
    }
    @objc func pause() { a.setPaused(a.phase != .paused) }
    @objc func hush() { if a.hushed { a.unmute() } else { a.hush() } }
    @objc func fresh() { a.newConversation() }
    @objc func chats() { ChatsWindow.show(folder: Chat.folder, current: a.claude.assistantChat) { [weak self] in self?.a.resume($0) } }
    @objc func setProject(_ i: NSMenuItem) {
        let path = i.representedObject as! String
        a.setProject(path.isEmpty ? nil : Project(url: URL(fileURLWithPath: path)))
    }
    @objc func pickProject() {
        let o = NSOpenPanel()
        o.canChooseDirectories = true; o.canChooseFiles = false
        o.message = "Choose a folder you trust. Claude Code will be able to run and edit what's in it."
        NSApp.activate()
        guard o.runModal() == .OK, let u = o.url else { return }
        Project.remember(Project(url: u))
        a.setProject(Project(url: u))
    }
    @objc func createProject() {
        let s = NSSavePanel()
        s.title = "New Project"; s.message = "Name the new project and choose where its folder goes."
        s.nameFieldLabel = "Name:"; s.nameFieldStringValue = "new-project"; s.prompt = "Create"
        s.directoryURL = Project.parent; s.canCreateDirectories = true
        NSApp.activate()
        guard s.runModal() == .OK, let u = s.url else { return }
        // Never replaces anything, even if the panel offered to.
        do { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: false); a.open(new: Project(url: u), called: u.lastPathComponent) }
        catch { NSAlert(error: error).runModal() }
    }
    @objc func toggleWake(_ i: NSMenuItem) { let w = i.representedObject as! String; prefs.set(!Phrases.allows(w), forKey: "wake-" + w) }
    @objc func setModel(_ i: NSMenuItem) { a.claude.model = i.representedObject as! String; prefs.set(a.claude.model, forKey: "model"); a.reconfigure() }
    @objc func setMode(_ i: NSMenuItem) { a.claude.mode = i.representedObject as! String; prefs.set(a.claude.mode, forKey: "mode"); a.reconfigure() }
    @objc func useScreen() {
        if !a.claude.screen {
            let q = NSAlert()
            q.messageText = "Let Effie see and use your screen?"
            q.informativeText = "When a task can't be done another way, Claude can look at your screen, click and type. Pictures of the whole display go to Claude, including anything private that is visible. Effie leaves out password managers, asks before sending, buying or deleting, and waits while you use the mouse.\n\nmacOS will ask you to allow Screen Recording and Accessibility."
            q.addButton(withTitle: "Turn On"); q.addButton(withTitle: "Cancel")
            NSApp.activate()
            guard q.runModal() == .alertFirstButtonReturn else { return }
        }
        a.claude.screen.toggle(); prefs.set(a.claude.screen, forKey: "screen"); a.reconfigure()
        if a.claude.screen { allowScreen() }
    }
    @objc func allowScreen() { Screen.requestPermissions() }
    @objc func setVoice(_ i: NSMenuItem) { prefs.set(i.representedObject as! String, forKey: "voice"); if a.phase == .idle { a.speaker.say("Hi, this is how I sound.") } }
    @objc func setLook(_ i: NSMenuItem) { Fluid.swirls = i.representedObject as! String == "swirls" }
    @objc func voices() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent")!) }
    @objc func mute() { a.speaker.muted.toggle(); if a.speaker.muted { a.speaker.stop() }; prefs.set(a.speaker.muted, forKey: "muted") }
    @objc func follow() { a.followUps.toggle() }
    @objc func talkOver() { a.talkOver.toggle() }
    @objc func login() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } }
        catch { let al = NSAlert(error: error); al.runModal() }
    }
    @objc func quit() { NSApp.terminate(nil) }
}

/// Plays recorded speech through the real pipeline: `--sim idle:a.wav followup:b.wav approval:yes.wav`
@MainActor
enum Simulator {
    static func run(_ steps: [String]) {
        Chat.tidy(Chat.folder, olderThan: 3600)      // earlier tests' conversations; others may be running now
        let a = Assistant()
        a.verbose = true; a.speaker.muted = !CommandLine.arguments.contains("--speak")
        a.speaker.system.silent = CommandLine.arguments.contains("--silent"); a.speaker.system.onLog = { a.log("voice", $0) }
        if CommandLine.arguments.contains("--raw") { a.listener.onPass = { a.log("pass", String(format: "%.1fs audio in %.0fms", $0, $1 * 1000)) } }
        let args = CommandLine.arguments
        a.claude.model = args.contains("--haiku") ? "haiku" : "opus"
        a.claude.mode = args.contains("--manual") ? "manual" : "auto"
        a.claude.screen = args.contains("--screen")
        let overlay = CommandLine.arguments.contains("--overlay") ? Overlay(a) : nil
        a.onPhase = { overlay?.update($0) }
        let noise: Float = CommandLine.arguments.contains("--noise") ? 0.02 : 0.0005
        Task {
            await a.start(mic: false)
            let rate = 16000.0, f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
            var left = steps, clip: AVAudioPCMBuffer?, pos = 0, ended = 0.0
            let start = Date(); var fed = 0
            while true {
                let n = 1600
                if a.phase == .idle, clip == nil, let s = left.first, s == "badsession" { left.removeFirst(); a.project?.session = UUID().uuidString.lowercased(); let p = a.project; a.setProject(nil); a.setProject(p) }
                if a.phase == .idle, clip == nil, let s = left.first, s.hasPrefix("resume=") {       // part of what was first said
                    left.removeFirst()
                    if let c = Chat.all(in: Chat.folder).first(where: { $0.title.contains(s.dropFirst(7)) }) { a.resume(c) } else { print("no such chat") }
                }
                let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 1600)!; b.frameLength = 1600
                for i in 0..<n { b.floatChannelData![0][i] = Float.random(in: -noise...noise) }
                if clip == nil, let s = left.first {
                    let p = s.split(separator: ":", maxSplits: 1).map(String.init)
                    if a.phase.rawValue == p[0], Phrases.words(a.heard).isEmpty || p[0] != "followup", a.listener.silence > 0.9 || p[0] == "approval", Date().timeIntervalSince(a.since) > 0.4, Date().timeIntervalSince(start) - ended > 0.6 {
                        left.removeFirst(); clip = load(p[1], f); pos = 0; a.log("play", p[1])
                    }
                }
                if let c = clip {
                    let m = min(n, Int(c.frameLength) - pos)
                    for i in 0..<m { b.floatChannelData![0][i] += c.floatChannelData![0][pos + i] }
                    pos += m
                    if pos >= Int(c.frameLength) { clip = nil; ended = Date().timeIntervalSince(start); a.log("clip-end", "") }
                }
                a.listener.feedForTesting(b); fed += 1
                let t = Date().timeIntervalSince(start)
                if clip == nil, left.isEmpty, a.phase == .idle || a.phase == .hushed, t - ended > 3 { print("SIM OK"); break }
                if t > (CommandLine.arguments.contains("--long") ? 90 : 60) { print("SIM TIMEOUT in \(a.phase.rawValue), left \(left)"); break }
                let ahead = Double(fed) * 0.1 - t
                if ahead > 0 { try? await Task.sleep(for: .seconds(ahead)) }
            }
            prefs.removePersistentDomain(forName: "local.heyclaude.test\(getpid())")
            a.claude.shutdown(); exit(0)
        }
    }
    static func load(_ path: String, _ f: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: URL(fileURLWithPath: path)),
              let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { print("cannot read", path); return nil }
        try? file.read(into: b)
        precondition(file.processingFormat.sampleRate == f.sampleRate, "clips must be 16 kHz mono")
        return b
    }
}

/// Held by the one real Effie for as long as it runs; tests don't take it.
enum OnlyCopy {
    @MainActor static func claim() -> Bool {
        let f = open(ClaudeSession.workspace.deletingLastPathComponent().appendingPathComponent("running").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard f >= 0 else { return true }
        for _ in 0..<120 {      // an Effie that is just closing may need a moment
            if flock(f, LOCK_EX | LOCK_NB) == 0 { return true }
            usleep(100_000)
        }
        return false
    }
}

signal(SIGPIPE, SIG_IGN)
if CommandLine.arguments.contains("--screen-server") { MainActor.assumeIsolated { Screen.serve() } }
if let i = CommandLine.arguments.firstIndex(of: "--photo") {
    guard i + 1 < CommandLine.arguments.count else { print("Usage: --photo <new file>.jpg"); exit(2) }
    let file = URL(fileURLWithPath: (CommandLine.arguments[i + 1] as NSString).expandingTildeInPath)
    Task {
        do { try await Photo.take(to: file); print("Saved \(file.path)"); exit(0) }
        catch { print("No photo: \((error as? Photo.Problem)?.text ?? error.localizedDescription)"); exit(1) }
    }
    dispatchMain()
}
if CommandLine.arguments.contains("--mic-stress") {     // switch and restart the microphone over and over; does the app ever hang?
    let beat = Beat()
    Thread.detachNewThread {
        while true {
            Thread.sleep(forTimeInterval: 0.25)
            let stuck = beat.age
            if stuck > 6 { print("FROZEN after \(beat.rounds) rounds"); fflush(stdout); exit(1) }
        }
    }
    let app = NSApplication.shared
    Task { @MainActor in
        let l = Listener(), start = Date()
        l.onError = { print("error", $0) }
        try? await l.prepare(); try? l.startMic()
        let ticker = Task { @MainActor in while true { beat.hit(); try? await Task.sleep(for: .milliseconds(50)) } }
        while Date().timeIntervalSince(start) < 45 {
            l.setEcho(beat.rounds % 2 == 0)
            try? await Task.sleep(for: .milliseconds(Int.random(in: 200...1500)))
            // A real notice arrives on the engine's own thread at the same moment as a restart.
            l.stressRestart()
            try? await Task.sleep(for: .milliseconds(Int.random(in: 100...900)))
            beat.next()
        }
        try? await Task.sleep(for: .seconds(4)); _ = l.takeGap(); try? await Task.sleep(for: .seconds(1))
        print("OK \(beat.rounds) rounds, longest pause of the app \(Int(beat.worst * 1000)) ms, sound still arriving: \(l.hearing)")
        ticker.cancel(); fflush(stdout); exit(0)
    }
    app.run()
}
if let i = CommandLine.arguments.firstIndex(of: "--chats"), i + 1 < CommandLine.arguments.count {     // <folder> [chat to keep]: tidy it, then list it
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    print("deleted", Chat.tidy(dir, keep: Set(CommandLine.arguments.dropFirst(i + 2))))
    for c in Chat.all(in: dir) { print(c.id.prefix(8), c.title); for l in c.read() { print("  ", l.mine ? "you:" : "effie:", l.text.replacingOccurrences(of: "\n", with: "/")) } }
    exit(0)
}
if CommandLine.arguments.contains("--goodbyes") {   // "wanted|what Claude last said|remark"
    var bad = 0
    while let l = readLine() {
        let p = l.components(separatedBy: "|"); guard p.count == 3 else { continue }
        let got = Phrases.goodbye(p[2], after: p[1]).map { "\($0)" } ?? "no"
        if got != p[0] { bad += 1; print("WRONG \(got)  \(l)") }
    }
    print("\(bad) wrong"); exit(bad == 0 ? 0 : 1)
}
if CommandLine.arguments.contains("--looks") {     // "wanted|remark"
    var bad = 0
    while let l = readLine() {
        let p = l.components(separatedBy: "|"); guard p.count == 2 else { continue }
        let got = Phrases.look(p[1]).map { "\($0)" } ?? "no"
        if got != p[0] { bad += 1; print("WRONG \(got)  \(l)") }
    }
    print("\(bad) wrong"); exit(bad == 0 ? 0 : 1)
}
if CommandLine.arguments.contains("--mutes") {     // "mute|unmute|no", then the remark; "unmute" lines are read as if muted
    var bad = 0
    while let l = readLine() {
        let p = l.components(separatedBy: "|"); guard p.count == 2 else { continue }
        let m = Phrases.mutes(p[1]), u = Phrases.unmutes(p[1], settled: true), got = m && u ? "both" : m ? "mute" : u ? "unmute" : "no"
        if got != p[0] { bad += 1; print("WRONG \(got)  \(l)") }
    }
    print("\(bad) wrong"); exit(bad == 0 ? 0 : 1)
}
if CommandLine.arguments.contains("--phrases") {     // each input line -> how it would be understood
    while let l = readLine() {
        let m = Phrases.mode(l, coding: true)
        var out = m.map { "\($0)" } ?? "-"
        if case .code(let n?) = m { out += " => " + (Project.match(n)?.name ?? "LIST") }
        print(out.padding(toLength: 62, withPad: " ", startingAt: 0), l)
    }
    exit(0)
}
/// Steps through the window's states without microphone or Claude: `--ui listen,work,reply`
@MainActor
enum Gallery {
    static func run(_ names: [String]) {
        let a = Assistant(), o = Overlay(a)
        a.speaker.muted = true
        a.onPhase = { o.update($0) }
        a.listener.testLevel = { let t = Date().timeIntervalSinceReferenceDate; return a.phase == .capturing ? max(0, 0.45 + 0.4 * sin(t * 9) * sin(t * 2.3)) : 0 }
        let maple = Project(url: URL(fileURLWithPath: "/tmp/maple"))
        let list = ["Almanac", "beacon", "Coffee Dashboard Source", "maple", "quokka", "sundial-os"].map { Project(url: URL(fileURLWithPath: "/tmp/" + $0)) }
        if let b = CommandLine.arguments.first(where: { $0.hasPrefix("--backdrop=") })?.dropFirst(11), let v = NSScreen.main?.visibleFrame {
            let w = NSWindow(contentRect: CGRect(x: v.midX - 280, y: v.maxY - 480, width: 560, height: 480), styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .floating
            let photo = LinearGradient(colors: [.blue, .teal, .green, .yellow], startPoint: .topLeading, endPoint: .bottomTrailing)
            w.contentView = NSHostingView(rootView: ZStack(alignment: .topLeading) {
                if b == "photo" { photo } else { b == "light" ? Color.white : Color(white: 0.11) }
                if b != "plain" { Text(String(repeating: "The quick brown fox jumps over the lazy dog. ", count: 40)).padding().foregroundStyle(b == "light" ? .black : .white) }
            })
            w.orderFrontRegardless(); objc_setAssociatedObject(NSApp!, "backdrop", w, .OBJC_ASSOCIATION_RETAIN)
        }
        Fluid.swirls = CommandLine.arguments.contains("--swirls")
        if CommandLine.arguments.contains("--palettes") {        // hold each palette for a second
            Tide.fixed = 0; let t0 = Date()
            let t = Timer(timeInterval: 0.1, repeats: true) { _ in Tide.fixed = Double(max(0, Int(Date().timeIntervalSince(t0) - 1.5))) }
            RunLoop.main.add(t, forMode: .common)
        }
        let step = CommandLine.arguments.first { $0.hasPrefix("--step=") }.flatMap { Double($0.dropFirst(7)) } ?? 2.5
        func go(_ s: String) {
            let ask = "What should I cook tonight with chicken, rice, and a lemon?"
            switch s {
            case "listen": a.preview(.capturing)
            case "heard": a.preview(.capturing, heard: ask)
            case "work": a.preview(.working, heard: ask)
            case "reply": a.preview(.speaking, heard: ask, reply: "Lemon chicken and rice in one pan. Brown the chicken, toast the rice in the same oil, then add stock and lemon and cover for eighteen minutes. Want the full recipe?")
            case "idle": a.preview(.followup)
            case "page1", "page2", "all", "all-idle":
                let l = ["Coffee's story begins in Ethiopia, where legend says a goatherd named Kaldi saw his goats dancing after they ate some red berries.",
                         "The first solid evidence of people brewing it comes from Yemen in the fourteen hundreds, where Sufi monks drank it to stay awake through their night prayers.",
                         "From there it spread across the Middle East, and coffeehouses in cities like Cairo and Istanbul became lively places to talk, play chess and hear the news.",
                         "Coffee reached Europe by the sixteen hundreds, and London's coffeehouses got so popular that King Charles the Second tried to ban them.",
                         "The Dutch and French then carried plants to Asia and the Caribbean, and coffee became a huge colonial crop, much of it grown with enslaved labor.",
                         "Brazil took over as the world's biggest producer in the eighteen hundreds, and it still holds that spot today.",
                         "The twentieth century brought instant coffee, espresso machines and big chains, which helped make it one of the most popular drinks on Earth."]
                if s != "page2" && s != "all-idle" { a.preview(.speaking, heard: "Tell me about the history of coffee.", reply: l.joined(separator: " ")) }
                if s == "all-idle" { a.preview(.idle, heard: "Tell me about the history of coffee.", reply: l.joined(separator: " ")) }
                a.previewPage(s == "page2" ? 1 : s == "all" ? 4 : 0, of: l); if s.hasPrefix("all") { a.expanded = true }
            case "long1", "long4":
                let l = (1...26).map { "Sentence number \($0) is here to make this reply far too long for the window." }
                if s == "long1" { a.preview(.speaking, heard: "Say something long.", reply: l.joined(separator: " ")) }
                a.previewPage(s == "long1" ? 0 : 4, of: l); a.expanded = true
            case "click-all": o.press(x: 353, fromBottom: 21)
            case "ready": a.preview(.followup, project: maple)
            case "ready-long": a.preview(.followup, project: list[2])
            case "choose": a.preview(.followup, reply: "Which project? Say its number.", choices: list)
            case "code": a.preview(.working, heard: "The total is off by one. Fix it and run a quick check.", activity: "Editing cart.py", project: maple)
            case "mini": a.preview(.working, activity: "Editing cart.py", project: maple); DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { o.stage.mini = true }
            case "approve": a.preview(.approval, heard: "Clear out the old builds", project: maple, approvals: [Approval(id: "x", tool: "Bash", summary: "Run a command that deletes files", detail: "rm -rf build/old dist/2025-*", inputJSON: Data())])
            case "click-new": o.press(x: 120, fromBottom: 27)
            case "click-code": o.press(x: 339, fromTop: 24)
            case "click-assistant": o.press(x: 294, fromTop: 24)
            case "muted": a.preview(.hushed)
            case "chats": ChatsWindow.show(folder: CommandLine.arguments.first { $0.hasPrefix("--chats-in=") }.map { URL(fileURLWithPath: String($0.dropFirst(11))) } ?? Chat.folder, current: nil) { print("resume", $0.id); fflush(stdout) }
            case "fail": a.preview(.failed, problem: "Microphone access is off. Turn it on in System Settings, Privacy & Security, Microphone, then reopen Effie.")
            default: a.preview(.idle)
            }
            print(Date().timeIntervalSince1970, s, a.phase, a.choices.count, a.project?.name ?? "-"); fflush(stdout)
        }
        for (i, n) in names.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + Double(i) * step) { go(n) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + Double(names.count) * step) { exit(0) }
    }
}

/// Diagnostics: switches the microphone between plain and echo-cancelled while it runs, with Claude's voice playing,
/// and prints anything the app would think the user said.
@MainActor
enum EchoTest {
    static func run(_ dir: String) {
        Task {
            let l = Listener()
            try! await l.prepare()
            l.onChange = { print(String(format: "%.2f HEARD", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)), l.text); fflush(stdout) }
            l.keepAll = true; l.alert = true
            let t = Timer(timeInterval: 0.04, repeats: true) { _ in MainActor.assumeIsolated { l.poll() } }
            RunLoop.main.add(t, forMode: .common)
            try! l.startMic()
            @MainActor func stamp(_ s: String) { print(String(format: "%.2f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)), s, String(format: "largest gap in audio %.0f ms", l.takeGap() * 1000)); fflush(stdout) }
            try? await Task.sleep(for: .seconds(1)); stamp("plain")
            for round in 0..<2 {
                l.setEcho(true); try? await Task.sleep(for: .seconds(1.2)); stamp("switched to echo cancelling")
                let v = SystemVoice(); var done = false
                v.onFinish = { done = true }
                l.reset(); l.peak = 0
                v.say(round == 0 ? "The largest planet in the solar system is Jupiter, and it has dozens of moons, some of them bigger than Mercury."
                                 : "You could roast it with lemon and garlic. Yes, that works well, and it only takes forty minutes in a hot oven.")
                while !done { try? await Task.sleep(for: .seconds(0.02)); l.peak = max(l.peak, l.level) }
                stamp("voice done, heard: [\(l.text)] peak level \(String(format: "%.2f", l.peak))")
                l.setEcho(false); try? await Task.sleep(for: .seconds(1.2)); stamp("back to plain"); l.reset()
            }
            print("END"); exit(0)
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    if let i = CommandLine.arguments.firstIndex(of: "--sim") {
        Simulator.run(CommandLine.arguments[(i + 1)...].filter { !$0.hasPrefix("--") })
        app.run()
    } else if let i = CommandLine.arguments.firstIndex(of: "--live"), i + 1 < CommandLine.arguments.count {
        // Real microphone and speakers; the question comes as text. Shows whether Claude's own voice interrupts it.
        let a = Assistant(); a.verbose = true; a.claude.model = "opus"; a.claude.mode = "auto"
        a.speaker.system.onLog = { a.log("voice", $0) }
        Task {
            await a.start(mic: true)
            try? await Task.sleep(for: .seconds(3))
            a.ask(CommandLine.arguments[i + 1])
            let t = Date()
            while a.phase != .idle, Date().timeIntervalSince(t) < 55 { try? await Task.sleep(for: .seconds(0.2)) }
            try? await Task.sleep(for: .seconds(12)); a.log("END", "echo \(a.listener.echo)"); a.claude.shutdown(); exit(0)
        }
        app.run()
    } else if let i = CommandLine.arguments.firstIndex(of: "--echo-test"), i + 1 < CommandLine.arguments.count {
        EchoTest.run(CommandLine.arguments[i + 1]); app.run()
    } else if let i = CommandLine.arguments.firstIndex(of: "--ui"), i + 1 < CommandLine.arguments.count {
        Gallery.run(CommandLine.arguments[i + 1].split(separator: ",").map(String.init))
        app.run()
    } else {
        // Two copies would both listen and both answer.
        if let odd = CommandLine.arguments.dropFirst().first(where: { $0.hasPrefix("--") }) { print("Unknown option \(odd)"); exit(2) }
        guard OnlyCopy.claim() else { print("Effie is already running."); exit(0) }
        let d = AppDelegate(); app.delegate = d
        withExtendedLifetime(d) { app.run() }
    }
}
