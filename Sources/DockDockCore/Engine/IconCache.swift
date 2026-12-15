import AppKit
import Foundation

@MainActor
public final class IconCache {
    public static let shared = IconCache()

    private var cache: [String: NSImage] = [:]
    private let maxEntries = 256

    public init() {}

    public func icon(forPath path: String) -> NSImage {
        if let existing = cache[path] {
            return existing
        }

        let image: NSImage
        if FileManager.default.fileExists(atPath: path) {
            image = NSWorkspace.shared.icon(forFile: path)
        } else {
            image = NSImage(systemSymbolName: "questionmark.app.dashed", accessibilityDescription: nil)
                ?? NSImage(size: NSSize(width: 64, height: 64))
        }
        image.size = NSSize(width: 128, height: 128)

        if cache.count >= maxEntries {
            cache.removeAll(keepingCapacity: true)
        }
        cache[path] = image
        return image
    }

    public func invalidate(path: String) {
        cache.removeValue(forKey: path)
    }

    public func clear() {
        cache.removeAll()
    }
}
