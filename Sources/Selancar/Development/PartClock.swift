import Foundation
import os

/// A part of the engine check that hangs ends the app after its limit. That goes on beside the main thread, which may be what
/// hangs, for example in a question that nobody answers. scripts/testing/run.py then starts the app again for the rest.
nonisolated final class PartClock: Sendable {
    private struct State {
        var part = "", last = "", began = ContinuousClock.now, limit = 0.0, isWatching = false
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    func begin(_ part: String, _ limit: Double) {
        let isFirst = state.withLock { state in
            defer { state.isWatching = true }
            (state.part, state.limit, state.began, state.last) = (part, limit, .now, "")
            return !state.isWatching
        }
        guard isFirst else { return }
        Thread.detachNewThread { [self] in
            while true {
                Thread.sleep(forTimeInterval: 1)
                let now = state.withLock { $0 }
                guard ContinuousClock.now - now.began > .seconds(now.limit) else { continue }
                giveUp("\(now.part) is not done after \(Int(now.limit)) s")
            }
        }
    }

    func last(_ check: String) { state.withLock { $0.last = check } }

    /// - Parameter why: A sentence for whoever reads the log.
    func giveUp(_ why: String) -> Never {
        let now = state.withLock { $0 }
        // What it was doing, or nobody can find out any more. Now and then "sample" hangs itself.
        let look = Process(), file = "\(NSTemporaryDirectory())hang.txt"
        look.executableURL = URL(filePath: "/usr/bin/sample")
        look.arguments = ["\(getpid())", "1", "-file", file]
        (look.standardOutput, look.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
        try? look.run()
        for _ in 0..<150 where look.isRunning { Thread.sleep(forTimeInterval: 0.1) }
        if look.isRunning { look.terminate() }
        // The main thread comes first in there.
        let lines = ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "").split(separator: "\n").prefix(90)
        print(lines.joined(separator: "\n"))
        print("FAILED   \(why) (part \(now.part), the last check was \"\(now.last)\")")
        fflush(stdout)
        _exit(75)
    }
}
