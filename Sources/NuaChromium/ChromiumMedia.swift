import AppKit
import CSelancarBridge
import SelancarEngine

extension ChromiumPage: @MainActor PageSoundSource {
    func listen(_ heard: (([Float], Double) -> Void)?) {
        let was = hears != nil
        hears = heard
        if was != (heard != nil) { bridge.page_listen(id, heard != nil) }
    }
}

extension ChromiumPage: @MainActor PageMediaSource {
    func mediaChanged(_ new: SelancarMediaState) {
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

    func floatingChanged(_ now: SelancarFloating?) {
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
        case .close: bridge.floating_do(id, SELANCAR_FLOATING_CLOSE)
        case .skipAd: bridge.floating_do(id, SELANCAR_FLOATING_SKIP_AD)
        case .toggle: bridge.floating_do(id, SELANCAR_FLOATING_TOGGLE)
        }
    }

    func floatingMoves(_ moves: Bool) { bridge.floating_moves(id, moves) }

    func watchVideo(_ show: ((CGImage) -> Void)?) {
        let was = watching != nil
        watching = show
        if was != (show != nil) { bridge.page_media_watch(id, show != nil) }
    }

    func media(_ action: PageMediaAction) {
        let (kind, value): (SelancarMediaAction, Double) =
            switch action {
            case .play: (SELANCAR_MEDIA_PLAY, 0)
            case .pause: (SELANCAR_MEDIA_PAUSE, 0)
            case .stop: (SELANCAR_MEDIA_STOP, 0)
            case .previous: (SELANCAR_MEDIA_PREVIOUS, 0)
            case .next: (SELANCAR_MEDIA_NEXT, 0)
            case .step(let seconds): (SELANCAR_MEDIA_SEEK_BY, seconds)
            case .seek(let seconds): (SELANCAR_MEDIA_SEEK_TO, seconds)
            case .microphone: (SELANCAR_MEDIA_MICROPHONE, 0)
            case .camera: (SELANCAR_MEDIA_CAMERA, 0)
            case .hangUp: (SELANCAR_MEDIA_HANG_UP, 0)
            case .float: (SELANCAR_MEDIA_FLOAT, 1)
            case .floatByItself: (SELANCAR_MEDIA_FLOAT, 2)
            case .land: (SELANCAR_MEDIA_FLOAT, 0)
            }
        bridge.page_media(id, kind, value)
    }
}

extension PageMedia {
    init(_ state: SelancarMediaState, told: Date) {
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
