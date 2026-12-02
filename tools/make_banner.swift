// Makes the README banner and the social preview (1280 x 640): the buddy on a soft gradient with the name and tagline.
//   swift tools/make_banner.swift <buddy frame.png from the probe> <out.png>
import AppKit

let arguments = CommandLine.arguments
guard arguments.count >= 3, let buddy = NSImage(contentsOfFile: arguments[1]) else {
    print("usage: make_banner.swift <buddy frame.png> <out.png>")
    exit(1)
}
let width = 1280
let height = 640
let ink = NSColor(srgbRed: 0.16, green: 0.17, blue: 0.36, alpha: 1)
let softInk = NSColor(srgbRed: 0.33, green: 0.34, blue: 0.55, alpha: 1)

func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
}

let image = NSImage(size: NSSize(width: width, height: height))
image.lockFocus()
let bounds = NSRect(x: 0, y: 0, width: width, height: height)
NSGradient(colors: [NSColor(srgbRed: 0.95, green: 0.94, blue: 1.0, alpha: 1), NSColor(srgbRed: 0.86, green: 0.89, blue: 1.0, alpha: 1)])?
    .draw(in: bounds, angle: -30)
// Soft glows, like the light in the concept art.
for (x, y, radius, colour) in [(250.0, 330.0, 330.0, NSColor(srgbRed: 1.0, green: 0.82, blue: 0.9, alpha: 0.55)),
                                (1120.0, 560.0, 300.0, NSColor(srgbRed: 0.72, green: 0.8, blue: 1.0, alpha: 0.55)),
                                (900.0, 40.0, 260.0, NSColor(srgbRed: 0.84, green: 0.78, blue: 1.0, alpha: 0.5))] {
    NSGradient(colors: [colour, colour.withAlphaComponent(0)])?
        .draw(fromCenter: NSPoint(x: x, y: y), radius: 0, toCenter: NSPoint(x: x, y: y), radius: radius, options: [])
}
// The buddy: the probe frame is square with the ground 12% up; scaled so the buddy stands about 520 px tall.
let side: CGFloat = 820
buddy.draw(in: NSRect(x: 260 - side / 2, y: 20 - side * 0.12 + 40, width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1)

let left: CGFloat = 560
NSAttributedString(string: "Desk Buddy", attributes: [.font: rounded(104, .heavy), .foregroundColor: ink])
    .draw(at: NSPoint(x: left, y: 372))
NSAttributedString(string: "A tiny 3D friend that lives on your Mac.", attributes: [.font: rounded(36, .medium), .foregroundColor: softInk])
    .draw(at: NSPoint(x: left + 4, y: 316))

// Little pills with what it does.
var pillX = left + 4
var pillY: CGFloat = 220
for text in ["Walks on your windows", "Naps when you're away", "Keeps you focused", "Holds your files"] {
    let label = NSAttributedString(string: text, attributes: [.font: rounded(22, .semibold), .foregroundColor: ink])
    let size = label.size()
    if pillX + size.width + 36 > CGFloat(width) - 40 {
        pillX = left + 4
        pillY -= 60
    }
    let pill = NSRect(x: pillX, y: pillY, width: size.width + 36, height: 46)
    NSColor.white.withAlphaComponent(0.78).setFill()
    NSBezierPath(roundedRect: pill, xRadius: 23, yRadius: 23).fill()
    NSColor(srgbRed: 0.6, green: 0.58, blue: 0.95, alpha: 0.35).setStroke()
    let edge = NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: 23, yRadius: 23)
    edge.lineWidth = 1
    edge.stroke()
    label.draw(at: NSPoint(x: pill.minX + 18, y: pill.midY - size.height / 2))
    pillX = pill.maxX + 14
}
NSAttributedString(string: "macOS 14+  ·  Swift  ·  SceneKit  ·  Blender", attributes: [.font: rounded(20, .medium), .foregroundColor: softInk.withAlphaComponent(0.8)])
    .draw(at: NSPoint(x: left + 6, y: 70))
image.unlockFocus()

guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: arguments[2]))
print("wrote \(arguments[2])")
