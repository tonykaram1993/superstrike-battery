// Draws the app icon and writes it as an .icns file: swift scripts/make-icon.swift AppIcon.icns
// The mouse is drawn by hand because Apple doesn't allow SF Symbols in app icons.
import AppKit

/// Draws on a 1024-point canvas with the origin at the top left, scaled to `pixels`.
func drawIcon(pixels: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: scale, y: -scale)

    // The tile: Apple's icon grid leaves 100 points around it.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    context.saveGState()
    context.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
    context.clip()
    let colors = [
        CGColor(srgbRed: 0x3A / 255, green: 0x3F / 255, blue: 0x4A / 255, alpha: 1),
        CGColor(srgbRed: 0x16 / 255, green: 0x18 / 255, blue: 0x1D / 255, alpha: 1),
    ]
    context.drawLinearGradient(
        CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!,
        start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])
    context.restoreGState()

    // The mouse, on its own layer so the gaps between its parts show the tile.
    let body = CGRect(x: 332, y: 212, width: 360, height: 600)
    let wheel = CGRect(x: 481, y: 290, width: 62, height: 102)
    let gap: CGFloat = 34
    let buttonsEnd: CGFloat = 452
    func fillCapsule(_ rect: CGRect) {
        let radius = rect.width / 2
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    context.setFillColor(CGColor(srgbRed: 0xF4 / 255, green: 0xF6 / 255, blue: 0xF8 / 255, alpha: 1))
    fillCapsule(body)
    context.setBlendMode(.clear)
    context.fill(CGRect(x: body.minX, y: buttonsEnd - gap / 2, width: body.width, height: gap))
    context.fill(CGRect(x: body.midX - gap / 2, y: body.minY, width: gap, height: buttonsEnd - body.minY))
    fillCapsule(wheel.insetBy(dx: -27, dy: -27))
    context.setBlendMode(.normal)
    fillCapsule(wheel)
    context.endTransparencyLayer()

    return context.makeImage()!
}

guard CommandLine.arguments.count == 2 else {
    print("usage: swift scripts/make-icon.swift <output.icns>")
    exit(1)
}
let files = FileManager.default
let iconset = files.temporaryDirectory.appending(path: "\(UUID().uuidString).iconset")
try files.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? files.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
    // macOS puts a pale frame around the icon at small sizes if it has 16 or 32 pixel 1x images.
    // Without them it scales a larger one down.
    for scale in points < 128 ? [2] : [1, 2] {
        let png = NSBitmapImageRep(cgImage: drawIcon(pixels: points * scale))
            .representation(using: .png, properties: [:])!
        let suffix = scale == 2 ? "@2x" : ""
        try png.write(to: iconset.appending(path: "icon_\(points)x\(points)\(suffix).png"))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", CommandLine.arguments[1]]
try iconutil.run()
iconutil.waitUntilExit()
if iconutil.terminationStatus != 0 { fatalError("iconutil failed") }
