import CryptoKit
import Foundation

/// One value kept in one file. Everything happens on its own queue, never on the main thread.
///
/// Changes that follow each other are written once. A file is replaced as a whole, so a crash leaves the old one or the
/// new one, never half of it. What is on the disk already is not written again.
public final class SavedFile<Value: Codable & Sendable>: @unchecked Sendable {
    /// Nil keeps nothing: private windows.
    private let url: URL?
    private let delay: TimeInterval
    // Only used on the queue.
    private let queue = DispatchQueue(label: "selancar.file", qos: .utility)
    private var waiting: Value?
    private var isScheduled = false
    /// Of what is in the file. The bytes themselves would stay in memory twice.
    private var written: SHA256Digest?

    public init(_ url: URL?, delay: TimeInterval = 0.8) {
        self.url = url
        self.delay = delay
    }

    /// Nil when there is no file, or when it cannot be read. A broken one is put aside, not deleted.
    public func load() async -> Value? {
        await withCheckedContinuation { done in
            queue.async { [self] in
                if let waiting { return done.resume(returning: waiting) }
                guard let url, let data = try? Data(contentsOf: url) else { return done.resume(returning: nil) }
                let value = try? JSONDecoder().decode(Value.self, from: data)
                written = SHA256.hash(data: data)
                if value == nil {
                    let aside = url.appendingPathExtension("broken")
                    try? FileManager.default.removeItem(at: aside)
                    try? FileManager.default.moveItem(at: url, to: aside)
                }
                done.resume(returning: value)
            }
        }
    }

    /// The file as it is now, beside it under another name. One that is there already stays.
    public func keepCopy(_ name: String) async {
        await withCheckedContinuation { done in
            queue.async { [self] in
                if let url {
                    try? FileManager.default.copyItem(at: url, to: url.deletingLastPathComponent().appending(path: name))
                }
                done.resume()
            }
        }
    }

    public func save(_ value: Value) {
        guard url != nil else { return }
        queue.async { [self] in
            waiting = value
            guard !isScheduled else { return }
            isScheduled = true
            queue.asyncAfter(deadline: .now() + delay) { [self] in write() }
        }
    }

    /// Returns once everything is on the disk.
    public func flush() async {
        await withCheckedContinuation { done in
            queue.async { [self] in
                write()
                done.resume()
            }
        }
    }

    private func write() {
        isScheduled = false
        guard let url, let value = waiting else { return }
        waiting = nil
        let encoder = JSONEncoder()
        // Without an order the same value is other bytes each time.
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(value) else { return }
        let digest = SHA256.hash(data: data)
        guard digest != written || !FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        written = (try? data.write(to: url, options: .atomic)) == nil ? nil : digest
    }
}
