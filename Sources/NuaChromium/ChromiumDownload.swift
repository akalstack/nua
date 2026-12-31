import CNuaBridge
import Foundation
import NuaEngine

/// A file that Chromium brings. Chromium chooses its name in the folder, checks it, and marks it for macOS.
final class ChromiumDownload: PageDownload {
    let source: URL?
    weak var delegate: (any PageDownloadDelegate)?
    var isKeptByEngine: Bool { true }
    private let id: UInt64
    private let bridge: NuaEngine

    init(_ download: NuaDownload, bridge: NuaEngine) {
        (id, source, self.bridge) = (download.id, URL(string: String(cString: download.url)), bridge)
    }

    func cancel() { bridge.download_cancel(id) }
    func pause() { bridge.download_pause(id) }
    func resume() { bridge.download_resume(id) }
    func keep() { bridge.download_keep(id) }
}

extension NuaDownload {
    var isOver: Bool { state == NUA_DOWNLOAD_DONE || state == NUA_DOWNLOAD_CANCELLED }

    var news: PageDownloadNews {
        PageDownloadNews(
            file: URL(filePath: String(cString: path)), received: received, total: total < 0 ? nil : total, phase: phase)
    }

    private var phase: PageDownloadNews.Phase {
        switch state {
        case NUA_DOWNLOAD_DONE: return .done
        case NUA_DOWNLOAD_CANCELLED: return .cancelled
        case NUA_DOWNLOAD_FAILED: return .failed(String(cString: problem), canResume: can_resume)
        default: break
        }
        switch danger {
        case NUA_DOWNLOAD_SAFE: return state == NUA_DOWNLOAD_PAUSED ? .paused : .running
        case NUA_DOWNLOAD_INSECURE: return .held(.insecure)
        case NUA_DOWNLOAD_HARMFUL: return .held(.harmful)
        // Also one that this version does not know.
        default: return .held(.unusual)
        }
    }
}
