import AppKit
import AVFoundation
import SwiftUI

enum Phase: String { case starting, idle, capturing, followup, working, speaking, approval, paused, failed, hushed = "muted" }

@MainActor
final class Assistant: ObservableObject {
    @Published private(set) var phase: Phase = .starting { didSet { if phase != oldValue { since = Date(); plainAt = phase == .idle || phase == .hushed ? Date().addingTimeInterval(10) : nil; if phase != .speaking { speaker.ducked = false; loudSince = nil }; listener.keepAll = phase == .capturing || phase == .followup; listener.alert = phase != .idle && phase != .hushed; log("phase", phase.rawValue); onPhase?(phase) } } }
    @Published var heard = ""
    @Published var reply = ""
    @Published var activity = ""
    @Published private(set) var captions = Captions()      // the reply in passages, and the one being read
    @Published private(set) var page = 0
    @Published private(set) var progress = 0.0
    /// The whole reply is on screen. It then stays there until closed.
    @Published var expanded = false { didSet { if expanded != oldValue { log("view", expanded ? "all" : "passage"); onPhase?(phase) } } }
    private var unread = ""                                 // what a wake phrase cut off, in case they only wanted to see the text
    @Published var approvals: [Approval] = []
    @Published var problem = ""
    @Published private(set) var project: Project?      // set in Claude Code mode
    @Published var choices: [Project] = []             // numbered list on screen
    @Published private(set) var naming = false         // waiting for a new project's name
    private var idea: String?                           // what the new project should do, if they said so
    private var justMade: Project?                      // can still be renamed if its name was misheard
    private var askedAgain = false
    private var awake: NSObjectProtocol?

    var onScreen: (() -> Void)?
    let listener = Listener(), claude = ClaudeSession(), speaker = Speaker()
    var onPhase: ((Phase) -> Void)?
    var verbose = false
    private(set) var since = Date()
    private var woken = false          // inside a request that began with the wake phrase
    private var wakeCount = 2           // how many words the wake phrase took
    private var single = false          // woken by "Claude" or "Yo" alone
    private var unsure = false          // that word was heard mid-sentence and could still turn out wrong
    private var prefix = ""             // already-sent words the user is still adding to
    private var acted = false           // Claude has started using tools for this request
    private var bargedIn = false       // the user spoke over a reply
    private var turnDone = true
    private var sentAt = Date(), sawFirst = false
    private var timer: Timer?
    // A request goes to Claude at the first pause. Its answer is held back until the user is clearly done,
    // and dropped if they keep talking.
    private var early: String?
    private var held: [() -> Void] = []
    private var retracted = 0                           // early sends dropped during this request

    /// Talking over a reply interrupts it.
    var talkOver: Bool {
        get { prefs.object(forKey: "talkOver") as? Bool ?? true }
        set { prefs.set(newValue, forKey: "talkOver"); if !newValue { listener.setEcho(false) } }
    }
    private var ownWords = 0                    // of Claude's voice at the start of the transcript
    private var loudSince: Date?
    private var plainAt: Date?                  // when to go back to the ordinary microphone

    var followUps: Bool {
        get { prefs.object(forKey: "followUps") as? Bool ?? true }
        set { prefs.set(newValue, forKey: "followUps") }
    }

    /// Mute mode: hears only "Claude, unmute". Kept when the app is reopened.
    private(set) var hushed: Bool {
        get { prefs.bool(forKey: "hushed") }
        set { prefs.set(newValue, forKey: "hushed") }
    }
    private var missed = false                  // work was finished while muted
    private var resting: Phase { hushed ? .hushed : .idle }

    func log(_ k: String, _ v: String) {
        if verbose { print(String(format: "%.2f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)), k, v); fflush(stdout) }
    }

    func start(mic: Bool) async {
        wire()
        speaker.warm()
        claude.start()                       // warm up so the first request is quick
        do {
            try await listener.prepare()
            if mic {
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    fail("Microphone access is off. Turn it on in System Settings, Privacy & Security, Microphone, then reopen Effie."); return
                }
                try listener.startMic()
            }
            phase = resting
        } catch { fail(error.localizedDescription) }
        let t = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func fail(_ s: String) { problem = s; phase = .failed }

    private func wire() {
        listener.onChange = { [weak self] in self?.heardSomething() }
        listener.onSwitching = { [weak self] on in self?.log("mic", on ? "switching" : "ready, echo \(self?.listener.echo == true)"); self?.speaker.system.held = on }
        listener.onError = { [weak self] in self?.fail($0) }
        claude.gate = { [weak self] f in
            guard let self, early != nil else { f(); return }
            held.append(f)
        }
        speaker.onSentence = { [weak self] in
            guard let self else { return }
            captions = Captions(speaker.sentences); follow()
            if speaker.muted, captions.pages.count > 1 { expanded = true }      // nothing is read out, so show it all
        }
        claude.onStart = { [weak self] in
            guard let self else { return }
            turnDone = false
            if phase == .idle || phase == .followup { phase = .working }
        }
        claude.onText = { [weak self] t in
            guard let self else { return }
            if !sawFirst { sawFirst = true; log("first-text", String(format: "%.2fs", Date().timeIntervalSince(sentAt))) }
            reply += t; activity = ""
            // Don't talk over the user or a pending approval question.
            if phase == .capturing, bargedIn { unread += t }
            guard phase == .working || phase == .speaking else { return }
            speaker.stream(t)
            if speaker.speaking { phase = .speaking }
        }
        claude.onBlockEnd = { [weak self] in
            guard let self, phase == .working || phase == .speaking else { return }
            speaker.flush(); if speaker.speaking { phase = .speaking }
            if !reply.isEmpty, !reply.hasSuffix("\n") { reply += "\n" }
        }
        claude.onActivity = { [weak self] in self?.activity = $0; self?.acted = true; self?.log("tool", $0) }
        claude.onScreen = { [weak self] in self?.onScreen?() }
        claude.onApproval = { [weak self] a in
            guard let self else { return }
            log("approval", a.summary)
            approvals.append(a)
            if approvals.count == 1, !hushed { askApproval() }
        }
        claude.onApprovalCancelled = { [weak self] id in
            guard let self else { return }
            let first = approvals.first?.id == id
            approvals.removeAll { $0.id == id }
            if first, !hushed { nextApproval() }
        }
        claude.onDone = { [weak self] err in
            guard let self else { return }
            if hushed, !turnDone, acted { missed = true }      // a plain answer that was silenced isn't news
            turnDone = true; activity = ""; approvals = []
            if let w = awake { ProcessInfo.processInfo.endActivity(w); awake = nil }
            log("done", err ?? reply.trimmingCharacters(in: .whitespacesAndNewlines))
            if let err { reply = err; if phase != .capturing, !hushed { speaker.say(err) } }
            guard phase == .working || phase == .speaking || phase == .approval else { return }
            if speaker.speaking { phase = .speaking } else { finishTurn() }
        }
        speaker.onIdle = { [weak self] in
            guard let self else { return }
            if phase == .speaking, listener.echo,
               Phrases.interrupts(Phrases.overTalk(listener.text, saying: speaker.recent).rest) || listener.silence < 0.3 {
                if turnDone { finishTurn(keep: true) } else { phase = .working }     // the user has already started talking
                return
            }
            if phase == .approval { listener.reset(after: 0.25); since = Date(); return }
            guard phase == .speaking else { return }
            if turnDone { finishTurn() } else { phase = .working; listener.reset(after: 0.25) }
        }
    }

    private func finishTurn(keep: Bool = false) {
        // Only audio that may contain our own voice is thrown away.
        if phase == .speaking, !keep { listener.reset(after: listener.echo ? 0.05 : 0.25) }
        woken = false; prefix = ""; ownWords = 0; heard = phase == .speaking ? "" : listener.text
        if keep {
            let own = Phrases.overTalk(listener.text, saying: speaker.recent).own
            ownWords = own >= 2 ? own : 0; heard = Phrases.drop(ownWords, from: listener.text)
        }
        phase = followUps || naming || !choices.isEmpty ? .followup : .idle
    }

    private func askApproval() {
        guard let a = approvals.first else { return }
        speaker.flush()
        listener.reset()
        phase = .approval
        speaker.say("I need your OK. \(a.summary). Yes or no?")
        if !speaker.speaking { listener.reset() }
        NSSound(named: "Ping")?.play()
    }
    private func nextApproval() {
        if !approvals.isEmpty { askApproval(); return }
        listener.reset(after: 0.1)
        if phase == .approval { phase = .working }
    }
    func resolve(_ allow: Bool, by source: String = "button") {
        guard let a = approvals.first else { return }
        log("answer", (allow ? "allow" : "deny") + " by " + source)
        approvals.removeFirst()
        speaker.stop()
        claude.answer(a, allow: allow)
        nextApproval()
    }

    // MARK: hearing

    /// Words that only the app acts on, or that depend on what is on screen, never go out early.
    private func sendEarly(_ text: String) {
        guard early == nil, retracted < 2, !naming, choices.isEmpty, approvals.isEmpty, !claude.busy, turnDone,
              justMade == nil || Phrases.correctedName(text) == nil,
              !Phrases.isStop(text), !Phrases.mutes(text), !Phrases.mutes(listener.text), !Phrases.unmutes("Claude " + text, settled: true),
              Phrases.goodbye(text) == nil, look(text) == nil, Phrases.mode(text, coding: project != nil) == nil else { return }
        log("early", text)
        early = text; held = []
        claude.send(text)
    }
    private func dropEarly() {
        guard early != nil else { return }
        log("early-drop", "")
        early = nil; held = []; retracted += 1
        claude.interrupt()
    }
    private func look(_ text: String) -> Phrases.Look? {
        guard !reply.isEmpty, !naming, choices.isEmpty, let l = Phrases.look(text), l == .expand || expanded else { return nil }
        return l
    }
    private func show(_ l: Phrases.Look) {
        dropEarly()
        let rest = bargedIn ? unread : ""
        listener.reset(); heard = ""; woken = false; prefix = ""; ownWords = 0; unsure = false; bargedIn = false; unread = ""; retracted = 0
        expanded = l == .expand
        if rest.rangeOfCharacter(from: .alphanumerics) != nil, l != .close {        // carry on reading
            phase = .speaking
            speaker.stream(rest); if turnDone { speaker.flush() }
            if !speaker.speaking { phase = .working }
        } else if !turnDone { phase = .working } else if l == .close { toIdle() } else {
            phase = followUps ? .followup : .idle; since = Date()
        }
    }
    /// Keeps the passage on screen in step with the voice.
    private func follow() {
        let at = speaker.position, p = captions.page(at: at)
        guard captions.pages.indices.contains(p) else { page = 0; return }       // a new request has cleared the old reply
        if p != page { page = p; log("page", "\(p + 1)/\(captions.pages.count) \(captions.pages[p].prefix(40))") }
        let f = at / Double(max(speaker.length, 1))
        if expanded, abs(f - progress) > 0.004 { progress = f }
    }
    private func goodbye(_ text: String) -> Phrases.Goodbye? { Phrases.goodbye(text, after: reply) }
    /// Short commands that can't be the start of something longer are acted on at once.
    private func definite(_ text: String) -> Bool {
        if goodbye(text) == .clear || look(text) != nil { return true }
        if naming { return false }
        if Phrases.isStop(text) { return true }
        if !choices.isEmpty { return Phrases.number(text) != nil }
        switch Phrases.mode(text, coding: project != nil) {
        case .assistant, .desktop: return true
        case .code(let n?): return Project.match(n) != nil
        default: return false
        }
    }

    /// A lone "Yo" is easily misheard as "Yeah". The recognizer's next guess counts too, but only for waking up: a "yeah" in conversation stays one.
    private func afterSingle(_ t: String) -> String? {
        Phrases.afterSingleWake(t) ?? (phase == .idle || phase == .capturing && woken && single ? listener.yoText.flatMap(Phrases.afterSingleWake) : nil)
    }
    /// What follows the wake phrase, or nil if there isn't one.
    private func wake(_ t: String) -> (rest: String, single: Bool)? {
        if let r = Phrases.afterWake(t) { return (r, false) }
        // While Claude talks, its own "you…" could pass for "yo", so only full phrases count then.
        guard phase != .speaking, !listener.trimmed, let r = afterSingle(t) else { return nil }
        // First guesses at short words are often wrong ("your yoga" starts out as "yo, yo"):
        // wait for a few more words or a pause.
        guard Phrases.words(r).count >= 3 || (listener.silence > 0.25 && listener.settled) else { return nil }
        return (r, true)
    }

    private func heardSomething() {
        let t = listener.text
        defer { if let e = early, Phrases.words(e) != Phrases.words(heard) { dropEarly() } }
        if verbose { log("hear", t) }
        if phase == .hushed { if Phrases.unmutes(t, settled: false) { unmute() }; return }
        switch phase {
        case .idle, .followup, .working, .speaking:
            let ownVoice = phase == .speaking && Phrases.afterWake(speaker.recent) != nil
            if !ownVoice, let (rest, one) = wake(t) {
                single = one; unsure = one && listener.silence < 0.25; wakeCount = max(1, Phrases.words(t).count - Phrases.words(rest).count)
                bargedIn = phase == .speaking
                unread = bargedIn ? speaker.takeRest() : ""
                speaker.stop(); woken = true; prefix = ""; phase = .capturing; heard = rest; speaker.warm()
                if verbose == false { NSSound(named: "Pop")?.play() }
            } else if phase == .followup, !t.isEmpty {
                heard = Phrases.drop(ownWords, from: t); since = Date()
            } else if phase == .working, !turnDone, !acted, !t.isEmpty, !Phrases.isStop(t), Date().timeIntervalSince(sentAt) < 2.5 {
                // They were only pausing: take the request back and keep listening.
                prefix = heard; bargedIn = true; woken = false
                phase = .capturing; heard = prefix + " " + t
            } else if phase == .speaking || phase == .working {
                let last = Phrases.words(t).suffix(3).joined(separator: " ")
                if !Phrases.words(speaker.recent).contains("stop"), last == "stop" || last.hasSuffix(" stop"), Phrases.words(t).count <= 3 || phase == .speaking {
                    stopEverything()
                } else if phase == .speaking, talkOver, listener.echo {
                    talkedOver(t)
                }
            }
        case .capturing:
            if !woken, let (rest, one) = wake(t) { single = one; unsure = one && listener.silence < 0.25; wakeCount = max(1, Phrases.words(t).count - Phrases.words(rest).count); woken = true; prefix = ""; heard = rest; return }
            heard = woken ? ((single ? afterSingle(t) : Phrases.afterWake(t)) ?? (single && !Phrases.likeSingleWake(t) ? t : Phrases.drop(wakeCount, from: t))) : (prefix + " " + Phrases.drop(ownWords, from: t)).trimmingCharacters(in: .whitespaces)
        case .approval:
            break   // decided in tick, once the answer has settled
        default: break
        }
    }

    /// The user is saying something over the reply.
    private func talkedOver(_ t: String, paused: Bool = false) {
        let (own, rest) = Phrases.overTalk(t, saying: speaker.recent), said = rest.joined(separator: " ")
        if !rest.isEmpty, Phrases.maybeLook(said) {
            // "Show me the whole thing" doesn't need to stop the voice; anything else will.
            guard paused else { return }
            if let l = look(said) {
                log("look", said)
                if l == .close { stopEverything(); expanded = false } else { expanded = l == .expand; listener.reset() }
                return
            }
            guard listener.silence > 0.7 else { return }
        }
        let early = Date().timeIntervalSince(max(since, min(listener.echoSince, Date()))) < 1.3
        if Phrases.interrupts(rest, early: early) || !early && Phrases.goodbye(said) != nil {
            log("interrupted", t)
            ownWords = own >= 2 ? own : 0       // one matching word is more likely the user's
            unread = speaker.takeRest()
            speaker.stop(); woken = false; prefix = ""; bargedIn = true
            phase = .capturing; heard = Phrases.drop(ownWords, from: t)
        }
    }

    private func tick() {
        listener.poll()
        if phase == .speaking {
            follow()
            if talkOver, listener.echo, listener.silence > 0.35, listener.settled, !listener.text.isEmpty { talkedOver(listener.text, paused: true) }
        }
        let now = Date(), silence = listener.silence
        let quiet = now.timeIntervalSince(listener.lastChange)
        // Get quieter the moment they start talking, before it's clear what they are saying.
        if phase == .speaking, talkOver, listener.echo, now.timeIntervalSince(since) > 0.8, now.timeIntervalSince(listener.echoSince) > 0.8 {
            if silence < 0.1 { loudSince = loudSince ?? now } else if silence > 0.5 { loudSince = nil }
            speaker.ducked = loudSince.map { now.timeIntervalSince($0) > 0.15 } ?? false
        }
        if let p = plainAt, now > p, silence > 1 { plainAt = nil; listener.setEcho(false) }
        // No later than the approval check below, which throws away anything that isn't a yes or no.
        if silence > 0.4, listener.settled, !listener.text.isEmpty {
            if phase == .hushed { if Phrases.unmutes(listener.text, settled: true) { unmute() }; return }
            if [.idle, .capturing, .followup, .working, .speaking, .approval].contains(phase), !Phrases.words(speaker.speaking ? speaker.recent : "").contains("mute") {
                let own = phase == .speaking ? Phrases.overTalk(listener.text, saying: speaker.recent).own : ownWords
                if Phrases.mutes(listener.text) || Phrases.mutes(Phrases.drop(own, from: listener.text)) { hush(); return }
            }
        }
        // A wake word said on its own is recognized once the pause after it is certain.
        if phase == .idle || phase == .working || phase == .followup, silence > 0.25, listener.settled, !listener.text.isEmpty, wake(listener.text) != nil { heardSomething() }
        switch phase {
        case .capturing, .followup:
            if Phrases.words(heard).isEmpty {
                if now.timeIntervalSince(since) > (naming || !choices.isEmpty ? 15 : phase == .capturing ? 8 : 6), silence > 0.5 || quiet > 3 { toIdle() }
                return
            }
            // Quick commands go out fast; longer dictation earns longer pauses.
            let n = Phrases.words(heard).count
            let need = Phrases.unfinished(heard) ? 1.8 : n < 14 ? 0.7 : n < 30 ? 1.1 : 1.5
            let text = heard.trimmingCharacters(in: .whitespacesAndNewlines)
            if silence > 0.3, listener.settled {
                if unsure {
                    if afterSingle(listener.text) == nil { log("mistaken", listener.text); toIdle(); return }
                    unsure = false
                }
                if definite(text) { submit(text); return }
                // Never so early that Claude could already be using tools before the wait is over.
                if !Phrases.unfinished(text), silence > need - 0.8 { sendEarly(text) }
            }
            // Normally wait for real silence; in a noisy room rely on the words having stopped.
            if (silence > need && listener.settled) || quiet > need + 1.5 {
                submit(text)
            }
        case .approval:
            guard !speaker.speaking else { return }
            if silence > 0.4 && listener.settled || quiet > 1.5, !listener.text.isEmpty {
                if let yes = Phrases.yesNo(listener.text) { resolve(yes, by: "voice") } else { listener.reset() }
            } else if now.timeIntervalSince(since) > 120 { resolve(false, by: "timeout") }
        default: break
        }
    }

    private func submit(_ text: String) {
        log("send", text)
        if Phrases.isStop(text) { stopEverything(); return }
        if Phrases.mutes(text) { hush(); return }
        if Phrases.unmutes("Claude " + text, settled: true) { announce("I'm not muted."); return }
        if let l = look(text) { show(l); return }
        if bargedIn, Phrases.isHold(text) {          // they stopped the reply but haven't said what they want yet
            listener.reset(); heard = ""; ownWords = 0; since = Date(); return
        }
        let choosing = !choices.isEmpty
        if naming {
            if goodbye(text) != nil { toIdle(); return }
            if Phrases.mode(text, coding: false) == nil {
                if let n = Phrases.projectName(text) { create(n) } else { askName("Sorry, I need a short name. What should I call it?") }
                return
            }
            naming = false; idea = nil
        }
        if !choices.isEmpty {
            let list = choices
            if Phrases.wantsNew(text) { newProject(); return }
            if let n = Phrases.number(text), list.indices.contains(n - 1) { setProject(list[n - 1]); return }
            if let p = Project.match(text, in: list) { setProject(p); return }
            if Phrases.words(text).count <= 3, !askedAgain, goodbye(text) == nil, Phrases.mode(text, coding: true) == nil {
                askedAgain = true
                announce("Sorry, which number? Or say new project."); choices = list; return
            }
            choices = []
        }
        if let p = justMade, p == project, turnDone, let n = Phrases.correctedName(text) { rename(p, to: n); return }
        switch Phrases.mode(text, coding: project != nil || choosing) {
        case .assistant: setProject(nil); return
        case .desktop: openClaudeCode(); return
        case .new(let name, let hasIdea):
            newProject(name, idea: hasIdea ? text : nil); return
        case .code(let name):
            if let name {
                if let p = Project.match(name) { setProject(p) }
                else { choose() }
            } else if let p = project ?? Project.last { setProject(p) }
            else { choose() }
            return
        case nil: break
        }
        if goodbye(text) != nil {
            // Mid-answer there is nothing left to wait for; work that has already started carries on.
            if turnDone || acted { toIdle() } else { stopEverything() }
            expanded = false
            return
        }
        request(text)
    }

    private func request(_ text: String, note: String = "") {
        let sent = early != nil && note.isEmpty && Phrases.words(early!) == Phrases.words(text)
        if !sent { dropEarly() }
        heard = text; reply = ""; activity = ""; problem = ""; unread = ""; expanded = false; progress = 0
        speaker.stop(); speaker.begin()
        listener.reset()
        woken = false; prefix = ""; ownWords = 0; acted = false; turnDone = false; sentAt = Date(); speaker.quick = true; sawFirst = false
        if let a = approvals.first {             // a new request replaces the pending question
            claude.answer(a, allow: false); approvals = []
        }
        phase = .working
        if talkOver, !speaker.muted { listener.setEcho(true) }      // before there is anything to say
        if project != nil, awake == nil {        // don't let the Mac doze off mid-task
            awake = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "Claude Code is working")
        }
        if bargedIn, !sent { claude.interrupt() }       // drop the rest of the old answer
        bargedIn = false
        retracted = 0
        if sent {                                // the answer may already be on its way
            let waiting = held
            early = nil; held = []
            waiting.forEach { $0() }
        } else { claude.send(text + note) }
    }

    /// Start a new project, asking for a name if none was given.
    func newProject(_ name: String? = nil, idea what: String? = nil) {
        if refuseIfBusy() { return }
        idea = what
        if let name, let n = Phrases.projectName(name) { create(n) } else { askName("What should I call the new project?") }
    }
    private func askName(_ s: String) {
        let keep = idea
        announce(s); naming = true; idea = keep
        if phase == .idle { phase = .followup }
    }
    private func create(_ name: String) {
        let folder = Project.folderName(name), url = Project.parent.appendingPathComponent(folder)
        if let p = Project.all.first(where: { $0.name.lowercased() == folder }) {
            log("exists", p.url.path)
            askName("You already have a project called \(name). What else should I call this one?"); return
        }
        if FileManager.default.fileExists(atPath: url.path) {
            askName("There's already a folder called \(name). What else should I call it?"); return
        }
        do { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false) }
        catch { log("error", error.localizedDescription); naming = false; idea = nil; announce("I couldn't create that folder. \(error.localizedDescription)"); return }
        log("created", url.path)
        open(new: Project(url: url), called: name)
    }
    /// Remember a new, empty project, enter it, and start on it if they already said what it should do.
    func open(new p: Project, called name: String) {
        if refuseIfBusy() { return }
        Project.remember(p)
        let what = idea
        justMade = p
        setProject(p, saying: "Created \(name). What should we build?")
        if let what {
            speaker.stop()
            request(what, note: "\n\n(The app has already created this project's empty folder, \"\(p.name)\", and you are in it. Build it here.)")
        }
    }
    /// Only while the new folder is still empty.
    private func rename(_ p: Project, to name: String) {
        let folder = Project.folderName(name), to = p.url.deletingLastPathComponent().appendingPathComponent(folder), f = FileManager.default
        guard (try? f.contentsOfDirectory(atPath: p.url.path))?.isEmpty == true else { justMade = nil; request("Rename this project to \(name)."); return }
        guard !f.fileExists(atPath: to.path) else { announce("There's already a folder called \(name). Tell me another name."); return }
        do { try f.moveItem(at: p.url, to: to) } catch { announce("I couldn't rename it. \(error.localizedDescription)"); return }
        prefs.set((prefs.stringArray(forKey: "projects") ?? []).filter { $0 != p.url.path }, forKey: "projects")
        log("renamed", to.path)
        let new = Project(url: to)
        Project.remember(new); justMade = new
        setProject(new, saying: "Okay, it's called \(name). What should we build?")
    }
    private func refuseIfBusy() -> Bool {
        guard claude.busy && !turnDone else { return false }
        announce("I'm still working in \(project?.name ?? "assistant mode"). Say stop first, or wait until I finish.")
        return true
    }

    /// The on-screen slider. Returns false if the mode can't change right now.
    func setCoding(_ on: Bool) -> Bool {
        if phase == .approval { return false }
        if claude.busy && !turnDone { setProject(on ? Project.last : nil); return false }    // says why
        if !on { setProject(nil) } else if let p = Project.last { setProject(p) } else { choose() }
        return on == (project != nil || !choices.isEmpty || naming)
    }

    /// Diagnostics: ask by text, with the real microphone and speakers.
    func ask(_ t: String) { request(t) }

    func previewPage(_ n: Int, of sentences: [String]) { captions = Captions(sentences); page = min(n, captions.pages.count - 1); progress = Double(n) / 4 }

    /// Puts the window into a state without a microphone or Claude, to look at the design.
    func preview(_ p: Phase, heard h: String = "", reply r: String = "", activity t: String = "", project j: Project? = nil,
                 choices c: [Project] = [], approvals q: [Approval] = [], problem e: String = "") {
        heard = h; reply = r; activity = t; project = j; choices = c; approvals = q; problem = e; captions = Captions(r.isEmpty ? [] : [r]); page = 0; expanded = false; phase = p
    }

    /// The Claude desktop app, on its Claude Code page.
    private func openClaudeCode() {
        let link = URL(string: "claude://code/new")!
        guard NSWorkspace.shared.urlForApplication(toOpen: link) != nil else { announce("I can't find the Claude desktop app on this Mac."); return }
        log("open", link.absoluteString)
        if !CommandLine.arguments.contains("--sim") { NSWorkspace.shared.open(link) }      // tests leave the screen alone
        announce("Opening Claude Code.")
    }

    func choose() {
        let list = Array(Project.all.prefix(9))
        guard !list.isEmpty else { newProject(); return }
        askedAgain = false
        announce("Which project? Say its number, or new project.")
        choices = list
        if phase == .idle { phase = .followup }
    }

    /// Enter Claude Code mode in a project, or return to the assistant with nil.
    func setProject(_ p: Project?, saying line: String? = nil) {
        if refuseIfBusy() { return }
        if p != project {
            project = p
            if let p { Project.last = p }
            claude.open(p)
        }
        log("mode", p?.name ?? "assistant")
        announce(line ?? p.map { "Claude Code mode, in \($0.name)." } ?? "Back to assistant mode.")
    }

    /// Say something of our own, without Claude.
    private func announce(_ s: String) {
        if hushed { log("unsaid", s); choices = []; naming = false; idea = nil; return }
        log("say", s)
        dropEarly(); retracted = 0; unsure = false; ownWords = 0; unread = ""; expanded = false; progress = 0
        speaker.stop(); speaker.begin(); listener.reset()
        choices = []; naming = false; idea = nil
        woken = false; prefix = ""; bargedIn = false; heard = ""; reply = s + (turnDone ? "" : "\n")
        phase = .speaking
        speaker.say(s)
        if !speaker.speaking { if turnDone { finishTurn() } else { phase = .working } }
    }

    private func toIdle() {
        dropEarly(); retracted = 0; unsure = false
        choices = []; naming = false; idea = nil; listener.reset(); woken = false; prefix = ""; bargedIn = false
        phase = turnDone ? .idle : .working
    }

    func stopEverything() {
        if !speaker.speaking, turnDone, unread.isEmpty { expanded = false }     // a first "stop" only ends the reading
        dropEarly(); retracted = 0; unsure = false
        speaker.stop()
        for a in approvals { claude.answer(a, allow: false) }
        choices = []; naming = false; idea = nil; approvals = []; prefix = ""; bargedIn = false
        claude.interrupt()
        turnDone = true; activity = ""; woken = false
        listener.reset()
        if phase != .paused { phase = resting }
    }

    /// Say nothing and react to nothing until "Claude, unmute". Work that has already started carries on quietly.
    func hush() {
        guard !hushed else { return }
        hushed = true; missed = false; expanded = false
        if turnDone { stopEverything(); reply = "" } else {
            dropEarly(); retracted = 0; unsure = false; choices = []; naming = false; idea = nil
            woken = false; prefix = ""; bargedIn = false; unread = ""; ownWords = 0
            speaker.stop(); listener.reset()
            phase = .hushed
        }
        heard = ""
        if !verbose { NSSound(named: "Bottle")?.play() }
    }
    func unmute() {
        guard hushed else { return }
        hushed = false
        listener.reset(after: 0.1)
        let news = missed ? reply.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        missed = false
        if !approvals.isEmpty { askApproval(); return }
        announce(!turnDone ? "I'm back, and still working on it." : news.isEmpty ? "I'm back." : "I'm back. I finished while I was muted. " + news)
    }

    /// Hotkey: start listening, or stop whatever is happening.
    func toggle() {
        switch phase {
        case .idle: listener.reset(); woken = false; unsure = false; heard = ""; reply = ""; phase = .capturing
            NSSound(named: "Pop")?.play()
        case .paused: setPaused(false); if phase == .idle { toggle() }
        case .capturing, .followup: toIdle()
        case .working, .speaking, .approval: stopEverything()
        case .hushed: unmute()
        default: break
        }
    }

    func setPaused(_ p: Bool) {
        if p { stopEverything(); listener.stopMic(); phase = .paused }
        else { do { try listener.startMic(); listener.reset(); phase = resting } catch { fail(error.localizedDescription) } }
    }

    /// Go back to an earlier conversation and listen.
    func resume(_ c: Chat) {
        if refuseIfBusy() { return }
        stopEverything(); reply = ""; heard = ""
        if project != nil || claude.assistantChat != c.id { project = nil; claude.resume(c.id) }
        log("resume", c.id)
        if phase == .idle { toggle() }
    }
    func newConversation() { stopEverything(); reply = ""; heard = ""; claude.restart(fresh: true) }
    func reconfigure() { stopEverything(); claude.restart(fresh: false) }
}
