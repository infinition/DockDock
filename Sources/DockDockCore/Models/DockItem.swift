import Foundation

public enum DockItemKind: String, Codable, Sendable, Equatable {
    case application
    case folder
    case file
}

public enum FolderDisplayMode: String, Codable, Sendable, Equatable {
    case stackGrid
    case finder
}

public struct DockItem: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var path: String
    public var kind: DockItemKind
    public var customLabel: String?
    public var folderDisplayMode: FolderDisplayMode

    public init(
        id: UUID = UUID(),
        path: String,
        kind: DockItemKind,
        customLabel: String? = nil,
        folderDisplayMode: FolderDisplayMode = .stackGrid
    ) {
        self.id = id
        self.path = path
        self.kind = kind
        self.customLabel = customLabel
        self.folderDisplayMode = folderDisplayMode
    }

    public var url: URL {
        URL(fileURLWithPath: path)
    }

    public var displayName: String {
        if let customLabel, !customLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return customLabel
        }
        let last = url.lastPathComponent
        if kind == .application, last.lowercased().hasSuffix(".app") {
            return String(last.dropLast(4))
        }
        return FileManager.default.displayName(atPath: path)
    }

    public var exists: Bool {
        FileManager.default.fileExists(atPath: path)
    }

    public static func detectKind(for url: URL) -> DockItemKind {
        let standardized = url.standardizedFileURL
        if standardized.pathExtension.lowercased() == "app" {
            return .application
        }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDir), isDir.boolValue {
            return .folder
        }
        return .file
    }

    public static func from(url: URL) -> DockItem {
        let standardized = url.standardizedFileURL
        let kind = detectKind(for: standardized)
        return DockItem(
            path: standardized.path,
            kind: kind,
            folderDisplayMode: kind == .folder ? .stackGrid : .finder
        )
    }
}
