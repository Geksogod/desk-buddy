import AppKit

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let coordinator = AppCoordinator()
    application.delegate = coordinator
    application.setActivationPolicy(.accessory)
    // NSApplication holds its delegate weakly, so the coordinator is kept alive here.
    withExtendedLifetime(coordinator) { application.run() }
}
