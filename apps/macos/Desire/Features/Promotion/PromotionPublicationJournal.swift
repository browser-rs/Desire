import Darwin
import Foundation

/// Serialization boundary for durable before-send writes. Unlike debounced
/// DiskStore saves, an acknowledgement means the atomic journal write finished.
actor PromotionPublicationJournal {
    enum Failure: Error { case unlocked }
    private var descriptor: Int32?
    private let url: URL
    init(url: URL) { self.url = url }

    /// Kernel-owned lock: process exit releases it, unlike a time-based lease.
    /// One global journal lane prevents two app processes overwriting snapshots.
    func acquire() -> Bool {
        guard descriptor == nil else { return false }
        do { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true) }
        catch { return false }
        let fd = open(url.appendingPathExtension("lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return false }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { close(fd); return false }
        descriptor = fd
        return true
    }

    func release() {
        if let fd = descriptor { _ = flock(fd, LOCK_UN); close(fd); descriptor = nil }
    }

    func read() throws -> Data? {
        guard descriptor != nil else { throw Failure.unlocked }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    func write(_ data: Data) throws {
        guard descriptor != nil else { throw Failure.unlocked }
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: url.path) {
            let backup = url.appendingPathExtension("bak")
            if fm.fileExists(atPath: backup.path) { try fm.removeItem(at: backup) }
            try fm.copyItem(at: url, to: backup)
        }
        try data.write(to: url, options: .atomic)
    }
}
