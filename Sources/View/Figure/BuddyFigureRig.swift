import SceneKit
import simd

/// Angles for the parts that trail behind the body: tuft, ears, scarf tails.
struct BuddySway {
    var tuftSide: Float = 0
    var tuftForward: Float = 0
    var ears: Float = 0
    var tailsBack: Float = 0
    var tailsSide: Float = 0
    /// Each ear's own lift on top of `ears`: flicks, perked up, drooping.
    var earLeft: Float = 0
    var earRight: Float = 0
}

/// Closed set of facial expressions.
struct BuddyExpression {
    static let smile = "smile"
    static let joy = "joy"
    static let content = "content"
    static let calm = "calm"
    static let sleep = "sleep"
    static let focus = "focus"
    static let wow = "wow"
    static let effort = "effort"
    static let think = "think"
    static let yawn = "yawn"
    /// Resting face: eyes open, a small mouth.
    static let neutral = "neutral"
    /// Brows up, eyes a little wider, a small mouth.
    static let curious = "curious"
    /// Brows down hard, eyes narrowed, mouth open in a snarl (the Dragon Prince's fangs show).
    static let angry = "angry"
    /// Cross: brows down, eyes a little narrowed, a flat mouth.
    static let grumpy = "grumpy"

    private init() {}
}

/// Drives the figure's nodes: the skeleton from a pose, the face from an expression, the props.
@MainActor
final class BuddyFigureRig {
    private struct Face {
        let eyes: String
        let mouth: String
        let browTilt: Float?
        let browRaise: Float
        let eyeSize: Float
    }

    private let _figure: BuddyFigure
    private let _faces: [String: Face] = [
        BuddyExpression.smile: Face(eyes: "Open", mouth: "smile", browTilt: nil, browRaise: 0, eyeSize: 1),
        BuddyExpression.joy: Face(eyes: "Up", mouth: "big", browTilt: nil, browRaise: 0, eyeSize: 1),
        BuddyExpression.content: Face(eyes: "Up", mouth: "smile", browTilt: nil, browRaise: 0, eyeSize: 1),
        BuddyExpression.calm: Face(eyes: "Down", mouth: "line", browTilt: nil, browRaise: 0, eyeSize: 1),
        BuddyExpression.sleep: Face(eyes: "Down", mouth: "dot", browTilt: nil, browRaise: 0, eyeSize: 1),
        BuddyExpression.focus: Face(eyes: "Open", mouth: "flat", browTilt: -0.38, browRaise: 0, eyeSize: 0.88),
        BuddyExpression.wow: Face(eyes: "Open", mouth: "o", browTilt: 0.12, browRaise: 0.05, eyeSize: 1.16),
        BuddyExpression.effort: Face(eyes: "Up", mouth: "o", browTilt: -0.45, browRaise: 0, eyeSize: 1),
        BuddyExpression.think: Face(eyes: "Open", mouth: "flat", browTilt: 0.2, browRaise: 0.03, eyeSize: 1),
        BuddyExpression.yawn: Face(eyes: "Down", mouth: "wide", browTilt: nil, browRaise: 0, eyeSize: 1),
        BuddyExpression.neutral: Face(eyes: "Open", mouth: "dot", browTilt: nil, browRaise: 0, eyeSize: 1),
        BuddyExpression.curious: Face(eyes: "Open", mouth: "dot", browTilt: 0.16, browRaise: 0.05, eyeSize: 1.08),
        BuddyExpression.angry: Face(eyes: "Open", mouth: "big", browTilt: -0.6, browRaise: -0.03, eyeSize: 0.86),
        BuddyExpression.grumpy: Face(eyes: "Open", mouth: "flat", browTilt: -0.42, browRaise: -0.02, eyeSize: 0.9),
    ]
    private let _mouths = ["smile", "big", "line", "flat", "dot", "o", "wide"]
    private var _expression = ""
    private var _eyeSize: Float = 1
    private var _mouthPop: Float = 1
    private var _rest: [String: simd_float4x4] = [:]
    let laptop: SCNNode

    private let _shadow: SCNNode
    private let _shadowScale: SIMD3<Float>
    private let _heldItem: BuddyHeldItem

    init(figure: BuddyFigure, shadow: SCNNode, heldItem: BuddyHeldItem) {
        _figure = figure
        _shadow = shadow
        _shadowScale = shadow.simdScale
        _heldItem = heldItem
        for (name, node) in figure.anchors {
            _rest[name] = node.simdTransform
        }
        // The laptop rides with the body's turn but not its squash: it hangs on the carrier.
        laptop = figure.anchors["laptop"] ?? SCNNode()
        figure.carrier.addChildNode(laptop)
        setExpression(BuddyExpression.smile)
        setOutfit(BuddySkin.classic)
        setWings(sweep: 0, lift: 0)
        setBellMics(left: 0, right: 0)
        setDragonProps(scroll: 0, coin: 0, mug: 0)
        setLaptop(scale: 0, lid: 0, facing: 0)
        setDumbbells(0)
        setBubble(0)
    }

    // MARK: - Skeleton

    func apply(_ pose: BuddyPose, sway: BuddySway) {
        _figure.carrier.simdPosition = SIMD3(pose.shiftX, pose.shiftY, 0)
        let width = 1 / max(0.3, pose.squash).squareRoot()
        _figure.ground.simdOrientation = buddyRotation(pitch: pose.flip, yaw: pose.facing + pose.spin, roll: pose.tumble)
        _figure.ground.simdScale = SIMD3(width, pose.squash, width)
        _figure.pelvis.simdPosition = SIMD3(0, pose.lift, 0)
        bone("torso")?.simdOrientation = buddyRotation(pitch: pose.pitch, yaw: pose.twist, roll: pose.roll)
        if let head = bone("head") {
            let headWidth = 1 / max(0.3, pose.headSquash).squareRoot()
            head.simdOrientation = buddyRotation(pitch: pose.headPitch, yaw: pose.headYaw, roll: pose.headRoll)
            head.simdScale = SIMD3(headWidth, pose.headSquash, headWidth)
        }
        bone("armLeft")?.simdOrientation = buddyRotation(pitch: -pose.armLeftSwing, roll: pose.armLeftRaise)
        bone("armRight")?.simdOrientation = buddyRotation(pitch: -pose.armRightSwing, roll: -pose.armRightRaise)
        bone("legLeft")?.simdOrientation = buddyRotation(pitch: -pose.legLeftSwing, roll: pose.legLeftSpread)
        bone("legRight")?.simdOrientation = buddyRotation(pitch: -pose.legRightSwing, roll: -pose.legRightSpread)
        bone("tuftLow")?.simdOrientation = buddyRotation(pitch: sway.tuftForward, roll: sway.tuftSide)
        bone("tuftHigh")?.simdOrientation = buddyRotation(pitch: sway.tuftForward * 1.4, roll: sway.tuftSide * 1.6)
        bone("earLeft")?.simdOrientation = buddyRotation(roll: sway.ears + sway.earLeft)
        bone("earRight")?.simdOrientation = buddyRotation(roll: -(sway.ears + sway.earRight))
        for (name, side) in [("tailLeft", Float(1)), ("tailRight", Float(-1))] {
            guard let node = _figure.anchors[name], let rest = _rest[name] else { continue }
            let swing = simd_float4x4(simd_quatf(angle: sway.tailsBack, axis: SIMD3(1, 0, 0)) *
                                      simd_quatf(angle: sway.tailsSide * side * 0.6, axis: SIMD3(0, 1, 0)))
            node.simdTransform = rest * swing
        }
        setEyes(open: pose.eyeOpen, lookX: pose.lookX, lookY: pose.lookY)
        // The shadow stays on the ground: it shrinks and fades as the body rises, and follows a body lying down.
        let height = max(0, pose.lift)
        let size = pose.shadow * (1 - min(0.5, height * 0.45))
        _shadow.simdScale = SIMD3(_shadowScale.x * size, _shadowScale.y * size * (pose.shadow > 1.3 ? 0.85 : 1), _shadowScale.z)
        _shadow.opacity = CGFloat(min(1, pose.shadow) * max(0.25, 1 - height * 0.7))
        // Under the middle of the body, also when it lies on either side.
        _shadow.simdPosition = SIMD3(pose.shiftX - 1.1 * sin(pose.tumble), 0.003, 0)
    }

    private func bone(_ name: String) -> SCNNode? {
        _figure.bones[name]
    }

    // MARK: - Face

    func setExpression(_ expression: String) {
        guard expression != _expression, let face = _faces[expression] else { return }
        let mouthChanged = _faces[_expression]?.mouth != face.mouth
        _expression = expression
        _eyeSize = face.eyeSize
        for side in ["Left", "Right"] {
            for kind in ["Open", "Up", "Down"] {
                _figure.groups["eye\(kind)\(side)"]?.isHidden = kind != face.eyes
            }
            guard let brow = _figure.groups["brow\(side)"] else { continue }
            brow.isHidden = face.browTilt == nil
            let sign: Float = side == "Left" ? 1 : -1
            brow.simdOrientation = simd_quatf(angle: -(face.browTilt ?? 0) * sign, axis: SIMD3(0, 0, 1))
            brow.simdPosition = SIMD3(0, face.browRaise, 0)
        }
        for mouth in _mouths {
            _figure.groups["mouth.\(mouth)"]?.isHidden = mouth != face.mouth
        }
        if mouthChanged { _mouthPop = 0.8 }
    }

    /// Eases the mouth back to full size after a change of shape: shapes swap with a small pop, not a cut.
    func update(dt: Float) {
        guard _mouthPop < 1 else { return }
        _mouthPop = min(1, _mouthPop + dt * 2.5)
        let scale = 0.8 + 0.2 * ((_mouthPop - 0.8) / 0.2).overshoot
        for mouth in _mouths {
            _figure.groups["mouth.\(mouth)"]?.simdScale = SIMD3(repeating: scale)
        }
    }

    private func setEyes(open: Float, lookX: Float, lookY: Float) {
        for side in ["Left", "Right"] {
            guard let group = _figure.groups["eyeOpen\(side)"] else { continue }
            group.simdScale = SIMD3(_eyeSize, _eyeSize * max(0.05, open), 1)
            group.simdPosition = SIMD3(lookX * 0.026, lookY * 0.022, 0)
        }
    }

    // MARK: - Outfit

    /// Shows the parts of one outfit (`BuddySkin`) and hides the others'. A part may belong to several outfits
    /// ("classic|dragonPrince") or to every outfit but one ("!dragonPrince").
    func setOutfit(_ skin: String) {
        let version = _figure.partsVersion
        _figure.wear(skin)
        if _figure.partsVersion != version {
            // New parts came in shown: the face and the props are set again for them.
            _mealGroups = []
            _mealPutAway = false
            let face = _expression
            _expression = ""
            setExpression(face.isEmpty ? BuddyExpression.smile : face)
        }
        for (outfit, nodes) in _figure.outfits {
            let worn = outfit.hasPrefix("!") ? String(outfit.dropFirst()) != skin : outfit.split(separator: "|").contains { $0 == skin }
            for node in nodes { node.isHidden = !worn }
        }
    }

    /// The forest fairy's wings, turned at their roots: `sweep` folds them back behind the body (negative opens them
    /// forward), `lift` raises their tips.
    func setWings(sweep: Float, lift: Float, scale: Float = 1) {
        for (name, side) in [("wingLeft", Float(1)), ("wingRight", Float(-1))] {
            guard let node = _figure.anchors[name], let rest = _rest[name] else { continue }
            // Each wing's frame has x out along the span and y up: both turn the same way on either side.
            let turn = simd_quatf(angle: sweep * side, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: lift, axis: SIMD3(0, 0, 1))
            node.simdTransform = rest * simd_float4x4(turn) * simd_float4x4(diagonal: SIMD4(scale, scale, scale, 1))
        }
    }

    /// Bellplume's twin tails, turned where they are tied: `outward` swings each away from the head (radians, level with
    /// it near 1.4), `back` swings it behind the head.
    func setPigtails(left: (outward: Float, back: Float), right: (outward: Float, back: Float)) {
        for (name, side, angles) in [("pigtailLeft", Float(1), left), ("pigtailRight", Float(-1), right)] {
            guard let node = _figure.anchors[name], let rest = _rest[name] else { continue }
            let turn = simd_quatf(angle: angles.back, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: angles.outward * side, axis: SIMD3(0, 0, 1))
            node.simdTransform = rest * simd_float4x4(turn)
        }
    }

    /// The Dragon Prince's tail, turned at its root: `swing` sweeps it round to its left, `lift` raises the tip.
    func setDragonTail(swing: Float, lift: Float) {
        guard let node = _figure.anchors["dragonTail"], let rest = _rest["dragonTail"] else { return }
        let turn = simd_quatf(angle: swing, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: lift, axis: SIMD3(1, 0, 0))
        node.simdTransform = rest * simd_float4x4(turn)
    }

    // MARK: - Props

    /// The Dragon Prince's checklist scroll, gold coin and mug: each pops in and out with a little overshoot.
    func setDragonProps(scroll: Float, coin: Float, mug: Float) {
        for (group, amount) in [("dragonScroll", scroll), ("dragonCoin", coin), ("dragonMug", mug)] {
            guard let node = _figure.groups[group] else { continue }
            node.isHidden = amount <= 0.002
            node.simdScale = SIMD3(repeating: max(0.001, amount.overshoot))
        }
    }

    /// Bellplume's bell mics, one for each hand: they pop in and out with a little overshoot.
    func setBellMics(left: Float, right: Float) {
        for (side, amount) in [("Left", left), ("Right", right)] {
            guard let group = _figure.groups["bellMic\(side)"] else { continue }
            group.isHidden = amount <= 0.002
            group.simdScale = SIMD3(repeating: max(0.001, amount.overshoot))
        }
    }

    /// Sits on the lap, screen towards the buddy; `lid` 0 is shut, 1 open.
    /// Meal time: shows the dish `food` (an id from `BuddyMenu`) popping in by `shown` and shrinking as it is eaten,
    /// the fork or spoon group `utensil` ("fork.bellplume"), and the food's bite on it. Every other dish is hidden.
    func setMeal(food: String?, utensil: String?, shown: Float, eaten: Float, utensilShown: Float, bite: Float) {
        // Nothing to eat and everything already put away: no need to touch a hundred dishes every frame.
        let isIdle = food == nil && utensil == nil
        if isIdle, _mealPutAway { return }
        _mealPutAway = isIdle
        if _mealGroups.isEmpty {
            _mealGroups = _figure.groups.keys.filter { $0.hasPrefix("food.") || $0.hasPrefix("fork.") || $0.hasPrefix("spoon.") || $0.hasPrefix("bite.") }
        }
        for name in _mealGroups {
            guard let group = _figure.groups[name] else { continue }
            var scale: Float = 0
            if let food, name == "food." + food, eaten < 0.999 { scale = shown <= 0.002 ? 0 : shown.overshoot * (1 - 0.8 * eaten.clamped01) }
            if let food, name == "bite." + food { scale = bite <= 0.002 ? 0 : bite.overshoot }
            if let utensil, name == utensil { scale = utensilShown <= 0.002 ? 0 : utensilShown.overshoot }
            group.isHidden = scale <= 0.002
            group.simdScale = SIMD3(repeating: max(0.001, scale))
        }
    }

    private var _mealGroups: [String] = []
    private var _mealPutAway = false

    func setLaptop(scale: Float, lid: Float, facing: Float) {
        laptop.isHidden = scale <= 0.002
        guard !laptop.isHidden else { return }
        laptop.simdPosition = SIMD3(sin(facing) * 0.73, 0.26, cos(facing) * 0.73)
        laptop.simdOrientation = simd_quatf(angle: facing, axis: SIMD3(0, 1, 0))
        laptop.simdScale = SIMD3(repeating: scale)
        if let lidNode = _figure.anchors["laptopLid"], let rest = _rest["laptopLid"] {
            lidNode.simdTransform = rest * simd_float4x4(simd_quatf(angle: lid * 1.85, axis: SIMD3(1, 0, 0)))
        }
    }

    func setDumbbells(_ scale: Float) {
        for side in ["Left", "Right"] {
            guard let group = _figure.groups["dumbbell\(side)"] else { continue }
            group.isHidden = scale <= 0.002
            group.simdScale = SIMD3(repeating: max(0.001, scale))
        }
    }

    func setBubble(_ scale: Float) {
        guard let group = _figure.groups["bubble"] else { return }
        group.isHidden = scale <= 0.02
        group.simdScale = SIMD3(repeating: max(0.001, scale))
    }

    /// The held files: between the hands (`inArms` 1) or set down on the ground beside the buddy (0), and the way
    /// between in a small arc. Scale 0 hides them. Call after `apply`, so the hands are where this frame put them.
    func setHeldItem(scale: Float, inArms: Float) {
        guard scale > 0.002, let left = _figure.anchors["handLeft"], let right = _figure.anchors["handRight"],
              let torso = bone("torso") else {
            _heldItem.place(at: .zero, orientation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), scale: 0)
            return
        }
        let space = _figure.node
        let turn = rotation(of: space.simdConvertTransform(torso.simdWorldTransform, from: nil))
        let hands = (left.simdConvertPosition(.zero, to: space) + right.simdConvertPosition(.zero, to: space)) / 2
        let held = hands + turn.act(SIMD3(0, _heldItemLift, _heldItemDepth))
        let half = _heldItem.size * scale / 2
        let aside = SIMD3<Float>(_heldItemAsideX, half, 0.25)
        let asideTurn = simd_quatf(angle: 0.22, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: -0.1, axis: SIMD3(0, 0, 1))
        let amount = inArms.clamped01
        let arc = SIMD3<Float>(0, 0.45 * amount.hump, 0)
        _heldItem.place(at: aside + (held - aside) * amount.smoothStep + arc,
                        orientation: simd_slerp(asideTurn, turn, amount.smoothStep), scale: scale)
    }

    var heldItemPlacement: (centre: SIMD3<Float>, size: Float)? { _heldItem.placement }

    /// The turn of a transform without its squash: the body's squash scales it unevenly.
    private func rotation(of matrix: simd_float4x4) -> simd_quatf {
        let up = simd_normalize(SIMD3(matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z))
        let forward = simd_normalize(SIMD3(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z))
        let side = simd_normalize(simd_cross(up, forward))
        return simd_normalize(simd_quatf(simd_float3x3(side, simd_cross(forward, side), forward)))
    }

    /// The picture sits between the hands, a little in front of them so the scarf does not cover its top.
    private let _heldItemLift: Float = -0.02
    private let _heldItemDepth: Float = 0.12
    /// Set down on the ground to the buddy's right (screen left), out of the way of the laptop.
    private let _heldItemAsideX: Float = -1.12
}
