import AppKit
import SwiftUI

/// The assistant's past conversations. Claude Code saves them as one file each; Effie lists them and deletes old ones.
struct Chat: Identifiable, Equatable, Sendable {
    struct Line: Identifiable, Equatable, Sendable { let id: Int; let mine: Bool; var text: String }
    let id: String          // Claude Code's session id, and the file's name
    let file: URL
    let used: Date
    let title: String       // the first thing the user said

    static let days = 7.0

    /// Where Claude Code keeps the chats held in Effie's own folder. Projects' chats live elsewhere and are never touched.
    @MainActor static var folder: URL {
        let path = ClaudeSession.workspace.resolvingSymlinksInPath().path
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
            .appendingPathComponent(String(path.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }))
    }

    static func all(in folder: URL) -> [Chat] {
        entries(folder).filter { $0.pathExtension == "jsonl" }.compactMap { f in
            guard let used = changed(f), let h = try? FileHandle(forReadingFrom: f) else { return nil }
            defer { try? h.close() }
            // The first request comes early; the rest of the file can be large.
            guard let head = try? h.read(upToCount: 512_000), let first = lines(head).first(where: \.mine) else { return nil }
            return Chat(id: f.deletingPathExtension().lastPathComponent, file: f, used: used, title: first.text)
        }.sorted { $0.used > $1.used }
    }

    func read() -> [Line] { (try? Data(contentsOf: file)).map(Self.lines) ?? [] }

    /// What was said, without tool use and other bookkeeping.
    static func lines(_ d: Data) -> [Line] {
        var out: [Line] = []
        for raw in d.split(separator: 10) {
            guard let o = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
                  let type = o["type"] as? String, type == "user" || type == "assistant",
                  o["isMeta"] as? Bool != true, o["isSidechain"] as? Bool != true,
                  let c = (o["message"] as? [String: Any])?["content"] else { continue }
            let parts = (c as? String).map { [$0] } ?? (c as? [[String: Any]] ?? []).compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
            let text = parts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty || text.hasPrefix("[Request interrupted") { continue }
            if type == "assistant", let l = out.last, !l.mine { out[out.count - 1].text += "\n\n" + text }
            else { out.append(Line(id: out.count, mine: type == "user", text: text)) }
        }
        return out
    }

    /// Deletes chats nobody has used for a while. Only touches files named like Claude Code's chats.
    @discardableResult
    static func tidy(_ folder: URL, olderThan age: TimeInterval = days * 86400, keep: Set<String> = []) -> Int {
        let limit = Date().addingTimeInterval(-age), m = FileManager.default
        var gone = 0
        for f in entries(folder) where f.pathExtension == "jsonl" {
            let id = f.deletingPathExtension().lastPathComponent
            guard !keep.contains(id), let used = changed(f), used < limit, (try? m.removeItem(at: f)) != nil else { continue }
            gone += 1
        }
        // Each chat may have a folder of long results beside it.
        for f in entries(folder) where f.pathExtension.isEmpty {
            let id = f.lastPathComponent
            guard !keep.contains(id), !m.fileExists(atPath: f.path + ".jsonl"), let used = changed(f), used < limit else { continue }
            try? m.removeItem(at: f)
        }
        return gone
    }

    private static func entries(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil }
    }
    private static func changed(_ f: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date
    }
}

struct ChatsView: View {
    let folder: URL
    let current: String?
    let resume: (Chat) -> Void
    @Held private var chats: [Chat]?
    @Held private var chosen: String?
    @Held private var lines: [Chat.Line] = []

    var body: some View {
        NavigationSplitView {
            List(chats ?? [], selection: $chosen) { c in
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.title).lineLimit(2)
                    Text(c.id == current ? "Current conversation" : c.used.formatted(.relative(presentation: .named)))
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical, 3)
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 250)
            .safeAreaInset(edge: .bottom) {
                Text("Conversations are deleted \(Int(Chat.days)) days after you last use them.")
                    .font(.caption).foregroundStyle(.secondary).padding(10)
            }
        } detail: {
            if let c = chats?.first(where: { $0.id == chosen }) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(lines) { l in
                            Text(l.text).textSelection(.enabled)
                                .padding(l.mine ? 10 : 0)
                                .background(l.mine ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
                                .frame(maxWidth: .infinity, alignment: l.mine ? .trailing : .leading)
                                .padding(.leading, l.mine ? 60 : 0)
                                .accessibilityLabel((l.mine ? "You: " : "Effie: ") + l.text)
                        }
                    }.padding(20)
                }
                .id(c.id)
                .toolbar { Button("Continue") { resume(c) }.help("Pick this conversation back up by voice") }
            } else if chats?.isEmpty == true {
                ContentUnavailableView("No Past Conversations", systemImage: "bubble.left.and.bubble.right",
                                       description: Text("What you talk about with Effie will show up here."))
            } else if chats != nil {
                ContentUnavailableView("Choose a Conversation", systemImage: "bubble.left.and.bubble.right")
            }
        }
        .task {
            let f = folder
            chats = await Task.detached { Chat.all(in: f) }.value
            chosen = chats?.first?.id
        }
        .task(id: chosen) {
            lines = []
            guard let c = chats?.first(where: { $0.id == chosen }) else { return }
            let l = await Task.detached { c.read() }.value
            if !Task.isCancelled { lines = l }
        }
    }
}

@MainActor
enum ChatsWindow {
    private static var window: NSWindow?
    static func show(folder: URL, current: String?, resume: @escaping (Chat) -> Void) {
        let w = window ?? {
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 780, height: 520),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Past Conversations"; w.isReleasedWhenClosed = false; w.center()
            window = w
            return w
        }()
        // A new view each time, so the list is up to date.
        let host = NSHostingController(rootView: ChatsView(folder: folder, current: current) { c in w.close(); resume(c) }.id(UUID()))
        host.sizingOptions = []
        let frame = w.frame
        w.contentViewController = host
        w.setFrame(frame, display: true)
        NSApp.activate(); w.makeKeyAndOrderFront(nil)
    }
}
