import AppKit
// A small window for testing the screen tools. It writes what happened to the file named in its first argument.
let log = CommandLine.arguments[1]
func note(_ s: String) { let h = FileHandle(forWritingAtPath: log)!; h.seekToEndOfFile(); h.write(Data((s + "\n").utf8)) }
final class D: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 520, height: 360), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    let name = NSTextField(), secret = NSSecureTextField(), said = NSTextField(labelWithString: "Nothing yet")
    func button(_ t: String, _ x: Int, _ y: Int) { let b = NSButton(title: t, target: self, action: #selector(hit)); b.frame = CGRect(x: x, y: y, width: 140, height: 32); w.contentView!.addSubview(b) }
    @objc func hit(_ b: NSButton) { note("\(b.title)|\(name.stringValue)"); said.stringValue = "\(b.title) pressed" }
    @objc func entered() { note("return|\(name.stringValue)") }
    func applicationDidFinishLaunching(_ n: Notification) {
        w.title = "Practice"; w.level = .normal
        name.frame = CGRect(x: 30, y: 280, width: 300, height: 24); name.placeholderString = "Your message"; name.target = self; name.action = #selector(entered)
        secret.frame = CGRect(x: 30, y: 240, width: 300, height: 24); secret.placeholderString = "Password"
        said.frame = CGRect(x: 30, y: 180, width: 300, height: 24)
        [name, secret, said].forEach(w.contentView!.addSubview)
        let spot = NSBox(frame: CGRect(x: 400, y: 240, width: 60, height: 60)); spot.boxType = .custom; spot.borderWidth = 0; spot.fillColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1); w.contentView!.addSubview(spot)
        button("Blue", 30, 100); button("Green", 190, 100); button("Send", 350, 100)
        let bar = NSMenu(), top = NSMenuItem(), edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        bar.addItem(NSMenuItem()); bar.addItem(top); top.submenu = edit; NSApp.mainMenu = bar
        w.center(); if CommandLine.arguments.contains("top"), let v = NSScreen.main?.visibleFrame { w.setFrameTopLeftPoint(CGPoint(x: v.midX - 260, y: v.maxY)) }      // partly under Effie's bubble
        w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
}
let d = D(); NSApplication.shared.delegate = d; NSApp.setActivationPolicy(.regular); NSApp.run()
