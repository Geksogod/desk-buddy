import AppKit
import Metal
import SceneKit

/// Plays a scripted scene through the real poser off screen and saves frames, to check motion without a window.
///   DB_SCENE_OUT=/folder DB_SCENE=tour|gestures|look|fly|hold|mood|fall|variety|fairy|bellplume|dragon|meals|meal-long "…/DeskBuddy"
/// DB_SKIN=forestFairy, bellplume or dragonPrince dresses it in another outfit (the fairy, bellplume and dragon scenes
/// wear theirs anyway).
/// The hold scene shows the icons of the files in DB_HOLD (paths separated by ":"). DB_SCENE_SIZE sets the
/// picture size in pixels (480). The show-… scenes (show-hello, show-walk, show-jump, show-fall, show-hold,
/// show-focus, show-sleep, show-pet, show-party) save 25 frames a second, for the animations in the README.
@MainActor
final class BuddyScenarioProbe {
    private struct Step {
        let label: String
        let duration: Double
        let shots: Int
        let setup: (inout BuddyBody, Double) -> Void
        var events: [BuddyBodyEvent] = []
        /// Run after the step's first frame, e.g. to pick the style the activity is shown in.
        var prepare: ((BuddyPoser) -> Void)?
        /// The figure travels with the body's x and y (in points from where the scene starts), for jumps and throws.
        var moves = false
    }

    private var _size = CGSize(width: 480, height: 480)
    /// The outfit the scene is shown in.
    private var _skin = BuddySkin.classic

    func run(directory: String, scene: String, environment: [String: String]) {
        guard let resources = Bundle.main.resourceURL?.appendingPathComponent("Buddy"),
              let assets = try? BuddyAssets(directory: resources) else {
            print("assets not found")
            return
        }
        let materials = BuddyMatcapMaterials(assets: assets)
        if scene == "paintings" {
            runPaintings(directory: directory)
            return
        }
        let figure = BuddyFigure(assets: assets, materials: materials)
        let stage = BuddyFigureStage(figure: figure)
        let heldItem = BuddyHeldItem(parent: figure.node)
        let rig = BuddyFigureRig(figure: figure, shadow: stage.shadow, heldItem: heldItem)
        let held = (environment["DB_HOLD"] ?? "/etc/hosts").split(separator: ":").map { URL(fileURLWithPath: String($0)) }
        let pictures = BuddyItemPictures()
        pictures.picture(for: held) { picture in heldItem.setPicture(picture) }
        // Give Quick Look a moment to send the previews.
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        let effects = BuddyEffects(figure: figure, parent: stage.scene.rootNode)
        let kinematics = BuddyKinematics(torsoPivot: figure.pivots["torso"] ?? .zero, headPivot: figure.pivots["head"] ?? .zero)
        let props = BuddyProjectProps(figure: figure, painter: BuddyCanvasPainter())
        let poser = BuddyPoser(rig: rig, effects: effects, kinematics: kinematics, gestures: BuddyGestureLibrary().gestures(),
                               props: props, onAffection: { materials.setBlush($0) })
        let skin = ["fairy": BuddySkin.forestFairy, "bellplume": BuddySkin.bellplume, "dragon": BuddySkin.dragonPrince][scene]
            ?? environment["DB_SKIN"] ?? BuddySkin.classic
        _skin = BuddySkin.all.contains(skin) ? skin : BuddySkin.classic
        poser.setSkin(_skin, animated: false)
        let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
        renderer.scene = stage.scene
        renderer.pointOfView = stage.camera
        renderer.autoenablesDefaultLighting = false
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        if let side = environment["DB_SCENE_SIZE"].flatMap(Double.init) { _size = CGSize(width: side, height: side) }

        let pointsPerUnit: Float = 150 / 2.3
        var body = BuddyBody()
        var shot = 0
        var time = 0.0
        let dt = 1.0 / 120
        let started = Date()
        var frames = 0
        for step in steps(scene) {
            var local = 0.0
            var pending = step.events
            let interval = step.duration / Double(max(1, step.shots))
            var nextShot = step.shots > 0 ? interval * 0.999 : .infinity
            while local < step.duration {
                step.setup(&body, local)
                poser.update(body: body, events: pending, dt: Float(dt), pointsPerUnit: pointsPerUnit)
                if local == 0 { step.prepare?(poser) }
                let travel = step.moves ? SIMD3<Float>(Float(body.x), Float(max(0, body.y)), 0) / pointsPerUnit : .zero
                figure.node.simdPosition = travel
                // The shadow stays on the ground under the body, fainter the higher it is.
                stage.shadow.simdPosition.x += travel.x
                stage.shadow.opacity *= CGFloat(max(0.2, 1 - travel.y * 0.55))
                pending = []
                local += dt
                time += dt
                frames += 1
                if local >= nextShot {
                    nextShot += interval
                    save(renderer, time: time, to: String(format: "%@/%03d-%@.png", directory, shot, step.label))
                    if environment["DB_PROBE_POINTS"] != nil { printPoints(figure, label: String(format: "%03d-%@", shot, step.label)) }
                    shot += 1
                }
            }
        }
        let seconds = Date().timeIntervalSince(started)
        print("posed \(frames) frames, saved \(shot) shots in \(String(format: "%.1f", seconds)) s")
    }

    /// Every subject in every style on one sheet (`all.png`: a row per subject, a column per style), and a few
    /// paintings full size in different light and weather, as the gallery keeps them.
    private func runPaintings(directory: String) {
        let painter = BuddyCanvasPainter()
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let cell = CGSize(width: 190, height: 150)
        let lights = [BuddyLight.dawn, BuddyLight.day, BuddyLight.dusk, BuddyLight.night]
        let skins = [BuddySkin.classic, BuddySkin.forestFairy, BuddySkin.bellplume, BuddySkin.dragonPrince]
        let finds = ["coin", "ruby", "ring", "keycapBlue", "acorn", "bell", "starCharm"]
        guard let sheet = painter.makeContext(size: CGSize(width: cell.width * 10, height: cell.height * 20)) else { return }
        let started = Date()
        for (row, subject) in BuddySubject.all.enumerated() {
            for (column, style) in BuddyPaintStyle.all.enumerated() {
                let plan = BuddyPaintingPlan(seed: UInt64(row * 97 + column * 13 + 5), skin: skins[(row + column) % 4], subject: subject,
                                             style: style, light: lights[(row + column) % 4], sky: BuddySky.clear,
                                             items: subject == BuddySubject.treasure ? finds : ["eggMuffin"], title: "\(subject) \(style)")
                guard let image = painter.image(for: plan, size: cell) else { continue }
                sheet.draw(image, in: CGRect(x: CGFloat(column) * cell.width, y: CGFloat(19 - row) * cell.height, width: cell.width - 4,
                                             height: cell.height - 4))
            }
        }
        print(String(format: "200 paintings in %.2f s", Date().timeIntervalSince(started)))
        save(sheet.makeImage(), to: "\(directory)/all.png")
        // A showcase: each subject in a different style, five across.
        let big = CGSize(width: 380, height: 300)
        guard let showcase = painter.makeContext(size: CGSize(width: big.width * 5 + 24, height: big.height * 4 + 18)) else { return }
        showcase.setFillColor(CGColor(srgbRed: 0.36, green: 0.41, blue: 0.53, alpha: 1))
        showcase.fill(CGRect(x: 0, y: 0, width: big.width * 5 + 24, height: big.height * 4 + 18))
        for (index, subject) in BuddySubject.all.enumerated() {
            let style = BuddyPaintStyle.all[(index * 3) % BuddyPaintStyle.all.count]
            let plan = BuddyPaintingPlan(seed: UInt64(index * 31 + 7), skin: skins[index % 4], subject: subject, style: style,
                                         light: lights[(index + 1) % 4], sky: index % 7 == 3 ? BuddySky.snow : BuddySky.clear,
                                         items: subject == BuddySubject.treasure ? Array(finds.prefix(5)) : ["eggMuffin"], title: subject)
            guard let image = painter.image(for: plan, size: big) else { continue }
            let column = index % 5, row = index / 5
            showcase.draw(image, in: CGRect(x: 4 + CGFloat(column) * (big.width + 4), y: 4 + CGFloat(3 - row) * (big.height + 3.5),
                                            width: big.width, height: big.height))
        }
        save(showcase.makeImage(), to: "\(directory)/showcase.png")
        let planner = BuddyPaintingPlanner(random: SystemRandom())
        for (index, (skin, hour, sky)) in [(BuddySkin.classic, 8, BuddySky.clear), (BuddySkin.forestFairy, 13, BuddySky.rain),
                                           (BuddySkin.bellplume, 21, BuddySky.clear), (BuddySkin.dragonPrince, 18, BuddySky.snow)].enumerated() {
            let plan = planner.plan(skin: skin, hour: hour, sky: sky, finds: finds, food: "eggMuffin")
            save(painter.image(for: plan, size: CGSize(width: 760, height: 600)), to: "\(directory)/painting-\(index)-\(plan.title).png")
        }
    }

    private func save(_ image: CGImage?, to path: String) {
        guard let image, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    /// For checking what is in front of what: the hands and the middle of the head in the figure's space, and how
    /// near each is to the camera (larger is nearer; the camera looks down by the frame's tilt).
    private func printPoints(_ figure: BuddyFigure, label: String) {
        let tilt = figure.frame.tiltDegrees * .pi / 180
        func near(_ p: SIMD3<Float>) -> Float { p.z * cos(tilt) + p.y * sin(tilt) }
        var parts: [String] = [label]
        for name in ["handRight", "handLeft"] {
            guard let node = figure.anchors[name] else { continue }
            let p = node.simdConvertPosition(.zero, to: figure.node)
            parts.append(String(format: "%@ (%.2f %.2f %.2f) near %.2f", name, p.x, p.y, p.z, near(p)))
        }
        if let head = figure.bones["head"] {
            let p = head.simdConvertPosition(SIMD3(0, 0.55, 0), to: figure.node)
            parts.append(String(format: "head (%.2f %.2f %.2f) near %.2f", p.x, p.y, p.z, near(p)))
        }
        print(parts.joined(separator: " | "))
    }

    private func save(_ renderer: SCNRenderer, time: Double, to path: String) {
        let image = renderer.snapshot(atTime: time, with: _size, antialiasingMode: .multisampling4X)
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    private func gesture(_ name: String) -> [BuddyBodyEvent] {
        [BuddyBodyEvent(kind: BuddyBodyEventKind.gesture, name: name, amount: 0)]
    }

    /// Short loops for the README, 25 frames a second.
    private func showcase(_ name: String) -> [Step] {
        let fps = 25.0
        func shots(_ seconds: Double) -> Int { Int((seconds * fps).rounded()) }
        func styled(_ activity: String, _ index: Int) -> (BuddyPoser) -> Void {
            { $0.setStyle(BuddyPoseStyle(index: index, isMirrored: false), for: activity) }
        }
        let still: (inout BuddyBody, Double) -> Void = { b, _ in
            b.activity = BuddyActivity.stand; b.velocityX = 0; b.velocityY = 0; b.facing = 0; b.x = 0; b.y = 0
        }
        switch name {
        case "hello":
            return [
                Step(label: "warm", duration: 1.5, shots: 0, setup: still, prepare: styled(BuddyActivity.stand, 0)),
                Step(label: "look", duration: 0.5, shots: shots(0.5), setup: still),
                Step(label: "wave", duration: 2.2, shots: shots(2.2), setup: still, events: gesture(BuddyGestureKind.wave)),
                Step(label: "giggle", duration: 1.3, shots: shots(1.3), setup: still, events: gesture(BuddyGestureKind.giggle)),
            ]
        case "walk":
            return [
                Step(label: "warm", duration: 1.0, shots: 0, setup: still),
                Step(label: "walk", duration: 2.4, shots: shots(2.4), setup: { b, _ in
                    b.activity = BuddyActivity.walk; b.velocityX = 102; b.facing = 1; b.x += 102.0 / 120 },
                     prepare: styled(BuddyActivity.walk, 1)),
                Step(label: "stop", duration: 1.6, shots: shots(1.6), setup: { b, _ in
                    b.activity = BuddyActivity.stand; b.velocityX = 0; b.facing = 0 }, events: gesture(BuddyGestureKind.tilt)),
            ]
        case "jump":
            let gravity = 1300.0
            let launch = 380.0
            let flight = 2 * launch / gravity
            return [
                Step(label: "warm", duration: 1.0, shots: 0, setup: still, moves: true),
                Step(label: "ready", duration: 0.4, shots: shots(0.4), setup: still, moves: true),
                Step(label: "crouch", duration: 0.24, shots: shots(0.24), setup: { b, t in
                    b.activity = BuddyActivity.crouch; b.crouch = t / 0.24 }, moves: true),
                Step(label: "air", duration: flight, shots: shots(flight), setup: { b, t in
                    b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.jump; b.crouch = 0
                    b.velocityY = launch - gravity * t; b.y = launch * t - 0.5 * gravity * t * t },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.takeOff, name: "", amount: 4)],
                     prepare: styled(BuddyActivity.air, 2), moves: true),
                Step(label: "land", duration: 0.5, shots: shots(0.5), setup: { b, _ in
                    b.activity = BuddyActivity.land; b.y = 0; b.velocityY = 0 },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.land, name: "", amount: 5)], moves: true),
                Step(label: "settle", duration: 0.8, shots: shots(0.8), setup: still, moves: true),
            ]
        case "fall":
            let flight = 0.62
            return [
                Step(label: "thrown", duration: flight, shots: shots(flight), setup: { b, t in
                    b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.thrown; b.facing = 1
                    b.x = -80 + 80 * t / flight; b.y = 150 * (t / flight) * (1 - t / flight) * 2.2
                    b.velocityX = 180; b.velocityY = 330 - 1060 * t; b.tumble = -5.6 * t }, moves: true),
                Step(label: "down", duration: 3.2, shots: shots(3.2), setup: { b, _ in
                    if b.activity != BuddyActivity.fallen { b.tumble = remainder(b.tumble, 2 * .pi); b.fallSide = b.tumble > 0 ? 1 : -1 }
                    b.activity = BuddyActivity.fallen; b.x = 0; b.y = 0; b.velocityX = 0; b.velocityY = 0; b.facing = 0 },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.land, name: "", amount: 12)], moves: true),
                Step(label: "up", duration: 0.6, shots: shots(0.6), setup: { b, _ in
                    b.activity = BuddyActivity.stand; b.tumble = 0; b.fallSide = 0 }, moves: true),
            ]
        case "hold":
            return [
                Step(label: "warm", duration: 1.0, shots: 0, setup: still),
                Step(label: "wait", duration: 0.5, shots: shots(0.5), setup: still),
                Step(label: "offered", duration: 1.3, shots: shots(1.3), setup: { b, _ in b.isOffered = true; b.lookAt = (b.x + 30, b.y + 240) }),
                Step(label: "caught", duration: 1.7, shots: shots(1.7), setup: { b, _ in b.isOffered = false; b.holding = 1; b.lookAt = nil },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.catchItem, name: "", amount: 1)] + gesture(BuddyGestureKind.giggle)),
                Step(label: "hug", duration: 1.0, shots: shots(1.0), setup: { _, _ in }),
            ]
        case "focus":
            return [
                Step(label: "warm", duration: 4.6, shots: 0, setup: { b, _ in b.activity = BuddyActivity.work }),
                Step(label: "work", duration: 3.4, shots: shots(3.4), setup: { b, _ in b.activity = BuddyActivity.work }),
            ]
        case "sleep":
            return [
                Step(label: "warm", duration: 3.0, shots: 0, setup: { b, _ in b.activity = BuddyActivity.deepSleep },
                     prepare: { $0.setStyle(BuddyPoseStyle(index: 0, isMirrored: false), for: BuddyActivity.deepSleep) }),
                Step(label: "sleep", duration: 4.0, shots: shots(4.0), setup: { b, _ in b.activity = BuddyActivity.deepSleep }),
            ]
        case "pet":
            return [
                Step(label: "warm", duration: 1.0, shots: 0, setup: still),
                Step(label: "hover", duration: 0.5, shots: shots(0.5), setup: { b, _ in b.isHovered = true; b.affection = 0.3; b.lookAt = (b.x, b.y + 200) }),
                Step(label: "petted", duration: 2.2, shots: shots(2.2), setup: { b, _ in b.affection = 1; b.lookAt = (b.x, b.y + 200) },
                     events: gesture(BuddyGestureKind.petted)),
                Step(label: "after", duration: 0.6, shots: shots(0.6), setup: { b, _ in b.affection = 0.6 }),
            ]
        default:
            return [
                Step(label: "warm", duration: 1.0, shots: 0, setup: still),
                Step(label: "celebrate", duration: 2.6, shots: shots(2.6), setup: still, events: gesture(BuddyGestureKind.celebrate)),
                Step(label: "bounce", duration: 1.5, shots: shots(1.5), setup: still, events: gesture(BuddyGestureKind.bounce)),
            ]
        }
    }

    private func steps(_ scene: String) -> [Step] {
        let height = 150.0
        if scene.hasPrefix("show-") { return showcase(String(scene.dropFirst(5))) }
        switch scene {
        case "variety":
            func styled(_ activity: String, _ index: Int, mirrored: Bool = false) -> (BuddyPoser) -> Void {
                { $0.setStyle(BuddyPoseStyle(index: index, isMirrored: mirrored), for: activity) }
            }
            var steps: [Step] = []
            for index in 0..<4 {
                steps.append(Step(label: "stand\(index)", duration: 1.2, shots: 1, setup: { b, _ in
                    b.activity = BuddyActivity.stand; b.velocityX = 0; b.facing = 0 }, prepare: styled(BuddyActivity.stand, index)))
                steps.append(Step(label: "standgap\(index)", duration: 0.6, shots: 0, setup: { b, _ in b.activity = BuddyActivity.crouch }))
            }
            for index in 0..<5 {
                steps.append(Step(label: "sit\(index)", duration: 1.5, shots: 1, setup: { b, _ in b.activity = BuddyActivity.sit },
                                  prepare: styled(BuddyActivity.sit, index)))
                steps.append(Step(label: "sitgap\(index)", duration: 0.7, shots: 0, setup: { b, _ in b.activity = BuddyActivity.crouch }))
            }
            for gait in 0..<3 {
                steps.append(Step(label: "walk\(gait)", duration: 1.3, shots: 2, setup: { b, _ in
                    b.activity = BuddyActivity.walk; b.velocityX = height * 0.68; b.facing = 1; b.x += b.velocityX / 120 },
                                  prepare: styled(BuddyActivity.walk, gait)))
                steps.append(Step(label: "walkgap\(gait)", duration: 0.5, shots: 0, setup: { b, _ in b.activity = BuddyActivity.stand }))
            }
            for style in 0..<3 {
                steps.append(Step(label: "jump\(style)", duration: 0.5, shots: 1, setup: { b, t in
                    b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.jump; b.velocityX = 0; b.facing = 0
                    b.velocityY = 900 - 2400 * t }, prepare: styled(BuddyActivity.air, style)))
                steps.append(Step(label: "jumpgap\(style)", duration: 0.4, shots: 0, setup: { b, _ in b.activity = BuddyActivity.stand }))
            }
            steps.append(Step(label: "dangle", duration: 1.8, shots: 2, setup: { b, t in
                b.activity = BuddyActivity.held; b.x = 600 + 30 * sin(t * 3) }, prepare: styled(BuddyActivity.held, 1)))
            steps.append(Step(label: "paddle", duration: 1.0, shots: 2, setup: { b, _ in
                b.activity = BuddyActivity.float; b.facing = 1 }, prepare: styled(BuddyActivity.float, 1)))
            steps.append(Step(label: "nap1", duration: 2.0, shots: 1, setup: { b, _ in b.activity = BuddyActivity.nap; b.facing = 0 },
                              prepare: styled(BuddyActivity.nap, 1, mirrored: true)))
            steps.append(Step(label: "deep-mirrored", duration: 2.5, shots: 1, setup: { b, _ in b.activity = BuddyActivity.deepSleep },
                              prepare: styled(BuddyActivity.deepSleep, 0, mirrored: true)))
            steps.append(Step(label: "wake", duration: 1.5, shots: 0, setup: { b, _ in b.activity = BuddyActivity.stand },
                              prepare: styled(BuddyActivity.stand, 0)))
            for kind in [BuddyGestureKind.tilt, BuddyGestureKind.peek, BuddyGestureKind.clap, BuddyGestureKind.bounce, BuddyGestureKind.sneeze] {
                steps.append(Step(label: kind, duration: 2.0, shots: 3, setup: { _, _ in }, events: gesture(kind)))
            }
            steps.append(Step(label: "ears-tired", duration: 4.0, shots: 1, setup: { b, _ in
                b.mood = BuddyMood(energy: 0.3, isGroggy: false, weather: nil) }))
            steps.append(Step(label: "ears-alert", duration: 2.0, shots: 1, setup: { b, _ in
                b.mood = BuddyMood(); b.isHovered = true }))
            return steps
        case "fall":
            let hit = [BuddyBodyEvent(kind: BuddyBodyEventKind.land, name: "", amount: 12)]
            return [
                Step(label: "thrown", duration: 0.5, shots: 2, setup: { b, _ in
                    b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.thrown; b.velocityX = 700; b.velocityY = 0
                    b.tumble -= 7.0 / 120; b.facing = 1 }),
                Step(label: "side", duration: 3.3, shots: 14, setup: { b, _ in
                    if b.activity != BuddyActivity.fallen { b.tumble = remainder(b.tumble, 2 * .pi); b.fallSide = b.tumble > 0 ? 1 : -1 }
                    b.activity = BuddyActivity.fallen; b.velocityX = 0; b.facing = 0 }, events: hit),
                Step(label: "up", duration: 0.6, shots: 1, setup: { b, _ in b.activity = BuddyActivity.stand; b.tumble = 0; b.fallSide = 0 }),
                Step(label: "thrown-left", duration: 0.45, shots: 1, setup: { b, _ in
                    b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.thrown; b.tumble -= 4.0 / 120; b.facing = -1 }),
                Step(label: "other-side", duration: 3.0, shots: 6, setup: { b, _ in
                    if b.activity != BuddyActivity.fallen { b.tumble = remainder(b.tumble, 2 * .pi); b.fallSide = b.tumble > 0 ? 1 : -1 }
                    b.activity = BuddyActivity.fallen; b.facing = 0 }, events: hit),
                Step(label: "reset", duration: 2.5, shots: 0, setup: { b, _ in b.activity = BuddyActivity.stand; b.tumble = 0; b.fallSide = 0 }),
                Step(label: "drop", duration: 0.3, shots: 1, setup: { b, _ in
                    b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.fall; b.velocityY = -1800 }),
                Step(label: "seat", duration: 2.0, shots: 8, setup: { b, _ in
                    b.activity = BuddyActivity.fallen; b.fallSide = 0; b.tumble = 0; b.velocityY = 0 }, events: hit),
            ]
        case "mood":
            let tired = BuddyMood(energy: 0.32, isGroggy: false, weather: nil)
            let cold = BuddyMood(energy: 0.8, isGroggy: false, weather: BuddyWeather(sky: BuddySky.cloudy, celsius: -2))
            let hot = BuddyMood(energy: 0.8, isGroggy: false, weather: BuddyWeather(sky: BuddySky.clear, celsius: 33))
            let rain = BuddyMood(energy: 0.8, isGroggy: false, weather: BuddyWeather(sky: BuddySky.rain, celsius: 12))
            let snow = BuddyMood(energy: 0.8, isGroggy: false, weather: BuddyWeather(sky: BuddySky.snow, celsius: -1))
            return [
                Step(label: "lively", duration: 1.0, shots: 1, setup: { b, _ in b.activity = BuddyActivity.stand }),
                Step(label: "tired", duration: 8.0, shots: 1, setup: { b, _ in b.mood = tired }),
                Step(label: "tired-sit", duration: 1.5, shots: 1, setup: { b, _ in b.activity = BuddyActivity.sit }),
                Step(label: "doze", duration: 3.2, shots: 5, setup: { b, _ in b.activity = BuddyActivity.sit }, events: gesture(BuddyGestureKind.doze)),
                Step(label: "yawn", duration: 2.6, shots: 2, setup: { b, _ in b.activity = BuddyActivity.stand }, events: gesture(BuddyGestureKind.yawn)),
                Step(label: "cold", duration: 4.0, shots: 1, setup: { b, _ in b.mood = cold }),
                Step(label: "shiver", duration: 2.2, shots: 3, setup: { _, _ in }, events: gesture(BuddyGestureKind.shiver)),
                Step(label: "hot", duration: 1.0, shots: 1, setup: { b, _ in b.mood = hot }),
                Step(label: "fan", duration: 2.4, shots: 3, setup: { _, _ in }, events: gesture(BuddyGestureKind.fan)),
                Step(label: "rain", duration: 0.6, shots: 6, setup: { b, _ in b.mood = rain }),
                Step(label: "snow", duration: 8.0, shots: 3, setup: { b, _ in b.mood = snow }),
            ]
        case "hold":
            let caught = [BuddyBodyEvent(kind: BuddyBodyEventKind.catchItem, name: "", amount: 1)]
            return [
                Step(label: "empty", duration: 0.8, shots: 1, setup: { b, _ in b.activity = BuddyActivity.stand }),
                Step(label: "offered", duration: 1.0, shots: 2, setup: { b, _ in b.isOffered = true; b.lookAt = (b.x + 40, b.y + 230) }),
                Step(label: "caught", duration: 1.4, shots: 4, setup: { b, _ in b.isOffered = false; b.holding = 1; b.lookAt = nil },
                     events: caught + gesture(BuddyGestureKind.giggle)),
                Step(label: "stand", duration: 1.0, shots: 1, setup: { b, _ in b.activity = BuddyActivity.stand }),
                Step(label: "walk", duration: 1.6, shots: 3, setup: { b, _ in
                    b.activity = BuddyActivity.walk; b.velocityX = height * 0.68; b.facing = 1; b.x += b.velocityX / 120 }),
                Step(label: "air", duration: 0.9, shots: 2, setup: { b, t in
                    b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.jump; b.velocityX = 300
                    b.velocityY = 1200 - 2400 * t; b.x += 300.0 / 120; b.y += b.velocityY / 120 }),
                Step(label: "carried", duration: 1.2, shots: 2, setup: { b, t in
                    b.activity = BuddyActivity.held; b.velocityX = 0; b.velocityY = 0; b.facing = 0; b.x = 600 + 140 * sin(t * 7) }),
                Step(label: "sit", duration: 1.6, shots: 1, setup: { b, _ in b.activity = BuddyActivity.sit }),
                Step(label: "work", duration: 3.0, shots: 3, setup: { b, _ in b.activity = BuddyActivity.work }),
                Step(label: "nap", duration: 2.5, shots: 1, setup: { b, _ in b.activity = BuddyActivity.nap }),
                Step(label: "deep", duration: 3.5, shots: 2, setup: { b, _ in b.activity = BuddyActivity.deepSleep }),
                Step(label: "back", duration: 1.8, shots: 2, setup: { b, _ in b.activity = BuddyActivity.stand }),
                Step(label: "wave", duration: 1.2, shots: 3, setup: { b, _ in b.holding = 0 }, events: gesture(BuddyGestureKind.wave)),
            ]
        case "gestures":
            return [
                Step(label: "wave", duration: 2.1, shots: 4, setup: { b, _ in b.activity = BuddyActivity.stand }, events: gesture(BuddyGestureKind.wave)),
                Step(label: "giggle", duration: 1.1, shots: 2, setup: { b, _ in b.activity = BuddyActivity.stand }, events: gesture(BuddyGestureKind.giggle)),
                Step(label: "celebrate", duration: 2.5, shots: 5, setup: { b, _ in b.activity = BuddyActivity.stand }, events: gesture(BuddyGestureKind.celebrate)),
                Step(label: "think", duration: 3.4, shots: 2, setup: { b, _ in b.activity = BuddyActivity.stand }, events: gesture(BuddyGestureKind.think)),
                Step(label: "petted", duration: 1.8, shots: 2, setup: { b, _ in b.activity = BuddyActivity.stand; b.affection = 1 }, events: gesture(BuddyGestureKind.petted)),
                Step(label: "dance", duration: 4.0, shots: 3, setup: { b, _ in b.affection = 0 }, events: gesture(BuddyGestureKind.dance)),
                Step(label: "yawn", duration: 2.6, shots: 2, setup: { _, _ in }, events: gesture(BuddyGestureKind.yawn)),
                Step(label: "stretch", duration: 2.4, shots: 2, setup: { _, _ in }, events: gesture(BuddyGestureKind.stretch)),
            ]
        case "fly":
            return [
                Step(label: "takeoff", duration: 0.4, shots: 1, setup: { b, _ in b.activity = BuddyActivity.float; b.facing = 1 }),
                Step(label: "flying", duration: 2.0, shots: 4, setup: { b, t in
                    b.activity = BuddyActivity.float; b.facing = 1; b.x += 300.0 / 120; b.y += 200.0 / 120 }),
                Step(label: "landing", duration: 0.6, shots: 2, setup: { b, _ in b.activity = BuddyActivity.land; b.facing = 0 },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.land, name: "", amount: 1.5)]),
            ]
        case "fairy":
            let stand: (inout BuddyBody, Double) -> Void = { b, _ in
                b.activity = BuddyActivity.stand; b.velocityX = 0; b.velocityY = 0; b.facing = 0; b.x = 0; b.y = 0
            }
            var steps = [Step(label: "stand", duration: 1.5, shots: 1, setup: stand)]
            for (kind, length, shots) in [(BuddyGestureKind.wingStretch, 2.9, 5), (BuddyGestureKind.flutter, 3.7, 6),
                                          (BuddyGestureKind.catchLeaf, 4.5, 9), (BuddyGestureKind.butterfly, 5.6, 11),
                                          (BuddyGestureKind.fairyDust, 3.1, 6)] {
                steps.append(Step(label: kind, duration: length, shots: shots, setup: stand, events: gesture(kind)))
            }
            steps.append(Step(label: "fly", duration: 1.6, shots: 4, setup: { b, _ in b.activity = BuddyActivity.float; b.facing = 1 }))
            steps.append(Step(label: "fly-front", duration: 1.2, shots: 2, setup: { b, _ in b.activity = BuddyActivity.float; b.facing = 0 }))
            steps.append(Step(label: "land", duration: 0.8, shots: 1, setup: { b, _ in b.activity = BuddyActivity.land; b.facing = 0 },
                              events: [BuddyBodyEvent(kind: BuddyBodyEventKind.land, name: "", amount: 1.5)]))
            steps.append(Step(label: "jump", duration: 0.7, shots: 3, setup: { b, t in
                b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.jump; b.velocityY = 520 - 1500 * t }))
            steps.append(Step(label: "dangle", duration: 1.4, shots: 2, setup: { b, t in
                b.activity = BuddyActivity.held; b.velocityY = 0; b.x = 600 + 30 * sin(t * 3) }))
            steps.append(Step(label: "celebrate", duration: 2.5, shots: 3, setup: stand, events: gesture(BuddyGestureKind.celebrate)))
            steps.append(Step(label: "deep", duration: 3.5, shots: 1, setup: { b, _ in b.activity = BuddyActivity.deepSleep }))
            return steps
        case "bellplume":
            let stand: (inout BuddyBody, Double) -> Void = { b, _ in
                b.activity = BuddyActivity.stand; b.velocityX = 0; b.velocityY = 0; b.facing = 0; b.x = 0; b.y = 0
            }
            var steps = [Step(label: "stand", duration: 1.5, shots: 1, setup: stand)]
            for (kind, length, shots) in [(BuddyGestureKind.idolDance, 6.1, 12), (BuddyGestureKind.listenMusic, 6.1, 6),
                                          (BuddyGestureKind.ringBells, 5.7, 11), (BuddyGestureKind.sing, 5.3, 8),
                                          (BuddyGestureKind.tailTwirl, 3.5, 7)] {
                steps.append(Step(label: kind, duration: length, shots: shots, setup: stand, events: gesture(kind)))
            }
            steps.append(Step(label: "walk", duration: 1.2, shots: 2, setup: { b, _ in
                b.activity = BuddyActivity.walk; b.velocityX = 100; b.facing = 1 }))
            steps.append(Step(label: "fly", duration: 1.6, shots: 4, setup: { b, _ in
                b.activity = BuddyActivity.float; b.facing = 1; b.velocityX = 0 }))
            steps.append(Step(label: "fly-front", duration: 1.2, shots: 2, setup: { b, _ in b.activity = BuddyActivity.float; b.facing = 0 }))
            steps.append(Step(label: "land", duration: 0.8, shots: 1, setup: { b, _ in b.activity = BuddyActivity.land; b.facing = 0 },
                              events: [BuddyBodyEvent(kind: BuddyBodyEventKind.land, name: "", amount: 1.5)]))
            steps.append(Step(label: "jump", duration: 0.7, shots: 3, setup: { b, t in
                b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.jump; b.velocityY = 520 - 1500 * t }))
            steps.append(Step(label: "dangle", duration: 1.4, shots: 2, setup: { b, t in
                b.activity = BuddyActivity.held; b.velocityY = 0; b.x = 600 + 30 * sin(t * 3) }))
            steps.append(Step(label: "sit", duration: 1.6, shots: 1, setup: { b, _ in b.activity = BuddyActivity.sit; b.x = 0 }))
            steps.append(Step(label: "work", duration: 7.0, shots: 2, setup: { b, _ in b.activity = BuddyActivity.work }))
            steps.append(Step(label: "celebrate", duration: 2.5, shots: 3, setup: stand, events: gesture(BuddyGestureKind.celebrate)))
            steps.append(Step(label: "deep", duration: 3.5, shots: 1, setup: { b, _ in b.activity = BuddyActivity.deepSleep }))
            return steps
        case "dragon":
            let stand: (inout BuddyBody, Double) -> Void = { b, _ in
                b.activity = BuddyActivity.stand; b.velocityX = 0; b.velocityY = 0; b.facing = 0; b.x = 0; b.y = 0
            }
            var steps = [Step(label: "stand", duration: 1.5, shots: 1, setup: stand)]
            for (kind, length, shots) in [(BuddyGestureKind.planScroll, 6.5, 8), (BuddyGestureKind.hoardCount, 6.1, 12),
                                          (BuddyGestureKind.coffeeBreak, 7.3, 7), (BuddyGestureKind.wingFlare, 4.3, 5),
                                          (BuddyGestureKind.fireBreath, 4.7, 10), (BuddyGestureKind.think, 3.5, 2)] {
                steps.append(Step(label: kind, duration: length, shots: shots, setup: stand, events: gesture(kind)))
            }
            steps.append(Step(label: "walk", duration: 1.2, shots: 2, setup: { b, _ in
                b.activity = BuddyActivity.walk; b.velocityX = 100; b.facing = 1 }))
            steps.append(Step(label: "fly", duration: 1.6, shots: 4, setup: { b, _ in
                b.activity = BuddyActivity.float; b.facing = 1; b.velocityX = 0 }))
            steps.append(Step(label: "fly-front", duration: 1.2, shots: 2, setup: { b, _ in b.activity = BuddyActivity.float; b.facing = 0 }))
            steps.append(Step(label: "jump", duration: 0.7, shots: 2, setup: { b, t in
                b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.jump; b.velocityY = 520 - 1500 * t }))
            steps.append(Step(label: "sit", duration: 1.6, shots: 1, setup: { b, _ in b.activity = BuddyActivity.sit; b.x = 0 }))
            steps.append(Step(label: "work", duration: 7.0, shots: 2, setup: { b, _ in b.activity = BuddyActivity.work }))
            steps.append(Step(label: "celebrate", duration: 2.5, shots: 3, setup: stand, events: gesture(BuddyGestureKind.celebrate)))
            steps.append(Step(label: "deep", duration: 3.5, shots: 1, setup: { b, _ in b.activity = BuddyActivity.deepSleep }))
            return steps
        case "meals":
            // Every dish on every menu, sitting down to eat: two shots of each, holding it and taking a bite.
            let sit: (inout BuddyBody, Double) -> Void = { b, _ in
                b.activity = BuddyActivity.sit; b.velocityX = 0; b.velocityY = 0; b.facing = 0; b.x = 0; b.y = 0
            }
            var steps: [Step] = []
            for skin in BuddySkin.all {
                steps.append(Step(label: "sit-\(skin)", duration: 1.0, shots: 0, setup: sit,
                                  prepare: { $0.setSkin(skin, animated: false) }))
                for meal in BuddyMealTime.all {
                    for food in BuddyMenu.foods(skin: skin, meal: meal) {
                        let moments: [Double] = food.style == BuddyEatStyle.nibble ? [0.9, 1.5]
                            : food.style == BuddyEatStyle.sip ? [1.4, 2.9] : [1.2, 1.82]
                        let events = [BuddyBodyEvent(kind: BuddyBodyEventKind.meal, name: food.id, amount: 0)]
                            + gesture(BuddyGestureKind.eating(food.style))
                        steps.append(Step(label: "\(food.id)-hold", duration: moments[0], shots: 1, setup: sit, events: events))
                        steps.append(Step(label: "\(food.id)-eat", duration: moments[1] - moments[0], shots: 1, setup: sit))
                        steps.append(Step(label: "\(food.id)-rest", duration: 8.6 - moments[1], shots: 0, setup: sit))
                    }
                }
            }
            return steps
        case "meal-long":
            // One dish of each kind eaten for 45 seconds, a long meal cut short: rounds of bites with a rest between.
            let sit: (inout BuddyBody, Double) -> Void = { b, _ in
                b.activity = BuddyActivity.sit; b.velocityX = 0; b.velocityY = 0; b.facing = 0; b.x = 0; b.y = 0
            }
            var steps: [Step] = [Step(label: "sit", duration: 1.0, shots: 0, setup: sit)]
            for id in ["eggMuffin", "classicTomatoSoup", "blueberryOats", "bowtiePasta"] {
                guard let food = BuddyMenu.food(id: id) else { continue }
                let events = [BuddyBodyEvent(kind: BuddyBodyEventKind.meal, name: food.id, amount: 0),
                              BuddyBodyEvent(kind: BuddyBodyEventKind.gesture, name: BuddyGestureKind.eating(food.style), amount: 45)]
                steps.append(Step(label: id, duration: 45.6, shots: 15, setup: sit, events: events))
            }
            return steps
        case "life":
            // Its own life: the new gestures, a find carried home, sulking, and each project from start to finish.
            let stand: (inout BuddyBody, Double) -> Void = { b, _ in
                b.activity = BuddyActivity.stand; b.velocityX = 0; b.velocityY = 0; b.facing = 0; b.x = 0; b.y = 0
                b.carrying = nil; b.isSulking = false; b.grumpy = 0
            }
            let finds = BuddyTrinkets().finds(skin: _skin).map(\.id)
            let find = finds.first ?? "coin"
            let other = finds.last ?? "coin"
            let carrying: (inout BuddyBody, Double) -> Void = { b, _ in
                b.activity = BuddyActivity.stand; b.velocityX = 0; b.facing = 0; b.x = 0; b.carrying = find
            }
            let paintPlan = BuddyPaintingPlanner(random: SystemRandom()).plan(skin: _skin, hour: 18, sky: BuddySky.clear)
            return [
                Step(label: "knock", duration: 3.0, shots: 4, setup: stand, events: gesture(BuddyGestureKind.knock)),
                Step(label: "huff", duration: 2.3, shots: 2, setup: { b, _ in b.activity = BuddyActivity.stand; b.grumpy = 0.7 },
                     events: gesture(BuddyGestureKind.huff)),
                Step(label: "sulk", duration: 7.0, shots: 4, setup: { b, _ in b.activity = BuddyActivity.sit; b.isSulking = true; b.grumpy = 0.7 }),
                Step(label: "unsulk", duration: 1.5, shots: 0, setup: stand),
                Step(label: "pickup", duration: 2.6, shots: 4, setup: { b, t in
                    b.activity = BuddyActivity.stand; b.isSulking = false; b.grumpy = 0; b.carrying = t > 0.95 ? find : nil },
                     events: gesture(BuddyGestureKind.pickUp)),
                Step(label: "carry", duration: 1.6, shots: 2, setup: { b, _ in
                    b.activity = BuddyActivity.walk; b.velocityX = 100; b.facing = 1; b.carrying = find }),
                Step(label: "carry-stand", duration: 1.0, shots: 1, setup: carrying),
                Step(label: "pack", duration: 3.2, shots: 6, setup: { b, t in
                    b.activity = BuddyActivity.stand; b.velocityX = 0; b.facing = 0; b.carrying = t < 1.5 ? find : nil },
                     events: gesture(BuddyGestureKind.pack)),
                Step(label: "rummage", duration: 4.4, shots: 8, setup: { b, t in
                    b.activity = BuddyActivity.stand; b.carrying = t > 1.45 && t < 3.05 ? other : nil },
                     events: gesture(BuddyGestureKind.rummage)),
                Step(label: "emote-found", duration: 1.0, shots: 2, setup: stand,
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.found, name: find, amount: 0)]),
                Step(label: "emote-curious", duration: 1.0, shots: 1, setup: stand,
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.thought, name: BuddyThought.curious, amount: 0)]),
                Step(label: "emote-angry", duration: 1.2, shots: 2, setup: { b, _ in b.activity = BuddyActivity.stand; b.grumpy = 0.8 },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.thought, name: BuddyThought.hmph, amount: 0)]),
                Step(label: "emote-forgiven", duration: 1.0, shots: 2, setup: stand,
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.thought, name: BuddyThought.forgiven, amount: 0)]),
                Step(label: "emote-idea", duration: 1.2, shots: 2, setup: stand,
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.thought, name: BuddyThought.idea, amount: 0)]
                        + gesture(BuddyGestureKind.think)),
                Step(label: "emote-ignored", duration: 0.6, shots: 1, setup: stand,
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.thought, name: BuddyThought.ignored, amount: 0)]),
                Step(label: "sigh", duration: 2.2, shots: 1, setup: stand, events: gesture(BuddyGestureKind.sigh)),
                Step(label: "hungry", duration: 2.8, shots: 2, setup: stand, events: gesture(BuddyGestureKind.hungry)),
                Step(label: "paint", duration: 40, shots: 8, setup: { b, _ in b.activity = BuddyActivity.paint },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.project, name: BuddyProject.paint, amount: 40)],
                     prepare: { $0.startPainting(paintPlan) }),
                Step(label: "paint-done", duration: 1.5, shots: 1, setup: stand,
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.projectEnded, name: BuddyProject.paint, amount: 1)]),
                Step(label: "tower", duration: 56, shots: 12, setup: { b, _ in b.activity = BuddyActivity.build },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.project, name: BuddyProject.tower, amount: 60)]),
                Step(label: "tower-push", duration: 4, shots: 8, setup: { b, _ in b.activity = BuddyActivity.build }),
                Step(label: "tower-fall", duration: 2.5, shots: 4, setup: stand,
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.projectEnded, name: BuddyProject.tower, amount: 1)]),
                Step(label: "read", duration: 40, shots: 5, setup: { b, _ in b.activity = BuddyActivity.read },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.project, name: BuddyProject.read, amount: 40)]),
            ]
        case "look":
            return [
                Step(label: "look-right", duration: 1.0, shots: 1, setup: { b, _ in b.lookAt = (b.x + 500, b.y + 150) }),
                Step(label: "look-left-up", duration: 1.0, shots: 1, setup: { b, _ in b.lookAt = (b.x - 400, b.y + 500) }),
                Step(label: "look-down", duration: 1.0, shots: 1, setup: { b, _ in b.lookAt = (b.x + 100, b.y - 300) }),
                Step(label: "hover", duration: 1.0, shots: 1, setup: { b, _ in b.lookAt = (b.x, b.y + 120); b.isHovered = true; b.affection = 0.3 }),
            ]
        default:
            return [
                Step(label: "stand", duration: 1.2, shots: 1, setup: { b, _ in b.activity = BuddyActivity.stand }),
                Step(label: "walk", duration: 1.6, shots: 4, setup: { b, _ in
                    b.activity = BuddyActivity.walk; b.velocityX = height * 0.68; b.facing = 1; b.x += b.velocityX / 120 }),
                Step(label: "crouch", duration: 0.25, shots: 1, setup: { b, t in
                    b.activity = BuddyActivity.crouch; b.velocityX = 0; b.crouch = t / 0.25 }),
                Step(label: "air", duration: 0.9, shots: 3, setup: { b, t in
                    b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.jump; b.velocityX = 300
                    b.velocityY = 1200 - 2400 * t; b.x += 300.0 / 120; b.y += b.velocityY / 120 },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.takeOff, name: "", amount: 8)]),
                Step(label: "land", duration: 0.5, shots: 2, setup: { b, _ in
                    b.activity = BuddyActivity.land; b.velocityX = 0; b.velocityY = 0 },
                     events: [BuddyBodyEvent(kind: BuddyBodyEventKind.land, name: "", amount: 8)]),
                Step(label: "sit", duration: 1.6, shots: 1, setup: { b, _ in b.activity = BuddyActivity.sit; b.facing = 0 }),
                Step(label: "work", duration: 7.5, shots: 3, setup: { b, _ in b.activity = BuddyActivity.work }),
                Step(label: "workout", duration: 9.0, shots: 6, setup: { b, _ in b.activity = BuddyActivity.workout }),
                Step(label: "nap", duration: 4.0, shots: 2, setup: { b, _ in b.activity = BuddyActivity.nap }),
                Step(label: "deep", duration: 4.5, shots: 2, setup: { b, _ in b.activity = BuddyActivity.deepSleep }),
                Step(label: "held", duration: 1.5, shots: 3, setup: { b, t in
                    b.activity = BuddyActivity.held; b.x = 600 + 140 * sin(t * 7) }),
                Step(label: "thrown", duration: 0.9, shots: 3, setup: { b, t in
                    b.activity = BuddyActivity.air; b.airMood = BuddyAirMood.thrown; b.velocityX = -900; b.velocityY = 900 - 2400 * t
                    b.tumble += 9.0 / 120 }),
            ]
        }
    }
}
