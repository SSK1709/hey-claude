import AppKit
import SwiftUI

/// A long reply is shown a passage at a time, in step with the voice.
struct Captions: Equatable {
    static let width = 318.0, lines = 3
    private(set) var pages: [String] = []
    private var starts: [Int] = []               // where each page begins, counted in spoken characters

    static func height(_ s: String, width: Double = width) -> Double {
        let p = NSMutableParagraphStyle(); p.lineSpacing = 1.5
        return NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 13.5), .paragraphStyle: p])
            .boundingRect(with: CGSize(width: width, height: 1e6), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
    }
    private static let limit = height(Array(repeating: "Ag", count: lines).joined(separator: "\n")) + 2
    private static func fits(_ s: String) -> Bool { height(s) <= limit }

    /// Breaks between sentences where possible. Adding sentences never moves earlier breaks.
    init(_ sentences: [String] = []) {
        var page = "", start = 0, at = 0
        func turn() { if !page.isEmpty { pages.append(page); starts.append(start) }; page = ""; start = at }
        var end = 0
        for s in sentences {
            end += s.count
            if !page.isEmpty, !Self.fits(page + " " + s) { turn() }
            if Self.fits(page.isEmpty ? s : page + " " + s) { page += (page.isEmpty ? "" : " ") + s; at += s.count; continue }
            for w in s.split(whereSeparator: \.isWhitespace) {       // one very long sentence
                if !page.isEmpty, !Self.fits(page + " " + w) { turn() }
                page += (page.isEmpty ? "" : " ") + w; at += w.count + 1
            }
            at = end
        }
        turn()
    }
    func page(at position: Double) -> Int { max(0, (starts.lastIndex { Double($0) <= position + 0.5 }) ?? 0) }
}

/// The whole reply. Scrolls along with the voice until the user scrolls it themself.
struct FullReply: View {
    let text: String, progress: Double, reading: Bool
    static let tallest = 340.0
    @Held private var position = ScrollPosition()
    @Held private var follow = true
    var body: some View {
        let tall = Captions.height(text) + 6, shown = min(tall, Self.tallest)
        ScrollView {
            Text(text).font(.system(size: 13.5)).lineSpacing(1.5).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: Captions.width, alignment: .leading)
                .padding(.bottom, tall > shown ? 16 : 0)         // the last line can scroll clear of the fade
        }
        .scrollPosition($position)
        .scrollIndicators(tall > shown ? .visible : .never)
        .frame(width: Captions.width, height: shown)
        .mask { VStack(spacing: 0) { Color.black; if tall > shown { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14) } } }
        .onScrollPhaseChange { _, new in if new == .interacting || new == .tracking { follow = false } }
        .onChange(of: progress, initial: true) {
            guard follow, reading, tall > shown else { return }
            withAnimation(.easeInOut(duration: 0.5)) { position.scrollTo(y: min(max(0, progress * tall - shown * 0.45), tall - shown + 16)) }
        }
    }
}
