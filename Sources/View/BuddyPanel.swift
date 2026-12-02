import AppKit

/// Borderless see-through window that stays above other windows, on every Space and over full-screen apps.
/// It never takes keyboard focus, so typing stays in the app you are working in.
final class BuddyPanel: NSPanel {
    init(contentView: NSView) {
        super.init(contentRect: NSRect(origin: .zero, size: contentView.frame.size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        self.contentView = contentView
    }

    /// The buddy may hang over the edge of a screen, in mid-jump or carried by the pointer.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
