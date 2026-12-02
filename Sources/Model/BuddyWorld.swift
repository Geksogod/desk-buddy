import Foundation

/// A strip the buddy can stand on: the bottom of a screen, or the visible part of a window's top edge.
/// Screen points, y up.
struct BuddySurface {
    /// Floors: -(screen index + 1). Window tops: the window number.
    let owner: Int
    let minX: Double
    let maxX: Double
    let y: Double

    var isFloor: Bool { owner < 0 }

    func contains(x: Double) -> Bool {
        x >= minX && x <= maxX
    }
}

/// One screen's usable area (without menu bar and Dock).
struct BuddyArea {
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double

    func contains(x: Double, y: Double) -> Bool {
        x >= minX && x <= maxX && y >= minY && y <= maxY
    }
}

struct BuddyWorld {
    var surfaces: [BuddySurface] = []
    var areas: [BuddyArea] = []
}

/// What the user is doing, sampled every frame.
struct BuddyInput {
    var pointerX: Double = 0
    var pointerY: Double = 0
    /// Seconds since the last keyboard or mouse input anywhere.
    var userIdleSeconds: Double = 0
    /// Seconds since the last key press anywhere.
    var keyIdleSeconds: Double = 1000
}

protocol BuddyRandomizing: AnyObject {
    /// A number in 0..<1.
    func next() -> Double
}
