import simd

/// Everything the poser can move, as plain numbers. Angles are radians, lengths body units
/// (the character is about 2.3 units tall). Model space: x to the character's left, y up, z towards the viewer.
struct BuddyPose {
    var shiftX: Float = 0
    var shiftY: Float = 0
    /// Turn of the whole body around the vertical axis: 0 faces the viewer, positive faces screen right.
    var facing: Float = 0
    var spin: Float = 0
    /// Roll of the whole body around the forward axis, and pitch around the side axis.
    var tumble: Float = 0
    var flip: Float = 0
    var lift: Float = 0
    /// Vertical squash measured from the feet; the width makes up for it.
    var squash: Float = 1
    var pitch: Float = 0
    var twist: Float = 0
    var roll: Float = 0
    var headPitch: Float = 0
    var headYaw: Float = 0
    var headRoll: Float = 0
    var headSquash: Float = 1
    /// Swing is forward, raise is out to the side and up.
    var armLeftSwing: Float = 0
    var armLeftRaise: Float = 0.07
    var armRightSwing: Float = 0
    var armRightRaise: Float = 0.07
    var legLeftSwing: Float = 0
    var legLeftSpread: Float = 0
    var legRightSwing: Float = 0
    var legRightSpread: Float = 0
    var eyeOpen: Float = 1
    var lookX: Float = 0
    var lookY: Float = 0
    var shadow: Float = 1
    /// Forest fairy: how hard the wings beat (0 still, 1 flying), and how far they open (positive spreads them wide,
    /// negative folds them back). Other outfits have no wings to move.
    var wingBeat: Float = 0
    var wingSpread: Float = 0
    /// Bellplume: how far the twin tails fly out from the head (1 is level with it), and how hard they beat like wings.
    var tailSpread: Float = 0
    var tailFlap: Float = 0
    /// Bellplume: a bell mic in each hand (`bells`) or only in the right (`mic`), 0 hidden, 1 shown.
    var bells: Float = 0
    var mic: Float = 0
    /// Meal time: the dish being eaten shown (0 hidden, 1 shown), how much of a nibbled food is gone (0 whole,
    /// 1 finished), the fork or spoon shown, and a bite on it.
    var meal: Float = 0
    var mealEaten: Float = 0
    var utensil: Float = 0
    var bite: Float = 0
    /// Dragon Prince: its checklist scroll (left hand), gold coin and mug (right hand), 0 hidden, 1 shown; and a
    /// swish of its tail on top of the way it sways by itself (radians, positive to its left).
    var scroll: Float = 0
    var coin: Float = 0
    var mug: Float = 0
    var tailSwish: Float = 0
    /// Its backpack, set down beside it (0 away, 1 there), and its lid (0 shut, 1 open).
    var bag: Float = 0
    var bagLid: Float = 0

    private static let channels: [WritableKeyPath<BuddyPose, Float>] = [
        \.shiftX, \.shiftY, \.facing, \.spin, \.tumble, \.flip, \.lift, \.squash, \.pitch, \.twist, \.roll,
        \.headPitch, \.headYaw, \.headRoll, \.headSquash, \.armLeftSwing, \.armLeftRaise, \.armRightSwing, \.armRightRaise,
        \.legLeftSwing, \.legLeftSpread, \.legRightSwing, \.legRightSpread, \.eyeOpen, \.lookX, \.lookY, \.shadow,
        \.wingBeat, \.wingSpread, \.tailSpread, \.tailFlap, \.bells, \.mic, \.meal, \.mealEaten, \.utensil, \.bite,
        \.scroll, \.coin, \.mug, \.tailSwish, \.bag, \.bagLid,
    ]

    func mixed(with other: BuddyPose, amount: Float) -> BuddyPose {
        var result = self
        for channel in BuddyPose.channels {
            result[keyPath: channel] = self[keyPath: channel] + (other[keyPath: channel] - self[keyPath: channel]) * amount
        }
        return result
    }

    /// How far each channel is from `base`.
    func difference(from base: BuddyPose) -> BuddyPose {
        var result = self
        for channel in BuddyPose.channels { result[keyPath: channel] = self[keyPath: channel] - base[keyPath: channel] }
        return result
    }

    /// This pose moved by `amount` times a difference.
    func adding(_ difference: BuddyPose, times amount: Float) -> BuddyPose {
        var result = self
        for channel in BuddyPose.channels { result[keyPath: channel] += difference[keyPath: channel] * amount }
        return result
    }

    /// Left and right swapped, as in a mirror: what one arm or leg did the other does, every lean and turn goes the
    /// other way. Also works on a difference.
    func mirrored() -> BuddyPose {
        var result = self
        result.shiftX = -shiftX
        result.facing = -facing
        result.spin = -spin
        result.tumble = -tumble
        result.twist = -twist
        result.roll = -roll
        result.headYaw = -headYaw
        result.headRoll = -headRoll
        result.lookX = -lookX
        result.armLeftSwing = armRightSwing
        result.armRightSwing = armLeftSwing
        result.armLeftRaise = armRightRaise
        result.armRightRaise = armLeftRaise
        result.legLeftSwing = legRightSwing
        result.legRightSwing = legLeftSwing
        result.legLeftSpread = legRightSpread
        result.legRightSpread = legLeftSpread
        result.tailSwish = -tailSwish
        return result
    }
}

/// One way of doing an activity: which of its styles, and whether mirrored.
struct BuddyPoseStyle {
    let index: Int
    let isMirrored: Bool
}

/// Small pure helpers for motion curves. Times are seconds.
extension Float {
    var clamped01: Float { Swift.min(1, Swift.max(0, self)) }

    /// 0...1 with soft start and end.
    var smoothStep: Float {
        let x = clamped01
        return x * x * x * (x * (x * 6 - 15) + 10)
    }

    /// 0 at both ends, 1 in the middle, for self in 0...1.
    var hump: Float {
        self > 0 && self < 1 ? sin(.pi * self) : 0
    }

    /// Ease out that passes the target and comes back.
    var overshoot: Float {
        let x = clamped01 - 1
        let amount: Float = 1.70158
        return 1 + (amount + 1) * x * x * x + amount * x * x
    }

    func ramp(_ start: Float, _ end: Float) -> Float {
        end <= start ? (self >= end ? 1 : 0) : ((self - start) / (end - start)).smoothStep
    }

    /// 0 before a, up to 1 by b, holds until c, back to 0 by d.
    func window(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Float {
        ramp(a, b) * (1 - ramp(c, d))
    }

    func wave(_ period: Float, _ phase: Float = 0) -> Float {
        sin(2 * .pi * (self / period + phase))
    }

    func cycle(_ period: Float) -> Float {
        let value = self / period
        return value - value.rounded(.down)
    }
}

/// Turn helpers matching the Blender rig: yaw about y, then pitch about x, then roll about z.
func buddyRotation(pitch: Float = 0, yaw: Float = 0, roll: Float = 0) -> simd_quatf {
    simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)) * simd_quatf(angle: pitch, axis: SIMD3(1, 0, 0)) * simd_quatf(angle: roll, axis: SIMD3(0, 0, 1))
}

/// A damped spring that follows a target: for anything that should move with weight.
struct BuddySpring {
    var value: Float = 0
    var speed: Float = 0
    var stiffness: Float
    var damping: Float

    init(stiffness: Float, damping: Float, value: Float = 0) {
        self.stiffness = stiffness
        self.damping = damping
        self.value = value
    }

    mutating func step(towards target: Float, force: Float = 0, dt: Float) {
        var left = dt
        while left > 0 {
            let h = Swift.min(left, 1.0 / 240)
            speed += ((target - value) * stiffness - speed * damping + force) * h
            value += speed * h
            left -= h
        }
    }

    mutating func kick(_ impulse: Float) {
        speed += impulse
    }
}
