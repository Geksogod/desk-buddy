import AppKit
import CoreGraphics

/// The buddy's finished paintings, saved as pictures in ~/Library/Application Support/Desk Buddy/Paintings.
@MainActor
final class PaintingGallery: BuddyGalleryKeeping {
    private let _renderer: BuddyPaintingRendering
    private let _fileManager = FileManager.default
    /// Big enough to look at properly: 4 by 3.2 inches at 300 dpi.
    private let _size = CGSize(width: 1200, height: 945)

    init(renderer: BuddyPaintingRendering) {
        _renderer = renderer
    }

    var folder: URL {
        let base = _fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Desk Buddy/Paintings", isDirectory: true)
    }

    var hasPaintings: Bool {
        ((try? _fileManager.contentsOfDirectory(atPath: folder.path)) ?? []).contains { $0.hasSuffix(".png") }
    }

    @discardableResult
    func save(_ plan: BuddyPaintingPlan) -> URL? {
        guard let image = _renderer.image(for: plan, size: _size) else { return nil }
        try? _fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        let name = "\(formatter.string(from: Date())) \(plan.title).png"
        let file = folder.appendingPathComponent(name)
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let png = bitmap.representation(using: .png, properties: [:]), (try? png.write(to: file)) != nil else { return nil }
        return file
    }
}
