import simd

/// A project on the go, as the view follows it: which one, when it started and how long it takes. Everything the
/// project shows (the painting's progress, the blocks on the tower) is worked out from the time into it.
struct BuddyProjectTimeline {
    let kind: String
    let start: Float
    let length: Float

    func time(at clock: Float) -> Float {
        clock - start
    }

    /// 0...1 of the way through.
    func progress(at clock: Float) -> Float {
        (time(at: clock) / max(1, length)).clamped01
    }

    /// The painting: painted by 90% of the way, admired after.
    func painted(at clock: Float) -> Double {
        Double((progress(at: clock) / 0.88).clamped01)
    }

    /// The tower: six blocks, each cycle bending down for a block, lifting it up and putting it on top; then it admires
    /// the tower and, near the end, pushes it over.
    var blockCycle: Float { max(4, length * 0.84 / 6) }

    /// Which block is being stacked, and how far into its cycle (0...1).
    func blockStep(at clock: Float) -> (index: Int, u: Float) {
        let t = time(at: clock)
        let index = Int(t / blockCycle)
        return (min(index, 6), index >= 6 ? 1 : (t / blockCycle).truncatingRemainder(dividingBy: 1))
    }

    /// Blocks standing on the tower.
    func blocksPlaced(at clock: Float) -> Int {
        let step = blockStep(at: clock)
        return min(6, step.index + (step.u > 0.47 ? 1 : 0))
    }

    /// When the push comes: a few seconds before the end.
    var pushTime: Float { max(length * 0.9, length - 3.2) }

    /// How far the tower has fallen over (0 standing, 1 gone).
    func topple(at clock: Float) -> Float {
        ((time(at: clock) - pushTime) / 3.0).clamped01
    }
}

/// The poses of the buddy's long projects: painting at the easel, stacking blocks, reading.
final class BuddyProjectPoses {
    private let _poses: BuddyActivityPoses

    init(poses: BuddyActivityPoses) {
        _poses = poses
    }

    // MARK: - Painting

    /// Leaning towards the easel on its right (screen left), the palette in its left hand, its right arm stretched out
    /// to the side so the brush dabs at the canvas from the front; now and then it brings both hands together for more
    /// paint. It glances at you, and at the end steps back to admire it, hand on chin. (The arm is short: the easel
    /// stands where the outstretched brush reaches it, see BuddyProjectProps.)
    func paint(_ t: Float, progress: Float, c: Float) -> BuddyPose {
        var p = _poses.stand(c)
        let admire = ((progress - 0.9) / 0.05).clamped01
        let painting = 1 - admire
        let glance = paintGlance(t) * painting
        let dip = (t.cycle(7.3) * 7.3).window(0, 0.45, 1.0, 1.5) * painting
        let reach = painting * (1 - dip) * t.ramp(0.3, 1.2)
        let dab = sin(t * 6.3)
        let sweep = sin(t * 1.9)
        p.spin = -0.15 * painting
        p.shiftX -= 0.15 * reach
        p.roll += 0.06 * reach
        p.pitch += 0.05 * painting - 0.04 * admire
        let palette = t.ramp(0, 0.8)
        p.armLeftSwing = blend(blend(p.armLeftSwing, 0.95, palette), 1.12, dip)
        p.armLeftRaise = blend(blend(p.armLeftRaise, -0.22, palette), -0.82, dip)
        p.armRightSwing = blend(blend(p.armRightSwing, -0.15 + 0.1 * dab, reach), 1.12, dip)
        p.armRightRaise = blend(blend(p.armRightRaise, 1.5 + 0.1 * sweep + 0.04 * dab, reach), -0.82, dip)
        p.headYaw = -0.42 * painting + 0.75 * glance + 0.05 * sin(t * 0.8)
        p.headPitch = 0.03 + 0.03 * sin(t * 1.3) + 0.12 * dip
        p.headRoll = 0.05 * sin(t * 0.7) * painting
        // Done: a step back, head on one side, a hand on its chin.
        p.shiftX += 0.16 * admire
        p.headRoll += 0.16 * admire
        p.headYaw -= 0.15 * admire
        p.armRightSwing = blend(p.armRightSwing, 1.62, admire)
        p.armRightRaise = blend(p.armRightRaise, -0.92, admire)
        return p
    }

    /// Glancing up from the easel at you.
    func paintGlance(_ t: Float) -> Float {
        (t.cycle(11) * 11).window(6.5, 7.0, 8.0, 8.5)
    }

    func paintFace(_ t: Float, progress: Float) -> String {
        if progress > 0.9 { return BuddyExpression.content }
        if paintGlance(t) > 0.5 { return BuddyExpression.joy }
        return (t.cycle(5.3) * 5.3) < 0.6 ? BuddyExpression.think : BuddyExpression.focus
    }

    // MARK: - Building

    /// Bends down for a block, turns to the tower and lifts it up to the top, sets it down, and has a look; after the
    /// sixth it admires the tower, then pushes it over with a giggle.
    func build(_ timeline: BuddyProjectTimeline, clock: Float, c: Float) -> BuddyPose {
        var p = _poses.stand(c)
        let t = timeline.time(at: clock)
        let step = timeline.blockStep(at: clock)
        let u = step.u
        let building = step.index < 6 ? 1 : Float(0)
        let bend = u.window(0.02, 0.12, 0.18, 0.26) * building
        let lift = u.window(0.2, 0.32, 0.44, 0.55) * building
        let height = Float(step.index) / 6
        p.spin = -0.55 * max(lift, 0.6 * (1 - bend))
        p.pitch += 0.45 * bend - 0.06 * lift * height
        p.lift -= 0.12 * bend
        p.squash -= 0.05 * bend
        let low: (Float, Float) = (0.55, -0.25)
        let high: (Float, Float) = (1.25 + 0.75 * height, -0.62)
        p.armLeftSwing = blend(blend(p.armLeftSwing, low.0, bend), high.0, lift)
        p.armLeftRaise = blend(blend(p.armLeftRaise, low.1, bend), high.1, lift)
        p.armRightSwing = blend(blend(p.armRightSwing, low.0, bend), high.0, lift)
        p.armRightRaise = blend(blend(p.armRightRaise, low.1, bend), high.1, lift)
        p.headPitch += 0.25 * bend - 0.2 * lift * (0.5 + height)
        // Pleased with each block: a little bounce, a clap now and then.
        let pleased = u.window(0.56, 0.62, 0.72, 0.8) * building
        p.lift += 0.05 * sin(t * 12) * pleased
        // Admiring the tower, then the push.
        let after = (t - timeline.length * 0.84)
        let admire = after.window(0, 0.6, timeline.length * 0.1, timeline.length * 0.1 + 0.4) * (1 - building)
        p.headRoll += 0.14 * admire
        p.headPitch -= 0.12 * admire
        let push = (t - timeline.pushTime).window(-0.35, -0.05, 0.25, 0.8)
        p.spin = blend(p.spin, -0.7, push)
        p.armRightSwing = blend(p.armRightSwing, 1.45, push)
        p.armRightRaise = blend(p.armRightRaise, 0.35, push)
        p.pitch += 0.08 * push
        return p
    }

    /// A block in its hands on the way up to the top.
    func carriedBlock(_ timeline: BuddyProjectTimeline, clock: Float) -> Float {
        let step = timeline.blockStep(at: clock)
        guard step.index < 6 else { return 0 }
        return step.u.window(0.14, 0.2, 0.45, 0.48)
    }

    func buildFace(_ timeline: BuddyProjectTimeline, clock: Float) -> String {
        let t = timeline.time(at: clock)
        if t > timeline.pushTime - 0.3 { return BuddyExpression.joy }
        let step = timeline.blockStep(at: clock)
        if step.index >= 6 { return BuddyExpression.content }
        if step.u > 0.2, step.u < 0.48 { return BuddyExpression.effort }
        return step.u > 0.55 ? BuddyExpression.smile : BuddyExpression.focus
    }

    // MARK: - Reading

    /// Sitting with the book open in both hands, the head bent over it, following the lines; it turns a page now and
    /// then, and now and then something in the story makes it look up, wide-eyed.
    func read(_ t: Float, c: Float) -> BuddyPose {
        var p = _poses.sit(c)
        let open = t.ramp(0, 1.0)
        // The book is held low and well out in front, so the big head stays above it: the eyes look down, not the head.
        p.armLeftSwing = blend(p.armLeftSwing, 1.2 + 0.02 * sin(c * 1.1), open)
        p.armRightSwing = blend(p.armRightSwing, 1.2, open)
        p.armLeftRaise = blend(p.armLeftRaise, -0.75, open)
        p.armRightRaise = blend(p.armRightRaise, -0.75, open)
        p.headPitch += (0.16 + 0.02 * sin(t * 0.9)) * open
        p.pitch -= 0.03 * open
        p.headYaw += 0.08 * sin(t * 0.5) * open
        let page = (t.cycle(14) * 14).window(0.0, 0.3, 0.55, 0.9) * t.ramp(3, 4)
        p.armRightRaise += 0.55 * page
        p.armRightSwing += 0.2 * page
        let gasp = readGasp(t)
        p.headPitch -= 0.22 * gasp
        p.lift += 0.03 * gasp
        // Eyes down on the page, following the lines.
        p.lookY -= 0.75 * open * (1 - gasp)
        p.lookX += 0.25 * sin(t * 1.7) * open
        return p
    }

    func readGasp(_ t: Float) -> Float {
        (t.cycle(37) * 37).window(20, 20.3, 21.5, 22.2)
    }

    func readFace(_ t: Float) -> String {
        readGasp(t) > 0.5 ? BuddyExpression.wow : (t.cycle(23) * 23 > 19 ? BuddyExpression.content : BuddyExpression.neutral)
    }

    private func blend(_ a: Float, _ b: Float, _ amount: Float) -> Float {
        a + (b - a) * amount
    }
}
