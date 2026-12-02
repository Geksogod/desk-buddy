// Makes the README animations: lays the probe's frames (transparent PNGs) on a soft backdrop, crops to the buddy
// and writes a looping GIF.
//   swift tools/make_gif.swift <frames folder> <out.gif> [size 360] [crop 0.8] [fps 25]
// `crop` keeps that share of the frame around the buddy (1 keeps everything, for jumps and throws).
import AppKit
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("usage: make_gif.swift <frames folder> <out.gif> [size] [crop] [fps]")
    exit(1)
}
let folder = URL(fileURLWithPath: arguments[1])
let output = URL(fileURLWithPath: arguments[2])
let side = arguments.count > 3 ? Int(arguments[3]) ?? 360 : 360
let crop = arguments.count > 4 ? CGFloat(Double(arguments[4]) ?? 0.8) : 0.8
let fps = arguments.count > 5 ? Double(arguments[5]) ?? 25 : 25
let backdrop = NSColor(srgbRed: 0.937, green: 0.933, blue: 0.984, alpha: 1)

let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.filter { $0.hasSuffix(".png") }.sorted() ?? []
guard !names.isEmpty, let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, names.count, nil) else {
    print("no frames in \(folder.path)")
    exit(1)
}
CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps, kCGImagePropertyGIFUnclampedDelayTime: 1 / fps]] as CFDictionary
let space = CGColorSpace(name: CGColorSpace.sRGB)!

for name in names {
    guard let frame = NSImage(contentsOf: folder.appendingPathComponent(name)),
          let source = frame.cgImage(forProposedRect: nil, context: nil, hints: nil),
          let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
    context.setFillColor(backdrop.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    context.interpolationQuality = .high
    // The probe films the ground 12% up from the bottom: the crop keeps the feet near the bottom, centred sideways.
    let full = CGFloat(source.width)
    let kept = full * crop
    let scale = CGFloat(side) / kept
    let originX = -(full - kept) / 2 * scale
    let originY = -(full * 0.12 - kept * 0.1) * scale
    context.draw(source, in: CGRect(x: originX, y: min(0, originY), width: full * scale, height: full * scale))
    if let image = context.makeImage() { CGImageDestinationAddImage(destination, image, delay) }
}
guard CGImageDestinationFinalize(destination) else {
    print("could not write \(output.path)")
    exit(1)
}
print("wrote \(output.lastPathComponent): \(names.count) frames")
