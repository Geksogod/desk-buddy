import Foundation

/// What the buddy is busy with. The stage turns it into movement.
struct BuddyMode {
    static let idle = "idle"
    static let focus = "focus"
    static let rest = "break"
    /// The user has been away for a while: a light nap.
    static let asleep = "asleep"
    /// The user has been away for long: lying down, fast asleep.
    static let deepAsleep = "deepAsleep"

    private init() {}
}

/// What the buddy's body is doing. The view has one animation clip per action.
struct BuddyAction {
    static let stand = "stand"
    static let walk = "walk"
    static let sit = "sit"
    static let work = "work"
    static let workout = "workout"
    static let nap = "nap"
    static let deepSleep = "deepSleep"
    static let celebrate = "celebrate"
    static let greet = "greet"
    static let hopPrep = "hopPrep"
    static let hopAir = "hopAir"
    static let land = "land"
    static let held = "held"
    static let fall = "fall"
    static let yawn = "yawn"
    static let startle = "startle"
    static let think = "think"
    static let dance = "dance"

    private init() {}
}

/// A short remark the buddy makes. The presenter turns the id into words.
struct BuddyNote {
    static let hello = "hello"
    static let focusDone = "focusDone"
    static let breakDone = "breakDone"
    static let welcomeBack = "welcomeBack"
    static let progress = "progress"
    static let stretch = "stretch"

    private init() {}
}

struct BuddyEventKind {
    /// Mode, mood, note or remaining time changed.
    static let changed = "changed"
    static let focusFinished = "focusFinished"
    static let breakFinished = "breakFinished"
    /// The user has been at the computer for a long time without a pause.
    static let stretchSuggested = "stretchSuggested"

    private init() {}
}

struct BuddyEvent {
    let kind: String
}

struct BuddyProgress {
    let sessions: Int
    let minutes: Int
}

/// Timings of the buddy's behaviour.
struct BuddyRules {
    /// 60 in the app. The self-test lowers it so a "25 minute" session ends in seconds.
    var secondsPerMinute: TimeInterval = 60
    /// No keyboard or mouse input for this long, and the buddy naps.
    var sleepAfterIdleSeconds: TimeInterval = 300
    /// Still no input after this long, and it lies down for a deep sleep.
    var deepSleepAfterIdleSeconds: TimeInterval = 1200
    /// This long at the computer without a pause, outside focus sessions, and the buddy suggests a stretch.
    var stretchAfterActiveSeconds: TimeInterval = 3000
    /// A gap in input at least this long counts as a pause.
    var pauseSeconds: TimeInterval = 180
    /// How long a remark stays under the buddy.
    var noteSeconds: TimeInterval = 5
    var shortBreakMinutes = 5
    var longBreakMinutes = 10
    /// A focus session longer than this is followed by the long break.
    var longFocusMinutes = 30
}

/// Keeps the count of finished focus sessions per day ("2026-11-30").
protocol BuddyStatsStoring: AnyObject {
    func sessions(onDay day: String) -> Int
    func minutes(onDay day: String) -> Int
    func addSession(minutes: Int, onDay day: String)
}
