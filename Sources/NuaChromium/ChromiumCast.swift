import CNuaBridge
import NuaEngine

extension ChromiumEngine: CastEngine {
    public func stopCasting(_ casting: Casting.ID) { whenReady { [bridge, id] in bridge.cast_stop(id, casting) } }
}

extension ChromiumPage: @MainActor CastPage {
    func showCastList() { bridge.cast_open(id) }
}
