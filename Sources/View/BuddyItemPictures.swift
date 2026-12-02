import AppKit
import QuickLookThumbnailing

/// Draws the picture of the files the buddy holds: up to three of them fanned out like a little stack, and the count
/// on a badge when there is more than one. Their Finder icons right away; previews of their contents, on a little
/// paper card, once Quick Look has made them (folders and apps keep their icons).
@MainActor
final class BuddyItemPictures {
    private let _pixels = 512
    private let _shown = 3
    private let _badgeColour = NSColor(srgbRed: 0.53, green: 0.40, blue: 0.96, alpha: 1)
    private var _request = 0
    private var _images: [NSImage] = []
    /// Previews are drawn on a card; icons as they are.
    private var _isPreview: [Bool] = []
    private var _count = 0

    /// Calls `update` with the picture now, and again each time a preview arrives. A newer call cancels the older one.
    func picture(for items: [URL], update: @escaping (CGImage) -> Void) {
        _request += 1
        let request = _request
        let shown = Array(items.prefix(_shown))
        _images = shown.map { NSWorkspace.shared.icon(forFile: $0.path) }
        _isPreview = shown.map { _ in false }
        _count = items.count
        if let picture = compose() { update(picture) }
        let size = CGSize(width: _pixels / 2, height: _pixels / 2)
        for (index, item) in shown.enumerated() {
            let preview = QLThumbnailGenerator.Request(fileAt: item, size: size, scale: 2, representationTypes: .thumbnail)
            QLThumbnailGenerator.shared.generateBestRepresentation(for: preview) { [weak self] thumbnail, _ in
                guard let image = thumbnail?.cgImage else { return }
                Task { @MainActor in
                    guard let self, self._request == request, index < self._images.count else { return }
                    self._images[index] = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                    self._isPreview[index] = true
                    if let picture = self.compose() { update(picture) }
                }
            }
        }
    }

    // MARK: - Drawing

    private func compose() -> CGImage? {
        guard !_images.isEmpty, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: _pixels, height: _pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let side = CGFloat(_pixels)
        let single = _images.count == 1
        let cardSide = side * (single ? 0.94 : 0.78)
        // Back to front: the first file lies on top, the others peek out from behind, turned a little.
        let fan: [(dx: CGFloat, dy: CGFloat, turn: CGFloat)] = [(0, -0.03, 0), (-0.1, 0.03, 0.16), (0.1, 0.05, -0.14)]
        for index in _images.indices.reversed() {
            let spot = single ? (dx: 0, dy: 0, turn: 0) : fan[index]
            context.saveGState()
            context.translateBy(x: side / 2 + spot.dx * side, y: side / 2 + spot.dy * side)
            context.rotate(by: spot.turn)
            context.setShadow(offset: CGSize(width: 0, height: -side * 0.012), blur: side * 0.035,
                              color: NSColor(srgbRed: 0.1, green: 0.08, blue: 0.25, alpha: 0.35).cgColor)
            if _isPreview[index] {
                drawCard(_images[index], fittingSquare: cardSide * 0.9)
            } else {
                draw(_images[index], fittingSquare: cardSide)
            }
            context.restoreGState()
        }
        if _count > 1 { drawBadge(context, side: side) }
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// Draws the image centred on the origin, as large as fits in a square of `side`, keeping its shape.
    private func draw(_ image: NSImage, fittingSquare side: CGFloat) {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(side / size.width, side / size.height)
        let rect = NSRect(x: -size.width * scale / 2, y: -size.height * scale / 2, width: size.width * scale, height: size.height * scale)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    }

    /// A preview on white paper with rounded corners and a hairline edge, centred on the origin.
    private func drawCard(_ image: NSImage, fittingSquare side: CGFloat) {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let margin = side * 0.04
        let scale = min((side - 2 * margin) / size.width, (side - 2 * margin) / size.height)
        let inner = NSRect(x: -size.width * scale / 2, y: -size.height * scale / 2, width: size.width * scale, height: size.height * scale)
        let card = inner.insetBy(dx: -margin, dy: -margin)
        let corner = side * 0.045
        NSColor.white.setFill()
        NSBezierPath(roundedRect: card, xRadius: corner, yRadius: corner).fill()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.cgContext.setShadow(offset: .zero, blur: 0, color: nil)
        NSBezierPath(roundedRect: inner, xRadius: corner * 0.5, yRadius: corner * 0.5).addClip()
        image.draw(in: inner, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        NSColor(srgbRed: 0.1, green: 0.08, blue: 0.25, alpha: 0.14).setStroke()
        let edge = NSBezierPath(roundedRect: card.insetBy(dx: side * 0.002, dy: side * 0.002), xRadius: corner, yRadius: corner)
        edge.lineWidth = side * 0.004
        edge.stroke()
    }

    private func drawBadge(_ context: CGContext, side: CGFloat) {
        let text = _count > 99 ? "99+" : "\(_count)"
        let base = NSFont.systemFont(ofSize: side * 0.15, weight: .bold)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: side * 0.15) } ?? base
        let label = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
        let textSize = label.size()
        let height = side * 0.25
        let width = max(height, textSize.width + height * 0.55)
        let badge = NSRect(x: side * 0.95 - width, y: side * 0.05, width: width, height: height)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -side * 0.008), blur: side * 0.02,
                          color: NSColor(srgbRed: 0.1, green: 0.08, blue: 0.25, alpha: 0.4).cgColor)
        _badgeColour.setFill()
        NSBezierPath(roundedRect: badge, xRadius: height / 2, yRadius: height / 2).fill()
        context.restoreGState()
        NSColor.white.setStroke()
        let ring = NSBezierPath(roundedRect: badge.insetBy(dx: side * 0.006, dy: side * 0.006), xRadius: height / 2, yRadius: height / 2)
        ring.lineWidth = side * 0.012
        ring.stroke()
        label.draw(at: NSPoint(x: badge.midX - textSize.width / 2, y: badge.midY - textSize.height / 2))
    }
}
