// Draws the Mac app's icon from docs/brand/icon.svg: swift scripts/mac-icon.swift <icon.svg> <folder.iconset>
import AppKit

let from = URL(fileURLWithPath: CommandLine.arguments[1]), to = URL(fileURLWithPath: CommandLine.arguments[2])
guard let art = NSImage(contentsOf: from) else { fatalError("can't read \(from.path)") }
try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let side = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        // Apple's grid: the shape is 824 of 1024, with room around it.
        let box = NSRect(x: 0, y: 0, width: side, height: side).insetBy(dx: CGFloat(side) * 100 / 1024, dy: CGFloat(side) * 100 / 1024)
        NSBezierPath(roundedRect: box, xRadius: box.width * 0.225, yRadius: box.width * 0.225).addClip()
        art.draw(in: box)
        NSGraphicsContext.current?.flushGraphics()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: to.appendingPathComponent(name))
    }
}
