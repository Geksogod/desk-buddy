import AppKit
import ServiceManagement

/// Fires once a second, also while a menu is open.
@MainActor
final class SecondTicker: Ticking {
    private var _timer: Timer?

    func start(_ onTick: @escaping () -> Void) {
        stop()
        let timer = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { onTick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        _timer = timer
    }

    func stop() {
        _timer?.invalidate()
        _timer = nil
    }
}

@MainActor
final class LoginItemService: LoginItemControlling {
    var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    func setEnabled(_ isEnabled: Bool) -> Bool {
        do {
            if isEnabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            return false
        }
    }
}

@MainActor
final class SystemChime: ChimePlaying {
    func play() {
        NSSound(named: "Glass")?.play()
    }
}


@MainActor
final class WorkspaceFiles: FileOpening {
    func open(_ items: [URL]) {
        for item in items { NSWorkspace.shared.open(item) }
    }

    func reveal(_ items: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(items)
    }
}
