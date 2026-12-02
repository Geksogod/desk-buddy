import AppKit
import CoreGraphics

/// Reads the screens and the windows of other apps. Window positions need no permission.
@MainActor
final class DesktopWorld: BuddyWorldSensing {
    private let _ownProcess = Int(ProcessInfo.processInfo.processIdentifier)

    func world(bodyHeight: Double) -> BuddyWorld {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return BuddyWorld() }
        let primaryHeight = Double(primary.frame.maxY)
        var world = BuddyWorld()
        for (index, screen) in screens.enumerated() {
            let area = screen.visibleFrame
            world.areas.append(BuddyArea(minX: Double(area.minX), minY: Double(area.minY), maxX: Double(area.maxX), maxY: Double(area.maxY)))
            world.surfaces.append(BuddySurface(owner: -(index + 1), minX: Double(area.minX), maxX: Double(area.maxX), y: Double(area.minY)))
        }
        let windows = visibleWindows(primaryHeight: primaryHeight)
        for (index, window) in windows.enumerated() {
            let top = window.maxY
            guard let area = world.areas.first(where: { $0.contains(x: (window.minX + window.maxX) / 2, y: top) }),
                  top + bodyHeight * 1.05 <= area.maxY else { continue }
            var pieces = [(max(window.minX, area.minX), min(window.maxX, area.maxX))]
            // Windows in front that cover this edge cut it into pieces.
            for front in windows[..<index] where front.minY <= top + 1 && front.maxY >= top - 1 {
                pieces = pieces.flatMap { piece -> [(Double, Double)] in
                    if front.maxX <= piece.0 || front.minX >= piece.1 { return [piece] }
                    var rest: [(Double, Double)] = []
                    if front.minX > piece.0 { rest.append((piece.0, front.minX)) }
                    if front.maxX < piece.1 { rest.append((front.maxX, piece.1)) }
                    return rest
                }
            }
            for piece in pieces where piece.1 - piece.0 > bodyHeight * 0.9 {
                world.surfaces.append(BuddySurface(owner: window.number, minX: piece.0, maxX: piece.1, y: top))
            }
        }
        return world
    }

    func windowTop(_ number: Int) -> (minX: Double, maxX: Double, y: Double)? {
        guard let primary = NSScreen.screens.first,
              let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(number)) as? [[String: Any]],
              let info = list.first, (info[kCGWindowIsOnscreen as String] as? Bool) == true,
              let bounds = info[kCGWindowBounds as String] as? [String: Double] else { return nil }
        let x = bounds["X"] ?? 0, y = bounds["Y"] ?? 0, width = bounds["Width"] ?? 0
        return (x, x + width, Double(primary.frame.maxY) - y)
    }

    private struct Window {
        let number: Int
        let minX: Double
        let minY: Double
        let maxX: Double
        let maxY: Double
    }

    /// Normal windows of other apps on the current Space, front to back, in AppKit coordinates.
    private func visibleWindows(primaryHeight: Double) -> [Window] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  (info[kCGWindowOwnerPID as String] as? Int) != _ownProcess,
                  ((info[kCGWindowAlpha as String] as? Double) ?? 1) > 0.1,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? [String: Double] else { return nil }
            let x = bounds["X"] ?? 0, y = bounds["Y"] ?? 0, width = bounds["Width"] ?? 0, height = bounds["Height"] ?? 0
            guard width >= 160, height >= 80 else { return nil }
            return Window(number: number, minX: x, minY: primaryHeight - y - height, maxX: x + width, maxY: primaryHeight - y)
        }
    }
}

@MainActor
final class DesktopInput: BuddyInputSensing {
    /// DB_AWAKE=1 pretends the user is at the computer, for testing while away.
    private let _stayAwake = ProcessInfo.processInfo.environment["DB_AWAKE"] != nil

    func sample() -> BuddyInput {
        let pointer = NSEvent.mouseLocation
        var input = BuddyInput()
        input.pointerX = Double(pointer.x)
        input.pointerY = Double(pointer.y)
        if let anyInput = CGEventType(rawValue: ~0) {
            input.userIdleSeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        }
        input.keyIdleSeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        if _stayAwake { input.userIdleSeconds = 0 }
        return input
    }
}

/// Mouse clicks in other apps. Watching mouse clicks needs no permission; key presses would.
@MainActor
final class DesktopClickWatcher: BuddyClickWatching {
    private var _monitor: Any?

    func start(_ onClick: @escaping (Double, Double) -> Void) {
        stop()
        _monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            let point = NSEvent.mouseLocation
            MainActor.assumeIsolated { onClick(Double(point.x), Double(point.y)) }
        }
    }

    func stop() {
        if let monitor = _monitor { NSEvent.removeMonitor(monitor) }
        _monitor = nil
    }
}

final class SystemRandom: BuddyRandomizing {
    func next() -> Double {
        Double.random(in: 0..<1)
    }
}
