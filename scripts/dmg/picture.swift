// Draws the ground of the disk image window: scripts/dmg/picture.swift <width> <height> <scale> <file.png>
// Finder writes the names below the icons in black or in white, as the Mac looks, and the picture cannot follow. So the band
// behind the names has a lightness on which both can be read, and this stops when it has not.
import AppKit

let words = CommandLine.arguments
guard words.count == 5, let width = Double(words[1]), let height = Double(words[2]), let scale = Double(words[3]) else {
    fatalError("picture.swift <width> <height> <scale> <file.png>")
}
/// Where the names stand, from the top. The same places as in settings.py.
let names = 252.0...284.0, middle = 180.0

func light(_ rgb: [Double]) -> Double {
    let parts = rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
    return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
}
/// The sea of the logo, as light as asked.
func sea(_ wanted: Double) -> [Double] {
    var low = 0.0, high = 1.0
    for _ in 0..<40 {
        let part = (low + high) / 2
        if light(mix(part)) < wanted { low = part } else { high = part }
    }
    return mix(low)
}
func mix(_ part: Double) -> [Double] {
    // From the night blue of the icon to a pale one.
    zip([0.055, 0.125, 0.300], [0.800, 0.910, 1.000]).map { $0 + ($1 - $0) * part }
}
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ rgb: [Double], _ alpha: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: rgb.map { CGFloat($0) } + [alpha])!
}

let context = CGContext(
    data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// From the top, in points.
context.translateBy(x: 0, y: height * scale)
context.scaleBy(x: scale, y: -scale)

// Lighter above, darker below, and even where the names are.
let stops: [(Double, Double)] = [(0, 0.30), (names.lowerBound - 12, 0.182), (names.upperBound + 6, 0.176), (height, 0.10)]
context.drawLinearGradient(
    CGGradient(colorsSpace: space, colors: stops.map { color(sea($0.1)) } as CFArray, locations: stops.map { $0.0 / height })!,
    start: .zero, end: CGPoint(x: 0, y: height), options: [])

// Two calm waves at the bottom, below the names.
func wave(_ top: Double, _ rise: Double, _ shift: Double, _ dark: Double) {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 0, y: height))
    for x in stride(from: 0.0, through: width, by: 2) {
        path.addLine(to: CGPoint(x: x, y: top - rise * sin((x / width) * 2 * .pi + shift)))
    }
    path.addLine(to: CGPoint(x: width, y: height))
    path.closeSubpath()
    context.addPath(path)
    context.setFillColor(color([0.03, 0.08, 0.22], dark))
    context.fillPath()
}
wave(height - 62, 14, 0.4, 0.16)
wave(height - 34, 11, 2.2, 0.22)

// A quiet arrow from one icon to the other.
let from = width / 2 - 34, to = width / 2 + 34
context.setStrokeColor(color([1, 1, 1], 0.62))
context.setLineWidth(5)
context.setLineCap(.round)
context.setLineJoin(.round)
context.move(to: CGPoint(x: from, y: middle))
context.addLine(to: CGPoint(x: to, y: middle))
context.move(to: CGPoint(x: to - 17, y: middle - 17))
context.addLine(to: CGPoint(x: to, y: middle))
context.addLine(to: CGPoint(x: to - 17, y: middle + 17))
context.strokePath()

let picture = context.makeImage()!
let map = NSBitmapImageRep(cgImage: picture)
map.size = NSSize(width: width, height: height)
let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
for y in stride(from: names.lowerBound, through: names.upperBound, by: 4) {
    for x in stride(from: 4.0, to: width, by: 20) {
        let place = Int(y * scale) * context.bytesPerRow + Int(x * scale) * 4
        let ground = light((0..<3).map { Double(bytes[place + $0]) / 255 })
        let black = (ground + 0.05) / 0.05, white = 1.05 / (ground + 0.05)
        guard min(black, white) >= 4.4 else { fatalError("Names cannot be read at \(x), \(y): \(black) and \(white)") }
    }
}
try! map.representation(using: .png, properties: [:])!.write(to: URL(filePath: words[4]))
