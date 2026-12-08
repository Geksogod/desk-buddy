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
}

/// Paints the buddy's pictures: naive gouache landscapes in thick strokes. The scene comes from the plan: the outfit's
/// motif (its camp, a mushroom meadow, a stage, a castle), the light of the hour it was painted, the weather outside.
/// The strokes come in painting order (sky, far, near, details), so showing more of them paints the picture.
final class BuddyCanvasPainter {
    private struct Palette {
        let skyTop: CGColor
        let skyBottom: CGColor
        let sun: CGColor
        let far: CGColor
        let near: CGColor
        let grass: CGColor
    }

    /// The canvas: width over height, as on the easel.
    let aspect: CGFloat = 0.76 / 0.6

    func strokes(for plan: BuddyPaintingPlan) -> [BuddyBrushStroke] {
        let noise = BuddySeededNoise(seed: plan.seed)
        let palette = palette(light: plan.light, sky: plan.sky)
        var strokes: [BuddyBrushStroke] = []
        paintSky(&strokes, palette: palette, plan: plan, noise: noise)
        paintFar(&strokes, palette: palette, plan: plan, noise: noise)
        paintNear(&strokes, palette: palette, plan: plan, noise: noise)
        paintMotif(&strokes, palette: palette, plan: plan, noise: noise)
        paintWeather(&strokes, plan: plan, noise: noise)
        // Its little mark in the corner.
        heart(&strokes, at: CGPoint(x: 0.93, y: 0.06), size: 0.022, colour: colour("#ff6f9f"))
        return strokes
    }

    /// The whole picture, `size` in pixels.
    func image(for plan: BuddyPaintingPlan, size: CGSize) -> CGImage? {
        guard let context = makeContext(size: size) else { return nil }
        let strokes = strokes(for: plan)
        draw(strokes[...], in: context, size: size)
        return context.makeImage()
    }

    /// A blank sheet of paper to paint on.
    func makeContext(size: CGSize) -> CGContext? {
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(colour("#fbf4e4"))
        context.fill(CGRect(origin: .zero, size: size))
        // A faint paper grain.
        let grain = BuddySeededNoise(seed: 77)
        for _ in 0..<Int(size.width * size.height / 90) {
            let x = grain.next() * size.width, y = grain.next() * size.height
            context.setFillColor(CGColor(srgbRed: 0.7, green: 0.62, blue: 0.5, alpha: 0.05 + 0.05 * grain.next()))
            context.fill(CGRect(x: x, y: y, width: 1.2, height: 1.2))
        }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        return context
    }

    /// Paints `strokes` onto the canvas, as thick paint with bristle marks along each stroke.
    func draw(_ strokes: ArraySlice<BuddyBrushStroke>, in context: CGContext, size: CGSize) {
        for stroke in strokes {
            let points = stroke.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            guard let first = points.first else { continue }
            let width = stroke.width * size.width
            if stroke.isWash {
                let path = CGMutablePath()
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
                path.closeSubpath()
                context.addPath(path)
                context.setFillColor(stroke.colour)
                context.fillPath()
                // Soft brushed edges round the wash.
                context.addPath(path)
                context.setStrokeColor(stroke.colour)
                context.setLineWidth(max(1, width))
                context.strokePath()
                continue
            }
            let path = smoothPath(points)
            context.addPath(path)
            context.setStrokeColor(stroke.colour.copy(alpha: 0.94) ?? stroke.colour)
            context.setLineWidth(max(1, width))
            context.strokePath()
            // Bristle marks: a lighter and a darker streak along the stroke.
            for (shift, tone, alpha) in [(CGFloat(0.22), CGFloat(1.12), CGFloat(0.3)), (-0.25, 0.86, 0.22)] {
                var transform = CGAffineTransform(translationX: 0, y: shift * width)
                guard let moved = path.copy(using: &transform) else { continue }
                context.addPath(moved)
                context.setStrokeColor(scaled(stroke.colour, tone).copy(alpha: alpha) ?? stroke.colour)
                context.setLineWidth(max(1, width * 0.32))
                context.strokePath()
            }
        }
    }

    private func smoothPath(_ points: [CGPoint]) -> CGPath {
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

    // MARK: - The scene

    private func paintSky(_ s: inout [BuddyBrushStroke], palette: Palette, plan: BuddyPaintingPlan, noise: BuddySeededNoise) {
        for band in 0..<11 {
            let y = 1.03 - CGFloat(band) * 0.072
            let points = stride(from: -0.05, through: 1.05, by: 0.22).map { CGPoint(x: $0, y: y + noise.between(-0.012, 0.012)) }
            s.append(BuddyBrushStroke(points: points, width: 0.11, colour: mixed(palette.skyTop, palette.skyBottom, min(1, CGFloat(band) / 7)),
                                      isWash: false))
        }
        let overcast = [BuddySky.cloudy, BuddySky.fog, BuddySky.rain, BuddySky.storm, BuddySky.snow].contains(plan.sky)
        if plan.light == BuddyLight.night {
            // The moon, a crescent, and stars.
            let moon = CGPoint(x: noise.between(0.62, 0.84), y: noise.between(0.76, 0.86))
            disc(&s, at: moon, radius: 0.065, colour: palette.sun)
            disc(&s, at: CGPoint(x: moon.x + 0.035, y: moon.y + 0.02), radius: 0.056, colour: mixed(palette.skyTop, palette.skyBottom, 0.2))
            for _ in 0..<(overcast ? 3 : 10) {
                twinkle(&s, at: CGPoint(x: noise.between(0.05, 0.95), y: noise.between(0.6, 0.97)), size: noise.between(0.012, 0.022),
                        colour: colour("#fff4c8"))
            }
        } else if !overcast || noise.next() < 0.4 {
            let sun = CGPoint(x: noise.between(0.15, 0.85), y: plan.light == BuddyLight.day ? noise.between(0.78, 0.88) : noise.between(0.6, 0.7))
            disc(&s, at: sun, radius: plan.light == BuddyLight.dusk ? 0.09 : 0.07, colour: palette.sun)
            if plan.light == BuddyLight.day {
                for ray in 0..<8 {
                    let a = CGFloat(ray) / 8 * 2 * .pi + noise.between(0, 0.3)
                    s.append(BuddyBrushStroke(points: [CGPoint(x: sun.x + cos(a) * 0.1, y: sun.y + sin(a) * 0.1 * aspect),
                                                       CGPoint(x: sun.x + cos(a) * 0.14, y: sun.y + sin(a) * 0.14 * aspect)],
                                              width: 0.012, colour: palette.sun, isWash: false))
                }
            }
        }
        let clouds = overcast ? 4 : Int(noise.between(0, 2.99))
        for _ in 0..<clouds {
            cloud(&s, at: CGPoint(x: noise.between(0.1, 0.9), y: noise.between(0.72, 0.92)), size: noise.between(0.05, 0.08),
                  colour: plan.sky == BuddySky.storm ? colour("#7d7f95") : overcast ? colour("#e3e6f0") : colour("#ffffff"), noise: noise)
        }
    }

    private func paintFar(_ s: inout [BuddyBrushStroke], palette: Palette, plan: BuddyPaintingPlan, noise: BuddySeededNoise) {
        if plan.motif == BuddyMotif.castle {
            // Mountains with snowy tops.
            var x: CGFloat = -0.05
            while x < 1.05 {
                let width = noise.between(0.22, 0.34), height = noise.between(0.5, 0.66)
                let peak = CGPoint(x: x + width / 2, y: height)
                s.append(BuddyBrushStroke(points: [CGPoint(x: x, y: 0.3), peak, CGPoint(x: x + width, y: 0.3)], width: 0.004,
                                          colour: palette.far, isWash: true))
                s.append(BuddyBrushStroke(points: [CGPoint(x: peak.x - width * 0.13, y: height - 0.07), peak,
                                                   CGPoint(x: peak.x + width * 0.13, y: height - 0.07),
                                                   CGPoint(x: peak.x, y: height - 0.05)], width: 0.004,
                                          colour: colour(plan.light == BuddyLight.night ? "#c9d0ee" : "#ffffff"), isWash: true))
                x += width * 0.72
            }
        }
        var far: [CGPoint] = [CGPoint(x: -0.05, y: 0.0)]
        let phase = noise.between(0, 6)
        for step in 0...12 {
            let x = -0.05 + CGFloat(step) / 12 * 1.1
            far.append(CGPoint(x: x, y: 0.42 + 0.06 * sin(x * 6 + phase) + 0.03 * sin(x * 13 + phase * 2)))
        }
        far.append(CGPoint(x: 1.05, y: 0.0))
        s.append(BuddyBrushStroke(points: far, width: 0.006, colour: palette.far, isWash: true))
    }

    private func paintNear(_ s: inout [BuddyBrushStroke], palette: Palette, plan: BuddyPaintingPlan, noise: BuddySeededNoise) {
        var near: [CGPoint] = [CGPoint(x: -0.05, y: -0.02)]
        let phase = noise.between(0, 6)
        for step in 0...10 {
            let x = -0.05 + CGFloat(step) / 10 * 1.1
            near.append(CGPoint(x: x, y: 0.27 + 0.05 * sin(x * 4.5 + phase)))
        }
        near.append(CGPoint(x: 1.05, y: -0.02))
        s.append(BuddyBrushStroke(points: near, width: 0.006, colour: palette.near, isWash: true))
        // Grass in short upward flicks.
        for _ in 0..<26 {
            let x = noise.between(0.0, 1.0), y = noise.between(0.03, 0.26)
            s.append(BuddyBrushStroke(points: [CGPoint(x: x, y: y), CGPoint(x: x + noise.between(-0.01, 0.01), y: y + 0.035)],
                                      width: 0.008, colour: palette.grass, isWash: false))
        }
    }

    private func paintMotif(_ s: inout [BuddyBrushStroke], palette: Palette, plan: BuddyPaintingPlan, noise: BuddySeededNoise) {
        switch plan.motif {
        case BuddyMotif.meadow: meadow(&s, plan: plan, noise: noise)
        case BuddyMotif.stage: stage(&s, plan: plan, noise: noise)
        case BuddyMotif.castle: castle(&s, plan: plan, noise: noise)
        default: camp(&s, plan: plan, noise: noise)
        }
        // Flowers dotted about the front.
        let colours = [colour("#ff8fb8"), colour("#ffd45e"), colour("#ffffff"), colour("#b8a8ff")]
        for _ in 0..<12 {
            let point = CGPoint(x: noise.between(0.03, 0.97), y: noise.between(0.04, 0.2))
            s.append(BuddyBrushStroke(points: [point], width: noise.between(0.014, 0.022), colour: colours[Int(noise.next() * 4) % 4],
                                      isWash: false))
        }
    }

    private func camp(_ s: inout [BuddyBrushStroke], plan: BuddyPaintingPlan, noise: BuddySeededNoise) {
        // A tree on the left.
        let tree = CGPoint(x: noise.between(0.12, 0.24), y: 0.3)
        s.append(BuddyBrushStroke(points: [tree, CGPoint(x: tree.x + 0.005, y: tree.y + 0.22)], width: 0.03, colour: colour("#7a4a2a"), isWash: false))
        for (dx, dy, r) in [(CGFloat(0), CGFloat(0.3), CGFloat(0.08)), (-0.06, 0.25, 0.06), (0.06, 0.25, 0.065), (0, 0.38, 0.06)] {
            s.append(BuddyBrushStroke(points: [CGPoint(x: tree.x + dx, y: tree.y + dy)], width: r * 1.6,
                                      colour: colour(dx == 0 && dy > 0.35 ? "#8ccf6a" : "#5aa04a"), isWash: false))
        }
        // The tent, striped, its door open.
        let tent = CGPoint(x: noise.between(0.56, 0.7), y: 0.24)
        s.append(BuddyBrushStroke(points: [CGPoint(x: tent.x - 0.15, y: tent.y), CGPoint(x: tent.x, y: tent.y + 0.24),
                                           CGPoint(x: tent.x + 0.15, y: tent.y)], width: 0.004, colour: colour("#8f93f5"), isWash: true))
        for stripe in [-0.07, 0.0, 0.07] as [CGFloat] {
            s.append(BuddyBrushStroke(points: [CGPoint(x: tent.x + stripe * 1.9, y: tent.y + 0.01), CGPoint(x: tent.x + stripe * 0.4, y: tent.y + 0.2)],
                                      width: 0.012, colour: colour("#c3c5ff"), isWash: false))
        }
        s.append(BuddyBrushStroke(points: [CGPoint(x: tent.x - 0.05, y: tent.y), CGPoint(x: tent.x, y: tent.y + 0.12),
                                           CGPoint(x: tent.x + 0.05, y: tent.y)], width: 0.004, colour: colour("#2a2950"), isWash: true))
        s.append(BuddyBrushStroke(points: [CGPoint(x: tent.x, y: tent.y + 0.24), CGPoint(x: tent.x + 0.06, y: tent.y + 0.27)],
                                  width: 0.014, colour: colour("#ff8fb8"), isWash: false))
        selfPortrait(&s, at: CGPoint(x: tent.x - 0.22, y: 0.16), body: colour("#eef0ff"), scarf: colour("#6f8cff"))
    }

    private func meadow(_ s: inout [BuddyBrushStroke], plan: BuddyPaintingPlan, noise: BuddySeededNoise) {
        // A big old tree.
        let x = noise.between(0.1, 0.2)
        s.append(BuddyBrushStroke(points: [CGPoint(x: x - 0.04, y: 0.26), CGPoint(x: x - 0.02, y: 0.62), CGPoint(x: x + 0.03, y: 0.62),
                                           CGPoint(x: x + 0.05, y: 0.26)], width: 0.004, colour: colour("#6e4626"), isWash: true))
        for _ in 0..<9 {
            s.append(BuddyBrushStroke(points: [CGPoint(x: x + noise.between(-0.13, 0.13), y: noise.between(0.6, 0.78))],
                                      width: noise.between(0.09, 0.14), colour: colour(noise.next() < 0.5 ? "#4f8a36" : "#6fb04c"), isWash: false))
        }
        // Giant spotted mushrooms.
        for index in 0..<3 {
            let base = CGPoint(x: 0.42 + CGFloat(index) * 0.18 + noise.between(-0.03, 0.03), y: 0.14 + noise.between(0, 0.06))
            let size = noise.between(0.07, 0.11) * (index == 1 ? 1.3 : 1)
            s.append(BuddyBrushStroke(points: [base, CGPoint(x: base.x, y: base.y + size * 1.1)], width: size * 0.45,
                                      colour: colour("#fbf0dc"), isWash: false))
            var cap: [CGPoint] = []
            for step in 0...10 {
                let a = CGFloat.pi * CGFloat(step) / 10
                cap.append(CGPoint(x: base.x + cos(a) * size, y: base.y + size * 1.05 + sin(a) * size * 0.8 * aspect))
            }
            s.append(BuddyBrushStroke(points: cap, width: 0.004, colour: colour("#e0463a"), isWash: true))
            for _ in 0..<4 {
                s.append(BuddyBrushStroke(points: [CGPoint(x: base.x + noise.between(-0.6, 0.6) * size,
                                                           y: base.y + size * 1.1 + noise.between(0.15, 0.6) * size * aspect)],
                                          width: size * 0.22, colour: colour("#fff6e8"), isWash: false))
            }
        }
        if plan.light == BuddyLight.dusk || plan.light == BuddyLight.night {
            for _ in 0..<8 {
                s.append(BuddyBrushStroke(points: [CGPoint(x: noise.between(0.05, 0.95), y: noise.between(0.2, 0.6))], width: 0.012,
                                          colour: colour("#fff27a"), isWash: false))
            }
        }
    }

    private func stage(_ s: inout [BuddyBrushStroke], plan: BuddyPaintingPlan, noise: BuddySeededNoise) {
        // The stage floor, the arch, the curtains, spotlights, and Bellplume singing.
        s.append(BuddyBrushStroke(points: [CGPoint(x: 0.12, y: 0.14), CGPoint(x: 0.88, y: 0.14), CGPoint(x: 0.92, y: 0.22),
                                           CGPoint(x: 0.08, y: 0.22)], width: 0.004, colour: colour("#8e2c4e"), isWash: true))
        var arch: [CGPoint] = []
        for step in 0...14 {
            let a = CGFloat.pi * CGFloat(step) / 14
            arch.append(CGPoint(x: 0.5 - cos(a) * 0.36, y: 0.22 + sin(a) * 0.5))
        }
        s.append(BuddyBrushStroke(points: arch, width: 0.025, colour: colour("#e8b54e"), isWash: false))
        for side in [-1, 1] as [CGFloat] {
            s.append(BuddyBrushStroke(points: [CGPoint(x: 0.5 + side * 0.35, y: 0.22), CGPoint(x: 0.5 + side * 0.34, y: 0.62),
                                               CGPoint(x: 0.5 + side * 0.2, y: 0.68), CGPoint(x: 0.5 + side * 0.24, y: 0.45),
                                               CGPoint(x: 0.5 + side * 0.28, y: 0.22)], width: 0.004, colour: colour("#b8476f"), isWash: true))
            s.append(BuddyBrushStroke(points: [CGPoint(x: 0.5 + side * 0.18, y: 0.95), CGPoint(x: 0.5 + side * 0.03, y: 0.22),
                                               CGPoint(x: 0.5 + side * 0.15, y: 0.22)], width: 0.004,
                                      colour: CGColor(srgbRed: 1, green: 0.95, blue: 0.7, alpha: 0.35), isWash: true))
        }
        selfPortrait(&s, at: CGPoint(x: 0.5, y: 0.24), body: colour("#ffd9e6"), scarf: colour("#8e2c4e"))
        for _ in 0..<5 {
            note(&s, at: CGPoint(x: noise.between(0.1, 0.9), y: noise.between(0.55, 0.9)), colour: colour(noise.next() < 0.5 ? "#ffd45e" : "#ff8fb8"))
        }
        for _ in 0..<6 {
            twinkle(&s, at: CGPoint(x: noise.between(0.05, 0.95), y: noise.between(0.7, 0.97)), size: 0.018, colour: colour("#fff4c8"))
        }
    }

    private func castle(_ s: inout [BuddyBrushStroke], plan: BuddyPaintingPlan, noise: BuddySeededNoise) {
        // A castle on a crag, a dragon in the sky, and a heap of gold in front.
        let x = noise.between(0.55, 0.72)
        s.append(BuddyBrushStroke(points: [CGPoint(x: x - 0.17, y: 0.3), CGPoint(x: x - 0.08, y: 0.42), CGPoint(x: x + 0.1, y: 0.44),
                                           CGPoint(x: x + 0.18, y: 0.3)], width: 0.004, colour: colour("#5e5470"), isWash: true))
        for (dx, width, height) in [(CGFloat(-0.08), CGFloat(0.05), CGFloat(0.2)), (0.0, 0.08, 0.14), (0.08, 0.05, 0.24)] {
            let left = x + dx - width / 2, bottom: CGFloat = 0.42
            s.append(BuddyBrushStroke(points: [CGPoint(x: left, y: bottom), CGPoint(x: left, y: bottom + height),
                                               CGPoint(x: left + width, y: bottom + height), CGPoint(x: left + width, y: bottom)],
                                      width: 0.004, colour: colour("#d8d2e8"), isWash: true))
            s.append(BuddyBrushStroke(points: [CGPoint(x: left - 0.01, y: bottom + height), CGPoint(x: left + width / 2, y: bottom + height + 0.08),
                                               CGPoint(x: left + width + 0.01, y: bottom + height)], width: 0.004, colour: colour("#9e1b2c"), isWash: true))
            s.append(BuddyBrushStroke(points: [CGPoint(x: left + width / 2, y: bottom + height * 0.55)], width: 0.014,
                                      colour: colour(plan.light == BuddyLight.night ? "#ffd45e" : "#3a3048"), isWash: false))
        }
        // The dragon: a curve of a body with two wings.
        let dragon = CGPoint(x: noise.between(0.15, 0.4), y: noise.between(0.72, 0.85))
        s.append(BuddyBrushStroke(points: [CGPoint(x: dragon.x - 0.08, y: dragon.y - 0.02), CGPoint(x: dragon.x, y: dragon.y + 0.01),
                                           CGPoint(x: dragon.x + 0.07, y: dragon.y - 0.01), CGPoint(x: dragon.x + 0.1, y: dragon.y + 0.02)],
                                  width: 0.016, colour: colour("#9e1b2c"), isWash: false))
        for side in [-1, 1] as [CGFloat] {
            s.append(BuddyBrushStroke(points: [CGPoint(x: dragon.x, y: dragon.y), CGPoint(x: dragon.x + side * 0.05, y: dragon.y + 0.09),
                                               CGPoint(x: dragon.x + side * 0.02, y: dragon.y + 0.03)], width: 0.004,
                                      colour: colour("#c42c3f"), isWash: true))
        }
        // The hoard.
        var heap: [CGPoint] = []
        for step in 0...10 {
            let a = CGFloat.pi * CGFloat(step) / 10
            heap.append(CGPoint(x: 0.25 - cos(a) * 0.17, y: 0.06 + sin(a) * 0.1))
        }
        s.append(BuddyBrushStroke(points: heap, width: 0.004, colour: colour("#e8b54e"), isWash: true))
        for _ in 0..<10 {
            s.append(BuddyBrushStroke(points: [CGPoint(x: noise.between(0.1, 0.4), y: noise.between(0.07, 0.14))], width: 0.018,
                                      colour: colour(noise.next() < 0.3 ? "#d0102e" : "#ffe08a"), isWash: false))
        }
        twinkle(&s, at: CGPoint(x: 0.22, y: 0.2), size: 0.03, colour: colour("#fffbe0"))
    }

    private func paintWeather(_ s: inout [BuddyBrushStroke], plan: BuddyPaintingPlan, noise: BuddySeededNoise) {
        if plan.sky == BuddySky.rain || plan.sky == BuddySky.storm {
            for _ in 0..<34 {
                let point = CGPoint(x: noise.between(0, 1), y: noise.between(0.05, 0.95))
                s.append(BuddyBrushStroke(points: [point, CGPoint(x: point.x - 0.015, y: point.y - 0.05)], width: 0.005,
                                          colour: CGColor(srgbRed: 0.75, green: 0.85, blue: 1, alpha: 0.8), isWash: false))
            }
        }
        if plan.sky == BuddySky.storm {
            let x = noise.between(0.3, 0.7)
            s.append(BuddyBrushStroke(points: [CGPoint(x: x, y: 0.9), CGPoint(x: x - 0.04, y: 0.75), CGPoint(x: x + 0.02, y: 0.74),
                                               CGPoint(x: x - 0.03, y: 0.58)], width: 0.012, colour: colour("#ffe45e"), isWash: false))
        }
        if plan.sky == BuddySky.snow {
            for _ in 0..<44 {
                s.append(BuddyBrushStroke(points: [CGPoint(x: noise.between(0, 1), y: noise.between(0.05, 0.98))], width: noise.between(0.008, 0.014),
                                          colour: colour("#ffffff"), isWash: false))
            }
        }
    }

    // MARK: - Little things

    private func disc(_ s: inout [BuddyBrushStroke], at centre: CGPoint, radius: CGFloat, colour: CGColor) {
        var points: [CGPoint] = []
        for step in 0..<20 {
            let a = CGFloat(step) / 20 * 2 * .pi
            points.append(CGPoint(x: centre.x + cos(a) * radius, y: centre.y + sin(a) * radius * aspect))
        }
        s.append(BuddyBrushStroke(points: points, width: 0.004, colour: colour, isWash: true))
    }

    private func cloud(_ s: inout [BuddyBrushStroke], at centre: CGPoint, size: CGFloat, colour: CGColor, noise: BuddySeededNoise) {
        for index in 0..<5 {
            let dx = (CGFloat(index) - 2) * size * 0.55
            let dy = (index == 1 || index == 3 ? 0.35 : index == 2 ? 0.55 : 0) * size
            s.append(BuddyBrushStroke(points: [CGPoint(x: centre.x + dx, y: centre.y + dy)], width: size * noise.between(0.9, 1.3),
                                      colour: colour, isWash: false))
        }
    }

    private func twinkle(_ s: inout [BuddyBrushStroke], at point: CGPoint, size: CGFloat, colour: CGColor) {
        s.append(BuddyBrushStroke(points: [CGPoint(x: point.x - size, y: point.y), CGPoint(x: point.x + size, y: point.y)], width: size * 0.35,
                                  colour: colour, isWash: false))
        s.append(BuddyBrushStroke(points: [CGPoint(x: point.x, y: point.y - size * aspect), CGPoint(x: point.x, y: point.y + size * aspect)],
                                  width: size * 0.35, colour: colour, isWash: false))
    }

    private func note(_ s: inout [BuddyBrushStroke], at point: CGPoint, colour: CGColor) {
        s.append(BuddyBrushStroke(points: [point], width: 0.03, colour: colour, isWash: false))
        s.append(BuddyBrushStroke(points: [CGPoint(x: point.x + 0.012, y: point.y), CGPoint(x: point.x + 0.012, y: point.y + 0.08),
                                           CGPoint(x: point.x + 0.04, y: point.y + 0.06)], width: 0.008, colour: colour, isWash: false))
    }

    private func heart(_ s: inout [BuddyBrushStroke], at point: CGPoint, size: CGFloat, colour: CGColor) {
        s.append(BuddyBrushStroke(points: [CGPoint(x: point.x - size * 0.5, y: point.y + size * 0.4)], width: size, colour: colour, isWash: false))
        s.append(BuddyBrushStroke(points: [CGPoint(x: point.x + size * 0.5, y: point.y + size * 0.4)], width: size, colour: colour, isWash: false))
        s.append(BuddyBrushStroke(points: [CGPoint(x: point.x - size, y: point.y + size * 0.4), CGPoint(x: point.x, y: point.y - size * 0.8),
                                           CGPoint(x: point.x + size, y: point.y + size * 0.4)], width: 0.002, colour: colour, isWash: true))
    }

    /// The painter itself, small, in its outfit's colours.
    private func selfPortrait(_ s: inout [BuddyBrushStroke], at feet: CGPoint, body: CGColor, scarf: CGColor) {
        s.append(BuddyBrushStroke(points: [CGPoint(x: feet.x, y: feet.y + 0.04)], width: 0.06, colour: body, isWash: false))
        s.append(BuddyBrushStroke(points: [CGPoint(x: feet.x, y: feet.y + 0.11)], width: 0.075, colour: body, isWash: false))
        for side in [-1, 1] as [CGFloat] {
            s.append(BuddyBrushStroke(points: [CGPoint(x: feet.x + side * 0.03, y: feet.y + 0.13), CGPoint(x: feet.x + side * 0.055, y: feet.y + 0.16)],
                                      width: 0.016, colour: body, isWash: false))
            s.append(BuddyBrushStroke(points: [CGPoint(x: feet.x + side * 0.014, y: feet.y + 0.115)], width: 0.008,
                                      colour: colour("#2a2950"), isWash: false))
        }
        s.append(BuddyBrushStroke(points: [CGPoint(x: feet.x - 0.03, y: feet.y + 0.07), CGPoint(x: feet.x + 0.03, y: feet.y + 0.07)],
                                  width: 0.014, colour: scarf, isWash: false))
    }

    // MARK: - Colours

    private func palette(light: String, sky: String) -> Palette {
        var top: CGColor, bottom: CGColor, sun: CGColor, far: CGColor, near: CGColor, grass: CGColor
        switch light {
        case BuddyLight.dawn:
            (top, bottom, sun) = (colour("#9ec5ff"), colour("#ffd0b0"), colour("#ffb070"))
            (far, near, grass) = (colour("#8fb7a8"), colour("#7fbf6a"), colour("#5fa04a"))
        case BuddyLight.dusk:
            (top, bottom, sun) = (colour("#6a5bd8"), colour("#ff9a7a"), colour("#ff7a4a"))
            (far, near, grass) = (colour("#7a6ca0"), colour("#5f8f5a"), colour("#4a7a40"))
        case BuddyLight.night:
            (top, bottom, sun) = (colour("#1d2556"), colour("#44509a"), colour("#fff1c8"))
            (far, near, grass) = (colour("#34406e"), colour("#2f5a4a"), colour("#284a3c"))
        default:
            (top, bottom, sun) = (colour("#6fb2ff"), colour("#d2ecff"), colour("#ffd45e"))
            (far, near, grass) = (colour("#7fb8a0"), colour("#74c060"), colour("#4f9a3c"))
        }
        if [BuddySky.cloudy, BuddySky.fog, BuddySky.rain, BuddySky.storm].contains(sky) {
            let grey = colour(sky == BuddySky.storm ? "#6d7088" : "#a7b0c4")
            top = mixed(top, grey, 0.55)
            bottom = mixed(bottom, grey, 0.45)
        }
        if sky == BuddySky.snow {
            far = mixed(far, colour("#e6ecfa"), 0.7)
            near = colour(light == BuddyLight.night ? "#aab4d8" : "#f3f6ff")
            grass = colour("#d6def5")
        }
        return Palette(skyTop: top, skyBottom: bottom, sun: sun, far: far, near: near, grass: grass)
    }

    private func colour(_ hex: String) -> CGColor {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        return CGColor(srgbRed: CGFloat((value >> 16) & 0xff) / 255, green: CGFloat((value >> 8) & 0xff) / 255,
                       blue: CGFloat(value & 0xff) / 255, alpha: 1)
    }

    private func mixed(_ a: CGColor, _ b: CGColor, _ t: CGFloat) -> CGColor {
        let ca = a.components ?? [0, 0, 0, 1], cb = b.components ?? [0, 0, 0, 1]
        guard ca.count >= 3, cb.count >= 3 else { return a }
        return CGColor(srgbRed: ca[0] + (cb[0] - ca[0]) * t, green: ca[1] + (cb[1] - ca[1]) * t, blue: ca[2] + (cb[2] - ca[2]) * t, alpha: 1)
    }

    private func scaled(_ c: CGColor, _ k: CGFloat) -> CGColor {
        let parts = c.components ?? [0, 0, 0, 1]
        guard parts.count >= 3 else { return c }
        return CGColor(srgbRed: min(1, parts[0] * k), green: min(1, parts[1] * k), blue: min(1, parts[2] * k), alpha: 1)
    }
}

/// A canvas being painted: shows the first strokes of a plan, more as the painting goes on.
final class BuddyCanvas {
    let plan: BuddyPaintingPlan
    private let _painter: BuddyCanvasPainter
    private let _strokes: [BuddyBrushStroke]
    private let _context: CGContext?
    private let _size: CGSize
    private var _drawn = 0

    init(plan: BuddyPaintingPlan, painter: BuddyCanvasPainter, size: CGSize) {
        self.plan = plan
        _painter = painter
        _strokes = painter.strokes(for: plan)
        _size = size
        _context = painter.makeContext(size: size)
    }

    /// Paints up to `progress` (0 blank, 1 finished); the new picture when anything was added, else nil.
    func paint(to progress: Double) -> CGImage? {
        let target = min(_strokes.count, Int((Double(_strokes.count) * max(0, progress)).rounded(.up)))
        guard let context = _context else { return nil }
        if _drawn == 0, target == 0 { _drawn = -1; return context.makeImage() }
        guard target > max(0, _drawn) else { return nil }
        _painter.draw(_strokes[max(0, _drawn)..<target], in: context, size: _size)
        _drawn = target
        return context.makeImage()
    }
}

extension BuddyCanvasPainter: BuddyPaintingRendering {}
