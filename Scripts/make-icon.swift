// Draws the DockPreview app icon and writes Resources/AppIcon.icns.
// Run from the project root:  swift Scripts/make-icon.swift
import AppKit

func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}
func gradient(_ ctx: CGContext, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// Everything is drawn on a 1024-point canvas (origin bottom-left) and scaled.
func draw(_ ctx: CGContext) {
    // Background tile: standard macOS icon shape (824 pt square, centred).
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0, 0, 0.35))
    ctx.addPath(rounded(tile, 186)); ctx.setFillColor(rgb(40, 90, 200)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(rounded(tile, 186)); ctx.clip()
    gradient(ctx, [rgb(96, 190, 255), rgb(52, 110, 235), rgb(70, 60, 190)],
             from: CGPoint(x: 200, y: 924), to: CGPoint(x: 824, y: 100))

    // Dock: a translucent shelf with three app tiles.
    let dock = CGRect(x: 212, y: 168, width: 600, height: 150)
    ctx.addPath(rounded(dock, 44)); ctx.setFillColor(rgb(255, 255, 255, 0.30)); ctx.fillPath()
    ctx.addPath(rounded(dock.insetBy(dx: 2, dy: 2), 42)); ctx.setStrokeColor(rgb(255, 255, 255, 0.45))
    ctx.setLineWidth(4); ctx.strokePath()
    let tiles: [(CGFloat, CGColor)] = [(252, rgb(255, 255, 255, 0.55)), (452, rgb(255, 255, 255, 1)), (652, rgb(255, 255, 255, 0.55))]
    for (x, color) in tiles {
        ctx.addPath(rounded(CGRect(x: x, y: 193, width: 120, height: 100), 28))
        ctx.setFillColor(color); ctx.fillPath()
    }

    // Preview bubble with a pointer aimed at the middle Dock tile.
    let bubble = CGRect(x: 182, y: 392, width: 660, height: 400)
    let shape = CGMutablePath()
    shape.addPath(rounded(bubble, 64))
    shape.move(to: CGPoint(x: 462, y: 394)); shape.addLine(to: CGPoint(x: 512, y: 340))
    shape.addLine(to: CGPoint(x: 562, y: 394)); shape.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: rgb(0, 0, 40, 0.45))
    ctx.addPath(shape); ctx.setFillColor(rgb(22, 24, 34, 0.92)); ctx.fillPath()
    ctx.restoreGState()

    // Two window thumbnails inside the bubble.
    for x in [CGFloat(226), 530] {
        let win = CGRect(x: x, y: 446, width: 268, height: 292)
        ctx.saveGState()
        ctx.addPath(rounded(win, 26)); ctx.clip()
        gradient(ctx, [rgb(250, 252, 255), rgb(214, 226, 245)],
                 from: CGPoint(x: win.minX, y: win.maxY), to: CGPoint(x: win.minX, y: win.minY))
        // title bar
        ctx.setFillColor(rgb(196, 208, 230)); ctx.fill(CGRect(x: win.minX, y: win.maxY - 58, width: win.width, height: 58))
        let dots = [rgb(255, 95, 87), rgb(254, 188, 46), rgb(40, 200, 64)]
        for (i, c) in dots.enumerated() {
            ctx.setFillColor(c)
            ctx.fillEllipse(in: CGRect(x: win.minX + 22 + CGFloat(i) * 36, y: win.maxY - 42, width: 26, height: 26))
        }
        // content lines
        ctx.setFillColor(rgb(150, 168, 200, 0.75))
        for (i, w) in [CGFloat(200), 150, 180].enumerated() {
            ctx.addPath(rounded(CGRect(x: win.minX + 30, y: win.maxY - 118 - CGFloat(i) * 52, width: w, height: 22), 11))
            ctx.fillPath()
        }
        ctx.restoreGState()
    }
    ctx.restoreGState()
}

func png(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw(ctx)
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = fm.temporaryDirectory.appendingPathComponent("DockPreview-\(ProcessInfo.processInfo.processIdentifier).iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try tool.run(); tool.waitUntilExit()
if CommandLine.arguments.count > 1 { try png(512).write(to: URL(fileURLWithPath: CommandLine.arguments[1])) }
try? fm.removeItem(at: iconset)
print(tool.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
