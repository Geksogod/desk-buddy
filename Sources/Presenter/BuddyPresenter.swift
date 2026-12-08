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
    private let _onQuit: () -> Void
    private let _sizes: [(title: String, height: Int)] = [("Small", 110), ("Medium", 150), ("Large", 200)]
    private let _skinTitles: [String: String] = [BuddySkin.classic: "Classic", BuddySkin.forestFairy: "Forest Fairy",
                                                   BuddySkin.bellplume: "Bellplume",
                                                   BuddySkin.dragonPrince: "Dragon Prince"]
    private var _subscription: Subscription?
    private var _worldAge: Double = 0
    /// A remark shown under the buddy for a moment: what it just caught, the weather turning.
    private var _caption: (text: String, until: Date)?
    private var _weather: BuddyWeather?
    private var _ticks = 0
    private lazy var _meals = BuddyMealClock(lastEaten: _settings.lastMeal)

    init(model: BuddyModel, brain: BuddyBrain, view: BuddyViewing, menuHosts: [BuddyMenuHosting],
         input: BuddyInputSensing, world: BuddyWorldSensing, clicks: BuddyClickWatching, ticker: Ticking,
         settings: BuddySettingsStoring, loginItem: LoginItemControlling, chime: ChimePlaying, files: FileOpening,
         weather: BuddyWeatherSensing, dayMood: BuddyDayMood, onQuit: @escaping () -> Void) {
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
        _onQuit = onQuit
    }

    /// Wires everything and puts the buddy where it stood last time.
    func prepare() {
        _view.onFrame = { [weak self] dt in self?.frame(dt) }
        _view.onClick = { [weak self] in self?.clicked() }
        _view.onGrab = { [weak self] x, y in self?._brain.grab(pointerX: x, pointerY: y) }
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
        if let window = _brain.standingWindow {
            _brain.moveStandingWindow(to: _world.windowTop(window))
        }
        _worldAge += dt
        if _worldAge >= 0.25 {
            _worldAge = 0
            _brain.updateWorld(_world.world(bodyHeight: Double(_settings.bodyHeight)))
        }
        _brain.advance(dt: dt, input: _input.sample())
        _view.render(body: _brain.body, events: _brain.drainEvents(), dt: dt)
        if let caption = _caption, caption.until <= Date() {
            _caption = nil
            _view.showBubble(bubbleText())
        }
    }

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
    }

    /// At meal times on the user's clock the buddy eats, as soon as it is free to.
    private func serveMeal(at now: Date) {
        guard _settings.isVisible, let meal = _meals.due(at: now), _brain.eat(meal) else { return }
        _meals.markEaten(meal, at: now)
        _settings.lastMeal = _meals.lastEaten
        if let food = _brain.lastFood { showCaption("\(meal.name.capitalized): \(food.name)", seconds: 5) }
    }

    // MARK: - Weather

    private func weatherChanged(_ weather: BuddyWeather) {
        let previous = _weather
        _weather = weather
        _brain.setMood(_dayMood.mood(at: Date(), weather: weather))
        guard weather.isWet, previous?.sky != weather.sky, let words = wetWords(weather.sky) else { return }
        showCaption(words, seconds: 4)
    }

    private func wetWords(_ sky: String) -> String? {
        if sky == BuddySky.rain { return "It's raining outside" }
        if sky == BuddySky.snow { return "It's snowing outside!" }
        if sky == BuddySky.storm { return "Thunderstorm outside" }
        return nil
    }

    /// "14°, rainy", in the user's units; nil until the weather is known.
    private func weatherText() -> String? {
        guard let weather = _weather else { return nil }
        let formatter = MeasurementFormatter()
        formatter.unitStyle = .short
        formatter.numberFormatter.maximumFractionDigits = 0
        let temperature = formatter.string(from: Measurement(value: weather.celsius, unit: UnitTemperature.celsius))
        let hour = Calendar.current.component(.hour, from: Date())
        let words: [String: String] = [
            BuddySky.clear: hour >= 7 && hour < 20 ? "sunny" : "clear", BuddySky.cloudy: "cloudy", BuddySky.fog: "foggy",
            BuddySky.rain: "rainy", BuddySky.snow: "snowy", BuddySky.storm: "stormy",
        ]
        return "\(temperature), \(words[weather.sky] ?? "outside")"
    }

    private func showCaption(_ text: String, seconds: TimeInterval) {
        _caption = (text, Date().addingTimeInterval(seconds))
        _view.showBubble(bubbleText())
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
        showCaption(heldItemsName(), seconds: 2.5)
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

    private func bubbleText() -> String? {
        if let caption = _caption, caption.until > Date() { return caption.text }
        if let note = _model.note { return text(forNote: note) }
        if _model.mode == BuddyMode.focus { return clock(_model.remainingSeconds) }
        if _model.mode == BuddyMode.rest { return "Break \(clock(_model.remainingSeconds))" }
        return nil
    }

    private func text(forNote note: String) -> String? {
        if note == BuddyNote.hello { return nil }
        if note == BuddyNote.focusDone { return "Done! Break time" }
        if note == BuddyNote.breakDone { return "Break is over" }
        if note == BuddyNote.welcomeBack { return welcomeText() }
        if note == BuddyNote.progress { return progressText() }
        if note == BuddyNote.stretch { return "Time to stretch?" }
        return nil
    }

    private func welcomeText() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        let greeting = hour >= 5 && hour < 11 ? "Good morning!" : (hour >= 18 && hour < 23 ? "Good evening!" : "Welcome back!")
        return weatherText().map { "\(greeting) \($0)" } ?? greeting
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
