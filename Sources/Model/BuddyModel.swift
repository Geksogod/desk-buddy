import Foundation

/// The buddy's day: focus sessions and breaks with their timers, sleeping while the user is away,
/// short remarks, today's numbers. Plain logic with no UI types. Time comes in through the commands,
/// changes go out as events.
final class BuddyModel {
    private(set) var mode = BuddyMode.idle
    private(set) var note: String?
    /// Time left in the focus session or break, in seconds. 0 when there is none.
    private(set) var remainingSeconds = 0

    private let _stats: BuddyStatsStoring
    private let _rules: BuddyRules
    private let _calendar: Calendar
    private var _handlers: [UUID: (BuddyEvent) -> Void] = [:]
    private var _publishedMode = BuddyMode.idle
    private var _sessionEnd: Date?
    private var _sessionMinutes = 0
    private var _pendingNote: String?
    private var _noteEnd = Date.distantPast
    private var _activeSince: Date?

    init(stats: BuddyStatsStoring, rules: BuddyRules, calendar: Calendar) {
        _stats = stats
        _rules = rules
        _calendar = calendar
    }

    // MARK: - Events

    func subscribe(_ handler: @escaping (BuddyEvent) -> Void) -> Subscription {
        let id = UUID()
        _handlers[id] = handler
        return Subscription { [weak self] in self?._handlers[id] = nil }
    }

    // MARK: - Commands

    @discardableResult
    func startFocus(minutes: Int, now: Date) -> Bool {
        guard minutes > 0 else { return false }
        begin(mode: BuddyMode.focus, minutes: minutes, now: now)
        refresh(now: now)
        return true
    }

    @discardableResult
    func startBreak(minutes: Int, now: Date) -> Bool {
        guard minutes > 0 else { return false }
        begin(mode: BuddyMode.rest, minutes: minutes, now: now)
        refresh(now: now)
        return true
    }

    /// Ends the focus session or break early. An unfinished focus session is not counted.
    @discardableResult
    func stopSession(now: Date) -> Bool {
        guard _sessionEnd != nil else { return false }
        _sessionEnd = nil
        mode = BuddyMode.idle
        say(nil, now: now)
        refresh(now: now)
        return true
    }

    /// The user clicked the buddy.
    func poke(now: Date) {
        if isAsleep() {
            mode = BuddyMode.idle
            say(BuddyNote.welcomeBack, now: now)
        } else if mode == BuddyMode.idle {
            say(BuddyNote.hello, now: now)
        }
        refresh(now: now)
    }

    /// The buddy tells today's numbers for a few seconds.
    @discardableResult
    func showProgress(now: Date) -> BuddyProgress {
        say(BuddyNote.progress, now: now)
        refresh(now: now)
        return todayProgress(now: now)
    }

    func todayProgress(now: Date) -> BuddyProgress {
        let day = dayKey(now)
        return BuddyProgress(sessions: _stats.sessions(onDay: day), minutes: _stats.minutes(onDay: day))
    }

    /// Called about once a second. `idleSeconds` is the time since the last keyboard or mouse input.
    func tick(now: Date, idleSeconds: TimeInterval) {
        if let end = _sessionEnd, now >= end { finishSession(now: now) }
        updateSleep(now: now, idleSeconds: idleSeconds)
        updateStretch(now: now, idleSeconds: idleSeconds)
        refresh(now: now)
    }

    // MARK: - Rules

    private func begin(mode newMode: String, minutes: Int, now: Date) {
        mode = newMode
        _sessionMinutes = minutes
        _sessionEnd = now.addingTimeInterval(TimeInterval(minutes) * _rules.secondsPerMinute)
        say(nil, now: now)
    }

    private func finishSession(now: Date) {
        if mode == BuddyMode.focus {
            _stats.addSession(minutes: _sessionMinutes, onDay: dayKey(now))
            let breakMinutes = _sessionMinutes > _rules.longFocusMinutes ? _rules.longBreakMinutes : _rules.shortBreakMinutes
            begin(mode: BuddyMode.rest, minutes: breakMinutes, now: now)
            say(BuddyNote.focusDone, now: now)
            emit(BuddyEventKind.focusFinished)
        } else {
            _sessionEnd = nil
            mode = BuddyMode.idle
            say(BuddyNote.breakDone, now: now)
            emit(BuddyEventKind.breakFinished)
        }
    }

    /// Only an idle buddy sleeps: during a focus session or a break the user may just be reading.
    private func updateSleep(now: Date, idleSeconds: TimeInterval) {
        if isAsleep() {
            if idleSeconds < _rules.sleepAfterIdleSeconds {
                mode = BuddyMode.idle
                say(BuddyNote.welcomeBack, now: now)
            } else if idleSeconds >= _rules.deepSleepAfterIdleSeconds {
                mode = BuddyMode.deepAsleep
            }
        } else if mode == BuddyMode.idle, idleSeconds >= _rules.sleepAfterIdleSeconds {
            mode = idleSeconds >= _rules.deepSleepAfterIdleSeconds ? BuddyMode.deepAsleep : BuddyMode.asleep
            say(nil, now: now)
        }
    }

    /// Sessions bring their own breaks, so the clock for the nudge runs only outside them.
    private func updateStretch(now: Date, idleSeconds: TimeInterval) {
        guard mode == BuddyMode.idle, idleSeconds < _rules.pauseSeconds else {
            _activeSince = nil
            return
        }
        guard let since = _activeSince else {
            _activeSince = now
            return
        }
        if now.timeIntervalSince(since) >= _rules.stretchAfterActiveSeconds {
            _activeSince = now
            say(BuddyNote.stretch, now: now)
            emit(BuddyEventKind.stretchSuggested)
        }
    }

    private func isAsleep() -> Bool {
        mode == BuddyMode.asleep || mode == BuddyMode.deepAsleep
    }

    private func say(_ newNote: String?, now: Date) {
        _pendingNote = newNote
        _noteEnd = newNote == nil ? Date.distantPast : now.addingTimeInterval(_rules.noteSeconds)
    }

    /// Recomputes what is shown and reports a change once.
    private func refresh(now: Date) {
        let newNote = now < _noteEnd ? _pendingNote : nil
        let newRemaining = _sessionEnd.map { max(0, Int($0.timeIntervalSince(now).rounded(.up))) } ?? 0
        guard newNote != note || newRemaining != remainingSeconds || mode != _publishedMode else { return }
        note = newNote
        remainingSeconds = newRemaining
        _publishedMode = mode
        emit(BuddyEventKind.changed)
    }

    private func emit(_ kind: String) {
        let event = BuddyEvent(kind: kind)
        for handler in Array(_handlers.values) { handler(event) }
    }

    private func dayKey(_ date: Date) -> String {
        let parts = _calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
