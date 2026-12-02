import simd

/// Where points of the posed body are, in model space. Matches the rig in BuddyFigureRig.
struct BuddyKinematics {
    let torsoPivot: SIMD3<Float>
    let headPivot: SIMD3<Float>

    private func ground(_ pose: BuddyPose) -> (simd_float3x3, simd_float3x3) {
        let width = 1 / max(0.3, pose.squash).squareRoot()
        let turn = simd_float3x3(buddyRotation(pitch: pose.flip, yaw: pose.facing + pose.spin, roll: pose.tumble))
        return (turn * simd_float3x3(diagonal: SIMD3(width, pose.squash, width)), turn)
    }

    func torsoPoint(_ pose: BuddyPose, _ point: SIMD3<Float>) -> SIMD3<Float> {
        let (matrix, _) = ground(pose)
        let torso = simd_float3x3(buddyRotation(pitch: pose.pitch, yaw: pose.twist, roll: pose.roll))
        let local = torsoPivot + torso * (point - torsoPivot) + SIMD3(0, pose.lift, 0)
        return matrix * local + SIMD3(pose.shiftX, pose.shiftY, 0)
    }

    func headPoint(_ pose: BuddyPose, _ point: SIMD3<Float>) -> SIMD3<Float> {
        let width = 1 / max(0.3, pose.headSquash).squareRoot()
        let head = simd_float3x3(buddyRotation(pitch: pose.headPitch, yaw: pose.headYaw, roll: pose.headRoll)) *
            simd_float3x3(diagonal: SIMD3(width, pose.headSquash, width))
        return torsoPoint(pose, headPivot + head * (point - headPivot))
    }

    func headTurn(_ pose: BuddyPose) -> simd_float3x3 {
        let (_, turn) = ground(pose)
        return turn * simd_float3x3(buddyRotation(pitch: pose.pitch, yaw: pose.twist, roll: pose.roll)) *
            simd_float3x3(buddyRotation(pitch: pose.headPitch, yaw: pose.headYaw, roll: pose.headRoll))
    }

    func torsoTurn(_ pose: BuddyPose) -> simd_float3x3 {
        let (_, turn) = ground(pose)
        return turn * simd_float3x3(buddyRotation(pitch: pose.pitch, yaw: pose.twist, roll: pose.roll))
    }
}

/// The tuft, ears and scarf tails trail behind: damped springs pushed by what their tips feel
/// when the body accelerates, plus gravity once the body tips over.
struct BuddySecondaryMotion {
    private let _kinematics: BuddyKinematics
    private var _tuftSide = BuddySpring(stiffness: 170, damping: 10)
    private var _tuftForward = BuddySpring(stiffness: 170, damping: 10)
    private var _ears = BuddySpring(stiffness: 130, damping: 8)
    private var _tailsBack = BuddySpring(stiffness: 60, damping: 6)
    private var _tailsSide = BuddySpring(stiffness: 60, damping: 6)
    private var _previous: [SIMD3<Float>] = []
    private var _velocity: [SIMD3<Float>] = []
    private var _acceleration: [SIMD3<Float>] = []
    private let _gravity = SIMD3<Float>(0, -6, 0)
    private let _tips: [SIMD3<Float>] = [SIMD3(0.40, 2.20, 0), SIMD3(0.95, 1.10, -0.46), SIMD3(0.30, 0.15, -0.60)]

    init(kinematics: BuddyKinematics) {
        _kinematics = kinematics
    }

    /// `offset` is where the whole figure is in the world, in body units (the window's travel).
    mutating func update(pose: BuddyPose, offset: SIMD3<Float>, dt: Float) -> BuddySway {
        let points = [
            _kinematics.headPoint(pose, _tips[0]) + offset,
            _kinematics.headPoint(pose, _tips[1]) + offset,
            _kinematics.torsoPoint(pose, _tips[2]) + offset,
        ]
        if _previous.isEmpty {
            _previous = points
            _velocity = Array(repeating: .zero, count: points.count)
            _acceleration = Array(repeating: .zero, count: points.count)
        }
        let smoothing = 1 - exp(-dt / 0.035)
        for index in points.indices {
            let velocity = (points[index] - _previous[index]) / max(dt, 1.0 / 400)
            let acceleration = (velocity - _velocity[index]) / max(dt, 1.0 / 400)
            _acceleration[index] += (simd_clamp(acceleration, SIMD3(repeating: -400), SIMD3(repeating: 400)) - _acceleration[index]) * smoothing
            _velocity[index] = velocity
            _previous[index] = points[index]
        }
        let headTurn = _kinematics.headTurn(pose).transpose
        let torsoTurn = _kinematics.torsoTurn(pose).transpose
        let tuft = headTurn * (_gravity - _acceleration[0]) - _gravity
        let ear = headTurn * (_gravity - _acceleration[1]) - _gravity
        let tail = torsoTurn * (_gravity - _acceleration[2]) - _gravity
        _tuftSide.step(towards: 0, force: -tuft.x * 1.7, dt: dt)
        _tuftForward.step(towards: 0, force: tuft.z * 1.7, dt: dt)
        _ears.step(towards: 0, force: ear.y * 1.5, dt: dt)
        _tailsBack.step(towards: 0, force: -tail.z * 1.2, dt: dt)
        _tailsSide.step(towards: 0, force: tail.x * 1.2, dt: dt)
        return BuddySway(tuftSide: clamp(_tuftSide.value, 0.55), tuftForward: clamp(_tuftForward.value, 0.55),
                         ears: clamp(_ears.value, 0.5), tailsBack: clamp(_tailsBack.value, 0.9), tailsSide: clamp(_tailsSide.value, 0.6))
    }

    private func clamp(_ value: Float, _ limit: Float) -> Float {
        min(limit, max(-limit, value))
    }
}
