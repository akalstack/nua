import AppKit
import SelancarCore

/// The menu bar while Selancar is in the Dock without a window. Whatever is chosen brings the last window back first.
final class WindowlessMenu: NSObject {
    private let center: WindowCenter
    private var actions: [ObjectIdentifier: () -> Void] = [:]

    init(center: WindowCenter) { self.center = center }

    func show() { NSApp.mainMenu = make() }

    func make() -> NSMenu {
        actions = [:]
        let main = NSMenu()
        add("Selancar", to: main) { menu in
            menu.addItem(
                withTitle: say("About Selancar"), action: #selector(NSApplication.showAboutSelancar(_:)), keyEquivalent: "")
            menu.addItem(.separator())
            command(.settings, say("Settings…"), in: menu)
            menu.addItem(.separator())
            menu.addItem(withTitle: say("Hide Selancar"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
            let others = menu.addItem(
                withTitle: say("Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            others.keyEquivalentModifierMask = [.command, .option]
            menu.addItem(.separator())
            item(say("Quit Selancar"), "q", .command, in: menu) { [weak center] in center?.quit() }
            item(say("Quit Completely"), "q", [.command, .option], in: menu) { [weak center] in center?.background.end() }
                .isAlternate = true
        }
        add(say("File"), to: main) { menu in
            for name in [BrowserCommand.newTab, .newWindow, .newPrivateWindow] { command(name, in: menu) }
            menu.addItem(.separator())
            command(.openAddress, in: menu)
        }
        add(say("Library"), to: main) { menu in
            for name in [BrowserCommand.showBookmarks, .showHistory, .showDownloads] { command(name, in: menu) }
        }
        return main
    }

    private func add(_ title: String, to main: NSMenu, _ fill: (NSMenu) -> Void) {
        let menu = NSMenu(title: title)
        fill(menu)
        main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
    }

    private func command(_ command: BrowserCommand, _ title: String? = nil, in menu: NSMenu) {
        let shortcut = center.look.shortcuts[command]
        item(title ?? command.title, shortcut?.menuKey ?? "", shortcut?.menuModifiers ?? [], in: menu) { [weak center] in
            guard let center else { return }
            Task {
                await center.background.leave()
                // The window that came back is the new one.
                if command != .newWindow { center.front?.perform(command, from: .keyboard) }
            }
        }
    }

    @discardableResult
    private func item(
        _ title: String, _ key: String, _ modifiers: NSEvent.ModifierFlags, in menu: NSMenu, _ action: @escaping () -> Void
    ) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: #selector(choose(_:)), keyEquivalent: key)
        item.target = self
        item.keyEquivalentModifierMask = modifiers
        actions[ObjectIdentifier(item)] = action
        return item
    }

    @objc private func choose(_ item: NSMenuItem) { actions[ObjectIdentifier(item)]?() }
}
