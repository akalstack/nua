import AppKit
import ScreenCaptureKit

// A picture of one window as it stands on the screen of sharp-screen.m, with every pixel it has there, also while the
// Mac is locked. Other windows are never in it.
//   sharp-photo <number of the window> <file.png>
setbuf(stdout, nil)
_ = NSApplication.shared
let number = CGWindowID(CommandLine.arguments[1]) ?? 0, file = URL(filePath: CommandLine.arguments[2])

func take() async throws -> Bool {
    // The window server needs a moment for the new size.
    try await Task.sleep(for: .milliseconds(150))
    let seen = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    guard let window = seen.windows.first(where: { $0.windowID == number }),
        let screen = seen.displays.first(where: { $0.frame.contains(window.frame) })
    else { return false }
    let wanted = SCStreamConfiguration()
    (wanted.width, wanted.height) = (screen.width * 2, screen.height * 2)
    (wanted.showsCursor, wanted.captureResolution) = (false, .best)
    let all = try await SCScreenshotManager.captureImage(
        contentFilter: SCContentFilter(display: screen, including: [window]), configuration: wanted)
    // macOS puts the window into the upper left corner.
    let size = CGRect(x: 0, y: 0, width: window.frame.width * 2, height: window.frame.height * 2)
    guard let picture = all.cropping(to: size),
        let data = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])
    else { return false }
    try data.write(to: file)
    return true
}

Task {
    for _ in 0..<5 {
        do { if try await take() { exit(0) } } catch { print(error) }
    }
    print("No picture for \(file.lastPathComponent)")
    // The app would take one of its own otherwise, which is not as sharp.
    exit(0)
}
RunLoop.main.run()
