// Draws the app icon: the full-body character on a soft gradient tile.
// Usage: swift tools/make_icon.swift <hero.png> <out.iconset>

import AppKit

final class IconMaker {
    private let _sizes: [(points: Int, scale: Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]

    func run(heroPath: String, outDir: String) throws {
        guard let hero = NSImage(contentsOfFile: heroPath) else {
            throw NSError(domain: "icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot read \(heroPath)"])
        }
        try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        for size in _sizes {
            let pixels = size.points * size.scale
            let suffix = size.scale == 2 ? "@2x" : ""
            let path = "\(outDir)/icon_\(size.points)x\(size.points)\(suffix).png"
            try render(hero: hero, pixels: pixels).write(to: URL(fileURLWithPath: path))
        }
    }

    private func render(hero: NSImage, pixels: Int) throws -> Data {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw NSError(domain: "icon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Cannot create the bitmap"])
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high

        let side = CGFloat(pixels)
        // macOS icon grid: the tile takes about 80% of the canvas.
        let tile = NSRect(x: side * 0.1, y: side * 0.1, width: side * 0.8, height: side * 0.8)
        let path = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
        let gradient = NSGradient(colors: [
            NSColor(srgbRed: 0.98, green: 0.80, blue: 0.87, alpha: 1),
            NSColor(srgbRed: 0.80, green: 0.74, blue: 1.00, alpha: 1),
            NSColor(srgbRed: 0.52, green: 0.67, blue: 1.00, alpha: 1),
        ])
        gradient?.draw(in: path, angle: -55)

        let heroSize = hero.size
        let fit = min(tile.width * 0.86 / heroSize.width, tile.height * 0.86 / heroSize.height)
        let drawSize = NSSize(width: heroSize.width * fit, height: heroSize.height * fit)
        hero.draw(in: NSRect(x: tile.midX - drawSize.width / 2, y: tile.midY - drawSize.height / 2 - tile.height * 0.01,
                             width: drawSize.width, height: drawSize.height),
                  from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "icon", code: 3, userInfo: [NSLocalizedDescriptionKey: "Cannot encode the icon"])
        }
        return data
    }
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    print("usage: swift tools/make_icon.swift <hero.png> <out.iconset>")
    exit(2)
}
do {
    try IconMaker().run(heroPath: arguments[1], outDir: arguments[2])
} catch {
    print("error: \(error.localizedDescription)")
    exit(1)
}
