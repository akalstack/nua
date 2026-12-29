import Foundation
import SelancarAI
import SelancarCore

/// How a `selancar --my-profile` in a terminal speaks to the Selancar that is open. A socket in a private folder: nothing
/// listens on the network, and no website can reach it. One line of JSON each way, and then what was asked for.
nonisolated enum CommandWire {
    struct Question: Codable {
        /// What was typed, read again on the other side.
        var words: [String]
    }
    struct Answer: Codable {
        var end: Int32
        var notes: [String]
        var size: Int
    }

    static let longestLine = 256 * 1024

    /// Nil when the folder lies so deep that no socket can have this name.
    static func door(in root: URL) -> String? {
        let path = root.appending(path: "Command/door").path(percentEncoded: false)
        return path.utf8.count < 104 ? path : nil
    }

    static func socket(at path: String, _ use: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32? {
        let number = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard number >= 0 else { return nil }
        _ = fcntl(number, F_SETFD, FD_CLOEXEC)
        var on: Int32 = 1
        setsockopt(number, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8.prefix(103)) + [0]) }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { use(number, $0, size) }
        }
        guard result == 0 else {
            close(number)
            return nil
        }
        return number
    }

    static func line(from socket: Int32) -> Data? {
        var line = Data(), byte: UInt8 = 0
        while line.count < longestLine {
            guard read(socket, &byte, 1) == 1 else { return nil }
            if byte == 10 { return line }
            line.append(byte)
        }
        return nil
    }

    static func bytes(_ count: Int, from socket: Int32) -> Data? {
        var all = Data(), buffer = [UInt8](repeating: 0, count: 65536)
        while all.count < count {
            let got = read(socket, &buffer, min(buffer.count, count - all.count))
            guard got > 0 else { return nil }
            all.append(contentsOf: buffer[0..<got])
        }
        return all
    }

    @discardableResult static func write(_ data: Data, to socket: Int32) -> Bool {
        data.withUnsafeBytes { all in
            var done = 0
            while done < all.count {
                let sent = Darwin.write(socket, all.baseAddress! + done, all.count - done)
                guard sent > 0 else { return false }
                done += sent
            }
            return true
        }
    }

    /// The side of the terminal. Waits as long as the person needs for a yes.
    /// - Returns: Nil when no Selancar is open that lets commands in.
    static func ask(_ words: [String], at path: String) -> (answer: Answer, data: Data)? {
        guard let socket = socket(at: path, { connect($0, $1, $2) }) else { return nil }
        defer { close(socket) }
        guard let question = try? JSONEncoder().encode(Question(words: words)), write(question + [10], to: socket),
            let line = line(from: socket), let answer = try? JSONDecoder().decode(Answer.self, from: line),
            let data = bytes(max(0, answer.size), from: socket)
        else { return nil }
        return (answer, data)
    }
}

/// Which program is at the other end, as macOS says it.
nonisolated enum CommandCaller {
    enum Found: Equatable {
        case program(OutsideProgram)
        /// An AI that Selancar itself started. It has tools of its own, with their own questions.
        case ours
        case unknown
    }

    /// Programs that only start others. The one behind them is meant.
    private static let shells: Set = [
        "sh", "bash", "zsh", "dash", "fish", "ksh", "tcsh", "csh", "nu", "env", "login", "xargs", "time",
    ]

    static func who(_ socket: Int32) -> Found {
        var user = uid_t(), group = gid_t(), process = pid_t(), size = socklen_t(MemoryLayout<pid_t>.size)
        guard getpeereid(socket, &user, &group) == 0, user == geteuid(),
            getsockopt(socket, SOL_LOCAL, LOCAL_PEERPID, &process, &size) == 0
        else { return .unknown }
        var token = Data(count: MemoryLayout<audit_token_t>.size), length = socklen_t(token.count)
        guard token.withUnsafeMutableBytes({ getsockopt(socket, SOL_LOCAL, LOCAL_PEERTOKEN, $0.baseAddress, &length) }) == 0
        else {
            return .unknown
        }
        let door = OutsideDoor { _ in }, own = getpid()
        guard let command = door.program(pid: UInt32(process), token: token), let me = Bundle.main.executableURL else {
            return .unknown
        }
        return who(
            command: command, of: process, isOurs: { isFile($0.path, me) && $0.team == OutsideDoor.ownTeam }, own: own,
            program: { door.program(pid: UInt32($0), token: Data()) }, parent: parent)
    }

    /// - Parameter isOurs: Only Selancar's own program speaks here, so nobody else can say which pages it wants.
    static func who(
        command: OutsideProgram, of process: pid_t, isOurs: (OutsideProgram) -> Bool, own: pid_t,
        program: (pid_t) -> OutsideProgram?, parent: (pid_t) -> pid_t?
    ) -> Found {
        guard isOurs(command) else { return .unknown }
        var above: [pid_t] = [], next = process
        while let up = parent(next), up > 1, above.count < 60, !above.contains(up) {
            above.append(up)
            next = up
        }
        if above.contains(own) { return .ours }
        for process in above {
            guard let found = program(process) else { return .unknown }
            if !shells.contains(URL(filePath: found.path).lastPathComponent) { return .program(found) }
        }
        return .unknown
    }

    private static func isFile(_ path: String, _ wanted: URL) -> Bool {
        URL(filePath: path).resolvingSymlinksInPath().path == wanted.resolvingSymlinksInPath().path
    }

    private static func parent(_ process: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(process, PROC_PIDTBSDINFO, 0, &info, size) == size ? pid_t(info.pbi_ppid) : nil
    }
}
