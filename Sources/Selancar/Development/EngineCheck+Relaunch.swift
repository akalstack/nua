import Foundation

/// Chromium's pages have buttons that end the app to start it again. It has to come back.
extension EngineCheck {
    /// The app ends in the middle of this part. So it writes its report before, and scripts/check-engine.sh looks for the app
    /// that comes back. That needs a start of its own.
    func relaunch() async {
        guard LaunchOptions.value(after: "--parts")?.contains("relaunch") == true else { return }
        let name = "Chromium's Relaunch can be pressed"
        guard let folder = LaunchOptions.value(after: "--user-data-dir") else { return skip(name, "no --user-data-dir") }
        page.engine.load(URL(string: "chrome://settings/system")!)
        _ = await wait { !self.page.isLoading && self.page.url?.host() == "settings" }
        guard let line = await ToolsLine(folder: URL(filePath: folder), page: "/system") else {
            return check(name, false, "no settings page")
        }
        defer { line.close() }
        // The button only comes with a change that needs it.
        let find =
            "(() => { const all = []; const walk = r => r.querySelectorAll('*').forEach(e => { all.push(e); "
            + "if (e.shadowRoot) walk(e.shadowRoot) }); walk(document); const b = all.find(WHICH); "
            + "if (!b) return ''; b.scrollIntoView({block: 'center'}); const r = b.getBoundingClientRect(); "
            + "return r.width ? (r.left + r.width / 2) + ',' + (r.top + r.height / 2) : '' })()"
        for which in [
            "e => e.tagName === 'CR-TOGGLE' && e.closest('settings-toggle-button, div')",
            "e => e.tagName === 'CR-BUTTON' && e.textContent.trim() === 'Relaunch'",
        ] {
            // The app may be gone before the answer is here.
            if which.contains("CR-BUTTON") { save() }
            var isPressed = false
            let began = Date.now
            while !isPressed, Date.now.timeIntervalSince(began) < 10 {
                let text = await line.value(find.replacingOccurrences(of: "WHICH", with: which)) ?? ""
                let place = text.split(separator: ",").compactMap { Double($0) }
                await pause(0.5)
                guard place.count == 2 else { continue }
                // With the pointer in the tab, as a person does it.
                let view = page.engine.view
                let inView = CGPoint(x: place[0], y: view.isFlipped ? place[1] : view.bounds.height - place[1])
                mouse(at: view.convert(inView, to: nil))
                isPressed = true
                await pause(0.5)
            }
            guard isPressed else { return check(name, false, "no button for \(which)") }
        }
        await pause(20)
        check("Relaunch ends the app", false, "it is still running")
    }
}
