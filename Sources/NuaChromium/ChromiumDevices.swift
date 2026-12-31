import CNuaBridge
import Foundation
import NuaEngine

extension ChromiumPage: PageDeviceChanger {
    func devicesInUse() async -> PageDevicesInUse {
        guard id != 0, let found = try? await answer({ bridge.page_devices(id, $0, $1) }) else { return PageDevicesInUse() }
        return (try? JSONDecoder().decode(PageDevicesInUse.self, from: Data(found.utf8))) ?? PageDevicesInUse()
    }

    func use(_ device: String, _ kind: PageDeviceKind) { bridge.page_device_choose(id, kind.known, device) }
}

extension PageDeviceKind {
    var known: NuaDevice {
        switch self {
        case .camera: NUA_DEVICE_CAMERA
        case .microphone: NUA_DEVICE_MICROPHONE
        case .speaker: NUA_DEVICE_SPEAKER
        }
    }
}
