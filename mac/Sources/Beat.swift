import Foundation

/// Diagnostics: notices when the main thread stops responding.
final class Beat: @unchecked Sendable {
    private let lock = NSLock()
    private var last = ProcessInfo.processInfo.systemUptime, n = 0, most = 0.0
    func hit() { lock.lock(); let t = ProcessInfo.processInfo.systemUptime; most = max(most, t - last); last = t; lock.unlock() }
    func next() { lock.lock(); n += 1; lock.unlock() }
    var age: Double { lock.lock(); defer { lock.unlock() }; return ProcessInfo.processInfo.systemUptime - last }
    var worst: Double { lock.lock(); defer { lock.unlock() }; return most }
    var rounds: Int { lock.lock(); defer { lock.unlock() }; return n }
}
