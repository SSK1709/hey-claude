import simd
import SwiftUI

/// The default look: a few long rivers of lava that cross the bubble, or bend back to the side they came from, and a few round bubbles.
/// Everything is one smooth liquid shape, so rivers and bubbles join and part softly, lit from above like glass.
enum Lava {
    private struct River { var p: [SIMD2<Float>], r: [Float] }

    /// Where each river enters, bends and leaves, as fractions of the bubble. Positions just outside 0...1 are off the edge.
    private static let wide: [[SIMD2<Float>]] = [
        [[-0.08, 0.20], [0.30, -0.10], [0.62, 1.10], [1.08, 0.62]],           // left to right
        [[0.10, 1.30], [0.16, 0.10], [0.42, 0.25], [0.46, 1.30]],             // up from the bottom and back down
        [[0.66, -0.30], [0.72, 0.55], [0.95, 0.60], [1.08, 0.02]],            // down from the top, out to the right
    ]
    private static let tall: [[SIMD2<Float>]] = [
        [[-0.10, 0.10], [0.45, 0.02], [0.50, 0.42], [1.10, 0.26]],            // left to right
        [[-0.10, 0.36], [0.85, 0.34], [0.80, 0.72], [-0.10, 0.66]],           // out from the left and back again
        [[1.10, 0.48], [0.62, 0.62], [0.95, 0.88], [0.52, 1.08]],             // right to bottom
        [[0.12, 1.08], [0.10, 0.84], [0.34, 0.80], [0.40, 1.08]],             // up from the bottom and back down
    ]

    static func paint(_ size: CGSize, _ now: Double, _ voice: Double) -> CGImage? {
        guard size.width > 4, size.height > 4 else { return nil }
        let big = size.height > 200, step = big ? 3.0 : 2.0
        let w = Int((size.width / step).rounded(.up)), h = Int((size.height / step).rounded(.up))
        let W = Float(size.width), H = Float(size.height), v = Float(voice)
        let t = now.truncatingRemainder(dividingBy: 100_000)
        func wave(_ speed: Double, _ phase: Double) -> Float { Float(sin(t * speed + phase)) }
        let scale = min(max(H / 110, 0.5), 1.35)

        // Deep water behind, lava in front: separate lightness ranges keep them apart in every palette, and white text readable on both.
        let shades = 48, lags = 32
        var deep = [SIMD3<Float>](repeating: .zero, count: shades * lags), lava = deep
        for l in 0..<lags {
            for s in 0..<shades {
                let x = Double(s) / Double(shades - 1) * 4, lag = 0.42 * Double(l) / Double(lags - 1)
                deep[l * shades + s] = SIMD3<Float>(Tide.rgb(now, x, lag: lag, light: 0.16...0.34, vivid: true))
                lava[l * shades + s] = SIMD3<Float>(Tide.rgb(now, x, lag: lag, light: 0.42...0.505, vivid: true))
            }
        }

        let paths = big ? tall : H < 60 ? Array(wide.prefix(1)) : wide
        let rivers: [River] = paths.enumerated().map { n, c in
            let k = Double(n) * 1.9
            let q = (0..<4).map { i -> SIMD2<Float> in                       // the banks wander slowly
                let j = k + Double(i) * 1.3, m: Float = i == 0 || i == 3 ? 0.5 : 1
                return c[i] * SIMD2(W, H) + SIMD2(20 * wave(0.17, j), min(20, H * 0.15) * wave(0.21, j * 1.7)) * m
            }
            var p: [SIMD2<Float>] = [], r: [Float] = []
            for i in 0...16 {
                let s = Float(i) / 16, u = 1 - s
                p.append(q[0] * (u * u * u) + q[1] * (3 * u * u * s) + q[2] * (3 * u * s * s) + q[3] * (s * s * s))
                r.append(scale * (n == 0 ? 13 : 10.5) * (1 + 0.2 * Float(sin(Double(s) * 8 - t * 0.9 + k)) + 0.15 * v))      // swells travel downstream
            }
            return River(p: p, r: r)
        }
        let count = big ? 4 : 3
        let bubbles: [SIMD3<Float>] = (0..<count).map { i in                 // rise, linger, sink
            let k = Double(i)
            return [W * (Float(i) + 0.55) / Float(count) + 22 * wave(0.10, k * 1.9 + 0.6),
                    H * (0.5 + 0.5 * wave(0.20 + 0.03 * k, k * 2.4)),
                    scale * (11.5 + 2 * wave(0.27, k * 2.7) + 2 * v)]
        }

        // Distance to the liquid's surface at every point (negative inside), with neighbors melting together.
        let melt: Float = 5 * scale
        // It changes smoothly, so it is worked out at every third pixel and filled in between.
        let gw = w + 2, gh = h + 2, sx = W / Float(w), sy = H / Float(h), skip = 3
        let cw = (gw - 1) / skip + 2, ch = (gh - 1) / skip + 2
        var coarse = [Float](repeating: 0, count: cw * ch)
        for j in 0..<ch {
            for i in 0..<cw {
                let p = SIMD2((Float(i * skip) - 0.5) * sx, (Float(j * skip) - 0.5) * sy)
                var sum: Float = 1e-12
                for o in rivers {
                    var best = Float.greatestFiniteMagnitude
                    for s in 0..<16 {
                        let a = o.p[s], ab = o.p[s + 1] - a, ap = p - a
                        let f = min(max(simd_dot(ap, ab) / max(simd_length_squared(ab), 0.01), 0), 1)
                        best = min(best, simd_length(ap - ab * f) - (o.r[s] + (o.r[s + 1] - o.r[s]) * f))
                    }
                    sum += exp(-best / melt)
                }
                for b in bubbles { sum += exp(-(simd_length(p - SIMD2(b.x, b.y)) - b.z) / melt) }
                coarse[j * cw + i] = -melt * log(sum)
            }
        }
        var dist = [Float](repeating: 0, count: gw * gh)
        // A cubic fit rather than straight lines, so highlights stay smooth.
        let fit: [SIMD4<Float>] = (0..<skip).map { k in
            let f = Float(k) / Float(skip), g = f * f, h = g * f
            return [(1 - 3 * f + 3 * g - h) / 6, (4 - 6 * g + 3 * h) / 6, (1 + 3 * f + 3 * g - 3 * h) / 6, h / 6]
        }
        var across = [Float](repeating: 0, count: gw * ch)
        for j in 0..<ch {
            for i in 0..<gw {
                let c = i / skip, m = fit[i % skip], o = j * cw
                across[j * gw + i] = m.x * coarse[o + max(c - 1, 0)] + m.y * coarse[o + c] + m.z * coarse[o + min(c + 1, cw - 1)] + m.w * coarse[o + min(c + 2, cw - 1)]
            }
        }
        for j in 0..<gh {
            let c = j / skip, m = fit[j % skip]
            let a = max(c - 1, 0) * gw, b = c * gw, d = min(c + 1, ch - 1) * gw, e = min(c + 2, ch - 1) * gw
            for i in 0..<gw { dist[j * gw + i] = m.x * across[a + i] + m.y * across[b + i] + m.z * across[d + i] + m.w * across[e + i] }
        }

        var px = [UInt8](repeating: 255, count: w * h * 4)
        let light = simd_normalize(SIMD2<Float>(-0.45, -0.9)), lip = 3.2 * max(scale, 0.7)
        for j in 0..<h {
            for i in 0..<w {
                let at = (j + 1) * gw + i + 1, d = dist[at]
                let n = SIMD2(dist[at + 1] - dist[at - 1], dist[at + gw] - dist[at - gw]) / SIMD2(2 * sx, 2 * sy)
                let facing = simd_dot(n, light)                              // 1 on the lit bank, -1 on the shaded one
                let u = (Float(i) + 0.5) / Float(w), z = (Float(j) + 0.5) / Float(h)
                let row = Int((0.55 * (1 - u) + 0.45 * (1 - z)) * Float(lags - 1) + 0.5) * shades
                func pick(_ s: Float) -> Int { row + Int(min(max(s / 4, 0), 1) * Float(shades - 1) + 0.5) }

                let glow = exp(-max(d, 0) / (9 * scale))
                let water = deep[pick(0.2 + 0.7 * z + 1.1 * glow)]
                let core = min(max(-d / (11 * scale), 0), 1)
                var c = lava[pick(1.7 + 1.5 * core + 0.35 * facing * (1 - core))]
                let edge = exp(-(d + lip) * (d + lip) / (lip * lip * 0.5))   // the thin bright lip that makes it look like glass
                c += (SIMD3<Float>(repeating: 1) - c) * (0.22 * edge * max(facing, 0))
                c *= 1 - 0.30 * edge * max(-facing, 0)
                let a = min(max(0.5 - d / 2.4, 0), 1), m = a * a * (3 - 2 * a)
                c = water + (c - water) * m
                c += (SIMD3<Float>(repeating: 1) - c) * (0.03 * max(1 - 2 * z, 0))          // light falling on the glass from above
                let o = (j * w + i) * 4
                px[o] = Fluid.gamma[Int(c.x * 1023)]; px[o + 1] = Fluid.gamma[Int(c.y * 1023)]; px[o + 2] = Fluid.gamma[Int(c.z * 1023)]
            }
        }
        return Fluid.image(px, w, h)
    }
}
