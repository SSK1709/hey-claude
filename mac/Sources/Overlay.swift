import AppKit
import SwiftUI

/// What the pop-up is doing on screen, separate from the conversation itself.
@MainActor
final class Stage: ObservableObject {
    @Published var present = false       // the character is out
    @Published var open = false          // the bubble has grown under it
    @Published var mini = false          // long task: only a small pill
    var top = 0.0                        // space above the character's drawing area
    var hit = CGRect.zero                // bubble, in window coordinates from the top left
}

private let bouncy = Animation.spring(duration: 0.55, bounce: 0.34)

struct OverlayView: View {
    @ObservedObject var a: Assistant
    @ObservedObject var stage: Stage
    @Held private var content = CGSize(width: 372, height: 48)
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityReduceTransparency) private var solid

    private var level: () -> Double { { [a] in a.listener.level } }
    private var mood: Mood {
        switch a.phase {
        case .capturing: .listening
        case .followup: a.heard.isEmpty ? .idle : .listening
        case .working: .working
        case .speaking: .speaking
        case .approval: .asking
        case .failed: .sad
        default: .idle
        }
    }
    private var title: String {
        switch a.phase {
        case .capturing: "Listening"
        case .followup: a.naming ? "Name your project" : !a.choices.isEmpty ? "Choose a project" : a.heard.isEmpty ? "Anything else?" : "Listening"
        case .working: a.activity.isEmpty ? (a.project.map { "Working in \($0.name)" } ?? "Working on it") : a.activity
        case .speaking: a.project?.name ?? "Claude"
        case .approval: "Needs your OK"
        case .failed: "Effie can't listen"
        case .hushed: "Muted"
        default: "Effie"
        }
    }
    private var target: CGSize { stage.open ? content : CGSize(width: 30, height: 30) }
    private var radius: Double { stage.mini ? 20 : 24 }

    var body: some View {
        VStack(spacing: -7 * Clawd.scale) {
            Clawd(mood: mood, level: level, calm: stage.mini)
                .scaleEffect(stage.present ? (stage.mini ? 0.85 : 1) : 0.01, anchor: .bottom)
                .offset(y: stage.present ? 0 : -62 * Clawd.scale)      // drops out of the notch, and hops back in
                .opacity(stage.present ? 1 : 0)
                .zIndex(1)
            bubble
            Spacer(minLength: 0)
        }
        .padding(.top, stage.top)
        .frame(width: Overlay.size.width, height: Overlay.size.height, alignment: .top)
        .coordinateSpace(name: "stage")
        .animation(still ? .easeOut(duration: 0.2) : bouncy, value: stage.present)
        .animation(still ? .easeOut(duration: 0.2) : bouncy, value: stage.open)
        .animation(still ? .easeOut(duration: 0.2) : bouncy, value: stage.mini)
        .animation(still ? .easeOut(duration: 0.2) : bouncy, value: content)
        .environment(\.colorScheme, .dark)
    }

    private var bubble: some View {
        let shape = RoundedRectangle(cornerRadius: min(radius, target.height / 2), style: .continuous)
        return Color.clear
            .frame(width: target.width, height: target.height)
            .overlay(alignment: .top) {
                Group { if stage.mini { pill } else { full } }
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { content = $0 }
                    .opacity(stage.open ? 1 : 0)
                    .blur(radius: stage.open ? 0 : 8)
            }
            .background { IrisGlow(level: level, listening: mood == .listening, calm: stage.mini, solid: solid) }
            .clipShape(shape)
            .overlay { rim(shape) }
            .glassEffect(.clear, in: shape)
            .shadow(color: Iris.night.opacity(0.45), radius: 18, y: 9)
            .opacity(stage.present ? 1 : 0)
            .scaleEffect(stage.present ? 1 : 0.2, anchor: .top)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("stage")) } action: { [stage] in stage.hit = $0 }
    }

    /// Light catching the edge of the bubble: bright on top, ember below.
    private func rim(_ s: RoundedRectangle) -> some View {
        ZStack {
            Tinted { t in
                LinearGradient(stops: [.init(color: .white.opacity(0.65), location: 0), .init(color: .white.opacity(0.10), location: 0.35),
                                                      .init(color: Tide.at(t, 3, light: 0.7...1).opacity(0.4), location: 0.75), .init(color: Tide.at(t, 4, light: 0.8...1).opacity(0.85), location: 1)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .mask(s.strokeBorder(.black, lineWidth: 1))          // only the plain gradient changes, which the graphics chip draws
            s.inset(by: 1.5).stroke(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center), lineWidth: 3).blur(radius: 2.5)
        }.allowsHitTesting(false)
    }

    private var pill: some View {
        HStack(spacing: 8) {
            StatusBubbles(mood: mood, level: level)
            Text(title).font(.system(size: 13, weight: .semibold, design: .rounded)).lineLimit(1)
                .frame(maxWidth: 220).fixedSize()
        }
        .foregroundStyle(.white)
        .padding(.leading, 14).padding(.trailing, 18).frame(height: 40)
        .contentShape(Rectangle())
        .onTapGesture { stage.mini = false }
        .accessibilityAddTraits(.isButton).accessibilityHint("Shows the full window")
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                StatusBubbles(mood: mood, level: level)
                Text(title).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(1)
                    .contentTransition(.opacity).animation(.easeOut(duration: 0.2), value: title).layoutPriority(1)
                Spacer(minLength: 8)
                let busy = a.phase == .working || a.phase == .speaking
                if let p = a.project, !busy, a.phase != .approval, a.phase != .hushed, a.choices.isEmpty, !a.naming {
                    Button { a.choose() } label: { Text(p.name).lineLimit(1) }
                        .buttonStyle(Bubble(.quiet)).help("Change project: \(p.name)")
                }
                if busy {
                    Button { a.stopEverything() } label: { Image(systemName: "stop.fill").font(.system(size: 10)) }
                        .buttonStyle(Bubble(.icon)).help("Stop").accessibilityLabel("Stop")
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
                if a.phase != .failed, a.phase != .approval, a.phase != .hushed {
                    ModeSlider(coding: a.project != nil || !a.choices.isEmpty || a.naming) { a.setCoding($0) }
                }
            }
            .frame(height: 30).animation(bouncy, value: a.phase)
            Group {
            if a.phase == .hushed { Text("Say “Claude, unmute” when you need me.").font(.system(size: 13)) } else {
            if a.phase == .failed { Text(a.problem).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true) }
            let live = a.phase == .capturing || a.phase == .followup
            // Once the answer is there, the question only takes up room.
            if !a.heard.isEmpty, live || a.phase == .approval || a.captions.pages.isEmpty || a.expanded {
                Text(a.heard).font(.system(size: live ? 15 : 12.5, weight: live ? .medium : .regular))
                    .foregroundStyle(.white.opacity(live ? 1 : 0.72))
                    .lineLimit(4).truncationMode(.head).fixedSize(horizontal: false, vertical: true)
            }
            if let p = a.approvals.first, a.phase == .approval { approval(p) }
            else if !a.reply.isEmpty {
                reply
            }
            if !a.choices.isEmpty { projects }
            }
            }.padding(.trailing, 7).padding(.bottom, 3)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 2, y: 0.5)      // keeps text clear of the lighter currents
        .padding(.leading, 16).padding(.trailing, 9).padding(.vertical, 9)
        .frame(width: 372, alignment: .leading)
    }

    @ViewBuilder private var reply: some View {
        let pages = a.captions.pages, page = min(a.page, max(pages.count - 1, 0))
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                if a.expanded {
                    FullReply(text: Speaker.display(a.reply), progress: a.progress, reading: a.phase == .speaking)
                        .transition(.opacity)
                } else if !pages.isEmpty {
                    Text(pages[page]).font(.system(size: 13.5)).lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .contentTransition(.opacity).animation(.easeOut(duration: 0.3), value: pages[page])
                        .id(page)
                        // The old passage is gone before the new one arrives.
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: still ? 0 : 5)).animation(.easeOut(duration: 0.4).delay(0.22)),
                                                removal: .opacity.combined(with: .offset(y: still ? 0 : -5)).animation(.easeIn(duration: 0.22))))
                }
            }
            .animation(.easeInOut(duration: 0.3), value: page)
            .animation(.easeInOut(duration: 0.3), value: a.expanded)
        }
        .frame(width: Captions.width, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottomTrailing) {       // beside the last line, so it takes no room of its own
            if pages.count > 1 || a.expanded {
                Button { a.expanded.toggle() } label: { Image(systemName: !a.expanded ? "chevron.down" : a.phase == .idle ? "xmark" : "chevron.up") }
                    .buttonStyle(Arrow()).offset(x: 5, y: 2)
                    .help(a.expanded ? "Put the full reply away" : "Show the full reply")
                    .accessibilityLabel(a.expanded ? "Put the full reply away" : "Show the full reply")
                    .transition(.opacity)
            }
        }
    }

    private var projects: some View {
        VStack(spacing: 4) {
            ForEach(Array(a.choices.enumerated()), id: \.offset) { i, p in
                Button { a.setProject(p) } label: {
                    HStack(spacing: 10) {
                        Text("\(i + 1)").font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(Iris.night).frame(width: 22, height: 22)
                            .background(TideFill().clipShape(Circle()))
                        Text(p.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        Spacer()
                    }
                }.buttonStyle(Row()).modifier(PopIn(delay: Double(i) * 0.04))
            }
            Button { a.newProject() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Iris.night).frame(width: 22, height: 22)
                        .background(TideFill().clipShape(Circle()))
                    Text("New project").font(.system(size: 14, weight: .medium))
                    Spacer()
                }
            }.buttonStyle(Row()).modifier(PopIn(delay: Double(a.choices.count) * 0.04))
        }
    }

    private func approval(_ p: Approval) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(p.summary).font(.system(size: 13.5, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            ScrollView { Text(p.detail).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(9) }
                .frame(maxHeight: 120).fixedSize(horizontal: false, vertical: true)
                .background(Iris.night.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            HStack(spacing: 8) {
                Text("Say yes or no").font(.system(size: 12, design: .rounded)).foregroundStyle(.white.opacity(0.8))
                Spacer()
                Button("Don't allow") { a.resolve(false) }.buttonStyle(Bubble(.glass))
                Button("Allow") { a.resolve(true) }.buttonStyle(Bubble(.ember))
            }
        }
    }
}

/// The palettes moving through the glass like liquid.
struct IrisGlow: View {
    var level: () -> Double
    var listening: Bool, calm: Bool, solid: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(minimumInterval: calm ? 1 / 12 : 1 / 24, paused: still)) { tl in
            Fluid(time: tl.date.timeIntervalSinceReferenceDate, voice: listening ? min(level() * 1.3, 1) : 0)
                .opacity(solid ? 1 : 0.92)
                .overlay { if Fluid.swirls { LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: .center) } }
        }
    }
}

struct Bubble: ButtonStyle {
    enum Kind { case glass, ember, quiet, icon }
    let kind: Kind
    init(_ k: Kind) { kind = k }
    func makeBody(configuration c: Configuration) -> some View { Face(kind: kind, c: c) }
    struct Face: View {
        let kind: Kind, c: Configuration
        @Held private var over = false
        var body: some View {
            c.label.font(.system(size: kind == .quiet ? 11.5 : 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(kind == .ember ? Iris.night : .white)
                .padding(.horizontal, kind == .icon ? 0 : kind == .quiet ? 10 : 14)
                .frame(width: kind == .icon ? 28 : nil, height: kind == .quiet ? 24 : 28)
                .background {
                    if kind == .ember { TideFill().clipShape(Capsule()) }
                    else { Capsule().fill(Iris.night.opacity(0.35)).overlay(Capsule().fill(.white.opacity(over ? 0.24 : 0.12))) }
                }
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8))
                .contentShape(Capsule())
                .scaleEffect(c.isPressed ? 0.92 : over ? 1.04 : 1)
                .animation(.spring(duration: 0.35, bounce: 0.5), value: c.isPressed)
                .animation(.spring(duration: 0.35, bounce: 0.4), value: over)
                .onHover { over = $0 }
        }
    }
}

/// A bare arrow with a comfortable area to click.
struct Arrow: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { Face(c: c) }
    struct Face: View {
        let c: Configuration
        @Held private var over = false
        var body: some View {
            c.label.font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(over ? 1 : 0.85))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Iris.night.opacity(over ? 0.55 : 0.32)))
                .contentShape(Circle().inset(by: -3))
                .scaleEffect(c.isPressed ? 0.88 : 1)
                .animation(.easeOut(duration: 0.15), value: over)
                .onHover { over = $0 }
        }
    }
}

struct Row: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { Face(c: c) }
    struct Face: View {
        let c: Configuration
        @Held private var over = false
        var body: some View {
            c.label.padding(.horizontal, 8).frame(height: 30)
                .background(Capsule().fill(Iris.night.opacity(0.28)).overlay(Capsule().fill(.white.opacity(over ? 0.2 : 0.07))))
                .contentShape(Capsule())
                .scaleEffect(c.isPressed ? 0.97 : 1)
                .animation(.spring(duration: 0.3, bounce: 0.5), value: c.isPressed)
                .animation(.easeOut(duration: 0.12), value: over)
                .onHover { over = $0 }
        }
    }
}

private struct PopIn: ViewModifier {
    let delay: Double
    @Held private var on = false
    func body(content: Content) -> some View {
        content.scaleEffect(on ? 1 : 0.8).opacity(on ? 1 : 0)
            .onAppear { withAnimation(.spring(duration: 0.45, bounce: 0.4).delay(0.08 + delay)) { on = true } }
    }
}

private final class ClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Ignores clicks made by the screen tools, so only the user can press Allow.
final class Panel: NSPanel {
    override func sendEvent(_ e: NSEvent) {
        if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == Screen.mark { return }
        super.sendEvent(e)
    }
}

/// Floats above other apps without taking keyboard focus from them.
/// The window is larger than the bubble so bounces have room; clicks outside the bubble pass straight through.
@MainActor
final class Overlay {
    static let size = CGSize(width: 520, height: 660)
    let stage = Stage()
    private let panel: NSPanel
    private var pending: [DispatchWorkItem] = []
    private var mouse: Timer?
    private let assistant: Assistant
    private var onScreen = false         // Claude is using the screen in this request
    private var aside = false            // so its clicks must reach what is underneath, except while asking for a yes

    init(_ a: Assistant) {
        assistant = a
        panel = Panel(contentRect: CGRect(origin: .zero, size: Self.size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.hidesOnDeactivate = false; panel.ignoresMouseEvents = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        a.onScreen = { [weak self] in
            guard let self, assistant.phase == .working || assistant.phase == .speaking else { return }
            onScreen = true; aside = true; panel.ignoresMouseEvents = true
            if assistant.phase == .working, !assistant.expanded { stage.mini = true }
        }
    }

    private func after(_ s: Double, _ f: @escaping @MainActor () -> Void) {
        let w = DispatchWorkItem { MainActor.assumeIsolated(f) }
        pending.append(w); DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
    }

    private func show() {
        if !panel.isVisible {
            let m = NSEvent.mouseLocation
            guard let s = NSScreen.screens.first(where: { $0.frame.contains(m) }) ?? NSScreen.main else { return }
            // Head just below the notch, or below the menu bar on screens without one.
            let v = s.frame, bar = max(s.safeAreaInsets.top, v.maxY - s.visibleFrame.maxY)
            stage.top = max(0, bar + 13 - Clawd.headroom)
            // Views exist only while on screen, so nothing animates in the background.
            let host = ClickHost(rootView: OverlayView(a: assistant, stage: stage))
            host.sizingOptions = []
            panel.contentView = host
            panel.setFrame(CGRect(x: v.midX - Self.size.width / 2, y: v.maxY - Self.size.height, width: Self.size.width, height: Self.size.height), display: true)
            panel.orderFrontRegardless()
            let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.track() } }
            RunLoop.main.add(t, forMode: .common); mouse = t
        }
        // The character pops out first, then the bubble grows from under its feet.
        after(0.02) { self.stage.present = true }
        if !stage.open { after(0.16) { self.stage.open = true } }
    }

    private func track() {
        let m = NSEvent.mouseLocation, f = panel.frame
        let inside = !aside && stage.open && stage.hit.contains(CGPoint(x: m.x - f.minX, y: f.maxY - m.y))
        if panel.ignoresMouseEvents == inside, NSEvent.pressedMouseButtons == 0 { panel.ignoresMouseEvents = !inside }
    }

    private func dismiss(after s: Double) {
        after(s) { self.stage.open = false }
        after(s + 0.22) { self.stage.present = false }
        after(s + 0.75) {
            self.panel.orderOut(nil); self.panel.contentView = nil
            self.mouse?.invalidate(); self.mouse = nil
            self.panel.ignoresMouseEvents = true; self.stage.mini = false
        }
    }

    /// Presses a point in the bubble with a real mouse event (design preview only).
    func press(x: Double, fromTop t: Double? = nil, fromBottom b: Double = 0) {
        let p = CGPoint(x: stage.hit.minX + x, y: panel.frame.height - (t.map { stage.hit.minY + $0 } ?? stage.hit.maxY - b))
        print("bubble", stage.hit, "press", p)
        for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { panel.sendEvent(e) }
        }
    }

    func update(_ p: Phase) {
        pending.forEach { $0.cancel() }; pending = []
        if ![.working, .speaking, .approval].contains(p) { onScreen = false }
        aside = onScreen && p != .approval
        if aside { panel.ignoresMouseEvents = true }
        switch p {
        case .idle, .paused: if panel.isVisible { if p == .idle, assistant.expanded { break }; dismiss(after: p == .paused ? 0 : 1.5) }
        case .starting: break
        case .hushed: stage.mini = false; show(); dismiss(after: 2.4)      // a glimpse, to confirm it
        default:
            stage.mini = aside && p == .working && !assistant.expanded
            show()
            if p == .working, assistant.project != nil, !assistant.expanded {     // coding can take minutes: shrink out of the way
                after(8) { self.stage.mini = true }
            }
        }
    }
}
