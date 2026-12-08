import AppKit
import CoreGraphics

/// One brushstroke of a painting, in canvas units (0...1 across, 0...1 up).
struct BuddyBrushStroke {
    let points: [CGPoint]
    let width: CGFloat
    let colour: CGColor
    /// A wash: the outline filled in one go (a hill, a tent), instead of a line of paint along it.
    let isWash: Bool
}

/// A little random-number source with a seed, so a painting plan always gives the same picture.
final class BuddySeededNoise {
    private var _state: UInt64

    init(seed: UInt64) {
        _state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
    }

    /// 0..<1
    func next() -> CGFloat {
        _state ^= _state << 13
        _state ^= _state >> 7
        _state ^= _state << 17
        return CGFloat(_state % 1_000_000) / 1_000_000
    }

    func between(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
        low + (high - low) * next()
    }

    func chance(_ probability: CGFloat) -> Bool {
        next() < probability
    }
}

/// Paints the buddy's pictures. Any of twenty subjects (`BuddySubject`) in any of ten styles (`BuddyPaintStyle`): the
/// scene is composed once as a list of strokes in painting order (sky, far, near, details), and the style decides how
/// each stroke goes on the paper, so showing more of the strokes paints the picture.
final class BuddyCanvasPainter {
    /// The canvas: width over height, as on the easel.
    let aspect: CGFloat = 0.76 / 0.6
    private let _brush = BuddyCanvasBrush()

    func strokes(for plan: BuddyPaintingPlan) -> [BuddyBrushStroke] {
        BuddyCanvasScene(plan: plan, aspect: aspect).compose()
    }

    /// The whole picture, `size` in pixels.
    func image(for plan: BuddyPaintingPlan, size: CGSize) -> CGImage? {
        guard let context = makeContext(size: size) else { return nil }
        draw(strokes(for: plan)[...], of: plan, in: context, size: size)
        return context.makeImage()
    }

    /// A blank sheet of paper to paint on.
    func makeContext(size: CGSize) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: 0.984, green: 0.957, blue: 0.894, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        // A faint paper grain.
        let grain = BuddySeededNoise(seed: 77)
        let count = Int(size.width * size.height / 90)
        for _ in 0..<count {
            let x = grain.next() * size.width, y = grain.next() * size.height
            context.setFillColor(CGColor(srgbRed: 0.7, green: 0.62, blue: 0.5, alpha: 0.05 + 0.05 * grain.next()))
            context.fill(CGRect(x: x, y: y, width: 1.2, height: 1.2))
        }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        return context
    }

    /// Paints `strokes` (a stretch of the plan's strokes, keeping their places in it) in the plan's style.
    func draw(_ strokes: ArraySlice<BuddyBrushStroke>, of plan: BuddyPaintingPlan, in context: CGContext, size: CGSize) {
        _brush.draw(strokes, style: plan.style, seed: plan.seed, in: context, size: size)
    }
}

extension BuddyCanvasPainter: BuddyPaintingRendering {}

/// A canvas being painted: shows the first strokes of a plan, more as the painting goes on.
final class BuddyCanvas {
    let plan: BuddyPaintingPlan
    private let _painter: BuddyCanvasPainter
    private let _strokes: [BuddyBrushStroke]
    private let _context: CGContext?
    private let _size: CGSize
    private var _drawn = 0
    private var _hasShown = false

    init(plan: BuddyPaintingPlan, painter: BuddyCanvasPainter, size: CGSize) {
        self.plan = plan
        _painter = painter
        _strokes = painter.strokes(for: plan)
        _size = size
        _context = painter.makeContext(size: size)
    }

    /// Paints up to `progress` (0 blank, 1 finished); the new picture when anything was added, else nil.
    func paint(to progress: Double) -> CGImage? {
        guard let context = _context else { return nil }
        let target = min(_strokes.count, Int((Double(_strokes.count) * max(0, progress)).rounded(.up)))
        if !_hasShown {
            _hasShown = true
            if target == 0 { return context.makeImage() }
        }
        guard target > _drawn else { return nil }
        _painter.draw(_strokes[_drawn..<target], of: plan, in: context, size: _size)
        _drawn = target
        return context.makeImage()
    }
}

// MARK: - Styles

/// Puts strokes on the paper in one of the ten styles. The same stroke always comes out the same way (its own seed).
final class BuddyCanvasBrush {
    private struct Colour {
        var r: CGFloat
        var g: CGFloat
        var b: CGFloat
    }

    private let _lead = CGColor(srgbRed: 0.15, green: 0.13, blue: 0.19, alpha: 1)
    private let _pencil = CGColor(srgbRed: 0.27, green: 0.26, blue: 0.31, alpha: 0.85)

    func draw(_ strokes: ArraySlice<BuddyBrushStroke>, style: String, seed: UInt64, in context: CGContext, size: CGSize) {
        for index in strokes.indices {
            let stroke = strokes[index]
            let noise = BuddySeededNoise(seed: seed &+ UInt64(index) &* 2_654_435_761)
            let colour = tone(stroke.colour, style: style)
            var points = stroke.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            guard let first = points.first else { continue }
            let unit = size.width
            var width = max(1, stroke.width * size.width)
            var isWash = stroke.isWash
            // Outlines round small dabs are thinner, or they would swallow them.
            var outline: CGFloat = 1
            if points.count == 1 {
                // A dab: a round blob of paint, filled the way the style fills any shape.
                let radius = width / 2
                points = (0..<16).map { step in
                    let a = CGFloat(step) / 16 * 2 * .pi
                    return CGPoint(x: first.x + cos(a) * radius, y: first.y + sin(a) * radius)
                }
                isWash = true
                outline = min(1, radius / (unit * 0.04))
                width = max(1, unit * 0.002)
            }
            context.saveGState()
            switch style {
            case BuddyPaintStyle.pointillism: dots(points, width: width, wash: isWash, colour: colour, unit: unit, noise: noise, in: context)
            case BuddyPaintStyle.watercolor: watercolor(points, width: width, wash: isWash, colour: colour, unit: unit, in: context)
            case BuddyPaintStyle.crayon: crayon(points, width: width, wash: isWash, colour: colour, unit: unit, noise: noise, in: context)
            case BuddyPaintStyle.mosaic: mosaic(points, width: width, wash: isWash, colour: colour, unit: unit, noise: noise, in: context)
            case BuddyPaintStyle.sketch: sketch(points, width: width, wash: isWash, colour: colour, unit: unit, in: context)
            case BuddyPaintStyle.stainedGlass, BuddyPaintStyle.pop:
                outlined(points, width: width, wash: isWash, colour: colour, unit: unit,
                         lead: (style == BuddyPaintStyle.stainedGlass ? 0.011 : 0.0045) * outline, in: context)
            default: gouache(points, width: width, wash: isWash, colour: colour, in: context)
            }
            context.restoreGState()
        }
    }

    // MARK: Techniques

    private func gouache(_ points: [CGPoint], width: CGFloat, wash: Bool, colour: CGColor, in context: CGContext) {
        if wash {
            let path = polygon(points)
            context.addPath(path)
            context.setFillColor(colour)
            context.fillPath()
            context.addPath(path)
            context.setStrokeColor(colour)
            context.setLineWidth(width)
            context.strokePath()
            return
        }
        let path = smooth(points)
        context.addPath(path)
        context.setStrokeColor(colour.copy(alpha: 0.94) ?? colour)
        context.setLineWidth(width)
        context.strokePath()
        // Bristle marks: a lighter and a darker streak along the stroke.
        for (shift, tone, alpha) in [(CGFloat(0.22), CGFloat(1.12), CGFloat(0.3)), (-0.25, 0.86, 0.22)] {
            var transform = CGAffineTransform(translationX: 0, y: shift * width)
            guard let moved = path.copy(using: &transform) else { continue }
            context.addPath(moved)
            context.setStrokeColor(scaled(colour, tone).copy(alpha: alpha) ?? colour)
            context.setLineWidth(max(1, width * 0.32))
            context.strokePath()
        }
    }

    /// Dots of colour, close together, each a little different.
    private func dots(_ points: [CGPoint], width: CGFloat, wash: Bool, colour: CGColor, unit: CGFloat, noise: BuddySeededNoise,
                      in context: CGContext) {
        let spacing = unit * 0.016
        let radius = spacing * 0.46
        var spots: [CGPoint] = []
        if wash {
            let path = polygon(points)
            context.addPath(path)
            context.clip()
            spots = grid(path.boundingBox, spacing: spacing, noise: noise)
        } else {
            spots = along(smooth(points), width: width, spacing: spacing * 0.8, noise: noise)
        }
        for spot in spots {
            context.setFillColor(jitter(colour, noise, 0.1))
            context.fillEllipse(in: CGRect(x: spot.x - radius, y: spot.y - radius, width: radius * 2, height: radius * 2))
        }
    }

    /// See-through washes laid one on another, slightly shifted, darker where they pool at the edges.
    private func watercolor(_ points: [CGPoint], width: CGFloat, wash: Bool, colour: CGColor, unit: CGFloat, in context: CGContext) {
        let bleed = unit * 0.004
        if wash {
            let path = polygon(points)
            for (dx, dy) in [(CGFloat(0), CGFloat(0)), (bleed, bleed), (-bleed, bleed * 0.5)] {
                var transform = CGAffineTransform(translationX: dx, y: dy)
                guard let moved = path.copy(using: &transform) else { continue }
                context.addPath(moved)
                context.setFillColor(colour.copy(alpha: 0.38) ?? colour)
                context.fillPath()
            }
            context.addPath(path)
            context.setStrokeColor(scaled(colour, 0.8).copy(alpha: 0.35) ?? colour)
            context.setLineWidth(unit * 0.003)
            context.strokePath()
            return
        }
        let path = smooth(points)
        for (scale, alpha) in [(CGFloat(1.15), CGFloat(0.35)), (0.6, 0.4)] {
            context.addPath(path)
            context.setStrokeColor(colour.copy(alpha: alpha) ?? colour)
            context.setLineWidth(width * scale)
            context.strokePath()
        }
    }

    /// Waxy hatching, the paper showing between the lines.
    private func crayon(_ points: [CGPoint], width: CGFloat, wash: Bool, colour: CGColor, unit: CGFloat, noise: BuddySeededNoise,
                        in context: CGContext) {
        let line = unit * 0.0055
        if wash {
            let path = polygon(points)
            context.saveGState()
            context.addPath(path)
            context.clip()
            let box = path.boundingBox
            let slant = box.height * noise.between(0.35, 0.7)
            var x = box.minX - slant
            while x < box.maxX + slant {
                context.move(to: CGPoint(x: x + noise.between(-1, 1), y: box.minY))
                context.addLine(to: CGPoint(x: x + slant + noise.between(-1, 1), y: box.maxY))
                x += unit * 0.0095
            }
            context.setStrokeColor(colour.copy(alpha: 0.9) ?? colour)
            context.setLineWidth(line)
            context.strokePath()
            context.restoreGState()
            context.addPath(path)
            context.setStrokeColor(scaled(colour, 0.82))
            context.setLineWidth(line * 0.8)
            context.strokePath()
            return
        }
        let path = smooth(points)
        let lines = max(1, Int(width / (line * 1.6)))
        for index in 0..<lines {
            let shift = (CGFloat(index) - CGFloat(lines - 1) / 2) * line * 1.6 + noise.between(-0.6, 0.6)
            var transform = CGAffineTransform(translationX: noise.between(-0.6, 0.6), y: shift)
            guard let moved = path.copy(using: &transform) else { continue }
            context.addPath(moved)
            context.setStrokeColor(jitter(colour, noise, 0.08).copy(alpha: 0.9) ?? colour)
            context.setLineWidth(line)
            context.strokePath()
        }
    }

    /// Little square tiles with grout between them.
    private func mosaic(_ points: [CGPoint], width: CGFloat, wash: Bool, colour: CGColor, unit: CGFloat, noise: BuddySeededNoise,
                        in context: CGContext) {
        let tile = unit * 0.026
        let gap = unit * 0.0035
        var spots: [CGPoint] = []
        if wash {
            let path = polygon(points)
            context.addPath(path)
            context.clip()
            let box = path.boundingBox
            var y = (box.minY / tile).rounded(.down) * tile
            while y < box.maxY {
                var x = (box.minX / tile).rounded(.down) * tile
                while x < box.maxX {
                    spots.append(CGPoint(x: x + tile / 2, y: y + tile / 2))
                    x += tile
                }
                y += tile
            }
        } else {
            spots = along(smooth(points), width: width, spacing: tile, noise: nil)
        }
        for spot in spots {
            context.setFillColor(jitter(colour, noise, 0.12))
            context.fill(CGRect(x: spot.x - tile / 2 + gap / 2, y: spot.y - tile / 2 + gap / 2, width: tile - gap, height: tile - gap))
        }
    }

    /// Pencil lines, a wash of colour only hinted at.
    private func sketch(_ points: [CGPoint], width: CGFloat, wash: Bool, colour: CGColor, unit: CGFloat, in context: CGContext) {
        let pencil = unit * 0.0028
        if wash {
            let path = polygon(points)
            context.addPath(path)
            context.setFillColor(colour.copy(alpha: 0.16) ?? colour)
            context.fillPath()
            for shift in [CGFloat(0), pencil * 0.8] {
                var transform = CGAffineTransform(translationX: shift, y: -shift)
                guard let moved = path.copy(using: &transform) else { continue }
                context.addPath(moved)
                context.setStrokeColor(_pencil)
                context.setLineWidth(pencil)
                context.strokePath()
            }
            return
        }
        let path = smooth(points)
        context.addPath(path)
        context.setStrokeColor(colour.copy(alpha: 0.22) ?? colour)
        context.setLineWidth(width * 0.8)
        context.strokePath()
        context.addPath(path)
        context.setStrokeColor(_pencil)
        context.setLineWidth(min(width * 0.3, pencil * 1.4))
        context.strokePath()
    }

    /// Flat colour inside dark outlines: thick leads for stained glass, thin ink for pop.
    private func outlined(_ points: [CGPoint], width: CGFloat, wash: Bool, colour: CGColor, unit: CGFloat, lead: CGFloat,
                          in context: CGContext) {
        if wash {
            let path = polygon(points)
            context.addPath(path)
            context.setFillColor(colour)
            context.fillPath()
            context.addPath(path)
            context.setStrokeColor(_lead)
            context.setLineWidth(unit * lead)
            context.strokePath()
            return
        }
        let path = smooth(points)
        context.addPath(path)
        context.setStrokeColor(_lead)
        context.setLineWidth(width + unit * lead)
        context.strokePath()
        context.addPath(path)
        context.setStrokeColor(colour)
        context.setLineWidth(width)
        context.strokePath()
    }

    // MARK: Colour

    /// The style's colours: paler for pastel, shades of blue for monochrome, louder for pop and stained glass.
    private func tone(_ colour: CGColor, style: String) -> CGColor {
        var c = parts(colour)
        switch style {
        case BuddyPaintStyle.pastel:
            c = Colour(r: c.r + (1 - c.r) * 0.45, g: c.g + (1 - c.g) * 0.45, b: c.b + (1 - c.b) * 0.45)
        case BuddyPaintStyle.monochrome:
            let light = 0.3 * c.r + 0.55 * c.g + 0.15 * c.b
            c = Colour(r: 0.12 + 0.74 * light, g: 0.17 + 0.76 * light, b: 0.42 + 0.58 * light)
        case BuddyPaintStyle.pop, BuddyPaintStyle.stainedGlass:
            c = saturated(c, by: style == BuddyPaintStyle.pop ? 1.6 : 1.3)
        default:
            break
        }
        return CGColor(srgbRed: min(1, c.r), green: min(1, c.g), blue: min(1, c.b), alpha: colour.alpha)
    }

    private func saturated(_ c: Colour, by amount: CGFloat) -> Colour {
        let high = max(c.r, c.g, c.b), low = min(c.r, c.g, c.b)
        guard high > 0.001 else { return c }
        let grey = (high + low) / 2
        return Colour(r: min(1, max(0, grey + (c.r - grey) * amount)), g: min(1, max(0, grey + (c.g - grey) * amount)),
                      b: min(1, max(0, grey + (c.b - grey) * amount)))
    }

    private func parts(_ colour: CGColor) -> Colour {
        let p = colour.components ?? [0, 0, 0, 1]
        return p.count >= 3 ? Colour(r: p[0], g: p[1], b: p[2]) : Colour(r: p[0], g: p[0], b: p[0])
    }

    private func scaled(_ colour: CGColor, _ k: CGFloat) -> CGColor {
        let c = parts(colour)
        return CGColor(srgbRed: min(1, c.r * k), green: min(1, c.g * k), blue: min(1, c.b * k), alpha: colour.alpha)
    }

    private func jitter(_ colour: CGColor, _ noise: BuddySeededNoise, _ amount: CGFloat) -> CGColor {
        scaled(colour, 1 + noise.between(-amount, amount))
    }

    // MARK: Shapes

    private func polygon(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    private func smooth(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 1 {
            path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y))
            return path
        }
        for index in 1..<points.count {
            let previous = points[index - 1], point = points[index]
            let middle = CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2)
            if index == 1 {
                path.addLine(to: middle)
            } else {
                path.addQuadCurve(to: middle, control: previous)
            }
            if index == points.count - 1 { path.addLine(to: point) }
        }
        return path
    }

    /// Points filling a box in staggered rows.
    private func grid(_ box: CGRect, spacing: CGFloat, noise: BuddySeededNoise) -> [CGPoint] {
        var spots: [CGPoint] = []
        var row = 0
        var y = box.minY
        while y <= box.maxY + spacing {
            var x = box.minX + (row % 2 == 0 ? 0 : spacing / 2)
            while x <= box.maxX + spacing {
                spots.append(CGPoint(x: x + noise.between(-0.25, 0.25) * spacing, y: y + noise.between(-0.25, 0.25) * spacing))
                x += spacing
            }
            y += spacing * 0.87
            row += 1
        }
        return spots
    }

    /// Points along a path (its corners, and evenly between them), in rows across its width.
    private func along(_ path: CGPath, width: CGFloat, spacing: CGFloat, noise: BuddySeededNoise?) -> [CGPoint] {
        var corners: [CGPoint] = []
        path.applyWithBlock { element in
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: corners.append(points[0])
            case .addQuadCurveToPoint: corners.append(points[1])
            case .addCurveToPoint: corners.append(points[2])
            default: break
            }
        }
        var samples: [CGPoint] = corners.isEmpty ? [] : [corners[0]]
        for (start, end) in zip(corners, corners.dropFirst()) {
            let length = hypot(end.x - start.x, end.y - start.y)
            let steps = max(1, Int(length / spacing))
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                samples.append(CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
            }
        }
        let rows = max(1, Int(width / spacing))
        var spots: [CGPoint] = []
        for sample in samples {
            for row in 0..<rows {
                let offset = (CGFloat(row) - CGFloat(rows - 1) / 2) * spacing
                let wobble = noise.map { $0.between(-0.3, 0.3) * spacing } ?? 0
                spots.append(CGPoint(x: sample.x + wobble, y: sample.y + offset + wobble))
            }
        }
        return spots
    }
}

// MARK: - Subjects

/// Composes one painting as strokes in painting order: the background (sky, wall, sea or space), the subject, the
/// weather, and its little mark in the corner. Twenty subjects, built from a handful of shapes (hills, trees, houses,
/// water, the buddy itself...) placed differently every time.
final class BuddyCanvasScene {
    private struct Palette {
        let skyTop: CGColor
        let skyBottom: CGColor
        let sun: CGColor
        let far: CGColor
        let near: CGColor
        let grass: CGColor
        let water: CGColor
    }

    private let _plan: BuddyPaintingPlan
    private let _aspect: CGFloat
    private let _noise: BuddySeededNoise
    private lazy var _palette: Palette = makePalette()
    private var _strokes: [BuddyBrushStroke] = []

    init(plan: BuddyPaintingPlan, aspect: CGFloat) {
        _plan = plan
        _aspect = aspect
        _noise = BuddySeededNoise(seed: plan.seed)
    }

    func compose() -> [BuddyBrushStroke] {
        switch _plan.subject {
        case BuddySubject.meadow: meadow()
        case BuddySubject.stage: stage()
        case BuddySubject.castle: castle()
        case BuddySubject.seaside: seaside()
        case BuddySubject.lake: lake()
        case BuddySubject.forest: forest()
        case BuddySubject.city: city()
        case BuddySubject.village: village()
        case BuddySubject.garden: garden()
        case BuddySubject.stillLife: stillLife()
        case BuddySubject.portrait: portrait()
        case BuddySubject.space: space()
        case BuddySubject.underwater: underwater()
        case BuddySubject.desert: desert()
        case BuddySubject.winter: winter()
        case BuddySubject.rainbow: rainbow()
        case BuddySubject.desk: desk()
        case BuddySubject.treasure: treasure()
        case BuddySubject.picnic: picnic()
        default: camp()
        }
        if !BuddySubject.indoors.contains(_plan.subject), _plan.subject != BuddySubject.space, _plan.subject != BuddySubject.underwater {
            weather()
        }
        heart(CGPoint(x: 0.93, y: 0.06), 0.022, hex("#ff6f9f"))
        return _strokes
    }

    // MARK: The twenty subjects

    private func camp() {
        sky()
        hills(0.42, 0.06, _palette.far)
        hills(0.27, 0.05, _palette.near)
        grass(26)
        tree(CGPoint(x: r(0.1, 0.26), y: 0.3), r(0.9, 1.2), kind: 0)
        let tent = CGPoint(x: r(0.55, 0.72), y: 0.24)
        wash([CGPoint(x: tent.x - 0.15, y: tent.y), CGPoint(x: tent.x, y: tent.y + 0.24), CGPoint(x: tent.x + 0.15, y: tent.y)], hex("#8f93f5"))
        for stripe in [-0.07, 0.0, 0.07] as [CGFloat] {
            line([CGPoint(x: tent.x + stripe * 1.9, y: tent.y + 0.01), CGPoint(x: tent.x + stripe * 0.4, y: tent.y + 0.2)], 0.012, hex("#c3c5ff"))
        }
        wash([CGPoint(x: tent.x - 0.05, y: tent.y), CGPoint(x: tent.x, y: tent.y + 0.12), CGPoint(x: tent.x + 0.05, y: tent.y)], hex("#2a2950"))
        line([CGPoint(x: tent.x, y: tent.y + 0.24), CGPoint(x: tent.x + 0.06, y: tent.y + 0.27)], 0.014, hex("#ff8fb8"))
        buddy(CGPoint(x: tent.x - 0.24, y: 0.15), 1)
        flowers(10)
    }

    private func meadow() {
        sky()
        hills(0.42, 0.06, _palette.far)
        hills(0.27, 0.05, _palette.near)
        grass(22)
        tree(CGPoint(x: r(0.08, 0.2), y: 0.26), r(1.4, 1.7), kind: 0)
        for index in 0..<3 {
            mushroom(CGPoint(x: 0.42 + CGFloat(index) * 0.18 + r(-0.03, 0.03), y: 0.14 + r(0, 0.06)), r(0.07, 0.11) * (index == 1 ? 1.3 : 1))
        }
        flowers(14)
        if _plan.light == BuddyLight.dusk || _plan.light == BuddyLight.night { sparks(9, hex("#fff27a")) }
    }

    private func stage() {
        sky()
        hills(0.3, 0.03, _palette.near)
        wash([CGPoint(x: 0.12, y: 0.14), CGPoint(x: 0.88, y: 0.14), CGPoint(x: 0.92, y: 0.22), CGPoint(x: 0.08, y: 0.22)], hex("#8e2c4e"))
        arc(CGPoint(x: 0.5, y: 0.22), 0.36, 0.5, 0, .pi, 0.025, hex("#e8b54e"))
        for side in [-1, 1] as [CGFloat] {
            wash([CGPoint(x: 0.5 + side * 0.35, y: 0.22), CGPoint(x: 0.5 + side * 0.34, y: 0.62), CGPoint(x: 0.5 + side * 0.2, y: 0.68),
                  CGPoint(x: 0.5 + side * 0.24, y: 0.45), CGPoint(x: 0.5 + side * 0.28, y: 0.22)], hex("#b8476f"))
            wash([CGPoint(x: 0.5 + side * 0.18, y: 0.95), CGPoint(x: 0.5 + side * 0.03, y: 0.22), CGPoint(x: 0.5 + side * 0.15, y: 0.22)],
                 CGColor(srgbRed: 1, green: 0.95, blue: 0.7, alpha: 0.35))
        }
        buddy(CGPoint(x: 0.5, y: 0.24), 1.1)
        for _ in 0..<5 { note(CGPoint(x: r(0.1, 0.9), y: r(0.55, 0.9)), pick(["#ffd45e", "#ff8fb8", "#8fd0ff"])) }
        sparks(6, hex("#fff4c8"), low: 0.7)
    }

    private func castle() {
        sky()
        mountains(0.3, 0.62)
        hills(0.42, 0.05, _palette.far)
        let x = r(0.55, 0.72)
        wash([CGPoint(x: x - 0.17, y: 0.3), CGPoint(x: x - 0.08, y: 0.42), CGPoint(x: x + 0.1, y: 0.44), CGPoint(x: x + 0.18, y: 0.3)], hex("#5e5470"))
        for (dx, width, height) in [(CGFloat(-0.08), CGFloat(0.05), CGFloat(0.2)), (0.0, 0.08, 0.14), (0.08, 0.05, 0.24)] {
            tower(CGPoint(x: x + dx, y: 0.42), width, height, wall: hex("#d8d2e8"), roof: hex("#9e1b2c"))
        }
        hills(0.27, 0.05, _palette.near)
        let dragon = CGPoint(x: r(0.15, 0.4), y: r(0.72, 0.85))
        line([CGPoint(x: dragon.x - 0.08, y: dragon.y - 0.02), CGPoint(x: dragon.x, y: dragon.y + 0.01),
              CGPoint(x: dragon.x + 0.07, y: dragon.y - 0.01), CGPoint(x: dragon.x + 0.1, y: dragon.y + 0.02)], 0.016, hex("#9e1b2c"))
        for side in [-1, 1] as [CGFloat] {
            wash([dragon, CGPoint(x: dragon.x + side * 0.05, y: dragon.y + 0.09), CGPoint(x: dragon.x + side * 0.02, y: dragon.y + 0.03)], hex("#c42c3f"))
        }
        mound(CGPoint(x: 0.25, y: 0.06), 0.17, 0.1, hex("#e8b54e"))
        for _ in 0..<10 { dot(CGPoint(x: r(0.1, 0.4), y: r(0.07, 0.14)), 0.018, pick(["#ffe08a", "#ffe08a", "#d0102e"])) }
        twinkle(CGPoint(x: 0.22, y: 0.2), 0.03, hex("#fffbe0"))
    }

    private func seaside() {
        sky()
        let horizon = r(0.34, 0.44)
        rect(0, 0.1, 1, horizon, _palette.water)
        for _ in 0..<12 {
            let y = r(0.14, horizon - 0.02), x = r(0, 0.9)
            line([CGPoint(x: x, y: y), CGPoint(x: x + r(0.05, 0.12), y: y + 0.004)], 0.006, scaled(_palette.water, 1.3))
        }
        if _plan.light != BuddyLight.night { line([CGPoint(x: 0.5, y: horizon - 0.02), CGPoint(x: 0.5, y: 0.16)], 0.03, scaled(_palette.sun, 0.95)) }
        wash([CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 0.12), CGPoint(x: 0.5, y: 0.1), CGPoint(x: 1, y: 0.14), CGPoint(x: 1, y: 0)], hex("#ecd59a"))
        boat(CGPoint(x: r(0.25, 0.55), y: horizon - r(0.06, 0.12)), r(0.8, 1.2))
        let tower = CGPoint(x: r(0.78, 0.88), y: 0.1)
        wash([CGPoint(x: tower.x - 0.035, y: tower.y), CGPoint(x: tower.x - 0.022, y: tower.y + 0.36),
              CGPoint(x: tower.x + 0.022, y: tower.y + 0.36), CGPoint(x: tower.x + 0.035, y: tower.y)], hex("#f4f0ea"))
        for band in [0.08, 0.2] as [CGFloat] {
            line([CGPoint(x: tower.x - 0.03, y: tower.y + band), CGPoint(x: tower.x + 0.03, y: tower.y + band)], 0.03, hex("#e04848"))
        }
        dot(CGPoint(x: tower.x, y: tower.y + 0.39), 0.04, _plan.light == BuddyLight.night ? hex("#fff27a") : hex("#e04848"))
        for _ in 0..<3 { gull(CGPoint(x: r(0.1, 0.7), y: r(0.62, 0.85))) }
    }

    private func lake() {
        sky()
        mountains(0.42, 0.72)
        let shore = r(0.34, 0.4)
        rect(0, 0.06, 1, shore, _palette.water)
        // The mountains again, upside down in the water.
        for _ in 0..<3 {
            let x = r(0.1, 0.9), width = r(0.2, 0.3)
            wash([CGPoint(x: x - width / 2, y: shore), CGPoint(x: x, y: shore - r(0.12, 0.2)), CGPoint(x: x + width / 2, y: shore)],
                 scaled(_palette.far, 0.85).copy(alpha: 0.5) ?? _palette.far)
        }
        for _ in 0..<10 {
            let y = r(0.08, shore - 0.02), x = r(0, 0.9)
            line([CGPoint(x: x, y: y), CGPoint(x: x + r(0.06, 0.14), y: y)], 0.005, scaled(_palette.water, 1.35))
        }
        hills(0.09, 0.02, _palette.near)
        for x in [r(0.02, 0.12), r(0.14, 0.24), r(0.78, 0.86), r(0.88, 0.97)] { tree(CGPoint(x: x, y: 0.08), r(0.8, 1.2), kind: 1) }
    }

    private func forest() {
        sky()
        hills(0.4, 0.04, _palette.far)
        for _ in 0..<14 { tree(CGPoint(x: r(0, 1), y: r(0.33, 0.4)), r(0.4, 0.6), kind: 1, tint: 0.8) }
        hills(0.25, 0.03, _palette.near)
        wash([CGPoint(x: 0.42, y: 0), CGPoint(x: 0.48, y: 0.28), CGPoint(x: 0.52, y: 0.28), CGPoint(x: 0.66, y: 0)], hex("#c9a46a"))
        for x in [r(0.02, 0.14), r(0.16, 0.3), r(0.7, 0.82), r(0.84, 0.98)] {
            tree(CGPoint(x: x, y: r(0.06, 0.16)), r(1.1, 1.6), kind: _noise.chance(0.6) ? 1 : 0)
        }
        mushroom(CGPoint(x: r(0.3, 0.38), y: 0.08), 0.05)
        if _plan.light == BuddyLight.day, _plan.sky == BuddySky.clear {
            for x in [0.3, 0.55, 0.75] as [CGFloat] {
                wash([CGPoint(x: x, y: 1), CGPoint(x: x + 0.05, y: 1), CGPoint(x: x - 0.1, y: 0.2), CGPoint(x: x - 0.16, y: 0.2)],
                     CGColor(srgbRed: 1, green: 0.97, blue: 0.8, alpha: 0.18))
            }
        }
    }

    private func city() {
        sky()
        let lit = _plan.light == BuddyLight.night || _plan.light == BuddyLight.dusk
        var x: CGFloat = -0.02
        while x < 1 {
            let width = r(0.06, 0.1)
            building(x, 0.28, width, r(0.14, 0.3), scaled(_palette.far, 0.9), lit: lit, windows: false)
            x += width * 0.9
        }
        x = -0.02
        while x < 1 {
            let width = r(0.08, 0.14)
            building(x, 0.12, width, r(0.2, 0.5), pick(["#6b6f9a", "#8a7aa8", "#5f7f9a", "#9a8070"]), lit: lit, windows: true)
            x += width + r(0, 0.02)
        }
        rect(0, 0, 1, 0.12, hex("#4a4a5a"))
        for x in stride(from: CGFloat(0.05), to: 1, by: 0.18) { line([CGPoint(x: x, y: 0.06), CGPoint(x: x + 0.08, y: 0.06)], 0.008, hex("#f2e9a0")) }
    }

    private func village() {
        sky()
        hills(0.44, 0.05, _palette.far)
        hills(0.3, 0.05, _palette.near)
        grass(18)
        let count = 3 + Int(r(0, 1.99))
        for index in 0..<count {
            let x = 0.15 + CGFloat(index) * (0.7 / CGFloat(count)) + r(-0.03, 0.03)
            house(CGPoint(x: x, y: r(0.2, 0.3)), r(0.09, 0.13), wall: pick(["#f4e4c8", "#f8d0c0", "#e8f0d8", "#dfe6f6"]),
                  roof: pick(["#c0503a", "#8a4a7a", "#4a6a9a", "#a0603a"]))
        }
        tree(CGPoint(x: r(0.84, 0.95), y: 0.18), r(0.9, 1.2), kind: 0)
        for post in stride(from: CGFloat(0.02), to: 1, by: 0.06) { line([CGPoint(x: post, y: 0.04), CGPoint(x: post, y: 0.1)], 0.008, hex("#a07850")) }
        line([CGPoint(x: 0, y: 0.08), CGPoint(x: 1, y: 0.08)], 0.006, hex("#a07850"))
    }

    private func garden() {
        sky()
        hills(0.4, 0.04, _palette.near)
        rect(0, 0, 1, 0.3, scaled(_palette.grass, 1.1))
        for post in stride(from: CGFloat(0.03), to: 1, by: 0.07) {
            wash([CGPoint(x: post - 0.012, y: 0.28), CGPoint(x: post - 0.012, y: 0.44), CGPoint(x: post, y: 0.47),
                  CGPoint(x: post + 0.012, y: 0.44), CGPoint(x: post + 0.012, y: 0.28)], hex("#f6f0e6"))
        }
        line([CGPoint(x: 0, y: 0.38), CGPoint(x: 1, y: 0.38)], 0.012, hex("#f6f0e6"))
        for row in 0..<3 {
            let y = 0.24 - CGFloat(row) * 0.08
            for index in 0..<9 {
                let x = 0.06 + CGFloat(index) * 0.11 + r(-0.02, 0.02)
                line([CGPoint(x: x, y: y - 0.05), CGPoint(x: x, y: y)], 0.006, hex("#4f8a36"))
                flower(CGPoint(x: x, y: y), 0.026 + CGFloat(row) * 0.006, pick(["#ff7fb0", "#ffd45e", "#b8a8ff", "#ff9a6a", "#ffffff"]))
            }
        }
        for _ in 0..<2 { butterfly(CGPoint(x: r(0.15, 0.85), y: r(0.5, 0.8))) }
    }

    private func stillLife() {
        wall()
        rect(0, 0, 1, 0.32, hex("#a87850"))
        line([CGPoint(x: 0, y: 0.32), CGPoint(x: 1, y: 0.32)], 0.012, hex("#c89870"))
        wash([CGPoint(x: 0.08, y: 0.32), CGPoint(x: 0.62, y: 0.32), CGPoint(x: 0.7, y: 0.12), CGPoint(x: 0.0, y: 0.1)], hex("#f4f0ff"))
        let vase = CGPoint(x: r(0.25, 0.35), y: 0.3)
        wash([CGPoint(x: vase.x - 0.05, y: vase.y), CGPoint(x: vase.x - 0.07, y: vase.y + 0.12), CGPoint(x: vase.x - 0.03, y: vase.y + 0.24),
              CGPoint(x: vase.x + 0.03, y: vase.y + 0.24), CGPoint(x: vase.x + 0.07, y: vase.y + 0.12), CGPoint(x: vase.x + 0.05, y: vase.y)],
             pick(["#5f8fd0", "#d06f7f", "#e8b54e", "#6fb08a"]))
        for _ in 0..<6 {
            let top = CGPoint(x: vase.x + r(-0.12, 0.12), y: vase.y + r(0.36, 0.52))
            line([CGPoint(x: vase.x, y: vase.y + 0.22), top], 0.006, hex("#4f8a36"))
            flower(top, r(0.03, 0.045), pick(["#ff7fb0", "#ffd45e", "#ffffff", "#ff9a6a"]))
        }
        let bowl = CGPoint(x: r(0.62, 0.72), y: 0.26)
        for _ in 0..<5 {
            dot(CGPoint(x: bowl.x + r(-0.07, 0.07), y: bowl.y + r(0.03, 0.08)), r(0.045, 0.06), pick(["#e04848", "#ffb43b", "#8fd04f", "#a050c0"]))
        }
        wash(ellipse(CGPoint(x: bowl.x, y: bowl.y), 0.11, 0.05, .pi, 2 * .pi), hex("#f0e8dc"))
    }

    private func portrait() {
        // A deeper backdrop than other walls: the buddy is white, and has to stand out in every style.
        let backdrop = scaled(wallColour(), 0.66)
        bands(scaled(backdrop, 0.9), backdrop)
        rect(0, 0, 1, 0.14, scaled(backdrop, 0.8))
        buddy(CGPoint(x: 0.5, y: -0.06), 4.6)
    }

    private func space() {
        bands(hex("#0b0f2e"), hex("#2a1f5e"))
        sparks(26, hex("#fff8d8"), low: 0.05)
        let planets = Int(r(2, 3.99))
        for index in 0..<planets {
            let centre = CGPoint(x: r(0.1, 0.9), y: r(0.25, 0.85)), radius = r(0.05, 0.12)
            disc(centre, radius, pick(["#e8925a", "#6fa0e8", "#c07ad0", "#e8c86a", "#6fd0b0"]))
            dot(CGPoint(x: centre.x - radius * 0.3, y: centre.y + radius * 0.35 * _aspect), radius * 0.6, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.25))
            if index == 0 { arc(centre, radius * 1.7, radius * 0.4, 0.15, .pi - 0.15, 0.01, hex("#f4e4b8")) }
        }
        rocket(CGPoint(x: r(0.2, 0.8), y: r(0.15, 0.4)))
    }

    private func underwater() {
        bands(hex("#3fa0d8"), hex("#0d3a6a"))
        for x in [0.2, 0.45, 0.7] as [CGFloat] {
            wash([CGPoint(x: x, y: 1), CGPoint(x: x + 0.06, y: 1), CGPoint(x: x - 0.04, y: 0.25), CGPoint(x: x - 0.1, y: 0.25)],
                 CGColor(srgbRed: 0.85, green: 0.95, blue: 1, alpha: 0.14))
        }
        wash([CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 0.12), CGPoint(x: 0.4, y: 0.15), CGPoint(x: 1, y: 0.1), CGPoint(x: 1, y: 0)], hex("#e8d090"))
        for _ in 0..<6 {
            let x = r(0.03, 0.97)
            line([CGPoint(x: x, y: 0.08), CGPoint(x: x + 0.03, y: 0.2), CGPoint(x: x - 0.02, y: 0.32), CGPoint(x: x + 0.02, y: r(0.4, 0.5))], 0.014,
                 pick(["#3f9a5a", "#5fb06a", "#2f7a6a"]))
        }
        let shoal = Int(r(3, 5.99))
        for _ in 0..<shoal { fish(CGPoint(x: r(0.1, 0.9), y: r(0.25, 0.85)), r(0.04, 0.07), pick(["#ffb43b", "#ff6f6f", "#ffe05e", "#8fd0ff"])) }
        for _ in 0..<10 {
            let centre = CGPoint(x: r(0.05, 0.95), y: r(0.2, 0.95)), radius = r(0.008, 0.02)
            line(ellipse(centre, radius, radius * _aspect, 0, 2 * .pi), 0.003, CGColor(srgbRed: 0.9, green: 0.97, blue: 1, alpha: 0.8))
        }
    }

    private func desert() {
        sky()
        for (index, colour) in ["#e8b878", "#d89a58", "#f0c890"].enumerated() { hills(0.4 - CGFloat(index) * 0.12, 0.06, hex(colour)) }
        let pyramids = Int(r(1, 2.99))
        for _ in 0..<pyramids {
            let x = r(0.55, 0.92)
            wash([CGPoint(x: x - 0.1, y: 0.34), CGPoint(x: x, y: 0.5), CGPoint(x: x + 0.1, y: 0.34)], hex("#c89a60"))
        }
        cactus(CGPoint(x: r(0.12, 0.35), y: 0.1), r(0.18, 0.26))
        cactus(CGPoint(x: r(0.4, 0.5), y: 0.18), r(0.1, 0.14))
    }

    private func winter() {
        sky()
        hills(0.42, 0.05, hex("#e6ecfa"))
        hills(0.26, 0.05, hex("#f8faff"))
        for x in [r(0.02, 0.15), r(0.18, 0.3), r(0.75, 0.88), r(0.88, 0.98)] { tree(CGPoint(x: x, y: r(0.2, 0.3)), r(0.8, 1.2), kind: 2) }
        let man = CGPoint(x: r(0.42, 0.62), y: 0.12)
        disc(CGPoint(x: man.x, y: man.y + 0.06), 0.07, hex("#ffffff"))
        disc(CGPoint(x: man.x, y: man.y + 0.17), 0.05, hex("#ffffff"))
        disc(CGPoint(x: man.x, y: man.y + 0.26), 0.036, hex("#ffffff"))
        line([CGPoint(x: man.x, y: man.y + 0.26), CGPoint(x: man.x + 0.05, y: man.y + 0.255)], 0.01, hex("#ff8a3a"))
        line([CGPoint(x: man.x - 0.045, y: man.y + 0.215), CGPoint(x: man.x + 0.045, y: man.y + 0.215)], 0.014, hex("#e04848"))
        for _ in 0..<40 { dot(CGPoint(x: r(0, 1), y: r(0.05, 0.98)), r(0.008, 0.014), hex("#ffffff")) }
    }

    private func rainbow() {
        sky()
        hills(0.36, 0.06, _palette.far)
        let centre = CGPoint(x: r(0.4, 0.6), y: 0.3)
        for (index, colour) in ["#ff5f5f", "#ffa04a", "#ffe05e", "#6fd06f", "#5f9fff", "#9a6fe8"].enumerated() {
            let radius = 0.42 - CGFloat(index) * 0.03
            arc(centre, radius, radius, 0.05, .pi - 0.05, 0.032, hex(colour))
        }
        cloud(CGPoint(x: centre.x - 0.4, y: 0.34), 0.07, hex("#ffffff"))
        cloud(CGPoint(x: centre.x + 0.4, y: 0.34), 0.07, hex("#ffffff"))
        hills(0.22, 0.05, _palette.near)
        flowers(14)
    }

    private func desk() {
        wall()
        let left = r(0.08, 0.18)
        let window = CGRect(x: left, y: 0.48, width: 0.34, height: 0.4)
        rect(window.minX, window.minY, window.maxX, window.maxY, _palette.skyBottom)
        rect(window.minX, window.midY, window.maxX, window.maxY, _palette.skyTop)
        if _plan.light == BuddyLight.night { dot(CGPoint(x: window.midX + 0.06, y: window.maxY - 0.08), 0.05, hex("#fff1c8")) }
        line([CGPoint(x: window.minX, y: window.minY), CGPoint(x: window.maxX, y: window.minY), CGPoint(x: window.maxX, y: window.maxY),
              CGPoint(x: window.minX, y: window.maxY), CGPoint(x: window.minX, y: window.minY)], 0.014, hex("#f6f0e6"))
        line([CGPoint(x: window.midX, y: window.minY), CGPoint(x: window.midX, y: window.maxY)], 0.01, hex("#f6f0e6"))
        rect(0, 0, 1, 0.3, hex("#b0845a"))
        line([CGPoint(x: 0, y: 0.3), CGPoint(x: 1, y: 0.3)], 0.014, hex("#d0a070"))
        let laptop = CGPoint(x: r(0.5, 0.62), y: 0.3)
        wash([CGPoint(x: laptop.x - 0.15, y: laptop.y), CGPoint(x: laptop.x - 0.13, y: laptop.y + 0.22), CGPoint(x: laptop.x + 0.13, y: laptop.y + 0.22),
              CGPoint(x: laptop.x + 0.15, y: laptop.y)], hex("#c8cad8"))
        rect(laptop.x - 0.115, laptop.y + 0.03, laptop.x + 0.115, laptop.y + 0.19, hex("#9ec8ff"))
        for row in 0..<3 {
            let y = laptop.y + 0.15 - CGFloat(row) * 0.035
            line([CGPoint(x: laptop.x - 0.08, y: y), CGPoint(x: laptop.x + r(-0.02, 0.07), y: y)], 0.008, hex("#5f6fb0"))
        }
        let mug = CGPoint(x: r(0.8, 0.88), y: 0.3)
        rect(mug.x - 0.035, mug.y, mug.x + 0.035, mug.y + 0.1, pick(["#ff8fb8", "#8f93f5", "#ffd45e"]))
        line(ellipse(CGPoint(x: mug.x + 0.045, y: mug.y + 0.05), 0.02, 0.03, -.pi / 2, .pi / 2), 0.008, hex("#ffffff"))
        for index in 0..<2 {
            let x = mug.x - 0.012 + CGFloat(index) * 0.024
            line([CGPoint(x: x, y: mug.y + 0.12), CGPoint(x: x + 0.01, y: mug.y + 0.16), CGPoint(x: x - 0.005, y: mug.y + 0.2)], 0.006,
                 CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.7))
        }
        let pot = CGPoint(x: r(0.25, 0.32), y: 0.3)
        wash([CGPoint(x: pot.x - 0.04, y: pot.y), CGPoint(x: pot.x - 0.05, y: pot.y + 0.07), CGPoint(x: pot.x + 0.05, y: pot.y + 0.07),
              CGPoint(x: pot.x + 0.04, y: pot.y)], hex("#d0754a"))
        for angle in [-0.6, -0.2, 0.2, 0.6] as [CGFloat] {
            line([CGPoint(x: pot.x, y: pot.y + 0.07), CGPoint(x: pot.x + sin(angle) * 0.08, y: pot.y + 0.07 + cos(angle) * 0.1)], 0.018, hex("#5fa04a"))
        }
    }

    private func treasure() {
        wall()
        // Its finds laid out on a velvet cloth.
        rect(0, 0, 1, 0.46, hex("#7a2a3a"))
        for y in stride(from: CGFloat(0.08), to: 0.46, by: 0.09) { line([CGPoint(x: 0, y: y), CGPoint(x: 1, y: y)], 0.004, hex("#d4a24a")) }
        line([CGPoint(x: 0, y: 0.46), CGPoint(x: 1, y: 0.46)], 0.012, hex("#d4a24a"))
        let items = _plan.items.isEmpty ? ["coin", "ruby", "coin"] : _plan.items
        let spacing = min(0.24, 0.86 / CGFloat(max(1, items.count)))
        let size = min(0.11, spacing * 0.44)
        for (index, id) in items.enumerated() {
            let x = 0.5 + (CGFloat(index) - CGFloat(items.count - 1) / 2) * spacing
            item(id, CGPoint(x: x, y: 0.3 + CGFloat(index % 2) * 0.08 + r(-0.02, 0.02)), size)
        }
        sparks(8, hex("#fffbe0"), low: 0.3)
    }

    private func picnic() {
        sky()
        hills(0.42, 0.05, _palette.far)
        hills(0.3, 0.05, _palette.near)
        grass(20)
        tree(CGPoint(x: r(0.05, 0.18), y: 0.26), r(1.1, 1.4), kind: 0)
        let blanket = CGPoint(x: r(0.4, 0.6), y: 0.1)
        for row in 0..<3 {
            for column in 0..<6 {
                let x = blanket.x - 0.24 + CGFloat(column) * 0.08 + CGFloat(row) * 0.03
                let y = blanket.y + CGFloat(row) * 0.04
                wash([CGPoint(x: x, y: y), CGPoint(x: x + 0.08, y: y), CGPoint(x: x + 0.11, y: y + 0.04), CGPoint(x: x + 0.03, y: y + 0.04)],
                     (row + column) % 2 == 0 ? hex("#e04848") : hex("#ffffff"))
            }
        }
        let basket = CGPoint(x: blanket.x + 0.2, y: blanket.y + 0.08)
        wash([CGPoint(x: basket.x - 0.05, y: basket.y), CGPoint(x: basket.x - 0.06, y: basket.y + 0.07), CGPoint(x: basket.x + 0.06, y: basket.y + 0.07),
              CGPoint(x: basket.x + 0.05, y: basket.y)], hex("#c08a4a"))
        arc(CGPoint(x: basket.x, y: basket.y + 0.07), 0.045, 0.05, 0, .pi, 0.008, hex("#8a5a2a"))
        // Today's dish on a plate.
        let plate = CGPoint(x: blanket.x - 0.06, y: blanket.y + 0.07)
        wash(ellipse(plate, 0.06, 0.025, 0, 2 * .pi), hex("#ffffff"))
        let food = _plan.items.first.map { foodColour($0) } ?? hex("#e8a05a")
        wash(ellipse(CGPoint(x: plate.x, y: plate.y + 0.012), 0.04, 0.025, 0, .pi), food)
        let kite = CGPoint(x: r(0.6, 0.85), y: r(0.7, 0.85))
        wash([CGPoint(x: kite.x, y: kite.y + 0.07), CGPoint(x: kite.x + 0.04, y: kite.y), CGPoint(x: kite.x, y: kite.y - 0.07),
              CGPoint(x: kite.x - 0.04, y: kite.y)], pick(["#ff8fb8", "#ffd45e", "#8fd0ff"]))
        line([CGPoint(x: kite.x, y: kite.y - 0.07), CGPoint(x: kite.x - 0.05, y: kite.y - 0.2), CGPoint(x: blanket.x + 0.05, y: blanket.y + 0.12)],
             0.003, hex("#5a5a6a"))
    }

    // MARK: Backgrounds

    private func sky() {
        bands(_palette.skyTop, _palette.skyBottom)
        let overcast = [BuddySky.cloudy, BuddySky.fog, BuddySky.rain, BuddySky.storm, BuddySky.snow].contains(_plan.sky)
        if _plan.light == BuddyLight.night {
            let moon = CGPoint(x: r(0.62, 0.84), y: r(0.76, 0.86))
            disc(moon, 0.065, _palette.sun)
            disc(CGPoint(x: moon.x + 0.035, y: moon.y + 0.02), 0.056, mix(_palette.skyTop, _palette.skyBottom, 0.2))
            sparks(overcast ? 3 : 10, hex("#fff4c8"), low: 0.6)
        } else if !overcast || _noise.chance(0.4) {
            let sun = CGPoint(x: r(0.15, 0.85), y: _plan.light == BuddyLight.day ? r(0.78, 0.88) : r(0.6, 0.7))
            disc(sun, _plan.light == BuddyLight.dusk ? 0.09 : 0.07, _palette.sun)
            if _plan.light == BuddyLight.day {
                for ray in 0..<8 {
                    let a = CGFloat(ray) / 8 * 2 * .pi + r(0, 0.3)
                    line([CGPoint(x: sun.x + cos(a) * 0.1, y: sun.y + sin(a) * 0.1 * _aspect),
                          CGPoint(x: sun.x + cos(a) * 0.14, y: sun.y + sin(a) * 0.14 * _aspect)], 0.012, _palette.sun)
                }
            }
        }
        let clouds = overcast ? 4 : Int(r(0, 2.99))
        let colour = _plan.sky == BuddySky.storm ? hex("#7d7f95") : overcast ? hex("#e3e6f0") : hex("#ffffff")
        for _ in 0..<clouds { cloud(CGPoint(x: r(0.1, 0.9), y: r(0.72, 0.92)), r(0.05, 0.08), colour) }
    }

    /// The colour of the wall behind an indoor picture: soft by day, deeper by night.
    private func wallColour() -> CGColor {
        let base = [hex("#f3dcc6"), hex("#dfe3f6"), hex("#f3d6e2"), hex("#dcefe2")][Int(_plan.seed % 4)]
        return _plan.light == BuddyLight.night ? scaled(base, 0.7) : base
    }

    private func wall() {
        let colour = wallColour()
        bands(scaled(colour, 0.92), colour)
        if _plan.seed % 3 == 0 {
            for x in stride(from: CGFloat(0.04), to: 1, by: 0.08) { line([CGPoint(x: x, y: 0.3), CGPoint(x: x, y: 1.02)], 0.012, scaled(colour, 1.06)) }
        }
    }

    /// The background in broad horizontal strokes, top to bottom, all the way down (the ground goes over it).
    private func bands(_ top: CGColor, _ bottom: CGColor) {
        for band in 0..<15 {
            let y = 1.03 - CGFloat(band) * 0.072
            let points = stride(from: CGFloat(-0.05), through: 1.05, by: 0.22).map { CGPoint(x: $0, y: y + r(-0.012, 0.012)) }
            line(points, 0.11, mix(top, bottom, min(1, CGFloat(band) / 7)))
        }
    }

    private func weather() {
        if _plan.sky == BuddySky.rain || _plan.sky == BuddySky.storm {
            for _ in 0..<34 {
                let point = CGPoint(x: r(0, 1), y: r(0.05, 0.95))
                line([point, CGPoint(x: point.x - 0.015, y: point.y - 0.05)], 0.005, CGColor(srgbRed: 0.75, green: 0.85, blue: 1, alpha: 0.8))
            }
        }
        if _plan.sky == BuddySky.storm {
            let x = r(0.3, 0.7)
            line([CGPoint(x: x, y: 0.9), CGPoint(x: x - 0.04, y: 0.75), CGPoint(x: x + 0.02, y: 0.74), CGPoint(x: x - 0.03, y: 0.58)], 0.012, hex("#ffe45e"))
        }
        if _plan.sky == BuddySky.snow, _plan.subject != BuddySubject.winter {
            for _ in 0..<44 { dot(CGPoint(x: r(0, 1), y: r(0.05, 0.98)), r(0.008, 0.014), hex("#ffffff")) }
        }
    }

    // MARK: Shapes

    private func hills(_ height: CGFloat, _ swell: CGFloat, _ colour: CGColor) {
        var points: [CGPoint] = [CGPoint(x: -0.05, y: -0.02)]
        let phase = r(0, 6)
        for step in 0...12 {
            let x = -0.05 + CGFloat(step) / 12 * 1.1
            points.append(CGPoint(x: x, y: height + swell * sin(x * 5 + phase) + swell * 0.5 * sin(x * 13 + phase * 2)))
        }
        points.append(CGPoint(x: 1.05, y: -0.02))
        wash(points, colour)
    }

    private func grass(_ count: Int) {
        for _ in 0..<count {
            let x = r(0, 1), y = r(0.03, 0.24)
            line([CGPoint(x: x, y: y), CGPoint(x: x + r(-0.01, 0.01), y: y + 0.035)], 0.008, _palette.grass)
        }
    }

    private func mountains(_ base: CGFloat, _ top: CGFloat) {
        var x: CGFloat = -0.05
        while x < 1.05 {
            let width = r(0.22, 0.34), height = r(top - 0.12, top)
            let peak = CGPoint(x: x + width / 2, y: height)
            wash([CGPoint(x: x, y: base), peak, CGPoint(x: x + width, y: base)], _palette.far)
            wash([CGPoint(x: peak.x - width * 0.13, y: height - 0.07), peak, CGPoint(x: peak.x + width * 0.13, y: height - 0.07),
                  CGPoint(x: peak.x, y: height - 0.05)], _plan.light == BuddyLight.night ? hex("#c9d0ee") : hex("#ffffff"))
            x += width * 0.72
        }
    }

    /// 0 a round leafy tree, 1 a pine, 2 a pine under snow.
    private func tree(_ foot: CGPoint, _ size: CGFloat, kind: Int, tint: CGFloat = 1) {
        if kind == 0 {
            line([foot, CGPoint(x: foot.x + 0.005, y: foot.y + 0.2 * size)], 0.028 * size, hex("#7a4a2a"))
            for (dx, dy, radius) in [(CGFloat(0), CGFloat(0.27), CGFloat(0.08)), (-0.06, 0.22, 0.06), (0.06, 0.22, 0.065), (0, 0.34, 0.06)] {
                dot(CGPoint(x: foot.x + dx * size, y: foot.y + dy * size), radius * 1.6 * size, scaled(dy > 0.3 ? hex("#8ccf6a") : hex("#5aa04a"), tint))
            }
            return
        }
        line([foot, CGPoint(x: foot.x, y: foot.y + 0.05 * size)], 0.018 * size, hex("#6e4626"))
        for tier in 0..<3 {
            let y = foot.y + (0.04 + CGFloat(tier) * 0.07) * size, half = (0.08 - CGFloat(tier) * 0.018) * size
            wash([CGPoint(x: foot.x - half, y: y), CGPoint(x: foot.x, y: y + 0.12 * size), CGPoint(x: foot.x + half, y: y)],
                 scaled(hex("#2f6a42"), tint * (1 + CGFloat(tier) * 0.08)))
            if kind == 2 {
                wash([CGPoint(x: foot.x - half * 0.6, y: y + 0.05 * size), CGPoint(x: foot.x, y: y + 0.12 * size),
                      CGPoint(x: foot.x + half * 0.6, y: y + 0.05 * size)], hex("#ffffff"))
            }
        }
    }

    private func mushroom(_ base: CGPoint, _ size: CGFloat) {
        line([base, CGPoint(x: base.x, y: base.y + size * 1.1)], size * 0.45, hex("#fbf0dc"))
        wash(ellipse(CGPoint(x: base.x, y: base.y + size * 1.05), size, size * 0.8 * _aspect, 0, .pi), hex("#e0463a"))
        for _ in 0..<4 {
            dot(CGPoint(x: base.x + r(-0.6, 0.6) * size, y: base.y + size * 1.1 + r(0.15, 0.6) * size * _aspect), size * 0.22, hex("#fff6e8"))
        }
    }

    private func tower(_ foot: CGPoint, _ width: CGFloat, _ height: CGFloat, wall: CGColor, roof: CGColor) {
        let left = foot.x - width / 2
        rect(left, foot.y, left + width, foot.y + height, wall)
        wash([CGPoint(x: left - 0.01, y: foot.y + height), CGPoint(x: foot.x, y: foot.y + height + 0.08), CGPoint(x: left + width + 0.01, y: foot.y + height)], roof)
        dot(CGPoint(x: foot.x, y: foot.y + height * 0.55), 0.014, _plan.light == BuddyLight.night ? hex("#ffd45e") : hex("#3a3048"))
    }

    private func house(_ foot: CGPoint, _ size: CGFloat, wall: CGColor, roof: CGColor) {
        rect(foot.x - size / 2, foot.y, foot.x + size / 2, foot.y + size * 0.8, wall)
        wash([CGPoint(x: foot.x - size * 0.62, y: foot.y + size * 0.78), CGPoint(x: foot.x, y: foot.y + size * 1.35),
              CGPoint(x: foot.x + size * 0.62, y: foot.y + size * 0.78)], roof)
        rect(foot.x - size * 0.1, foot.y, foot.x + size * 0.1, foot.y + size * 0.36, hex("#7a4a3a"))
        let window = _plan.light == BuddyLight.night || _plan.light == BuddyLight.dusk ? hex("#ffd45e") : hex("#9ec8ff")
        dot(CGPoint(x: foot.x - size * 0.28, y: foot.y + size * 0.5), size * 0.2, window)
        dot(CGPoint(x: foot.x + size * 0.28, y: foot.y + size * 0.5), size * 0.2, window)
        guard _noise.chance(0.6) else { return }
        let chimney = CGPoint(x: foot.x + size * 0.3, y: foot.y + size * 1.05)
        rect(chimney.x - 0.012, chimney.y - 0.04, chimney.x + 0.012, chimney.y + 0.05, scaled(roof, 0.8))
        for puff in 0..<3 {
            dot(CGPoint(x: chimney.x + CGFloat(puff) * 0.02, y: chimney.y + 0.08 + CGFloat(puff) * 0.05), 0.025 + CGFloat(puff) * 0.01,
                CGColor(srgbRed: 0.95, green: 0.95, blue: 0.97, alpha: 0.7))
        }
    }

    private func building(_ x: CGFloat, _ base: CGFloat, _ width: CGFloat, _ height: CGFloat, _ colour: CGColor, lit: Bool, windows: Bool) {
        rect(x, base, x + width, base + height, colour)
        guard windows else { return }
        var y = base + 0.03
        while y < base + height - 0.03 {
            var wx = x + 0.018
            while wx < x + width - 0.015 {
                if !lit || _noise.chance(0.7) { dot(CGPoint(x: wx, y: y), 0.012, lit ? hex("#ffe08a") : scaled(colour, 1.35)) }
                wx += 0.025
            }
            y += 0.045
        }
    }

    private func boat(_ waterline: CGPoint, _ size: CGFloat) {
        let w = 0.09 * size
        wash([CGPoint(x: waterline.x - w, y: waterline.y + 0.025 * size), CGPoint(x: waterline.x + w, y: waterline.y + 0.025 * size),
              CGPoint(x: waterline.x + w * 0.7, y: waterline.y - 0.02 * size), CGPoint(x: waterline.x - w * 0.7, y: waterline.y - 0.02 * size)],
             pick(["#c0503a", "#4a6a9a", "#e8b54e"]))
        line([CGPoint(x: waterline.x, y: waterline.y + 0.025 * size), CGPoint(x: waterline.x, y: waterline.y + 0.2 * size)], 0.006, hex("#5a3a22"))
        wash([CGPoint(x: waterline.x + 0.005, y: waterline.y + 0.04 * size), CGPoint(x: waterline.x + 0.005, y: waterline.y + 0.19 * size),
              CGPoint(x: waterline.x + 0.08 * size, y: waterline.y + 0.05 * size)], hex("#ffffff"))
    }

    private func fish(_ centre: CGPoint, _ size: CGFloat, _ colour: CGColor) {
        let facing: CGFloat = _noise.chance(0.5) ? 1 : -1
        wash(ellipse(centre, size, size * 0.55 * _aspect, 0, 2 * .pi), colour)
        wash([CGPoint(x: centre.x - facing * size * 0.9, y: centre.y), CGPoint(x: centre.x - facing * size * 1.5, y: centre.y + size * 0.5 * _aspect),
              CGPoint(x: centre.x - facing * size * 1.5, y: centre.y - size * 0.5 * _aspect)], colour)
        dot(CGPoint(x: centre.x + facing * size * 0.5, y: centre.y + size * 0.1), size * 0.22, hex("#1a1a2a"))
    }

    private func cactus(_ foot: CGPoint, _ height: CGFloat) {
        let green = hex("#4f9a5a")
        line([foot, CGPoint(x: foot.x, y: foot.y + height)], height * 0.22, green)
        line([CGPoint(x: foot.x, y: foot.y + height * 0.45), CGPoint(x: foot.x - height * 0.25, y: foot.y + height * 0.5),
              CGPoint(x: foot.x - height * 0.25, y: foot.y + height * 0.72)], height * 0.14, green)
        line([CGPoint(x: foot.x, y: foot.y + height * 0.6), CGPoint(x: foot.x + height * 0.22, y: foot.y + height * 0.62),
              CGPoint(x: foot.x + height * 0.22, y: foot.y + height * 0.82)], height * 0.12, green)
        dot(CGPoint(x: foot.x, y: foot.y + height + 0.01), 0.02, hex("#ff7fb0"))
    }

    private func rocket(_ base: CGPoint) {
        wash([CGPoint(x: base.x - 0.03, y: base.y), CGPoint(x: base.x - 0.03, y: base.y + 0.16), CGPoint(x: base.x, y: base.y + 0.24),
              CGPoint(x: base.x + 0.03, y: base.y + 0.16), CGPoint(x: base.x + 0.03, y: base.y)], hex("#f4f0ea"))
        dot(CGPoint(x: base.x, y: base.y + 0.13), 0.03, hex("#6fa0e8"))
        for side in [-1, 1] as [CGFloat] {
            wash([CGPoint(x: base.x + side * 0.03, y: base.y + 0.06), CGPoint(x: base.x + side * 0.06, y: base.y - 0.02),
                  CGPoint(x: base.x + side * 0.03, y: base.y)], hex("#e04848"))
        }
        wash([CGPoint(x: base.x - 0.02, y: base.y), CGPoint(x: base.x, y: base.y - 0.1), CGPoint(x: base.x + 0.02, y: base.y)], hex("#ffb43b"))
    }

    private func gull(_ centre: CGPoint) {
        line([CGPoint(x: centre.x - 0.03, y: centre.y + 0.01), centre, CGPoint(x: centre.x + 0.03, y: centre.y + 0.01)], 0.005, hex("#3a3a4a"))
    }

    private func butterfly(_ centre: CGPoint) {
        let colour = pick(["#ff8fb8", "#ffd45e", "#b8a8ff"])
        for side in [-1, 1] as [CGFloat] { dot(CGPoint(x: centre.x + side * 0.018, y: centre.y + 0.01), 0.03, colour) }
        line([CGPoint(x: centre.x, y: centre.y - 0.02), CGPoint(x: centre.x, y: centre.y + 0.03)], 0.006, hex("#3a3a4a"))
    }

    private func flower(_ centre: CGPoint, _ size: CGFloat, _ colour: CGColor) {
        for petal in 0..<5 {
            let a = CGFloat(petal) / 5 * 2 * .pi
            dot(CGPoint(x: centre.x + cos(a) * size * 0.5, y: centre.y + sin(a) * size * 0.5 * _aspect), size * 0.6, colour)
        }
        dot(centre, size * 0.45, hex("#ffc531"))
    }

    private func flowers(_ count: Int) {
        for _ in 0..<count { dot(CGPoint(x: r(0.03, 0.97), y: r(0.04, 0.2)), r(0.014, 0.022), pick(["#ff8fb8", "#ffd45e", "#ffffff", "#b8a8ff"])) }
    }

    private func sparks(_ count: Int, _ colour: CGColor, low: CGFloat = 0.2) {
        for _ in 0..<count { twinkle(CGPoint(x: r(0.04, 0.96), y: r(low, 0.97)), r(0.01, 0.02), colour) }
    }

    private func twinkle(_ point: CGPoint, _ size: CGFloat, _ colour: CGColor) {
        line([CGPoint(x: point.x - size, y: point.y), CGPoint(x: point.x + size, y: point.y)], size * 0.35, colour)
        line([CGPoint(x: point.x, y: point.y - size * _aspect), CGPoint(x: point.x, y: point.y + size * _aspect)], size * 0.35, colour)
    }

    private func note(_ point: CGPoint, _ colour: CGColor) {
        dot(point, 0.03, colour)
        line([CGPoint(x: point.x + 0.012, y: point.y), CGPoint(x: point.x + 0.012, y: point.y + 0.08), CGPoint(x: point.x + 0.04, y: point.y + 0.06)],
             0.008, colour)
    }

    private func heart(_ point: CGPoint, _ size: CGFloat, _ colour: CGColor) {
        dot(CGPoint(x: point.x - size * 0.5, y: point.y + size * 0.4), size, colour)
        dot(CGPoint(x: point.x + size * 0.5, y: point.y + size * 0.4), size, colour)
        wash([CGPoint(x: point.x - size, y: point.y + size * 0.4), CGPoint(x: point.x, y: point.y - size * 0.8),
              CGPoint(x: point.x + size, y: point.y + size * 0.4)], colour)
    }

    private func cloud(_ centre: CGPoint, _ size: CGFloat, _ colour: CGColor) {
        for index in 0..<5 {
            let dx = (CGFloat(index) - 2) * size * 0.55
            let dy = (index == 1 || index == 3 ? 0.35 : index == 2 ? 0.55 : 0) * size
            dot(CGPoint(x: centre.x + dx, y: centre.y + dy), size * r(0.9, 1.3), colour)
        }
    }

    private func mound(_ centre: CGPoint, _ width: CGFloat, _ height: CGFloat, _ colour: CGColor) {
        wash(ellipse(centre, width, height, 0, .pi), colour)
    }

    /// The painter itself, in its outfit: `scale` 1 is a little figure in a landscape, bigger for a portrait.
    private func buddy(_ feet: CGPoint, _ scale: CGFloat) {
        let skin = _plan.skin
        let body = skin == BuddySkin.bellplume ? hex("#fff0f4") : hex("#eef0ff")
        let s = 0.06 * scale
        dot(CGPoint(x: feet.x, y: feet.y + s * 0.7), s, body)
        dot(CGPoint(x: feet.x, y: feet.y + s * 1.9), s * 1.3, body)
        switch skin {
        case BuddySkin.forestFairy:
            line([CGPoint(x: feet.x, y: feet.y + s * 2.5), CGPoint(x: feet.x + s * 0.2, y: feet.y + s * 3.0)], s * 0.12, hex("#5fa04a"))
            dot(CGPoint(x: feet.x + s * 0.25, y: feet.y + s * 3.05), s * 0.25, hex("#8fd06f"))
            line([CGPoint(x: feet.x - s * 0.55, y: feet.y + s * 1.2), CGPoint(x: feet.x + s * 0.55, y: feet.y + s * 1.2)], s * 0.3, hex("#7fb35a"))
        case BuddySkin.bellplume:
            for side in [-1, 1] as [CGFloat] {
                line([CGPoint(x: feet.x + side * s * 0.6, y: feet.y + s * 2.4), CGPoint(x: feet.x + side * s * 1.1, y: feet.y + s * 1.6),
                      CGPoint(x: feet.x + side * s * 1.0, y: feet.y + s * 0.6)], s * 0.45, hex("#ff8fa8"))
            }
            line([CGPoint(x: feet.x - s * 0.6, y: feet.y + s * 2.5), CGPoint(x: feet.x + s * 0.6, y: feet.y + s * 2.5)], s * 0.4, hex("#ff8fa8"))
        case BuddySkin.dragonPrince:
            for side in [-1, 1] as [CGFloat] {
                line([CGPoint(x: feet.x + side * s * 0.6, y: feet.y + s * 2.6), CGPoint(x: feet.x + side * s * 1.0, y: feet.y + s * 3.2),
                      CGPoint(x: feet.x + side * s * 0.8, y: feet.y + s * 3.5)], s * 0.18, hex("#2a2228"))
            }
            line([CGPoint(x: feet.x - s * 0.45, y: feet.y + s * 2.95), CGPoint(x: feet.x + s * 0.45, y: feet.y + s * 2.95)], s * 0.22, hex("#e8b54e"))
            line([CGPoint(x: feet.x - s * 0.55, y: feet.y + s * 1.2), CGPoint(x: feet.x + s * 0.55, y: feet.y + s * 1.2)], s * 0.3, hex("#9e1b2c"))
        default:
            for side in [-1, 1] as [CGFloat] {
                line([CGPoint(x: feet.x + side * s * 0.9, y: feet.y + s * 2.2), CGPoint(x: feet.x + side * s * 1.5, y: feet.y + s * 2.6)], s * 0.28, body)
            }
            line([CGPoint(x: feet.x, y: feet.y + s * 3.0), CGPoint(x: feet.x + s * 0.25, y: feet.y + s * 3.5)], s * 0.28, body)
            line([CGPoint(x: feet.x - s * 0.55, y: feet.y + s * 1.2), CGPoint(x: feet.x + s * 0.55, y: feet.y + s * 1.2)], s * 0.3, hex("#6f8cff"))
        }
        let eyes = skin == BuddySkin.dragonPrince ? hex("#c0102e") : hex("#2a2950")
        for side in [-1, 1] as [CGFloat] {
            dot(CGPoint(x: feet.x + side * s * 0.4, y: feet.y + s * 1.95), s * 0.22, eyes)
            dot(CGPoint(x: feet.x + side * s * 0.75, y: feet.y + s * 1.6), s * 0.3, CGColor(srgbRed: 1, green: 0.6, blue: 0.7, alpha: 0.6))
        }
    }

    /// One of its finds, drawn simply.
    private func item(_ id: String, _ centre: CGPoint, _ size: CGFloat) {
        switch id {
        case "coin":
            disc(centre, size, hex("#f2c14e"))
            line(ellipse(centre, size * 0.75, size * 0.75 * _aspect, 0, 2 * .pi), size * 0.12, hex("#c98a2c"))
        case "ruby":
            wash([CGPoint(x: centre.x, y: centre.y + size * _aspect), CGPoint(x: centre.x + size * 0.8, y: centre.y),
                  CGPoint(x: centre.x, y: centre.y - size * _aspect), CGPoint(x: centre.x - size * 0.8, y: centre.y)], hex("#d0102e"))
            dot(CGPoint(x: centre.x - size * 0.2, y: centre.y + size * 0.3), size * 0.3, hex("#ff8a9a"))
        case "ring":
            line(ellipse(centre, size, size * _aspect, 0, 2 * .pi), size * 0.25, hex("#e8b54e"))
            dot(CGPoint(x: centre.x, y: centre.y + size * _aspect), size * 0.4, hex("#d0102e"))
        case "keycapBlue", "keycapPink", "keycapGold":
            let colour = id == "keycapBlue" ? hex("#4f7fff") : id == "keycapPink" ? hex("#ff6fa6") : hex("#e8b54e")
            rect(centre.x - size, centre.y - size * _aspect, centre.x + size, centre.y + size * _aspect, colour)
            rect(centre.x - size * 0.65, centre.y - size * 0.4 * _aspect, centre.x + size * 0.65, centre.y + size * 0.75 * _aspect, scaled(colour, 1.25))
        case "marble":
            disc(centre, size * 0.8, hex("#6fb6ff"))
            line([CGPoint(x: centre.x - size * 0.5, y: centre.y), CGPoint(x: centre.x, y: centre.y + size * 0.4), CGPoint(x: centre.x + size * 0.5, y: centre.y)],
                 size * 0.2, hex("#ffd45e"))
        case "acorn":
            wash(ellipse(CGPoint(x: centre.x, y: centre.y - size * 0.2), size * 0.6, size * 0.9 * _aspect, .pi, 2 * .pi), hex("#b8783e"))
            wash(ellipse(CGPoint(x: centre.x, y: centre.y - size * 0.2), size * 0.72, size * 0.5 * _aspect, 0, .pi), hex("#6b4a2c"))
        case "daisy":
            flower(centre, size * 1.2, hex("#ffffff"))
        case "mushroom":
            mushroom(CGPoint(x: centre.x, y: centre.y - size), size * 0.8)
        case "goldLeaf":
            wash([CGPoint(x: centre.x - size, y: centre.y - size * 0.6), CGPoint(x: centre.x - size * 0.2, y: centre.y + size * 0.6),
                  CGPoint(x: centre.x + size, y: centre.y + size * 0.7), CGPoint(x: centre.x + size * 0.3, y: centre.y - size * 0.5)], hex("#f2c14e"))
        case "bell":
            wash([CGPoint(x: centre.x - size * 0.8, y: centre.y - size * 0.6), CGPoint(x: centre.x - size * 0.45, y: centre.y + size * 0.6),
                  CGPoint(x: centre.x + size * 0.45, y: centre.y + size * 0.6), CGPoint(x: centre.x + size * 0.8, y: centre.y - size * 0.6)], hex("#e8b54e"))
            dot(CGPoint(x: centre.x, y: centre.y - size * 0.75), size * 0.3, hex("#c98a2c"))
        case "bow":
            for side in [-1, 1] as [CGFloat] {
                wash([centre, CGPoint(x: centre.x + side * size, y: centre.y + size * 0.6), CGPoint(x: centre.x + side * size, y: centre.y - size * 0.6)],
                     hex("#e55f95"))
            }
            dot(centre, size * 0.35, hex("#b8476f"))
        case "starCharm":
            let points = (0..<10).map { index -> CGPoint in
                let a = CGFloat.pi / 2 + CGFloat(index) * .pi / 5, radius = index % 2 == 0 ? size : size * 0.45
                return CGPoint(x: centre.x + cos(a) * radius, y: centre.y + sin(a) * radius * _aspect)
            }
            wash(points, hex("#f2c14e"))
        case "pearl":
            disc(centre, size * 0.75, hex("#fbf2f6"))
            dot(CGPoint(x: centre.x - size * 0.2, y: centre.y + size * 0.25), size * 0.25, hex("#ffffff"))
        default:
            disc(centre, size * 0.8, hex("#c8b8ff"))
        }
    }

    // MARK: Strokes

    private func line(_ points: [CGPoint], _ width: CGFloat, _ colour: CGColor) {
        _strokes.append(BuddyBrushStroke(points: points, width: width, colour: colour, isWash: false))
    }

    private func wash(_ points: [CGPoint], _ colour: CGColor) {
        _strokes.append(BuddyBrushStroke(points: points, width: 0.004, colour: colour, isWash: true))
    }

    private func dot(_ point: CGPoint, _ size: CGFloat, _ colour: CGColor) {
        _strokes.append(BuddyBrushStroke(points: [point], width: size, colour: colour, isWash: false))
    }

    private func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ colour: CGColor) {
        wash([CGPoint(x: x0, y: y0), CGPoint(x: x0, y: y1), CGPoint(x: x1, y: y1), CGPoint(x: x1, y: y0)], colour)
    }

    private func disc(_ centre: CGPoint, _ radius: CGFloat, _ colour: CGColor) {
        wash(ellipse(centre, radius, radius * _aspect, 0, 2 * .pi), colour)
    }

    private func ellipse(_ centre: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ start: CGFloat, _ end: CGFloat) -> [CGPoint] {
        (0...20).map { step in
            let a = start + (end - start) * CGFloat(step) / 20
            return CGPoint(x: centre.x + cos(a) * rx, y: centre.y + sin(a) * ry)
        }
    }

    private func arc(_ centre: CGPoint, _ rx: CGFloat, _ ry: CGFloat, _ start: CGFloat, _ end: CGFloat, _ width: CGFloat, _ colour: CGColor) {
        line(ellipse(centre, rx, ry, start, end), width, colour)
    }

    // MARK: Colour and chance

    private func r(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
        _noise.between(low, high)
    }

    private func pick(_ colours: [String]) -> CGColor {
        hex(colours[Int(_noise.next() * CGFloat(colours.count)) % colours.count])
    }

    /// A dish's colour on the picnic plate, the same for the same dish.
    private func foodColour(_ id: String) -> CGColor {
        let colours = ["#e8a05a", "#e04848", "#8fd04f", "#ffd45e", "#c07a4a", "#f4e4c8"]
        let sum = id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return hex(colours[sum % colours.count])
    }

    private func hex(_ value: String) -> CGColor {
        let number = UInt32(value.dropFirst(), radix: 16) ?? 0
        return CGColor(srgbRed: CGFloat((number >> 16) & 0xff) / 255, green: CGFloat((number >> 8) & 0xff) / 255,
                       blue: CGFloat(number & 0xff) / 255, alpha: 1)
    }

    private func mix(_ a: CGColor, _ b: CGColor, _ t: CGFloat) -> CGColor {
        let ca = a.components ?? [0, 0, 0, 1], cb = b.components ?? [0, 0, 0, 1]
        guard ca.count >= 3, cb.count >= 3 else { return a }
        return CGColor(srgbRed: ca[0] + (cb[0] - ca[0]) * t, green: ca[1] + (cb[1] - ca[1]) * t, blue: ca[2] + (cb[2] - ca[2]) * t, alpha: 1)
    }

    private func scaled(_ c: CGColor, _ k: CGFloat) -> CGColor {
        let parts = c.components ?? [0, 0, 0, 1]
        guard parts.count >= 3 else { return c }
        return CGColor(srgbRed: min(1, parts[0] * k), green: min(1, parts[1] * k), blue: min(1, parts[2] * k), alpha: c.alpha)
    }

    // MARK: Light and weather

    /// The colours of the hour and the weather: the sky, the sun or moon, the hills, the grass, the water.
    private func makePalette() -> Palette {
        let light = _plan.light, sky = _plan.sky, subject = _plan.subject
        var tones: [String]
        switch light {
        case BuddyLight.dawn: tones = ["#9ec5ff", "#ffd0b0", "#ffb070", "#8fb7a8", "#7fbf6a", "#5fa04a", "#7fb0d8"]
        case BuddyLight.dusk: tones = ["#6a5bd8", "#ff9a7a", "#ff7a4a", "#7a6ca0", "#5f8f5a", "#4a7a40", "#7a6cb8"]
        case BuddyLight.night: tones = ["#1d2556", "#44509a", "#fff1c8", "#34406e", "#2f5a4a", "#284a3c", "#2a3a70"]
        default: tones = ["#6fb2ff", "#d2ecff", "#ffd45e", "#7fb8a0", "#74c060", "#4f9a3c", "#4f9ad8"]
        }
        if subject == BuddySubject.desert, light != BuddyLight.night {
            tones[0] = "#ffb070"
            tones[1] = "#ffe8b0"
        }
        var skyTop = hex(tones[0]), skyBottom = hex(tones[1])
        var far = hex(tones[3]), near = hex(tones[4]), grass = hex(tones[5])
        if [BuddySky.cloudy, BuddySky.fog, BuddySky.rain, BuddySky.storm].contains(sky) {
            let grey = hex(sky == BuddySky.storm ? "#6d7088" : "#a7b0c4")
            skyTop = mix(skyTop, grey, 0.55)
            skyBottom = mix(skyBottom, grey, 0.45)
        }
        if sky == BuddySky.snow || subject == BuddySubject.winter {
            far = mix(far, hex("#e6ecfa"), 0.7)
            near = hex(light == BuddyLight.night ? "#aab4d8" : "#f3f6ff")
            grass = hex("#d6def5")
        }
        return Palette(skyTop: skyTop, skyBottom: skyBottom, sun: hex(tones[2]), far: far, near: near, grass: grass, water: hex(tones[6]))
    }
}
