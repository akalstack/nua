import AppKit
import CNuaBridge
import NuaEngine

extension ChromiumPage: @MainActor PageSoundSource {
    func listen(_ heard: (([Float], Double) -> Void)?) {
        let was = hears != nil
        hears = heard
        if was != (heard != nil) { bridge.page_listen(id, heard != nil) }
    }
}

extension ChromiumPage: @MainActor PageMediaSource {
    func mediaChanged(_ new: NuaMediaState) {
        media = new.is_there ? PageMedia(new, told: Date()) : nil
        if media == nil { watching = nil }
        delegate?.pageMediaDidChange(self)
    }

    func mediaPicture(_ picture: CGImage?, isVideo: Bool) {
        if isVideo {
            if let picture { watching?(picture) }
        } else {
            mediaCover = picture
            delegate?.pageMediaDidChange(self)
        }
    }

    func floatingChanged(_ now: NuaFloating?) {
        floating = now.flatMap { now in
            now.view.map {
                PageFloating(
                    view: Unmanaged<NSView>.fromOpaque($0).takeUnretainedValue(),
                    video: CGSize(width: now.width, height: now.height),
                    place: CGRect(x: now.from.x, y: now.from.y, width: now.from.width, height: now.from.height),
                    canSkipAd: now.can_skip_ad, isDrawn: now.is_drawn)
            }
        }
        if floating == nil { captions = nil }
        delegate?.pageMediaDidChange(self)
    }

    func captionsChanged(_ new: PageCaptions?) {
        captions = new
        delegate?.pageMediaDidChange(self)
    }

    func setCaptions(_ isOn: Bool) { bridge.page_captions(id, isOn) }

    func floating(_ action: PageFloatingAction) {
        switch action {
        case .close: bridge.floating_do(id, NUA_FLOATING_CLOSE)
        case .skipAd: bridge.floating_do(id, NUA_FLOATING_SKIP_AD)
        case .toggle: bridge.floating_do(id, NUA_FLOATING_TOGGLE)
        }
    }

    func floatingMoves(_ moves: Bool) { bridge.floating_moves(id, moves) }

    func watchVideo(_ show: ((CGImage) -> Void)?) {
        let was = watching != nil
        watching = show
        if was != (show != nil) { bridge.page_media_watch(id, show != nil) }
    }

    func media(_ action: PageMediaAction) {
        let (kind, value): (NuaMediaAction, Double) =
            switch action {
            case .play: (NUA_MEDIA_PLAY, 0)
            case .pause: (NUA_MEDIA_PAUSE, 0)
            case .stop: (NUA_MEDIA_STOP, 0)
            case .previous: (NUA_MEDIA_PREVIOUS, 0)
            case .next: (NUA_MEDIA_NEXT, 0)
            case .step(let seconds): (NUA_MEDIA_SEEK_BY, seconds)
            case .seek(let seconds): (NUA_MEDIA_SEEK_TO, seconds)
            case .microphone: (NUA_MEDIA_MICROPHONE, 0)
            case .camera: (NUA_MEDIA_CAMERA, 0)
            case .hangUp: (NUA_MEDIA_HANG_UP, 0)
            case .float: (NUA_MEDIA_FLOAT, 1)
            case .floatByItself: (NUA_MEDIA_FLOAT, 2)
            case .land: (NUA_MEDIA_FLOAT, 0)
            }
        bridge.page_media(id, kind, value)
    }
}

extension PageMedia {
    init(_ state: NuaMediaState, told: Date) {
        let known: [(Bool, Abilities)] = [
            (state.can_play, .play), (state.can_go_back, .previous), (state.can_go_on, .next), (state.can_seek, .seek),
            (state.can_seek_by, .step), (state.can_float, .float), (state.has_microphone, .microphone),
            (state.has_camera, .camera), (state.can_hang_up, .hangUp),
        ]
        self.init(
            title: state.title.map { String(cString: $0) } ?? "", artist: state.artist.map { String(cString: $0) } ?? "",
            isPlaying: state.is_playing, hasVideo: state.has_video, isCall: state.is_call, isFloating: state.is_floating,
            microphoneIsOn: state.microphone_is_on, cameraIsOn: state.camera_is_on,
            abilities: Abilities(known.filter(\.0).map(\.1)),
            position: state.duration > 0
                ? Position(seconds: state.position, length: state.duration, rate: state.rate, told: told) : nil)
    }
}
