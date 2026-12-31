import SwiftUI

/// SwiftUI's state wrapper by another name: the command line tools lack the plug-in behind the newer `@State` macro.
typealias Held = SwiftUI.State

/// The Iris Ember palette.
enum Iris {
    static let night = hex(0x140A2E), violet = hex(0x4A1A8A), magenta = hex(0xC2308F), ember = hex(0xFF6B4A), gold = hex(0xFFD08A)
    static let violetLight = hex(0x7A3FC4)
    static func hex(_ v: Int) -> Color {
        Color(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}

/// Outline of several bubbles on one line, joined with surface tension where they come close.
/// It is a real vector path (the zero line of a smooth union), so edges stay crisp at any size.
struct Bubbles {
    struct Blob { var x: Double, half: Double, r: Double }      // a pill: centre, half the straight part, radius
    var blobs: [Blob], midY: Double, pull = 9.0

    private func field(_ x: Double, _ y: Double) -> Double {
        var d = 1e6
        for b in blobs where b.r > 0.3 {
            let e = hypot(max(abs(x - b.x) - b.half, 0), y) - b.r
            let h = max(pull - abs(d - e), 0) / pull
            d = min(d, e) - h * h * pull / 4
        }
        return d
    }
    private func root(_ a: Double, _ b: Double, _ f: (Double) -> Double) -> Double {   // f(a) inside, f(b) outside
        var i = a, o = b
        for _ in 0..<16 { let m = (i + o) / 2; if f(m) < 0 { i = m } else { o = m } }
        return i
    }
    var path: Path {
        var p = Path()
        let live = blobs.filter { $0.r > 0.3 }
        guard let lo = live.map({ $0.x - $0.half - $0.r }).min(), let hi = live.map({ $0.x + $0.half + $0.r }).max() else { return p }
        var start: Double?, x = lo - pull
        while x <= hi + pull {
            let inside = field(x, 0) < 0
            if inside, start == nil { start = root(x, x - 1) { field($0, 0) } }
            if !inside, let s = start { add(s, root(x - 1, x) { field($0, 0) }, to: &p); start = nil }
            x += 1
        }
        return p
    }
    private func add(_ a: Double, _ b: Double, to p: inout Path) {
        let n = 56, top = pull + (blobs.map(\.r).max() ?? 0) * 1.5
        let pts = (1..<n).map { i -> CGPoint in
            let x = a + (b - a) * (1 - cos(Double(i) / Double(n) * .pi)) / 2
            return CGPoint(x: x, y: root(0, top) { field(x, $0) })
        }
        p.move(to: CGPoint(x: a, y: midY))
        for q in pts { p.addLine(to: CGPoint(x: q.x, y: midY - q.y)) }
        p.addLine(to: CGPoint(x: b, y: midY))
        for q in pts.reversed() { p.addLine(to: CGPoint(x: q.x, y: midY + q.y)) }
        p.closeSubpath()
    }
}

/// The slider's thumb. As `p` goes 0 -> 1 the left bubble drains through a droplet into the right one.
struct Thumb: Shape {
    var p: Double
    var split: Double                                    // where the left label ends
    var animatableData: Double { get { p } set { p = newValue } }

    func path(in r: CGRect) -> Path {
        let R = r.height / 2, over = max(p - 1, 0) - max(-p, 0), q = min(max(p, 0), 1)
        func s(_ a: Double, _ b: Double) -> Double { let x = min(max((q - a) / (b - a), 0), 1); return x * x * (3 - 2 * x) }
        // Mirror images: each side keeps its anchor while a droplet stretches a neck across the middle.
        let lc = split / 2, lh = split / 2 - R, rc = (split + r.width) / 2, rh = (r.width - split) / 2 - R
        let lm = 1 - s(0.12, 0.8), rm = s(0.2, 0.88)
        let left = Bubbles.Blob(x: lc + lh * 0.55 * s(0, 0.6), half: lh * (1 - s(0, 0.55)), r: R * sqrt(lm))
        let right = Bubbles.Blob(x: rc - rh * 0.55 * (1 - s(0.4, 1)), half: rh * s(0.45, 1), r: R * sqrt(rm))
        let drop = Bubbles.Blob(x: lc + (rc - lc) * s(0.08, 0.92), half: min(9, lh) * sin(q * .pi), r: R * 0.7 * sin(q * .pi))
        var path = Bubbles(blobs: [left, drop, right], midY: r.midY, pull: min(20, split * 0.32)).path
        if over != 0 {                                   // jelly wobble as it settles
            let c = over > 0 ? rc : lc, k = min(abs(over), 0.25)
            path = path.applying(CGAffineTransform(translationX: c, y: r.midY).scaledBy(x: 1 - k * 0.5, y: 1 - k * 0.5).translatedBy(x: -c, y: -r.midY))
        }
        return path.offsetBy(dx: r.minX, dy: 0)
    }
}

/// Assistant <-> Claude Code. Click a side or drag the bubble across.
struct ModeSlider: View {
    var coding: Bool
    var set: (Bool) -> Bool                              // returns whether the mode was accepted
    @Held private var drag: Double?
    @Environment(\.accessibilityReduceMotion) private var still

    private let width = 92.0, height = 30.0, split = 43.0, inset = 3.0
    private var p: Double { drag ?? (coding ? 1 : 0) }
    private var spring: Animation { still ? .easeOut(duration: 0.15) : .spring(duration: 0.85, bounce: 0.3) }

    var body: some View {
        ZStack {
            Capsule().fill(Iris.night.opacity(0.42))
            Capsule().strokeBorder(LinearGradient(colors: [.black.opacity(0.35), .white.opacity(0.22)], startPoint: .top, endPoint: .bottom))
            ZStack {
                symbols(.white.opacity(0.75), .white.opacity(0.75))
                ZStack {
                    Tinted { t in      // darker under the white spark, lighter under the dark character
                        LinearGradient(stops: [.init(color: Tide.at(t, 1.3, light: 0.42...0.56), location: 0), .init(color: Tide.at(t, 2, light: 0.5...0.6), location: 0.44),
                                               .init(color: Tide.at(t, 3, light: 0.72...1), location: 0.6), .init(color: Tide.at(t, 4, light: 0.8...1), location: 1)], startPoint: .leading, endPoint: .trailing)
                    }
                    LinearGradient(colors: [.white.opacity(0.38), .clear, .black.opacity(0.08)], startPoint: .top, endPoint: .bottom)
                    symbols(.white, Iris.night)
                }
                .mask(Thumb(p: p, split: split))
                .shadow(color: .black.opacity(0.25), radius: 5, y: 1)
                Thumb(p: p, split: split)
                    .stroke(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            }
            .padding(inset)
        }
        .frame(width: width, height: height)
        .animation(drag == nil ? spring : .interactiveSpring(duration: 0.18), value: p)
        .contentShape(Capsule())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if abs(v.translation.width) > 3 { drag = min(max((coding ? 1 : 0) + v.translation.width / (width / 2), 0), 1) }
            }
            .onEnded { v in
                let want = abs(v.translation.width) > 3 ? (drag ?? 0) > 0.5 : v.location.x > split + inset
                drag = nil
                if want != coding { choose(want) }
            })
        .help(coding ? "Claude Code mode. Click the spark for the assistant." : "Assistant mode. Click the character for Claude Code.")
        .accessibilityElement()
        .accessibilityLabel("Mode").accessibilityValue(coding ? "Claude Code" : "Assistant")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { choose(!coding) }
    }
    private func choose(_ on: Bool) {
        guard !set(on) else { return }
        drag = on ? 0.38 : 0.62                          // refused: lean over, then flow back
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { drag = nil }
    }
    private func symbols(_ a: Color, _ b: Color) -> some View {
        HStack(spacing: 0) {
            Spark().fill(a).frame(width: 16, height: 16).frame(width: split)
            PixelClaude().fill(b, style: FillStyle(eoFill: true)).frame(width: 18, height: 12).frame(maxWidth: .infinity)
        }
    }
}

/// Claude's spark: uneven tapered rays around a centre.
struct Spark: Shape {
    func path(in r: CGRect) -> Path {
        let R = min(r.width, r.height) / 2
        let rays: [(Double, Double)] = [(-92, 1), (-62, 0.93), (-33, 1), (-4, 0.92), (24, 0.98), (52, 0.9), (83, 1), (113, 0.92), (142, 1), (174, 0.95), (205, 0.98), (237, 0.92)]
        var p = Path()
        for (deg, len) in rays {
            let base = R * 0.08, tip = R * 0.125, l = R * len
            var ray = Path()
            ray.move(to: CGPoint(x: 0, y: -base)); ray.addLine(to: CGPoint(x: l - tip, y: -tip))
            ray.addArc(center: CGPoint(x: l - tip, y: 0), radius: tip, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            ray.addLine(to: CGPoint(x: 0, y: base)); ray.closeSubpath()
            p.addPath(ray, transform: CGAffineTransform(translationX: r.midX, y: r.midY).rotated(by: deg * .pi / 180))
        }
        p.addEllipse(in: CGRect(x: r.midX - R * 0.2, y: r.midY - R * 0.2, width: R * 0.4, height: R * 0.4))
        return p
    }
}

/// The Claude Code character as a small symbol, on the same 12 x 8 grid as the big one.
struct PixelClaude: Shape {
    func path(in r: CGRect) -> Path {
        let u = min(r.width / 12, r.height / 8)
        let o = CGPoint(x: r.midX - 6 * u, y: r.midY - 4 * u)
        // One outline, so there are no seams; the eyes are cut out.
        let pts: [(Double, Double)] = [(2, 0), (10, 0), (10, 2), (12, 2), (12, 4), (10, 4), (10, 8), (9, 8), (9, 6), (8, 6), (8, 8), (7, 8), (7, 6),
                                       (5, 6), (5, 8), (4, 8), (4, 6), (3, 6), (3, 8), (2, 8), (2, 4), (0, 4), (0, 2), (2, 2)]
        var p = Path()
        p.addLines(pts.map { CGPoint(x: o.x + $0.0 * u, y: o.y + $0.1 * u) }); p.closeSubpath()
        for x in [3.0, 8] { p.addRect(CGRect(x: o.x + x * u, y: o.y + u, width: u, height: u)) }
        return p
    }
}

/// Three small bubbles beside the status text: they follow the voice, or flow together while working.
struct StatusBubbles: View {
    var mood: Mood
    var level: () -> Double
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: still)) { tl in
            Canvas { ctx, size in
                let t = still ? 0.4 : tl.date.timeIntervalSinceReferenceDate, l = min(level() * 1.5, 1), mid = size.width / 2
                let blobs: [Bubbles.Blob] = (0..<3).map { i in
                    let d = Double(i) - 1
                    switch mood {
                    case .working:
                        return .init(x: mid + 9.5 * sin(t * 2.6 + d * 1.15), half: 0, r: 3.6 + 1.1 * cos(t * 2.6 + d * 1.15))
                    case .listening:
                        return .init(x: mid + d * (8.5 - 1.5 * l), half: 0, r: 2.7 + 4.2 * l * (0.6 + 0.4 * sin(t * 11 + d * 2)) + 0.4 * sin(t * 3 + d))
                    default:
                        return .init(x: mid + d * (6.8 + 1.7 * sin(t * 1.6)), half: 0, r: 3.2 + 0.5 * sin(t * 2.2 + d * 1.4))
                    }
                }
                ctx.fill(Bubbles(blobs: blobs, midY: size.height / 2, pull: 6).path,
                         with: .linearGradient(Gradient(colors: [2.0, 3, 4].map { Tide.at(tl.date.timeIntervalSinceReferenceDate, $0, light: 0.72...1) }), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            }
        }
        .frame(width: 32, height: 18).accessibilityHidden(true)
    }
}
