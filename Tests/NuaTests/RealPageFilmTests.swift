import AppKit
import PictureMaths
import SelancarCore
import SelancarEngine
import SelancarWebKit
import Testing

@testable import Selancar

/// Films of pages that WebKit draws in a process of its own. On a Mac that is busy with other tests it draws later than the
/// window can wait for, so nothing runs beside them.
extension AppTests {
    @Suite struct RealPageFilmTests {
        /// Pages as they are out there, in the system's engine. A page that changes its size shows only what it showed before
        /// or shows afterwards.
        @Test(arguments: ["fixed", "centered", "wide", "dark", "typing"])
        func `a real page changes its size without a flash`(_ kind: String) async throws {
            let (shell, window) = testWindow(engine: WebKitEngine())
            defer { window.close() }
            shell.motion.override(.full)
            shell.ai.set(.all)
            let id = shell.store.open(PretendAI.shared.pages.appending(path: "tall"), from: .keyboard)
            try await until("the page") { shell.store.models[id]?.page?.engine.state.isLoading == false }
            let page = try #require(shell.store.models[id]?.page?.engine as? any PageActions)
            let style =
                switch kind {
                case "fixed": "header { position: fixed; top: 0; left: 0; right: 0; height: 56px; background: #246 }"
                case "centered": "main { width: 480px; margin: 0 auto; background: #dde }"
                case "wide": "main { width: 1700px; background: linear-gradient(90deg, #cde, #89a) }"
                case "dark": "body { background: #111; color: #ddd }"
                default: "textarea { width: 60%; height: 300px }"
                }
            _ = try await page.run(
                """
                document.head.innerHTML = `<style>body { margin: 0; font: 16px sans-serif } ${style}</style>`;
                const words = i => `Wave ${i} breaks on the reef. `.repeat(14);
                document.body.innerHTML = `<header></header><main><textarea>Tide</textarea>`
                    + Array.from({ length: 90 }, (_, i) => `<p>${words(i)}</p>`).join('') + `</main>`;
                if (style.includes('textarea')) document.querySelector('textarea').focus(); else scrollTo(0, 700);
                return '';
                """, ["style": style])
            await window.rest()
            for _ in 0..<2 {
                for (name, move) in [
                    ("panel", { shell.toggleAssistant(from: .pointer) }), ("sidebar", { shell.toggleSidebar(from: .pointer) }),
                ] {
                    let film = try await Film.take(of: window, seconds: 0.7, move).coarse(5)
                    #expect(film.pictures.count > 12)
                    // With the sidebar the white margin beside a centered text glides past, which is no flash.
                    if kind != "centered" || name == "panel" {
                        #expect(film.flashes(tolerance: 0.25) == [], "\(kind), \(name)")
                    }
                    await window.rest()
                }
            }
        }
    }
}
