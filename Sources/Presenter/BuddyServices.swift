import CoreGraphics
import Foundation

@MainActor
protocol Ticking: AnyObject {
    func start(_ onTick: @escaping () -> Void)
    func stop()
}

protocol BuddySettingsStoring: AnyObject {
    /// Height of the character in points.
    var bodyHeight: Int { get set }
    var isSoundOn: Bool { get set }
    var isVisible: Bool { get set }
    var isRoaming: Bool { get set }
    /// The outfit it wears (`BuddySkin`).
    var skin: String { get set }
    /// Where the buddy stood last time, in screen points; nil on the first start.
    var lastPlace: (x: Double, y: Double)? { get set }
    /// The last meal eaten, as "yyyy-mm-dd meal" (`BuddyMealClock`); nil before the first.
    var lastMeal: String? { get set }
}

/// What the buddy keeps from one launch to the next: each outfit's finds in its backpack, and the day of the last
/// evening concert.
protocol BuddyLifeStoring: AnyObject {
    /// Trinket ids, oldest first.
    func finds(skin: String) -> [String]
    func addFind(_ id: String, skin: String)
    /// The day ("yyyy-mm-dd") of the last evening concert.
    var lastConcert: String? { get set }
}

/// Renders a painting from its plan.
protocol BuddyPaintingRendering: AnyObject {
    func image(for plan: BuddyPaintingPlan, size: CGSize) -> CGImage?
}

/// The buddy's finished paintings, kept as pictures in a folder.
@MainActor
protocol BuddyGalleryKeeping: AnyObject {
    /// Saves a finished painting; the file, or nil when it could not.
    @discardableResult
    func save(_ plan: BuddyPaintingPlan) -> URL?
    var folder: URL { get }
    var hasPaintings: Bool { get }
}

@MainActor
protocol LoginItemControlling: AnyObject {
    var isEnabled: Bool { get }
    /// Returns false when macOS refused the change.
    func setEnabled(_ isEnabled: Bool) -> Bool
}

@MainActor
protocol ChimePlaying: AnyObject {
    func play()
}

/// The screens and the window tops the buddy can stand on.
@MainActor
protocol BuddyWorldSensing: AnyObject {
    func world(bodyHeight: Double) -> BuddyWorld
    /// The top edge of one window right now; nil when it is gone or hidden.
    func windowTop(_ number: Int) -> (minX: Double, maxX: Double, y: Double)?
}

/// Pointer position and how recently the user typed or moved.
@MainActor
protocol BuddyInputSensing: AnyObject {
    func sample() -> BuddyInput
}

/// Clicks anywhere on the screen, outside the buddy.
@MainActor
protocol BuddyClickWatching: AnyObject {
    func start(_ onClick: @escaping (Double, Double) -> Void)
    func stop()
}

/// Opens files in their apps and shows them in Finder.
@MainActor
protocol FileOpening: AnyObject {
    func open(_ items: [URL])
    func reveal(_ items: [URL])
}

/// The weather where the user is. Calls back once it is known, and again each time it is checked.
@MainActor
protocol BuddyWeatherSensing: AnyObject {
    func start(_ onChange: @escaping (BuddyWeather) -> Void)
    func stop()
}
