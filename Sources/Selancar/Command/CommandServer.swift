import Foundation
import SelancarCore

/// `selancar serve`: Playwright and Puppeteer connect to an address with a secret in it. Each connection gets an unseen
/// browser of its own with an empty profile, which is gone when the connection ends.
///
/// Chromium itself never opens a port. Its tools speak through a pipe that only this process holds, and `ToolSocket` decides
/// who may speak to this process.
enum CommandServer {
    nonisolated static let childMark = "--one-browser"
    /// Each is a browser with all its processes.
    private nonisolated static let most = 6
    private nonisolated static let longest = 256 * 1024 * 1024

    static func run(port wanted: UInt16, _ terminal: CommandLineMode.Terminal) -> Never {
        guard let (socket, port) = listen(wanted), let program = Bundle.main.executablePath else {
            terminal.tell(say("Port \(String(wanted)) is taken."))
            exit(WebCommand.End.failed.rawValue)
        }
        AppFolders.removeOldCommands()
        let token = ToolSocket.newToken(), browsers = Browsers()
        let interrupts = CommandLineMode.onInterrupt { number in
            browsers.endAll()
            AppFolders.removeScratch()
            exit(128 + number)
        }
        try? terminal.write(Data("ws://127.0.0.1:\(port)/\(token)\n".utf8))
        terminal.tell(
            say("Waiting for Playwright or Puppeteer. Whoever has this address controls the browser. Control-C ends it."))
        Thread.detachNewThread {
            while true {
                let next = accept(socket, nil, nil)
                guard next >= 0 else {
                    // Too many are open for a moment.
                    usleep(100_000)
                    continue
                }
                Thread.detachNewThread {
                    Conversation(next, port: port, token: token, program: program, browsers: browsers).run()
                }
            }
        }
        // Not `dispatchMain`, which leaves the main thread.
        CFRunLoopRun()
        withExtendedLifetime(interrupts) {}
        exit(WebCommand.End.failed.rawValue)
    }

    /// Only this Mac reaches it.
    private static func listen(_ port: UInt16) -> (Int32, UInt16)? {
        let number = socket(AF_INET, SOCK_STREAM, 0)
        guard number >= 0 else { return nil }
        _ = fcntl(number, F_SETFD, FD_CLOEXEC)
        var on: Int32 = 1
        setsockopt(number, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        let isDone = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(number, $0, size) == 0 && Darwin.listen(number, 16) == 0 && getsockname(number, $0, &size) == 0
            }
        }
        guard isDone else {
            close(number)
            return nil
        }
        return (number, UInt16(bigEndian: address.sin_port))
    }

    /// The ones that run, so that none stays behind.
    private nonisolated final class Browsers: @unchecked Sendable {
        private let lock = NSLock()
        private var all: Set<pid_t> = []
        private var starting = 0

        func mayBegin() -> Bool {
            lock.withLock {
                guard all.count + starting < most else { return false }
                starting += 1
                return true
            }
        }
        func began(_ process: pid_t?) {
            lock.withLock {
                starting -= 1
                if let process { all.insert(process) }
            }
        }
        /// It takes its folder with it. One that hangs is ended for it.
        func end(_ process: pid_t) {
            kill(process, SIGTERM)
            var isGone = false
            for _ in 0..<60 where !isGone {
                isGone = waitpid(process, nil, WNOHANG) != 0
                if !isGone { usleep(50_000) }
            }
            if !isGone {
                kill(process, SIGKILL)
                waitpid(process, nil, 0)
            }
            lock.withLock { _ = all.remove(process) }
            AppFolders.removeOldCommands()
        }
        func endAll() {
            let left = lock.withLock { all }
            left.forEach { kill($0, SIGTERM) }
            left.forEach(end)
        }
    }

    /// One program and its browser. Two threads that wait for each other, so a slow reader never fills the memory.
    private nonisolated final class Conversation: @unchecked Sendable {
        private let socket: Int32, port: UInt16, token: String, program: String, browsers: Browsers
        private let writing = NSLock()

        init(_ socket: Int32, port: UInt16, token: String, program: String, browsers: Browsers) {
            (self.socket, self.port, self.token, self.program, self.browsers) = (socket, port, token, program, browsers)
        }

        func run() {
            defer { close(socket) }
            var on: Int32 = 1, patience = timeval(tv_sec: 5, tv_usec: 0)
            _ = fcntl(socket, F_SETFD, FD_CLOEXEC)
            setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(socket, IPPROTO_TCP, TCP_NODELAY, &on, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
            guard let head = head() else { return }
            switch ToolSocket.answer(head, port: port, token: token) {
            case .no(let words): CommandWire.write(Data(words.utf8), to: socket)
            case .welcome(let words):
                guard browsers.mayBegin() else {
                    CommandWire.write(Data(ToolSocket.full.utf8), to: socket)
                    return
                }
                let browser = Browser(program)
                browsers.began(browser?.process)
                guard let browser else { return }
                defer { browsers.end(browser.process) }
                patience.tv_sec = 0
                setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
                if CommandWire.write(Data(words.utf8), to: socket) { talk(browser) }
            }
        }

        private func head() -> String? {
            var all = Data()
            while all.count < 16384 {
                guard let next = CommandWire.bytes(1, from: socket) else { return nil }
                all += next
                if all.suffix(4) == Data([13, 10, 13, 10]) { return String(data: all.dropLast(4), encoding: .utf8) }
            }
            return nil
        }

        private func say(_ kind: ToolSocket.Kind, _ data: Data) -> Bool {
            writing.withLock { CommandWire.write(ToolSocket.frame(kind, data), to: socket) }
        }

        private func talk(_ browser: Browser) {
            let isDone = DispatchSemaphore(value: 0)
            Thread.detachNewThread { [self] in
                browser.eachMessage { say(.text, $0) }
                // The browser is closed, so the other thread hears it as well.
                _ = say(.close, Data([3, 232]))
                shutdown(socket, SHUT_RDWR)
                isDone.signal()
            }
            var reader = ToolSocket.Reader(limit: longest)
            loop: while let (kind, data) = reader.next({ CommandWire.bytes($0, from: self.socket) }) {
                switch kind {
                case .text: if !browser.tell(data) { break loop }
                case .ping: if !say(.pong, data) { break loop }
                case .close:
                    _ = say(.close, data.prefix(2))
                    break loop
                default: break
                }
            }
            browser.hangUp()
            isDone.wait()
        }
    }

    /// The same program once more, with the two ends of a pipe where Chromium looks for them.
    private nonisolated final class Browser: @unchecked Sendable {
        let process: pid_t
        private let toIt: Int32, fromIt: Int32
        private let lock = NSLock()
        private var isOpen = true

        init?(_ program: String) {
            var down: [Int32] = [0, 0], up: [Int32] = [0, 0]
            guard pipe(&down) == 0 else { return nil }
            guard pipe(&up) == 0 else {
                down.forEach { close($0) }
                return nil
            }
            // 3 and 4 may be among them, and must not be closed by what puts the others there.
            let ends = (down + up).map { fcntl($0, F_DUPFD_CLOEXEC, 10) }
            (down + up).forEach { close($0) }
            var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
            posix_spawn_file_actions_init(&actions)
            posix_spawnattr_init(&attributes)
            defer {
                posix_spawn_file_actions_destroy(&actions)
                posix_spawnattr_destroy(&attributes)
            }
            posix_spawnattr_setflags(
                &attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETPGROUP))
            var signals = sigset_t()
            sigfillset(&signals)
            posix_spawnattr_setsigdefault(&attributes, &signals)
            posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
            posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
            posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
            posix_spawn_file_actions_adddup2(&actions, ends[0], 3)
            posix_spawn_file_actions_adddup2(&actions, ends[3], 4)
            var words: [UnsafeMutablePointer<CChar>?] =
                [program, "--command", CommandServer.childMark].map { strdup($0) } + [nil]
            defer { words.forEach { free($0) } }
            var process = pid_t()
            let isStarted = posix_spawn(&process, program, &actions, &attributes, &words, environ) == 0
            close(ends[0])
            close(ends[3])
            (toIt, fromIt, self.process) = (ends[1], ends[2], process)
            _ = fcntl(toIt, F_SETNOSIGPIPE, 1)
            if !isStarted {
                close(toIt)
                close(fromIt)
                return nil
            }
        }

        deinit { close(fromIt) }

        func tell(_ message: Data) -> Bool {
            // It would end there and begin another one.
            guard !message.contains(0) else { return false }
            return lock.withLock { isOpen && CommandWire.write(message + [0], to: toIt) }
        }

        func hangUp() {
            lock.withLock {
                if isOpen { close(toIt) }
                isOpen = false
            }
            // Its helpers can hold the other end a little longer.
            kill(process, SIGTERM)
        }

        func eachMessage(_ give: (Data) -> Bool) {
            var left = Data(), buffer = [UInt8](repeating: 0, count: 262_144)
            while true {
                let got = read(fromIt, &buffer, buffer.count)
                guard got > 0 else { return }
                var from = 0
                while let end = buffer[from..<got].firstIndex(of: 0) {
                    left.append(contentsOf: buffer[from..<end])
                    if !give(left) { return }
                    left = Data()
                    from = end + 1
                }
                left.append(contentsOf: buffer[from..<got])
            }
        }
    }
}
