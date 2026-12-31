import simd
import SwiftUI

/// Paints the inside of the bubble. The default is `Lava`; the "Swirls" look here has rivers that wind into slow spirals.
/// Drawn small and enlarged smoothly, which is cheap and gives the soft edges of real liquid.
struct Fluid: View {
    var time: Double, voice: Double
    /// Chosen in the menu under Colors.
    static var swirls: Bool {
        get { prefs.bool(forKey: "swirls") }
        set { prefs.set(newValue, forKey: "swirls") }
    }
    var body: some View {
        GeometryReader { g in
            let swirls = Self.swirls
            if let i = swirls ? Self.paint(g.size, time, voice) : Lava.paint(g.size, time, voice) {
                Image(decorative: i, scale: 1).resizable().interpolation(.high).frame(width: g.size.width, height: g.size.height)
                    .blur(radius: (g.size.height > 200 ? 2.2 : 1.6) * (swirls ? 1 : 0.6), opaque: true)       // melts the painted pixels together
            }
        }
    }

    private struct Eddy { var c: SIMD2<Float>, r: Float, twist: Float }
    private static let shades = 72, lags = 24
    static let gamma: [UInt8] = (0...1023).map { i in
        let c = Double(i) / 1023
        return UInt8((c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055) * 255 + 0.5)
    }
    /// One stretch across a river, bank to bank: deep water, mid shades, a bright current, and back.
    private static let across: [Float] = [0.0, 0.2, 0.9, 1.7, 2.5, 3.3, 2.6, 1.6, 0.7]

    static func paint(_ size: CGSize, _ now: Double, _ voice: Double) -> CGImage? {
        guard size.width > 4, size.height > 4 else { return nil }
        let step = size.height > 200 ? 3.0 : 2.0                      // points per painted pixel
        let w = Int((size.width / step).rounded(.up)), h = Int((size.height / step).rounded(.up))
        let W = Float(size.width), H = Float(size.height), v = Float(voice)
        let t = now.truncatingRemainder(dividingBy: 100_000)
        func wave(_ speed: Double, _ phase: Double) -> Float { Float(sin(t * speed + phase)) }

        // Colors for every shade, at every stage of the change from one palette to the next.
        var table = [SIMD3<Float>](repeating: .zero, count: shades * lags * 2)
        for l in 0..<lags {
            for s in 0..<shades {
                let x = Double(s) / Double(shades - 1) * 4, lag = 0.42 * Double(l) / Double(lags - 1)
                table[l * shades + s] = SIMD3<Float>(Tide.rgb(now, x, lag: lag, light: 0...0.505, vivid: true))         // white text runs over these
                table[(lags + l) * shades + s] = SIMD3<Float>(Tide.rgb(now, x, lag: lag, light: 0...0.95, vivid: false))
            }
        }
        // Spirals: one about every 170 points, turning opposite ways, each wandering a little.
        var eddies: [Eddy] = []
        let rows = max(1, Int((H / 120).rounded())), cols = max(1, Int((W / 150).rounded()))
        for j in 0..<rows {
            for i in 0..<cols {
                let k = Double(j * 5 + i), odd = (i + j) % 2 == 0
                let x = W * (Float(i) + 0.5 + (j % 2 == 0 ? 0.12 : -0.12)) / Float(cols) + 16 * wave(0.19, k * 2.1)
                let y = H * (Float(j) + 0.5) / Float(rows) + min(14, H * 0.13) * wave(0.23, k * 1.3 + 1)
                eddies.append(Eddy(c: [x, y], r: 44 + 7 * wave(0.17, k) + 8 * v, twist: (odd ? 1 : -1) * (6.0 + 1.3 * wave(0.21, k * 1.9) + 1.5 * v)))
            }
        }
        // Lava bubbles rise, linger and sink; where two meet they join.
        let n = min(3 + Int(H / 130), 6)
        let lava: [SIMD3<Float>] = (0..<n).map { i in
            let k = Double(i), r = 12.5 + 3 * wave(0.31, k * 2.7) + 2 * v
            let x = W * (Float(i) + 0.5) / Float(n) + 34 * wave(0.11, k * 1.9 + 0.6)
            let y = H * (0.5 + 0.52 * wave(0.21 + 0.03 * k, k * 2.4))
            return [x, y, r]
        }
        let a1 = Float(t * 0.42), a2 = Float(t * 0.31), a3 = Float(t * 0.23), run = Float((t * 0.045).truncatingRemainder(dividingBy: 1))
        let count = Float(across.count)

        var px = [UInt8](repeating: 255, count: w * h * 4)
        for j in 0..<h {
            let y = (Float(j) + 0.5) * H / Float(h)
            for i in 0..<w {
                let x = (Float(i) + 0.5) * W / Float(w)
                var p = SIMD2<Float>(x, y)
                for e in eddies {                                     // wind the water around each eddy, tightest at its centre
                    let d = p - e.c, q = simd_length_squared(d) / (e.r * e.r)
                    if q > 5 { continue }
                    let a = e.twist * exp(-1.5 * sqrt(q)) * (1 - q / 5), s = sin(a), c = cos(a)
                    p = e.c + SIMD2(c * d.x - s * d.y, s * d.x + c * d.y)
                }
                // Rivers run left to right, bending as they go.
                let bend = 13 * sin(p.x * 0.021 - a1) + 6 * sin(p.x * 0.047 + p.y * 0.02 - a2) + 4 * sin(p.y * 0.06 + a3)
                var f = (p.y + bend + p.x * 0.13) / 104 + run
                f = (f - floor(f)) * count
                let b = Int(f) % across.count, m = f - floor(f), sm = m * m * (3 - 2 * m)
                var shade = across[b] + (across[(b + 1) % across.count] - across[b]) * sm

                var field: Float = 0, lift: Float = 0
                for o in lava {
                    let d = SIMD2(x - o.x, y - o.y), g = o.z * o.z / (simd_length_squared(d) + 1)
                    field += g; lift += g * (-d.x * 0.5 - d.y) / o.z
                }
                if field > 0.45 {
                    let rim = min((field - 0.45) / 0.3, 1)            // darker water around it, so it stands out
                    shade *= 1 - 0.75 * rim * rim
                    let k = min(max((field - 0.75) / 0.3, 0), 1)      // the bubble itself, lit from above
                    shade += (min(max(2.7 + 1.1 * lift / field, 1.3), 4) - shade) * k * k * (3 - 2 * k)
                }

                let u = x / W, z = y / H
                let lag = min(max((0.55 * (1 - u) + 0.45 * (1 - z)) * Float(lags - 1), 0), Float(lags - 1))
                let at = Int(lag + 0.5) * shades + Int(min(max(shade / 4, 0), 1) * Float(shades - 1) + 0.5)
                // Pale shades keep their full brightness only along the bottom and the right edge, clear of the words.
                let open = max(min(max((y - (H - 11)) / 9, 0), 1), min(max((x - (W - 13)) / 11, 0), 1))
                let c = table[at] + (table[at + lags * shades] - table[at]) * open
                let o = (j * w + i) * 4
                px[o] = gamma[Int(c.x * 1023)]; px[o + 1] = gamma[Int(c.y * 1023)]; px[o + 2] = gamma[Int(c.z * 1023)]
            }
        }
        return image(px, w, h)
    }
    static func image(_ px: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
        guard let data = CGDataProvider(data: Data(px) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
