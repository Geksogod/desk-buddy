import AppKit
import SceneKit

/// The buddy on screen: a see-through 3D view inside a small window that follows the body around,
/// the caption under it, and the pointer handling (hover, click, pick up and throw, right-click menu,
/// files dropped on it and dragged back out of its arms).
@MainActor
final class BuddyStageView: NSView, BuddyViewing {
    var onFrame: ((Double) -> Void)?
    var onClick: (() -> Void)?
    var onGrab: ((Double, Double) -> Bool)?
    var onRelease: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    var onOffer: ((Bool) -> Void)?
    var onReceive: (([URL]) -> Void)?
    var onHandOverBegan: (() -> Void)?
    var onHandOverEnded: ((Bool) -> Void)?
    var onCommand: ((String, Int) -> Void)?
    var menuProvider: (() -> [BuddyMenuEntry])?

    private let _stage: BuddyFigureStage
    private let _poser: BuddyPoser
    private let _menuRenderer: BuddyMenuRenderer
    private let _heldItem: BuddyHeldItem
    private let _pictures: BuddyItemPictures
    private var _heldItems: [URL] = []
    private var _heldPicture: NSImage?
    private var _isOffered = false
    private var _mouseDownOnItem = false
    private let _sceneView = SCNView()
    private let _caption = BuddyCaptionView()
    private var _bodyHeight: CGFloat = 150
    private var _displayLink: CADisplayLink?
    private var _lastTimestamp: CFTimeInterval = 0
    private var _mouseDownAt: NSPoint?
    private var _isCarrying = false
    private var _isVisible = false
    private var _isHovered = false

    init(stage: BuddyFigureStage, poser: BuddyPoser, menuRenderer: BuddyMenuRenderer, heldItem: BuddyHeldItem,
         pictures: BuddyItemPictures) {
        _stage = stage
        _poser = poser
        _menuRenderer = menuRenderer
        _heldItem = heldItem
        _pictures = pictures
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
        _sceneView.scene = stage.scene
        _sceneView.pointOfView = stage.camera
        _sceneView.backgroundColor = .clear
        _sceneView.antialiasingMode = .multisampling4X
        _sceneView.autoenablesDefaultLighting = false
        _sceneView.allowsCameraControl = false
        _sceneView.rendersContinuously = true
        _sceneView.isJitteringEnabled = false
        _caption.autoresizingMask = [.width, .height]
        addSubview(_sceneView)
        addSubview(_caption)
        setFrameSize(preferredSize())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("BuddyStageView is created in code")
    }

    /// Body units across the filmed square, and how many points one unit is.
    private var frameUnits: CGFloat { CGFloat(_stage.figure.frame.width) }
    private var pointsPerUnit: CGFloat { _bodyHeight / CGFloat(_stage.figure.frame.bodyHeight) }
    private var groundFraction: CGFloat { CGFloat(_stage.figure.frame.groundFraction) }

    // MARK: - BuddyViewing

    func render(body: BuddyBody, events: [BuddyBodyEvent], dt: Double) {
        traceJump(body, dt: dt)
        _poser.update(body: body, events: events, dt: Float(dt), pointsPerUnit: Float(pointsPerUnit))
        pace(body)
        guard let window else { return }
        let size = window.frame.size
        let origin = NSPoint(x: CGFloat(body.x) - size.width / 2, y: CGFloat(body.y) - size.height * groundFraction)
        if abs(origin.x - window.frame.minX) > 0.01 || abs(origin.y - window.frame.minY) > 0.01 {
            window.setFrameOrigin(origin)
        }
        placeCaption(in: window)
    }

    func showBubble(_ text: String?) {
        _caption.show(text)
        if let window { placeCaption(in: window) }
    }

    /// The caption goes under the buddy's feet, unless that is hidden: standing on the bottom of the screen, under its
    /// feet is the Dock (always drawn over the buddy) or the screen's edge. Then it goes above its head instead.
    private func placeCaption(in window: NSWindow) {
        let below = max(2, window.frame.height * groundFraction - 26)
        var bottom = below
        if let screen = window.screen ?? NSScreen.main, window.frame.minY + below < screen.visibleFrame.minY + 1,
           let head = _stage.figure.bones["head"] {
            let centre = screenPoint(head.simdConvertPosition(SIMD3(0, 0.55, 0), to: nil), in: window.frame)
            let top = centre.y + 0.62 * pointsPerUnit - window.frame.minY
            bottom = min(window.frame.height - _caption.pillHeight - 2, max(below, top))
        }
        if abs(bottom - _captionBottom) > 0.5 {
            _captionBottom = bottom
            _caption.setBottom(bottom)
        }
    }

    private var _captionBottom: CGFloat = -1

    func setHeldItems(_ items: [URL]) {
        _heldItems = items
        // Emptied: the old picture stays while it shrinks away.
        guard !items.isEmpty else { return }
        _pictures.picture(for: items) { [weak self] picture in
            self?._heldItem.setPicture(picture)
            self?._heldPicture = NSImage(cgImage: picture, size: NSSize(width: picture.width, height: picture.height))
        }
    }

    func setBodyHeight(_ points: CGFloat) {
        _bodyHeight = points
        let size = preferredSize()
        if let window {
            let feetX = window.frame.midX
            let feetY = window.frame.minY + window.frame.height * groundFraction
            window.setFrame(NSRect(x: feetX - size.width / 2, y: feetY - size.height * groundFraction,
                                   width: size.width, height: size.height), display: true)
        } else {
            setFrameSize(size)
        }
        _captionBottom = -1
        if let window { placeCaption(in: window) } else { _caption.setBottom(max(2, size.height * groundFraction - 26)) }
    }

    func setSkin(_ skin: String, animated: Bool) {
        _poser.setSkin(skin, animated: animated)
    }

    func startPainting(_ plan: BuddyPaintingPlan) {
        _poser.startPainting(plan)
    }

    func setVisible(_ isVisible: Bool) {
        _isVisible = isVisible
        if isVisible {
            window?.orderFrontRegardless()
            startClock()
            startWatchdog()
        } else {
            window?.orderOut(nil)
            _displayLink?.invalidate()
            _displayLink = nil
        }
        _sceneView.isPlaying = isVisible
        _lastTimestamp = 0
    }

    private func preferredSize() -> NSSize {
        let side = (frameUnits * pointsPerUnit).rounded()
        return NSSize(width: side, height: side)
    }

    // MARK: - Frames

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateSharpness()
    }

    /// The frame clock: a display link of the screen the buddy is on, in step with its refresh.
    /// (A display link made from this view never fires: the see-through panel does not count as visible.)
    private func startClock() {
        _displayLink?.invalidate()
        _displayLink = nil
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        _fastest = Float(screen.maximumFramesPerSecond)
        let link = screen.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        _displayLink = link
        _linkScreen = screen
        // Starts smooth; `pace` settles it to what the buddy is doing.
        _frameRate = 0
        applyFrameRate(min(_moveRate, _fastest))
        if ProcessInfo.processInfo.environment["DB_TIMER"] != nil {
            // Testing with the displays asleep: display links only tick while a display is on.
            link.invalidate()
            _displayLink = nil
            let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick(at: CACurrentMediaTime()) }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private var _linkScreen: NSScreen?

    // MARK: - How often to draw

    /// The screen's fastest refresh, and the rate the buddy is drawn at now.
    private var _fastest: Float = 60
    private var _frameRate: Float = 0
    /// Smooth frames are kept a moment after the last movement, so a pause in motion does not stutter.
    private var _smoothUntil: CFTimeInterval = 0
    private let _restRate: Float = 30
    private let _sleepRate: Float = 20
    private let _moveRate: Float = 60
    private let _movingActivities: Set<String> = [BuddyActivity.walk, BuddyActivity.air, BuddyActivity.float, BuddyActivity.crouch,
                                                  BuddyActivity.land, BuddyActivity.fallen, BuddyActivity.workout]

    /// Draws only as often as what it is doing needs: every refresh while carried (it keeps up with the pointer),
    /// 60 a second while it moves or gestures, 30 at rest (breathing and swaying are slow), 20 asleep.
    private func pace(_ body: BuddyBody) {
        let now = CACurrentMediaTime()
        var rate = _restRate
        if body.activity == BuddyActivity.held {
            rate = _fastest
            _smoothUntil = now + 0.5
        } else if body.activity == BuddyActivity.nap || body.activity == BuddyActivity.deepSleep {
            rate = _sleepRate
        } else if _movingActivities.contains(body.activity) || _poser.isAnimating || body.isOffered {
            rate = _moveRate
            _smoothUntil = now + 0.4
        } else if now < _smoothUntil {
            rate = _moveRate
        }
        applyFrameRate(min(rate, _fastest))
    }

    private func applyFrameRate(_ rate: Float) {
        guard rate != _frameRate else { return }
        _frameRate = rate
        _displayLink?.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        _sceneView.preferredFramesPerSecond = Int(rate)
    }
    private var _watchdog: Timer?
    private var _lastTick: CFTimeInterval = 0

    /// Displays that sleep stop their display links; one made while a display was off may never start.
    /// Once a second, a clock that has gone quiet is made again.
    private func startWatchdog() {
        guard _watchdog == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self._isVisible, self._displayLink != nil else { return }
                if CACurrentMediaTime() - self._lastTick > 1.5 { self.startClock() }
            }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        _watchdog = timer
    }

    /// Moving to another screen: follow its refresh.
    private func followScreen() {
        guard let screen = window?.screen, screen != _linkScreen else { return }
        startClock()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateSharpness()
    }

    /// On a standard (non-Retina) screen the 3D view draws twice as many pixels each way and is shown scaled down,
    /// on top of multisampling: thin lines like the brows and the closed eyes stay smooth.
    private func updateSharpness() {
        let backing = window?.backingScaleFactor ?? 2
        let factor: CGFloat = backing < 2 ? 2 : 1
        _supersample = factor
        layoutScene()
        _sceneView.antialiasingMode = .multisampling4X
    }

    private var _supersample: CGFloat = 1

    private func layoutScene() {
        _sceneView.frame = bounds
        _sceneView.setBoundsSize(NSSize(width: bounds.width * _supersample, height: bounds.height * _supersample))
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutScene()
    }

    @objc private func step(_ link: CADisplayLink) {
        tick(at: link.timestamp)
    }

    private func tick(at timestamp: CFTimeInterval) {
        _lastTick = CACurrentMediaTime()
        let dt = _lastTimestamp == 0 ? 1.0 / 60 : min(0.1, timestamp - _lastTimestamp)
        _lastTimestamp = timestamp
        onFrame?(dt)
        followPointer()
        followScreen()
        trace(dt)
    }

    // MARK: - Debug trace (DB_TRACE=/folder): frame rate and a picture of the buddy every few seconds.

    private let _traceFolder = ProcessInfo.processInfo.environment["DB_TRACE"]
    private var _traceFrames = 0
    private var _traceTime: Double = 0
    private var _traceCount = 0
    var traceLine: (() -> String)?

    private var _tracedPlace: (x: Double, y: Double, activity: String)?

    /// Notes every frame in which the body moved further than it could at a fast run (a jump in place, not motion).
    private func traceJump(_ body: BuddyBody, dt: Double) {
        guard _traceFolder != nil else { return }
        defer { _tracedPlace = (body.x, body.y, body.activity) }
        guard let last = _tracedPlace else { return }
        let distance = hypot(body.x - last.x, body.y - last.y)
        // Faster than the hardest throw (22 body heights a second).
        guard distance > Double(_bodyHeight) * 0.2, distance / max(dt, 0.001) > Double(_bodyHeight) * 25 else { return }
        appendTrace(String(format: "JUMP %.0f pt in %.3f s: %@ (%.0f,%.0f) -> %@ (%.0f,%.0f) | %@\n", distance, dt, last.activity,
                           last.x, last.y, body.activity, body.x, body.y, traceLine?() ?? ""))
    }

    private func appendTrace(_ line: String) {
        guard let folder = _traceFolder else { return }
        let log = URL(fileURLWithPath: folder).appendingPathComponent("trace.log")
        if let handle = try? FileHandle(forWritingTo: log) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: log)
        }
    }

    private func trace(_ dt: Double) {
        guard let folder = _traceFolder else { return }
        _traceFrames += 1
        _traceTime += dt
        guard _traceTime >= 2 else { return }
        let metal = _sceneView.layer as? CAMetalLayer
        let pixels = metal.map { "\(Int($0.drawableSize.width))px scale \($0.contentsScale)" } ?? "layer \(type(of: _sceneView.layer))"
        let line = String(format: "%.0f fps %@ %@\n", Double(_traceFrames) / _traceTime, pixels, traceLine?() ?? "")
        _traceFrames = 0
        _traceTime = 0
        appendTrace(line)
        let image = _sceneView.snapshot()
        if let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent(String(format: "%03d.png", _traceCount)))
        }
        _traceCount += 1
    }

    /// The window is bigger than the buddy. Only the buddy itself takes clicks; everywhere else they go to what is behind.
    /// While a mouse button is held down in another app (a file being dragged), the buddy catches from a little further out.
    private func followPointer() {
        guard let window else { return }
        let pointer = NSEvent.mouseLocation
        let over = isPointerOverBody(pointer, in: window) || isPointerOverItem(pointer, in: window)
        let catching = _mouseDownAt == nil && NSEvent.pressedMouseButtons & 1 != 0 && isPointerOverBody(pointer, in: window, reach: 1.3)
        let shouldIgnore = !(over || catching || _mouseDownAt != nil)
        if window.ignoresMouseEvents != shouldIgnore { window.ignoresMouseEvents = shouldIgnore }
        if over != _isHovered, _mouseDownAt == nil {
            _isHovered = over
            onHover?(over)
        }
    }

    /// Where a point of the scene shows on the screen.
    private func screenPoint(_ point: SIMD3<Float>, in frame: NSRect) -> NSPoint {
        let tilt = CGFloat(_stage.figure.frame.tiltDegrees) * .pi / 180
        let x = CGFloat(point.x) * pointsPerUnit + frame.width / 2
        let y = frame.height * groundFraction + (CGFloat(point.y) * cos(tilt) - CGFloat(point.z) * sin(tilt)) * pointsPerUnit
        return NSPoint(x: frame.minX + x, y: frame.minY + y)
    }

    private func isPointerOverBody(_ pointer: NSPoint, in window: NSWindow, reach: CGFloat = 1) -> Bool {
        let figure = _stage.figure
        guard let head = figure.bones["head"], let torso = figure.bones["torso"] else { return false }
        let headCentre = screenPoint(head.simdConvertPosition(SIMD3(0, 0.55, 0), to: nil), in: window.frame)
        let torsoCentre = screenPoint(torso.simdConvertPosition(SIMD3(0, 0.12, 0), to: nil), in: window.frame)
        let headReach = 0.74 * pointsPerUnit * reach
        let torsoReach = 0.5 * pointsPerUnit * reach
        return hypot(pointer.x - headCentre.x, pointer.y - headCentre.y) < headReach
            || hypot(pointer.x - torsoCentre.x, pointer.y - torsoCentre.y) < torsoReach
    }

    /// Over the picture of the held files, in the arms or set down beside the buddy.
    private func isPointerOverItem(_ pointer: NSPoint, in window: NSWindow) -> Bool {
        guard !_heldItems.isEmpty, let rect = itemRect(in: window) else { return false }
        return rect.contains(pointer)
    }

    /// The held files' picture on the screen; nil while it is hidden.
    private func itemRect(in window: NSWindow) -> NSRect? {
        guard let placement = _heldItem.placement else { return nil }
        let centre = screenPoint(placement.centre, in: window.frame)
        let side = CGFloat(placement.size) * pointsPerUnit * 0.9
        return NSRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
    }

    // MARK: - Mouse

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            presentMenu(with: event)
            return
        }
        _mouseDownAt = NSEvent.mouseLocation
        _mouseDownOnItem = window.map { isPointerOverItem(NSEvent.mouseLocation, in: $0) } ?? false
        _isCarrying = false
    }

    /// Dragging the held files takes them out of the buddy's arms; dragging anywhere else on it picks the buddy up.
    override func mouseDragged(with event: NSEvent) {
        guard let start = _mouseDownAt else { return }
        let point = NSEvent.mouseLocation
        guard !_isCarrying, hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        if _mouseDownOnItem {
            handOver(with: event)
        } else if onGrab?(Double(start.x), Double(start.y)) ?? false {
            _isCarrying = true
        } else {
            // It hopped out of the way: this press is over, and is not a click either.
            _mouseDownAt = nil
        }
    }

    override func mouseUp(with event: NSEvent) {
        let wasPressed = _mouseDownAt != nil
        _mouseDownAt = nil
        if _isCarrying {
            _isCarrying = false
            onRelease?()
        } else if wasPressed {
            onClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        presentMenu(with: event)
    }

    private func presentMenu(with event: NSEvent) {
        guard let entries = menuProvider?() else { return }
        let menu = _menuRenderer.menu(for: entries) { [weak self] command, value in
            self?.onCommand?(command, value)
        }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    // MARK: - Files dropped on the buddy

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        offer(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        offer(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        setOffered(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        setOffered(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        _isOffered
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let items = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        guard !items.isEmpty else { return false }
        _isOffered = false
        onReceive?(items)
        return true
    }

    /// Takes files from other apps (not the ones it is handing over itself) when they are over the buddy.
    private func offer(_ sender: NSDraggingInfo) -> NSDragOperation {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let window, (sender.draggingSource as AnyObject?) !== self,
              sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: options),
              isPointerOverBody(window.convertPoint(toScreen: sender.draggingLocation), in: window, reach: 1.3) else {
            setOffered(false)
            return []
        }
        setOffered(true)
        let allowed = sender.draggingSourceOperationMask
        // The files stay where they are: the buddy only holds on to them.
        return [NSDragOperation.copy, .link, .generic, .move].first { allowed.contains($0) } ?? []
    }

    private func setOffered(_ isOffered: Bool) {
        guard isOffered != _isOffered else { return }
        _isOffered = isOffered
        onOffer?(isOffered)
    }

    // MARK: - Files dragged out of its arms

    private func handOver(with event: NSEvent) {
        guard let window, !_heldItems.isEmpty, let rect = itemRect(in: window) else { return }
        _mouseDownAt = nil
        _mouseDownOnItem = false
        let origin = convert(window.convertPoint(fromScreen: rect.origin), from: nil)
        let frame = NSRect(origin: origin, size: rect.size)
        let single = _heldItems.count == 1
        let items = _heldItems.map { url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let image = single ? (_heldPicture ?? NSWorkspace.shared.icon(forFile: url.path)) : NSWorkspace.shared.icon(forFile: url.path)
            item.setDraggingFrame(frame, contents: image)
            return item
        }
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .pile
        onHandOverBegan?()
    }
}

extension BuddyStageView: NSDraggingSource {
    /// Out of the app the files go wherever the user drops them, the way Finder would move or copy them there.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onHandOverEnded?(operation != [])
    }
}
