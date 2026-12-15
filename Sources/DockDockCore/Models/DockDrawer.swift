import Foundation

public struct DockDrawer: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var items: [DockItem]

    public init(id: UUID = UUID(), name: String, items: [DockItem] = []) {
        self.id = id
        self.name = name
        self.items = items
    }
}
