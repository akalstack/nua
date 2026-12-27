import SelancarCore
import SelancarEngine
import SwiftUI

/// What lies over a floating video. At rest there is nothing but its subtitles.
struct FloatingControls: View {
    let shell: ShellModel
    let video: FloatingVideo
    @Environment(MotionSettings.self) private var motion

    private var item: MediaItem? { shell.media.items[video.id] }
    private var site: String { shell.store.models[video.id]?.page?.url?.siteName ?? "" }

    /// Below this the buttons beside play go.
    private static let narrow: CGFloat = 230
    static let bar: CGFloat = 40

    var body: some View {
        let isUsed = video.isUsed || NSWorkspace.shared.isVoiceOverEnabled
        ZStack {
            FloatingHandle(video: video)
            if isUsed, let media = item?.media {
                buttons(media).transition(.opacity)
            }
            if let captions = video.captions, captions.isOn, !captions.words.isEmpty {
                words(captions.words, isUsed: isUsed && item?.media.isCall != true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Floating Video"))
    }

    // MARK: Subtitles

    private func words(_ text: String, isUsed: Bool) -> some View {
        // As large beside the picture as on a television, and never too small to read.
        let size = min(max(video.size.width * 0.042, 12), 30)
        return Text(text.split(separator: "\n").suffix(3).joined(separator: "\n"))
            .font(.system(size: size, weight: .medium)).foregroundStyle(Theme.onVideo).multilineTextAlignment(.center)
            .padding(.horizontal, size * 0.5).padding(.vertical, size * 0.2)
            .background(Theme.videoShade.opacity(0.72), in: RoundedRectangle(cornerRadius: size * 0.36, style: .continuous))
            .frame(maxWidth: video.size.width * 0.92)
            .padding(.bottom, isUsed ? Self.bar + 6 : size * 0.7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(false)
            .animation(motion.move(.slide) ?? motion.fade, value: isUsed)
    }

    // MARK: Buttons

    @ViewBuilder private func buttons(_ media: PageMedia) -> some View {
        let can = media.abilities, isWide = video.size.width >= Self.narrow
        ZStack {
            shades
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    button("pip.exit", say("Back to Tab")) { video.goBack() }
                    Text(site).words(12.5, .medium).foregroundStyle(Theme.onVideo).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity).allowsHitTesting(false)
                        .accessibilityAddTraits(.isHeader)
                    button("xmark", say("Close"), icon: 12) { video.close() }
                }
                .padding(.horizontal, 6).padding(.top, 6)
                Spacer(minLength: 0)
                if media.isCall { EmptyView() } else { foot(media) }
            }
            HStack(spacing: isWide ? 14 : 6) {
                if media.isCall {
                    if can.contains(.microphone) {
                        button(
                            media.microphoneIsOn ? "mic.fill" : "mic.slash.fill",
                            media.microphoneIsOn ? say("Turn Microphone Off") : say("Turn Microphone On"), size: 40, icon: 18
                        ) { send(.microphone) }
                    }
                    if can.contains(.camera) {
                        button(
                            media.cameraIsOn ? "video.fill" : "video.slash.fill",
                            media.cameraIsOn ? say("Turn Camera Off") : say("Turn Camera On"), size: 40, icon: 18
                        ) { send(.camera) }
                    }
                    if can.contains(.hangUp) {
                        button(
                            "phone.down.fill", say("Leave the Call"), size: 40, icon: 18,
                            ground: Theme.leaveCall
                        ) {
                            send(.hangUp)
                        }
                    }
                } else {
                    let steps = can.contains(.step) && media.position != nil && isWide
                    if steps { button("gobackward.10", say("Back 10 Seconds"), size: 36, icon: 19) { send(.step(by: -10)) } }
                    button(
                        media.isPlaying ? "pause.fill" : "play.fill", media.isPlaying ? say("Pause") : say("Play"), size: 52,
                        icon: 26
                    ) { video.toggle() }
                    if steps { button("goforward.10", say("Forward 10 Seconds"), size: 36, icon: 19) { send(.step(by: 10)) } }
                }
            }
        }
    }

    private func foot(_ media: PageMedia) -> some View {
        HStack(spacing: 2) {
            if let position = media.position {
                MediaBar(
                    position: position, seek: media.abilities.contains(.seek) ? { send(.seek(to: $0)) } : nil,
                    holds: { shell.media.isScrubbing = $0 }, focused: { if $0 { video.use(true) } }
                )
                .frame(height: MediaBar.height).padding(.leading, 6).padding(.trailing, 4)
            } else {
                Text(say("Live")).words(11.5, .semibold).foregroundStyle(Theme.onVideo).padding(.leading, 6)
                    .frame(maxWidth: .infinity, alignment: .leading).allowsHitTesting(false)
            }
            if video.canSkipAd {
                Button(say("Skip Ad")) { video.skipAd() }.buttonStyle(.plain).words(12, .medium).foregroundStyle(Theme.onVideo)
                    .padding(.horizontal, 8).frame(height: 28).contentShape(Rectangle())
            }
            if let captions = video.captions {
                button(
                    captions.isOn ? "captions.bubble.fill" : "captions.bubble",
                    captions.isOn ? say("Turn Subtitles Off") : say("Turn Subtitles On")
                ) { video.toggleCaptions() }
                .accessibilityAddTraits(captions.isOn ? .isSelected : [])
            }
            let isMuted = shell.store.isMuted(video.id)
            button(isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", isMuted ? say("Turn On Sound") : say("Mute")) {
                shell.store.setMuted(!isMuted, video.id)
            }
        }
        .padding(.horizontal, 6).frame(height: Self.bar)
    }

    /// Words and buttons can be read on every picture, and most of it stays as it is.
    private var shades: some View {
        ZStack {
            Theme.videoShade.opacity(0.18)
            VStack(spacing: 0) {
                LinearGradient(colors: [Theme.videoShade.opacity(0.62), .clear], startPoint: .top, endPoint: .bottom).frame(
                    height: 64)
                Spacer(minLength: 0)
                LinearGradient(colors: [.clear, Theme.videoShade.opacity(0.62)], startPoint: .top, endPoint: .bottom).frame(
                    height: 72)
            }
        }
        .clipShape(Rounded(Theme.cardRadius).shape(in: shell.space.look.style))
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func send(_ action: PageMediaAction) { shell.media.send(action, to: video.id) }

    private func button(
        _ symbol: String, _ label: String, size: CGFloat = 28, icon: CGFloat = 14, ground: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        FloatingVideoButton(symbol: symbol, label: label, size: size, icon: icon, ground: ground, action: action)
    }
}

/// The same on any picture, whatever the theme is.
private struct FloatingVideoButton: View {
    let symbol: String
    let label: String
    let size: CGFloat
    let icon: CGFloat
    let ground: Color?
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Sign(symbol).font(.system(size: icon, weight: .medium)).foregroundStyle(Theme.onVideo)
                .shadow(color: Theme.videoShade.opacity(0.5), radius: 2)
                .contentTransition(.identity)
                .frame(width: size, height: size)
                .background(ground ?? Theme.onVideo.opacity(isHovering ? 0.2 : 0), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: size / 2))
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
