import ImageIO
import SelancarAI
import SelancarCore
import SwiftUI

/// Themes of the Gallery's list. The list has only their names. The small picture is loaded when it is seen, and the theme
/// when somebody uses it. From then on it is one of the person's own, so it stays when it is offline or gone from the list.
extension GalleryItem {
    var isTheme: Bool { if case .theme = what { true } else { false } }
    /// Of the whole theme, which is downloaded.
    var themeFile: GalleryFile? { if case .theme(let file, _, _, _) = what { file } else { nil } }
    var themeCredits: [ThemeCredit] { if case .theme(_, _, _, let credits) = what { credits } else { [] } }
    var themeLicense: String { if case .theme(_, _, let license, _) = what { license } else { "" } }
    /// Its page, also before it is here.
    var themeAddress: GalleryAddress { .theme(Self.mark + id) }
    static let mark = "online:"

    /// Everybody else who made something, except the service an app belongs to.
    var isFromCommunity: Bool {
        if case .connector = what { false } else { !OurName.isOurs(maker) }
    }
    /// Beside its name wherever it is offered.
    var makerWords: String { isFromCommunity ? say("by \(maker), from the community") : say("by \(OurName.shown(maker))") }
}

extension Skills {
    var themes: [GalleryItem] { gallery.filter(\.isTheme) }

    /// Nil while there is no connection. Then the card shows a palette instead.
    func preview(of item: GalleryItem) async -> CGImage? {
        guard let data = await themeData(item, isPreview: true).data else { return nil }
        return await Task.detached { () -> CGImage? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                ["public.jpeg", "public.png"].contains(CGImageSourceGetType(source) as String?)
            else { return nil }
            let small: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1_200,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, small as CFDictionary)
        }.value
    }
}

extension ShellModel {
    /// Not in a private window, which always looks the same.
    var onlineThemes: [GalleryItem] { space.look.isFixed ? [] : gallerySkills?.themes ?? [] }

    func onlineTheme(_ address: String) -> GalleryItem? {
        guard address.hasPrefix(GalleryItem.mark) else { return nil }
        return onlineThemes.first { $0.themeAddress == .theme(address) }
    }

    /// The person's own one that came from there.
    func added(theme item: GalleryItem) -> BrowserTheme? { space.look.saved.first { $0.origin?.id == item.id } }

    /// Loads it when it is not here yet, and puts it on.
    func wear(online item: GalleryItem) async {
        if let theme = added(theme: item) { return await wear(theme) }
        if let problem = await load(online: item, inPlaceOf: nil) { notify(Notice(text: problem)) }
    }

    /// - Parameter old: The one that is here. It keeps its place, and the name the person gave it.
    /// - Returns: Why it did not work.
    func load(online item: GalleryItem, inPlaceOf old: BrowserTheme?) async -> String? {
        guard let skills = gallerySkills, let file = item.themeFile else {
            return say("The Gallery has changed. Look at it again.")
        }
        let answer = await skills.themeData(item, isPreview: false)
        guard let data = answer.data else { return answer.problem }
        do {
            let isWorn = old.map(space.look.isWearing) ?? true
            let origin = BrowserTheme.Origin(id: item.id, version: Int(item.version), hash: file.sha256)
            if let theme = try await space.look.open(data, from: origin, inPlaceOf: old), isWorn {
                try await space.look.wear(theme)
            }
            return nil
        } catch let problem as ThemeFile.Problem { return problem.words } catch { return error.localizedDescription }
    }

    /// Newer ones of those that are here, when really something else is in them.
    var themeUpdates: [GalleryUpdate] {
        onlineThemes.compactMap { item in
            guard let old = added(theme: item), let origin = old.origin, let file = item.themeFile, item.version > origin.version,
                file.sha256 != origin.hash
            else { return nil }
            return GalleryUpdate(id: "theme " + item.id, title: old.name, what: .theme(old, item), asks: [])
        }
    }
}

struct OnlineThemePicture: View {
    let shell: ShellModel
    let item: GalleryItem
    @State private var picture: CGImage?

    var body: some View {
        Theme.field.overlay {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFill()
            } else {
                Sign("paintpalette").font(.system(size: 28, weight: .light)).foregroundStyle(Theme.symbol)
            }
        }
        .clipped()
        .task(id: item.themeFile?.sha256) { picture = await shell.gallerySkills?.preview(of: item) }
    }
}

struct OnlineThemeCard: View {
    let shell: ShellModel
    let model: GalleryModel
    let item: GalleryItem

    var body: some View {
        PictureCard(title: item.title, line: item.description, maker: item.makerWords) {
            model.open(item.themeAddress, from: item.id)
        } picture: {
            OnlineThemePicture(shell: shell, item: item)
        } trailing: {
            UseOnlineTheme(shell: shell, item: item)
        }
        .id(item.id)
    }
}

struct UseOnlineTheme: View {
    let shell: ShellModel
    let item: GalleryItem
    @State private var isBusy = false

    var body: some View {
        let isWorn = shell.added(theme: item).map(shell.space.look.isWearing) == true
        Button(isBusy ? say("Loading…") : isWorn ? say("In Use") : say("Use")) {
            isBusy = true
            Task {
                await shell.wear(online: item)
                isBusy = false
            }
        }
        .disabled(isBusy || isWorn).fixedSize()
        .accessibilityLabel(isWorn ? say("\(item.title) is in use") : say("Use \(item.title)"))
    }
}

/// Its page before it is here. Afterwards it has one like every theme of the person.
struct OnlineThemePage: View {
    let shell: ShellModel
    let item: GalleryItem
    let layout: GalleryLayout

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            OnlineThemePicture(shell: shell, item: item).frame(height: layout.isNarrow ? 170 : 300).clipShape(
                Rounded(Theme.cardRadius)
            )
            .overlay(Rounded(Theme.cardRadius).strokeBorder(Theme.hairline)).accessibilityHidden(true)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).words(20, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Text(item.description).words(13).foregroundStyle(Theme.quiet)
                }
                Spacer(minLength: 8)
                UseOnlineTheme(shell: shell, item: item)
            }
            FactRows(facts: [
                Fact(say("By"), OurName.shown(item.maker)),
                Fact(say("From"), item.isFromCommunity ? say("The community") : "Nua"),
                Fact(say("License"), item.themeLicense),
                Fact(say("Size"), Int64(item.themeFile?.size ?? 0).formatted(.byteCount(style: .file))),
            ])
            .padding(.vertical, 6).card()
            ThemeCredits(
                credits: item.themeCredits.map {
                    .init(title: $0.title, maker: $0.maker, license: $0.license, address: $0.address.isEmpty ? nil : $0.address)
                })
        }
    }
}

/// A theme that is here and has a newer version.
struct ThemeUpdateRow: View {
    let shell: ShellModel
    let theme: BrowserTheme
    let item: GalleryItem
    @State private var isBusy = false

    var body: some View {
        HStack(spacing: 12) {
            OnlineThemePicture(shell: shell, item: item).frame(width: 48, height: 32).clipShape(Rounded(Theme.smallRadius))
            VStack(alignment: .leading, spacing: 2) {
                Text(theme.name).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                Text(say("New version of this theme")).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(isBusy ? say("Updating…") : say("Update")) {
                isBusy = true
                Task {
                    if let problem = await shell.load(online: item, inPlaceOf: theme) { shell.notify(Notice(text: problem)) }
                    isBusy = false
                }
            }
            .buttonStyle(.quiet).disabled(isBusy).accessibilityLabel(say("Update \(theme.name)"))
        }
        .padding(.vertical, 8).padding(.horizontal, 10).accessibilityElement(children: .contain)
    }
}
