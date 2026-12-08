import CoreGraphics
import Foundation

/// Runs the buddy: feeds the brain with the world and the user's input every frame, hands the body to the view,
/// turns the focus timer's news into behaviour, and the pointer and menu into commands.
@MainActor
final class BuddyPresenter {
    private let _model: BuddyModel
    private let _brain: BuddyBrain
    private let _view: BuddyViewing
    private let _menuHosts: [BuddyMenuHosting]
    private let _input: BuddyInputSensing
    private let _world: BuddyWorldSensing
    private let _clicks: BuddyClickWatching
    private let _ticker: Ticking
    private let _settings: BuddySettingsStoring
    private let _loginItem: LoginItemControlling
    private let _chime: ChimePlaying
    private let _files: FileOpening
    private let _weatherSource: BuddyWeatherSensing
    private let _dayMood: BuddyDayMood
    private let _life: BuddyLifeStoring
    private let _gallery: BuddyGalleryKeeping
    private let _planner: BuddyPaintingPlanner
    private let _onQuit: () -> Void
    private let _sizes: [(title: String, height: Int)] = [("Small", 110), ("Medium", 150), ("Large", 200)]
    private let _skinTitles: [String: String] = [BuddySkin.classic: "Classic", BuddySkin.forestFairy: "Forest Fairy",
                                                   BuddySkin.bellplume: "Bellplume",
                                                   BuddySkin.dragonPrince: "Dragon Prince"]
    private var _subscription: Subscription?
    private var _worldAge: Double = 0
    private var _weather: BuddyWeather?
    private var _ticks = 0
    private lazy var _meals = BuddyMealClock(lastEaten: _settings.lastMeal)
    /// The picture on the easel.
    private var _painting: BuddyPaintingPlan?

    init(model: BuddyModel, brain: BuddyBrain, view: BuddyViewing, menuHosts: [BuddyMenuHosting],
         input: BuddyInputSensing, world: BuddyWorldSensing, clicks: BuddyClickWatching, ticker: Ticking,
         settings: BuddySettingsStoring, loginItem: LoginItemControlling, chime: ChimePlaying, files: FileOpening,
         weather: BuddyWeatherSensing, dayMood: BuddyDayMood, life: BuddyLifeStoring,
         gallery: BuddyGalleryKeeping, planner: BuddyPaintingPlanner, onQuit: @escaping () -> Void) {
        _model = model
        _brain = brain
        _view = view
        _menuHosts = menuHosts
        _input = input
        _world = world
        _clicks = clicks
        _ticker = ticker
        _settings = settings
        _loginItem = loginItem
        _chime = chime
        _files = files
        _weatherSource = weather
        _dayMood = dayMood
        _life = life
        _gallery = gallery
        _planner = planner
        _onQuit = onQuit
    }

    /// Wires everything and puts the buddy where it stood last time.
    func prepare() {
        _view.onFrame = { [weak self] dt in self?.frame(dt) }
        _view.onClick = { [weak self] in self?.clicked() }
        _view.onGrab = { [weak self] x, y in self?._brain.grab(pointerX: x, pointerY: y) ?? false }
        _view.onRelease = { [weak self] in self?._brain.release() }
        _view.onHover = { [weak self] hovered in self?._brain.setHovered(hovered) }
        _view.onOffer = { [weak self] isOffered in self?._brain.offer(isOffered) }
        _view.onReceive = { [weak self] items in self?.received(items) }
        _view.onHandOverBegan = { [weak self] in self?._brain.startHandingOver() }
        _view.onHandOverEnded = { [weak self] isTaken in self?.handedOver(isTaken: isTaken) }
        for host in _menuHosts {
            host.menuProvider = { [weak self] in self?.menuEntries() ?? [] }
            host.onCommand = { [weak self] command, value in self?.perform(command, value: value) }
        }
        _subscription = _model.subscribe { [weak self] event in self?.handle(event) }
        applyBodyHeight(_settings.bodyHeight)
        applySkin(_settings.skin, animated: false)
        _brain.isRoaming = _settings.isRoaming
        _brain.setMood(_dayMood.mood(at: Date(), weather: nil))
        _brain.updateWorld(_world.world(bodyHeight: Double(_settings.bodyHeight)))
        _brain.collection = _life.finds(skin: _settings.skin)
        if let place = _settings.lastPlace {
            _brain.place(x: place.x, y: place.y)
        } else {
            _brain.placeAtDefault()
        }
        _view.render(body: _brain.body, events: [], dt: 1.0 / 60)
    }

    func start() {
        _view.setVisible(_settings.isVisible)
        _ticker.start { [weak self] in self?.tick() }
        _clicks.start { [weak self] x, y in self?._brain.noticeClick(x: x, y: y) }
        _weatherSource.start { [weak self] weather in self?.weatherChanged(weather) }
        if _settings.isVisible { _brain.greet() }
    }

    func dispose() {
        _settings.lastPlace = (_brain.body.x, _brain.body.y)
        _ticker.stop()
        _clicks.stop()
        _weatherSource.stop()
        _subscription?.cancel()
        _subscription = nil
        _view.onFrame = nil
        _view.onClick = nil
        _view.onGrab = nil
        _view.onRelease = nil
        _view.onHover = nil
        _view.onOffer = nil
        _view.onReceive = nil
        _view.onHandOverBegan = nil
        _view.onHandOverEnded = nil
        for host in _menuHosts {
            host.menuProvider = nil
            host.onCommand = nil
        }
    }

    // MARK: - Every frame

    private func frame(_ dt: Double) {
        _clock += dt
        followStandingWindow(dt)
        _worldAge += dt
        // Asking the window server about every window is costly: four times a second while the buddy is on the move,
        // less than twice a second while it stays put.
        let isStill = _brain.state == BuddyMotionState.grounded && abs(_brain.body.velocityX) < 1
        if _worldAge >= (isStill ? 0.6 : 0.25) {
            _worldAge = 0
            _brain.updateWorld(_world.world(bodyHeight: Double(_settings.bodyHeight)))
        }
        _brain.advance(dt: dt, input: _input.sample())
        let events = _brain.drainEvents()
        handleLife(events)
        _view.render(body: _brain.body, events: events, dt: dt)
    }

    /// The window it stands on: asked about every frame while it moves (so the buddy rides along smoothly), and only
    /// a few times a second while it is still. Each question is a round trip to the window server.
    private func followStandingWindow(_ dt: Double) {
        guard let window = _brain.standingWindow else {
            _polledWindow = nil
            return
        }
        _windowPollAge += dt
        let isMoving = _clock - _windowMovedAt < 0.6
        guard window != _polledWindow || isMoving || _windowPollAge >= 0.08 else { return }
        _windowPollAge = 0
        let top = _world.windowTop(window)
        if window != _polledWindow || top.map({ $0.minX != _polledTop?.minX || $0.y != _polledTop?.y || $0.maxX != _polledTop?.maxX }) ?? true {
            if window == _polledWindow { _windowMovedAt = _clock }
        }
        _polledWindow = window
        _polledTop = top
        _brain.moveStandingWindow(to: top)
    }

    private var _clock: Double = 0
    private var _polledWindow: Int?
    private var _polledTop: (minX: Double, maxX: Double, y: Double)?
    private var _windowPollAge: Double = 0
    private var _windowMovedAt: Double = -10

    private func tick() {
        let now = Date()
        _model.tick(now: now, idleSeconds: _input.sample().userIdleSeconds)
        _brain.setMood(_dayMood.mood(at: now, weather: _weather))
        _ticks += 1
        // Remember the place now and then too, not only on quit: a forced restart then starts it where it was.
        if _ticks % 15 == 0, _brain.state == BuddyMotionState.grounded {
            _settings.lastPlace = (_brain.body.x, _brain.body.y)
        }
        serveMeal(at: now)
        _brain.wants.setLevel(BuddyNeed.hunger, _meals.hunger(at: now))
        serveConcert(at: now)
    }

    // MARK: - Its life: thoughts, finds, projects

    private func handleLife(_ events: [BuddyBodyEvent]) {
        for event in events {
            switch event.kind {
            case BuddyBodyEventKind.stash:
                stash(event.name)
            case BuddyBodyEventKind.project:
                startedProject(event.name)
            case BuddyBodyEventKind.projectEnded:
                endedProject(event.name, isDone: event.amount > 0.5)
            default:
                break
            }
        }
    }

    /// A find goes into the backpack, and stays there.
    private func stash(_ id: String) {
        let skin = _settings.skin
        _life.addFind(id, skin: skin)
        _brain.collection = _life.finds(skin: skin)
        let count = _brain.collection.count
        // A round number in the backpack: worth a little celebration.
        if [1, 5, 10, 25, 50, 100].contains(count) || count % 50 == 0 { _brain.celebrate() }
    }

    private func startedProject(_ project: String) {
        if project == BuddyProject.paint {
            let plan = _planner.plan(skin: _settings.skin, hour: Calendar.current.component(.hour, from: Date()),
                                     sky: _weather?.sky ?? BuddySky.clear, finds: _brain.collection, food: _brain.lastFood?.id)
            _painting = plan
            _view.startPainting(plan)
        }
    }

    /// A finished painting goes into the gallery.
    private func endedProject(_ project: String, isDone: Bool) {
        guard isDone, project == BuddyProject.paint, let plan = _painting else { return }
        _painting = nil
        _gallery.save(plan)
    }

    /// Bellplume gives a concert every evening.
    private func serveConcert(at now: Date) {
        guard _settings.isVisible, _settings.skin == BuddySkin.bellplume else { return }
        let hour = Calendar.current.component(.hour, from: now)
        guard hour >= 18, hour < 21, _life.lastConcert != dayKey(now), _brain.perform(BuddyProject.concert) else { return }
        _life.lastConcert = dayKey(now)
    }

    private func dayKey(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// At meal times on the user's clock the buddy eats, as soon as it is free to.
    private func serveMeal(at now: Date) {
        guard _settings.isVisible, let meal = _meals.due(at: now), _brain.eat(meal) else { return }
        _meals.markEaten(meal, at: now)
        _settings.lastMeal = _meals.lastEaten
    }

    // MARK: - Weather

    private func weatherChanged(_ weather: BuddyWeather) {
        _weather = weather
        _brain.setMood(_dayMood.mood(at: Date(), weather: weather))
    }

    // MARK: - Model

    private func handle(_ event: BuddyEvent) {
        if event.kind == BuddyEventKind.changed {
            _brain.setMode(_model.mode)
            _view.showBubble(bubbleText())
        } else if event.kind == BuddyEventKind.focusFinished {
            _brain.celebrate()
            if _settings.isSoundOn { _chime.play() }
        } else if event.kind == BuddyEventKind.breakFinished {
            _brain.greet()
            if _settings.isSoundOn { _chime.play() }
        } else if event.kind == BuddyEventKind.stretchSuggested {
            _brain.suggestStretch()
        }
    }

    private func clicked() {
        _model.poke(now: Date())
        _brain.click()
    }

    // MARK: - Held files

    private func received(_ items: [URL]) {
        _model.poke(now: Date())
        _brain.take(items)
        _view.setHeldItems(_brain.heldItems)
    }

    private func handedOver(isTaken: Bool) {
        _brain.endHandingOver(isTaken: isTaken)
        if isTaken { _view.setHeldItems([]) }
    }

    private func letGo() {
        _brain.letGo()
        _view.setHeldItems([])
    }

    /// "report.pdf", or "3 files".
    private func heldItemsName() -> String {
        let items = _brain.heldItems
        guard items.count == 1, let item = items.first else { return "\(items.count) files" }
        let name = FileManager.default.displayName(atPath: item.path)
        return name.count > 32 ? String(name.prefix(31)) + "…" : name
    }

    /// It says nothing: the only words under it are the ones you ask for (the timer, today's numbers).
    private func bubbleText() -> String? {
        if _model.note == BuddyNote.progress { return progressText() }
        if _model.mode == BuddyMode.focus { return clock(_model.remainingSeconds) }
        if _model.mode == BuddyMode.rest { return "Break \(clock(_model.remainingSeconds))" }
        return nil
    }

    private func progressText() -> String {
        let progress = _model.todayProgress(now: Date())
        guard progress.sessions > 0 else { return "No focus sessions today yet" }
        let sessions = progress.sessions == 1 ? "1 session" : "\(progress.sessions) sessions"
        return "Today: \(sessions) · \(progress.minutes) min"
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func applySkin(_ skin: String, animated: Bool) {
        _view.setSkin(skin, animated: animated)
        _brain.skin = skin
        _brain.collection = _life.finds(skin: skin)
    }

    private func applyBodyHeight(_ points: Int) {
        _view.setBodyHeight(CGFloat(points))
        _brain.setBodyHeight(Double(points))
    }

    // MARK: - Menu

    private func menuEntries() -> [BuddyMenuEntry] {
        var entries: [BuddyMenuEntry] = []
        if !_brain.heldItems.isEmpty {
            let count = _brain.heldItems.count
            entries.append(.item(count == 1 ? "Open \u{201C}\(heldItemsName())\u{201D}" : "Open \(count) Files", command: BuddyCommand.openItems))
            entries.append(.item("Show in Finder", command: BuddyCommand.revealItems))
            entries.append(.item(count == 1 ? "Let Go of It" : "Let Go of Them", command: BuddyCommand.letGo))
            entries.append(.separator())
        }
        if _model.mode == BuddyMode.focus {
            entries.append(.item("Stop Focus", command: BuddyCommand.stop))
            entries.append(.separator())
        } else if _model.mode == BuddyMode.rest {
            entries.append(.item("End Break", command: BuddyCommand.stop))
            entries.append(.separator())
        }
        entries.append(.item("Focus for 25 Minutes", command: BuddyCommand.focus, value: 25))
        entries.append(.item("Focus for 50 Minutes", command: BuddyCommand.focus, value: 50))
        entries.append(.item("Take a 5-Minute Break", command: BuddyCommand.rest, value: 5))
        entries.append(.item("Today's Progress", command: BuddyCommand.progress))
        entries.append(.separator())
        entries.append(.item("Work Out", command: BuddyCommand.workout))
        if _brain.canJumpToOtherScreen {
            entries.append(.item("Jump to the Other Screen", command: BuddyCommand.jump))
        }
        entries.append(.item("Roam Around", command: BuddyCommand.roam, isChecked: _settings.isRoaming))
        if _gallery.hasPaintings { entries.append(.item("Open Gallery", command: BuddyCommand.gallery)) }
        entries.append(.separator())
        entries.append(.group("Size", children: _sizes.map {
            .item($0.title, command: BuddyCommand.size, value: $0.height, isChecked: $0.height == _settings.bodyHeight)
        }))
        entries.append(.group("Skin", children: BuddySkin.all.enumerated().map { index, skin in
            .item(_skinTitles[skin] ?? skin, command: BuddyCommand.skin, value: index, isChecked: skin == _settings.skin)
        }))
        entries.append(.item("Sound", command: BuddyCommand.sound, isChecked: _settings.isSoundOn))
        entries.append(.item("Launch at Login", command: BuddyCommand.loginItem, isChecked: _loginItem.isEnabled))
        entries.append(.separator())
        entries.append(.item(_settings.isVisible ? "Hide Buddy" : "Show Buddy", command: BuddyCommand.toggleVisible))
        entries.append(.item("Quit Desk Buddy", command: BuddyCommand.quit))
        return entries
    }

    private func perform(_ command: String, value: Int) {
        let now = Date()
        if command == BuddyCommand.openItems {
            _files.open(_brain.heldItems)
        } else if command == BuddyCommand.revealItems {
            _files.reveal(_brain.heldItems)
        } else if command == BuddyCommand.letGo {
            letGo()
        } else if command == BuddyCommand.focus {
            _model.startFocus(minutes: value, now: now)
        } else if command == BuddyCommand.rest {
            _model.startBreak(minutes: value, now: now)
        } else if command == BuddyCommand.stop {
            _model.stopSession(now: now)
        } else if command == BuddyCommand.progress {
            _model.showProgress(now: now)
            _brain.greet()
        } else if command == BuddyCommand.workout {
            _brain.workOut(seconds: 27)
        } else if command == BuddyCommand.jump {
            _brain.jumpToOtherScreen()
        } else if command == BuddyCommand.roam {
            _settings.isRoaming = !_settings.isRoaming
            _brain.isRoaming = _settings.isRoaming
        } else if command == BuddyCommand.gallery {
            _files.open([_gallery.folder])
        } else if command == BuddyCommand.size {
            _settings.bodyHeight = value
            applyBodyHeight(value)
        } else if command == BuddyCommand.skin {
            guard let skin = BuddySkin.all[safe: value], skin != _settings.skin else { return }
            _settings.skin = skin
            applySkin(skin, animated: _settings.isVisible)
            _brain.greet()
        } else if command == BuddyCommand.sound {
            _settings.isSoundOn = !_settings.isSoundOn
        } else if command == BuddyCommand.loginItem {
            if !_loginItem.setEnabled(!_loginItem.isEnabled) {
                _view.showBubble("Could not change Launch at Login")
            }
        } else if command == BuddyCommand.toggleVisible {
            _settings.isVisible = !_settings.isVisible
            _view.setVisible(_settings.isVisible)
        } else if command == BuddyCommand.quit {
            _onQuit()
        }
    }
}
