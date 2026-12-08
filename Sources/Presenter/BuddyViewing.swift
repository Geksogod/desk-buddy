import CoreGraphics
import Foundation

/// Menu commands. Some carry a number (minutes, size in points).
struct BuddyCommand {
    static let openItems = "openItems"
    static let revealItems = "revealItems"
    static let letGo = "letGo"
    static let focus = "focus"
    static let rest = "break"
    static let stop = "stop"
    static let progress = "progress"
    static let workout = "workout"
    static let jump = "jump"
    static let roam = "roam"
    static let size = "size"
    /// The value is the index of the outfit in `BuddySkin.all`.
    static let skin = "skin"
    static let sound = "sound"
    static let loginItem = "loginItem"
    static let toggleVisible = "toggleVisible"
    /// Opens the folder of its paintings.
    static let gallery = "gallery"
    static let quit = "quit"

    private init() {}
}

struct BuddyMenuEntry {
    let title: String
    let command: String
    let value: Int
    let isChecked: Bool
    let isSeparator: Bool
    let children: [BuddyMenuEntry]

    static func item(_ title: String, command: String, value: Int = 0, isChecked: Bool = false) -> BuddyMenuEntry {
        BuddyMenuEntry(title: title, command: command, value: value, isChecked: isChecked, isSeparator: false, children: [])
    }

    static func group(_ title: String, children: [BuddyMenuEntry]) -> BuddyMenuEntry {
        BuddyMenuEntry(title: title, command: "", value: 0, isChecked: false, isSeparator: false, children: children)
    }

    static func separator() -> BuddyMenuEntry {
        BuddyMenuEntry(title: "", command: "", value: 0, isChecked: false, isSeparator: true, children: [])
    }
}

/// Anything that can show the buddy's menu: the buddy itself, the menu-bar icon.
@MainActor
protocol BuddyMenuHosting: AnyObject {
    /// Asked for the entries each time the menu opens.
    var menuProvider: (() -> [BuddyMenuEntry])? { get set }
    var onCommand: ((String, Int) -> Void)? { get set }
}

/// The buddy on screen. Passive: it shows the body it is given and reports the pointer.
@MainActor
protocol BuddyViewing: BuddyMenuHosting {
    /// Called once per displayed frame with the time since the previous one, in seconds.
    var onFrame: ((Double) -> Void)? { get set }
    var onClick: (() -> Void)? { get set }
    /// The pointer picked the buddy up at this point (screen points) / let it go. The answer is false when the buddy
    /// will not be picked up (it hopped out of the way): the drag then does nothing.
    var onGrab: ((Double, Double) -> Bool)? { get set }
    var onRelease: (() -> Void)? { get set }
    /// The pointer came over the buddy or left it.
    var onHover: ((Bool) -> Void)? { get set }
    /// Files are being dragged over the buddy (true), or went away (false).
    var onOffer: ((Bool) -> Void)? { get set }
    /// Files were dropped on the buddy.
    var onReceive: (([URL]) -> Void)? { get set }
    /// The user started dragging the held files out of the buddy's arms.
    var onHandOverBegan: (() -> Void)? { get set }
    /// That drag ended: true when it was dropped somewhere that took the files.
    var onHandOverEnded: ((Bool) -> Void)? { get set }

    func render(body: BuddyBody, events: [BuddyBodyEvent], dt: Double)
    /// The files to show in the buddy's arms (the body's `holding` says when). Empty when it holds nothing.
    func setHeldItems(_ items: [URL])
    func showBubble(_ text: String?)
    /// Height of the character in points.
    func setBodyHeight(_ points: CGFloat)
    /// Dresses the buddy in an outfit (`BuddySkin`). `animated` changes it with a little puff of magic.
    func setSkin(_ skin: String, animated: Bool)
    func setVisible(_ isVisible: Bool)
    /// The picture the buddy is about to paint: its easel gets a blank canvas for it.
    func startPainting(_ plan: BuddyPaintingPlan)
}
