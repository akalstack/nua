import AppKit
import SelancarCore
import SelancarEngine

/// A site as an app. It is made of a page on this Mac, stands in the person's Applications folder for a few seconds as
/// "Harbour talk", and is taken out again.
extension EngineCheck {
    func sitesAsApps() async {
        await show("media/talk")
        _ = await wait(8) { self.page.title == "Harbour talk" && !self.page.isLoading }
        guard let engine = store.space.engine.siteApps else {
            return check("sites can be apps", false)
        }
        check("a page can be installed", shell.isAvailable(.installApp))
        shell.perform(.installApp, from: .pointer)
        _ = await wait(15) { self.shell.notice?.kind == "siteApp" }
        let made = await engine.installed().first
        check("a page becomes an app", made?.name == "Harbour talk", "\(shell.notice?.text ?? "") \(String(describing: made))")
        guard let made else { return }
        check("and is in the list", await engine.installed().map(\.id) == [made.id])
        func shim() -> NSRunningApplication? {
            NSWorkspace.shared.runningApplications.first { $0.bundleURL?.lastPathComponent == "\(made.name).app" }
        }
        let isRunning = await wait(15) { shim() != nil }
        check("it runs with an icon of its own", isRunning, "\(shim()?.bundleURL?.path() ?? "nothing")")
        await pause(4)
        let info = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = info.filter { $0[kCGWindowOwnerPID as String] as? Int32 == shim()?.processIdentifier }
        check("and has a window", !windows.isEmpty, "\(windows)")
        let folder = shim()?.bundleURL
        let place = folder?.deletingLastPathComponent().lastPathComponent ?? ""
        check("in a folder with our name", place.hasPrefix("Selancar Apps"), place)
        check("Selancar knows that one is open", SiteApps.areOpen)
        check("Undo takes it out", shell.undoRemoval())
        _ = await wait(10) { shim() == nil }
        let isGone = folder.map { !FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) } ?? false
        let left = await engine.installed()
        check("without leaving anything", left.isEmpty && shim() == nil && isGone, "\(left)")
    }
}
