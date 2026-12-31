import SwiftUI

enum Mood { case idle, listening, working, speaking, asking, sad }

/// The Claude character on its 12 x 8 pixel grid. Every mood is a pose computed from the clock,
/// so moods can be blended into each other at any moment.
struct Clawd: View {
    var mood: Mood
    var level: () -> Double                      // microphone loudness, 0...1
    var calm = false                             // small and on screen for a long time: fewer frames
    @Held private var old: Mood = .idle
    @Held private var changed = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var still

    static let scale = 0.5                       // how big the character is on screen
    static let size = CGSize(width: 168, height: 104)      // the drawing, before scaling
    static let headroom = 42.0 * scale                  // empty space above the head when standing
    static let coral = Color(red: 0.851, green: 0.467, blue: 0.341)

    var body: some View {
        TimelineView(.animation(minimumInterval: calm ? 1 / 24 : 1 / 60, paused: still)) { tl in
            Canvas { ctx, _ in
                ctx.scaleBy(x: Self.scale, y: Self.scale)
                let t = tl.date.timeIntervalSinceReferenceDate, l = level()
                let k = still ? 1 : ease(tl.date.timeIntervalSince(changed) / 0.32)
                let time = still ? 0.6 : t
                let p = Pose.of(old, time, l).mixed(with: Pose.of(mood, time, l), k)
                Self.draw(&ctx, Self.size, p, time, l)
            }
        }
        .frame(width: Self.size.width * Self.scale, height: Self.size.height * Self.scale)
        .onChange(of: mood) { o, _ in old = o; changed = Date() }
        .accessibilityHidden(true)
    }

    private static func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ p: Pose, _ t: Double, _ level: Double) {
        let u = 7.0, ground = size.height - 6, cx = size.width / 2
        // Contact shadow tightens as the character leaves the ground.
        let sw = 66 * p.sx * (1 - min(p.hop / 40, 0.5))
        ctx.drawLayer { c in
            c.addFilter(.blur(radius: 3))
            c.fill(Path(ellipseIn: CGRect(x: cx - sw / 2, y: ground - 2, width: sw, height: 5)), with: .color(Iris.night.opacity(0.55)))
        }
        if p.waves > 0.01 { waves(&ctx, CGPoint(x: cx, y: ground - 4.6 * u), p.waves, t, level) }

        // Grid space: x -6...6, y 0 (feet) up to -8 (top of head).
        var g = ctx
        g.translateBy(x: cx, y: ground - p.hop)
        g.rotate(by: .radians(p.lean))
        g.scaleBy(x: u * p.sx, y: u * p.sy)

        var body = Path(CGRect(x: -4, y: -8, width: 8, height: 6.02))
        for (i, x) in [-4.0, -2, 1, 3].enumerated() {
            body.addRect(CGRect(x: x, y: -2.5, width: 1, height: 2.5 - p.legs[i]))
        }
        for (side, arm, turn) in [(-1.0, p.armL, p.turnL), (1.0, p.armR, p.turnR)] {
            let r = CGRect(x: side < 0 ? -6 : 3.4, y: -1, width: 2.6, height: 2)
            let m = CGAffineTransform(translationX: 0, y: -5 - arm)
                .translatedBy(x: side * 4, y: 0).rotated(by: -side * turn).translatedBy(x: -side * 4, y: 0)
            body.addPath(Path(r).applying(m))
        }
        g.fill(body, with: .color(coral))

        for x in [-2.5, 2.5] {
            let h = max(p.eye, 0.14), w = p.eye < 0.3 ? 1.25 : 1.0
            g.fill(Path(CGRect(x: x - w / 2 + p.lookX, y: -6.5 - h / 2 - p.lookY, width: w, height: h)), with: .color(Iris.night))
        }
        if p.laptop > 0.01 { laptop(&ctx, CGPoint(x: cx, y: ground), u, p.laptop, t) }
        if p.mark > 0.01 {
            var m = ctx
            m.translateBy(x: cx + 9.3 * u, y: ground - 5.6 * u - p.hop); m.scaleBy(x: u * p.mark, y: u * p.mark)
            m.fill(Path(CGRect(x: -0.5, y: -2, width: 1, height: 2.4)), with: .color(Iris.gold))
            m.fill(Path(CGRect(x: -0.5, y: 0.9, width: 1, height: 1)), with: .color(Iris.gold))
        }
    }

    /// Pixel sound waves that travel in towards the character and grow with the voice.
    private static func waves(_ ctx: inout GraphicsContext, _ c: CGPoint, _ amount: Double, _ t: Double, _ level: Double) {
        let colors = [Iris.gold, Iris.ember, Iris.magenta]
        for i in 0..<3 {
            let phase = 1 - (t * 0.9 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            let x = 50 + phase * 28, h = 5 + (6 + 24 * level) * (0.35 + 0.65 * phase)
            let a = sin(phase * .pi) * amount * (0.5 + 0.5 * min(level * 1.6, 1))
            for s in [-1.0, 1] {
                ctx.fill(Path(roundedRect: CGRect(x: c.x + s * x - 2, y: c.y - h / 2, width: 4, height: h), cornerRadius: 1), with: .color(colors[i].opacity(a)))
            }
        }
    }

    private static func laptop(_ ctx: inout GraphicsContext, _ o: CGPoint, _ u: Double, _ k: Double, _ t: Double) {
        let drop = (1 - k) * 10
        // Finished bits of work float up out of the screen.
        let colors = [Iris.gold, Iris.ember, Iris.magenta, Iris.gold, Iris.ember]
        for i in 0..<5 {
            let q = (t * 0.55 + Double(i) * 0.2).truncatingRemainder(dividingBy: 1)
            let side = i % 2 == 0 ? 1.0 : -1.0
            let x = o.x + side * (46 + 12 * q + 4 * sin(q * 7 + Double(i))), y = o.y - 20 - 58 * q, s = 4.5 * (1 - q * 0.5)
            ctx.fill(Path(CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s)), with: .color(colors[i].opacity(sin(q * .pi) * k)))
        }
        var c = ctx
        c.opacity = k
        c.translateBy(x: o.x, y: o.y + drop)
        let lid = Path(roundedRect: CGRect(x: -3.4 * u, y: -4 * u, width: 6.8 * u, height: 3.6 * u), cornerRadius: 2.5)
        c.fill(lid, with: .linearGradient(Gradient(colors: [Iris.violetLight, Iris.violet]), startPoint: .init(x: 0, y: -4 * u), endPoint: .zero))
        c.stroke(lid, with: .color(.white.opacity(0.28)), lineWidth: 0.8)
        c.fill(Path(roundedRect: CGRect(x: -4.3 * u, y: -0.65 * u, width: 8.6 * u, height: 0.75 * u), cornerRadius: 2), with: .color(Color(red: 0.86, green: 0.80, blue: 0.95)))
        let glow = 0.65 + 0.35 * sin(t * 4)
        c.fill(Path(CGRect(x: -0.5 * u, y: -2.7 * u, width: u, height: u)), with: .color(Iris.gold.opacity(glow)))
    }
}

private func ease(_ x: Double) -> Double { let c = min(max(x, 0), 1); return c * c * (3 - 2 * c) }

struct Pose {
    var hop = 0.0, sx = 1.0, sy = 1.0, lean = 0.0
    var armL = 0.0, armR = 0.0, turnL = 0.0, turnR = 0.0     // grid units up, radians up
    var eye = 1.0, lookX = 0.0, lookY = 0.0
    var legs = [0.0, 0, 0, 0]
    var laptop = 0.0, waves = 0.0, mark = 0.0

    /// Keep volume while squashing and stretching.
    mutating func stretch(_ s: Double) { sy = s; sx = 1 + (1 - s) * 0.7 }

    /// 0...1...0 for `length` seconds out of every `every`.
    private static func now_(_ t: Double, every: Double, length: Double, at: Double = 0) -> Double {
        let x = (t + at).truncatingRemainder(dividingBy: every)
        return x < length ? x / length : 0
    }
    private static func blink(_ t: Double) -> Double {
        let q = max(sin(now_(t, every: 3.4, length: 0.17) * .pi), sin(now_(t, every: 8.3, length: 0.17, at: 2.1) * .pi))
        return 1 - q
    }
    /// Crouch, leap, land: one bouncy hop as q goes 0...1.
    private mutating func leap(_ q: Double, height: Double) {
        guard q > 0 else { return }
        if q < 0.22 { stretch(1 - 0.16 * sin(q / 0.22 * .pi / 2)) }
        else if q < 0.72 {
            let a = (q - 0.22) / 0.5
            hop = height * 4 * a * (1 - a); stretch(1 + 0.1 * cos(a * .pi * 2) * (a < 0.25 || a > 0.75 ? 1 : 0.3))
            armL = 0.9 * sin(a * .pi); armR = armL
        } else { let a = (q - 0.72) / 0.28; stretch(1 - 0.17 * exp(-3 * a) * cos(a * 9)) }
    }

    static func of(_ m: Mood, _ t: Double, _ level: Double) -> Pose {
        var p = Pose()
        switch m {
        case .idle:
            p.stretch(1 + 0.022 * sin(t * 2.3))
            p.armL = 0.12 * sin(t * 2.3 - 0.6); p.armR = p.armL
            p.eye = blink(t)
            let look = now_(t, every: 6.5, length: 2.2, at: 1)          // glance one way, then the other
            p.lookX = look == 0 ? 0 : 0.55 * (look < 0.5 ? -1 : 1) * min(1, 6 * min(abs(look - 0.5), min(look, 1 - look)))
            let wave = now_(t, every: 9, length: 1.5, at: 4)            // a little wave
            if wave > 0 { let e = sin(wave * .pi); p.armR += 1.5 * min(e * 1.6, 1); p.turnR = min(e * 1.6, 1) * (0.55 + 0.3 * sin(wave * 26)) }
            p.leap(now_(t, every: 9, length: 0.85), height: 11)
        case .listening:
            let v = min(level * 1.4, 1)
            p.stretch(1.02 + 0.02 * sin(t * 3) + 0.09 * v)
            p.lean = 0.045 + 0.02 * sin(t * 1.7)                         // leaning in, one hand cupped to an ear
            p.eye = 0.2 + 1.05 * blink(t); p.lookY = 0.15; p.lookX = 0.35 + 0.2 * sin(t * 1.7)
            p.armL = -0.25 + 0.15 * sin(t * 3); p.turnL = -0.12
            p.armR = 1.55 + 0.3 * v; p.turnR = 0.62 + 0.08 * sin(t * 3)
            p.waves = 1
        case .working:
            p.stretch(0.985 + 0.018 * abs(sin(t * 9)))
            p.laptop = 1
            p.armL = -0.75 + 0.42 * max(0, sin(t * 19)); p.armR = -0.75 + 0.42 * max(0, -sin(t * 19))
            p.turnL = -0.22; p.turnR = -0.22
            p.lookY = -0.42; p.lookX = 0.5 * (((t * 0.8).truncatingRemainder(dividingBy: 1)) * 2 - 1)   // reading along the lines
            p.eye = 0.85 * blink(t)
            let up = now_(t, every: 5.2, length: 0.9)                   // looks up to think
            if up > 0 { let e = min(sin(up * .pi) * 2, 1); p.lookY += 0.75 * e; p.lookX *= 1 - e; p.eye += 0.2 * e }
        case .speaking:
            let s = abs(sin(t * 7.3)) * (0.55 + 0.45 * sin(t * 2.9))    // syllable-like bobbing
            p.stretch(1 + 0.055 * s); p.hop = 2.2 * max(s, 0)
            p.lean = 0.035 * sin(t * 2.1)
            p.armL = 0.55 + 0.75 * sin(t * 3.1); p.armR = 0.55 - 0.75 * sin(t * 3.1)
            p.turnL = 0.22 * sin(t * 3.1); p.turnR = -p.turnL
            p.eye = blink(t); p.lookX = 0.2 * sin(t * 1.3)
        case .asking:
            p.stretch(1.02 + 0.02 * sin(t * 4)); p.lean = -0.05
            p.armR = 1.9; p.turnR = 0.75 + 0.22 * sin(t * 7)
            p.eye = 0.1 + 1.1 * blink(t); p.mark = 1 + 0.12 * sin(t * 5)
        case .sad:
            p.stretch(0.93 + 0.012 * sin(t * 1.4)); p.armL = -0.9; p.armR = -0.9; p.turnL = -0.35; p.turnR = -0.35
            p.eye = 0.28; p.lookY = -0.35
        }
        return p
    }

    func mixed(with b: Pose, _ k: Double) -> Pose {
        if k >= 1 { return b }
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * k }
        var r = Pose()
        r.hop = m(hop, b.hop) + 7 * sin(k * .pi); r.sx = m(sx, b.sx); r.sy = m(sy, b.sy); r.lean = m(lean, b.lean)
        r.armL = m(armL, b.armL); r.armR = m(armR, b.armR); r.turnL = m(turnL, b.turnL); r.turnR = m(turnR, b.turnR)
        r.eye = m(eye, b.eye); r.lookX = m(lookX, b.lookX); r.lookY = m(lookY, b.lookY)
        r.legs = zip(legs, b.legs).map(m); r.laptop = m(laptop, b.laptop); r.waves = m(waves, b.waves); r.mark = m(mark, b.mark)
        return r
    }
}
