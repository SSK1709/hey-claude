import simd
import SwiftUI

/// The bubble's colors: thirteen palettes, dark to light, that flow into one another.
enum Tide {
    /// Ordered so that neighbors share a hue and the change never passes through gray for long.
    private static let palettes: [(String, [Int])] = [
        ("Iris Ember", [0x140A2E, 0x4A1A8A, 0xC2308F, 0xFF6B4A, 0xFFD08A]),
        ("Golden Hour", [0x5B2A86, 0xE0567A, 0xFF9A3D, 0xFFCF5C, 0xFFF3C4]),
        ("Blood Orange", [0x3D0A12, 0xC92A1E, 0xFF6A2B, 0xFFB26B, 0xFFF1DC]),
        ("Butter Cocoa", [0x2A140B, 0x7A4524, 0xC68F4E, 0xF5D98C, 0xFFF6D6]),
        ("Persimmon Teal", [0x063B44, 0x117C82, 0x7CC4B0, 0xFFC58F, 0xF2603A]),
        ("Emerald Night", [0x04140F, 0x0B4534, 0x0F7D55, 0x5ED6A0, 0xDCFBE9]),
        ("Glacier Mint", [0x0B3A52, 0x1A8C9C, 0x4CCFC0, 0xA9F0DC, 0xEEFFF9]),
        ("Lime Cobalt", [0x0A1F6B, 0x1B55C4, 0x4FA9A6, 0xC8E06C, 0xF3F8B8]),
        ("Tangerine Sky", [0x1546C8, 0x5C9DF5, 0xC4DAF0, 0xFFC08A, 0xFF6B2C]),
        ("Alpine Dusk", [0x101B3A, 0x35427F, 0x7D5BA8, 0xF09AA8, 0xFFE0C7]),
        ("Orchid Sky", [0x111A5E, 0x3E63F0, 0x9A8CFF, 0xDDA8FF, 0xFBE8FF]),
        ("Ultraviolet", [0x0B0620, 0x2B1480, 0x5B2BFF, 0xA67BFF, 0xEBDDFF]),
        ("Black Plum", [0x1C0A26, 0x53205F, 0x9A4794, 0xDDA3CB, 0xF9E6F2]),
    ]
    static var names: [String] { palettes.map(\.0) }
    static let seconds = 5.5                             // per palette
    static var fixed: Double?                            // design preview: hold one palette

    // Colors are mixed in OKLab, where halfway between two colors looks halfway.
    private static let lab: [[SIMD3<Double>]] = palettes.map { $0.1.map(toLab) }
    private static func toLab(_ v: Int) -> SIMD3<Double> {
        func lin(_ i: Int) -> Double { let c = Double(i & 255) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = lin(v >> 16), g = lin(v >> 8), b = lin(v)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s]
    }
    private static func cube(_ v: Double) -> Double { v * v * v }
    private static func linear(_ c: SIMD3<Double>) -> SIMD3<Double> {
        let l = cube(c.x + 0.3963377774 * c.y + 0.2158037573 * c.z)
        let m = cube(c.x - 0.1055613458 * c.y - 0.0638541728 * c.z)
        let s = cube(c.x - 0.0894841775 * c.y - 1.2914855480 * c.z)
        return simd_clamp([4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                           -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                           -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s], .zero, .one)
    }
    private static func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ f: Double) -> SIMD3<Double> { a + (b - a) * f }
    private static func tone(_ p: Int, _ x: Double) -> SIMD3<Double> {
        let x = min(max(x, 0), 4), i = min(Int(x), 3)
        return mix(lab[p][i], lab[p][i + 1], x - Double(i))
    }

    /// Pale shades turn muddy when darkened, so step to the nearest richer one in the same palette.
    private static let richer: [[Double]] = (0..<lab.count).map { p in (0...80).map { search(p, Double($0) / 20) } }
    private static func strong(_ p: Int, _ x: Double) -> Double {
        let k = min(max(x, 0), 4) * 20, i = min(Int(k), 79)
        return richer[p][i] + (richer[p][i + 1] - richer[p][i]) * (k - Double(i))
    }
    private static func search(_ p: Int, _ x: Double) -> Double {
        for d in stride(from: 0.0, through: 4, by: 0.1) {
            for y in [x - d, x + d] where y >= 0 && y <= 4 {
                let c = tone(p, y)
                if c.x <= 0.79, y < 0.6 || c.y * c.y + c.z * c.z > 0.0064 { return y }
            }
        }
        return x
    }

    /// The color at brightness step `x` (0 dark ... 4 light). `lag` is how late the next palette arrives there, in palettes.
    /// Lightness can be kept inside a range so that text and symbols stay readable whatever the palette.
    static func at(_ t: Double, _ x: Double, lag: Double = 0, light: ClosedRange<Double> = 0...1, vivid: Bool = false) -> Color {
        let c = rgb(t, x, lag: lag, light: light, vivid: vivid)
        return Color(.sRGBLinear, red: c.x, green: c.y, blue: c.z)
    }
    /// The same as linear red, green and blue.
    static func rgb(_ t: Double, _ x: Double, lag: Double, light: ClosedRange<Double>, vivid: Bool) -> SIMD3<Double> {
        let n = lab.count, q = (fixed ?? t / seconds) - (fixed == nil ? lag : 0)
        let whole = floor(q), i = ((Int(whole) % n) + n) % n
        let f = min(max((q - whole - 0.35) / 0.65, 0), 1), e = f * f * (3 - 2 * f)      // rest a moment, then flow on
        let (a, b) = (i, (i + 1) % n)
        var c = vivid ? mix(tone(a, strong(a, x)), tone(b, strong(b, x)), e) : mix(tone(a, x), tone(b, x), e)
        let l = min(max(c.x, light.lowerBound), light.upperBound)
        if l < c.x { let k = max(l / c.x, 0.8) * 1.12; c.y *= k; c.z *= k }
        c.x = l
        return linear(c)
    }
}

/// Fills a small part (rim, slider, buttons) with the current palette.
struct Tinted<V: View>: View {
    @ViewBuilder var content: (Double) -> V
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 5, paused: still)) { content($0.date.timeIntervalSinceReferenceDate) }
    }
}
/// Light, warm end of the palette behind dark symbols.
struct TideFill: View {
    var body: some View {
        Tinted { t in LinearGradient(colors: [Tide.at(t, 3.8, light: 0.8...1), Tide.at(t, 2.8, light: 0.7...1)], startPoint: .top, endPoint: .bottom) }
    }
}
