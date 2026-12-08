import AppKit

/// Composition root: creates the model, the brain, the 3D figure and its view, the services and the presenter,
/// wires them and owns their lifetime.
@MainActor
final class AppCoordinator: NSObject, NSApplicationDelegate {
    private var _presenter: BuddyPresenter?
    private var _panel: BuddyPanel?
    private var _statusItemView: BuddyStatusItemView?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let environment = ProcessInfo.processInfo.environment
        if let directory = environment["DB_SCENE_OUT"] {
            BuddyScenarioProbe().run(directory: directory, scene: environment["DB_SCENE"] ?? "tour", environment: environment)
            NSApp.terminate(nil)
            return
        }
        guard let resources = Bundle.main.resourceURL?.appendingPathComponent("Buddy"),
              let assets = try? BuddyAssets(directory: resources) else {
            NSLog("Desk Buddy: the character assets are missing")
            NSApp.terminate(nil)
            return
        }
        let defaults = UserDefaults.standard
        var rules = BuddyRules()
        if let secondsPerMinute = environment["DB_SECONDS_PER_MINUTE"].flatMap(Double.init) {
            rules.secondsPerMinute = secondsPerMinute
        }
        let model = BuddyModel(stats: DefaultsStatsStore(defaults: defaults), rules: rules, calendar: .current)
        let brain = BuddyBrain(random: SystemRandom())
        if let pace = environment["DB_LIFE_PACE"].flatMap(Double.init) {
            // A demo: its wants build up this many times faster and its projects are as much shorter.
            brain.pace = pace
        }

        let materials = BuddyMatcapMaterials(assets: assets)
        let figure = BuddyFigure(assets: assets, materials: materials)
        let stage = BuddyFigureStage(figure: figure)
        let heldItem = BuddyHeldItem(parent: figure.node)
        let rig = BuddyFigureRig(figure: figure, shadow: stage.shadow, heldItem: heldItem)
        let effects = BuddyEffects(figure: figure, parent: stage.scene.rootNode)
        let kinematics = BuddyKinematics(torsoPivot: figure.pivots["torso"] ?? .zero, headPivot: figure.pivots["head"] ?? .zero)
        let painter = BuddyCanvasPainter()
        let props = BuddyProjectProps(figure: figure, painter: painter)
        let poser = BuddyPoser(rig: rig, effects: effects, kinematics: kinematics, gestures: BuddyGestureLibrary().gestures(),
                               props: props, onAffection: { materials.setBlush($0) })
        let view = BuddyStageView(stage: stage, poser: poser, menuRenderer: BuddyMenuRenderer(), heldItem: heldItem,
                                  pictures: BuddyItemPictures())
        let panel = BuddyPanel(contentView: view)
        let statusItemView = BuddyStatusItemView(menuRenderer: BuddyMenuRenderer())

        let presenter = BuddyPresenter(model: model, brain: brain, view: view, menuHosts: [view, statusItemView],
                                       input: DesktopInput(), world: DesktopWorld(), clicks: DesktopClickWatcher(),
                                       ticker: SecondTicker(), settings: DefaultsSettingsStore(defaults: defaults),
                                       loginItem: LoginItemService(), chime: SystemChime(), files: WorkspaceFiles(),
                                       weather: weatherSource(environment), dayMood: BuddyDayMood(calendar: .current),
                                       life: DefaultsLifeStore(defaults: defaults),
                                       gallery: PaintingGallery(renderer: painter), planner: BuddyPaintingPlanner(random: SystemRandom()),
                                       onQuit: { NSApp.terminate(nil) })
        _panel = panel
        _statusItemView = statusItemView
        _presenter = presenter
        presenter.prepare()
        presenter.start()
        if environment["DB_TRACE"] != nil {
            view.traceLine = {
                let body = brain.body
                return String(format: "%@ %@ at %.0f,%.0f v %.0f,%.0f face %d look %@ | %@", brain.state, body.activity, body.x, body.y,
                              body.velocityX, body.velocityY, body.facing, body.lookAt == nil ? "-" : "pointer", brain.debugWorld)
                    + String(format: " holding %d energy %.2f %@", body.holding, body.mood.energy,
                             body.mood.weather.map { "\($0.sky) \(Int($0.celsius))C" } ?? "no weather")
                    + " | " + brain.debugMind
            }
        }
        if let path = environment["DB_HOLD"] {
            // Testing without a mouse: these files (paths separated by ":") are dropped on the buddy after 2 s.
            let items = path.split(separator: ":").map { URL(fileURLWithPath: String($0)) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { view.onReceive?(items) }
        }
    }

    /// The real weather, or for testing a fixed one: DB_WEATHER=rain:12 (sky:°C).
    private func weatherSource(_ environment: [String: String]) -> BuddyWeatherSensing {
        guard let fixed = environment["DB_WEATHER"]?.split(separator: ":"), fixed.count == 2, let celsius = Double(fixed[1]) else {
            return OpenMeteoWeather(timeZone: .current)
        }
        return FixedWeather(BuddyWeather(sky: String(fixed[0]), celsius: celsius))
    }

    func applicationWillTerminate(_ notification: Notification) {
        _presenter?.dispose()
    }
}
