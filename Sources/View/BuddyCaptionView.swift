import AppKit

/// The small pill of text under the buddy: the timer, a remark.
@MainActor
final class BuddyCaptionView: NSView {
    private let _pill = CALayer()
    private let _text = CATextLayer()
    private let _height: CGFloat = 22
    private let _font: NSFont
    private let _inkColor = NSColor(srgbRed: 0.17, green: 0.18, blue: 0.35, alpha: 1)
    private var _textSize = CGSize.zero
    /// Distance from the bottom edge of the view to the pill.
    private var _bottom: CGFloat = 4

    init() {
        let base = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        _font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 11.5) } ?? base
        super.init(frame: .zero)
        layer = CALayer()
        wantsLayer = true
        _pill.backgroundColor = NSColor.white.withAlphaComponent(0.94).cgColor
        _pill.borderColor = NSColor(srgbRed: 0.78, green: 0.76, blue: 0.95, alpha: 1).cgColor
        _pill.borderWidth = 0.5
        _pill.cornerRadius = _height / 2
        _pill.shadowColor = _inkColor.cgColor
        _pill.shadowOpacity = 0.22
        _pill.shadowRadius = 3
        _pill.shadowOffset = CGSize(width: 0, height: -1)
        _pill.isHidden = true
        _text.alignmentMode = .center
        _text.truncationMode = .end
        _pill.addSublayer(_text)
        layer?.addSublayer(_pill)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("BuddyCaptionView is created in code")
    }

    /// Clicks go through to the buddy underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ text: String?) {
        guard let text, !text.isEmpty else {
            _pill.isHidden = true
            return
        }
        let attributed = NSAttributedString(string: text, attributes: [.font: _font, .foregroundColor: _inkColor])
        let size = attributed.size()
        _textSize = CGSize(width: ceil(size.width), height: ceil(size.height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        _text.string = attributed
        _pill.isHidden = false
        arrange()
        CATransaction.commit()
    }

    /// How tall the pill is.
    var pillHeight: CGFloat { _height }

    func setBottom(_ bottom: CGFloat) {
        _bottom = bottom
        arrange()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        arrange()
    }

    private func arrange() {
        let padding: CGFloat = 10
        let width = min(bounds.width - 8, _textSize.width + padding * 2)
        _text.contentsScale = window?.backingScaleFactor ?? 2
        _pill.frame = CGRect(x: (bounds.width - width) / 2, y: _bottom, width: width, height: _height)
        _text.frame = CGRect(x: padding, y: (_height - _textSize.height) / 2, width: width - padding * 2, height: _textSize.height)
    }
}
