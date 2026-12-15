import Foundation
import XCTest
@testable import DockDockCore

@MainActor
final class DockStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("DockDockTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testDrawerLifecycleAndPersistence() throws {
        let configURL = tempDir.appendingPathComponent("config.json")
        let localizer = Localizer()
        localizer.setLanguage(.en)

        let store = DockStore(configURL: configURL, localizer: localizer)
        let initialCount = store.drawers.count
        XCTAssertGreaterThanOrEqual(initialCount, 2)

        let created = store.addDrawer(name: "Work")
        XCTAssertEqual(store.drawers.count, initialCount + 1)
        XCTAssertEqual(store.activeDrawer.id, created.id)

        store.renameDrawer(id: created.id, to: "Studio")
        XCTAssertEqual(store.activeDrawer.name, "Studio")

        // Add two temporary directories and verify deduplication.
        let folderA = tempDir.appendingPathComponent("FolderA", isDirectory: true)
        let folderB = tempDir.appendingPathComponent("FolderB", isDirectory: true)
        try FileManager.default.createDirectory(at: folderA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folderB, withIntermediateDirectories: true)

        let added = store.addItems(from: [folderA, folderB, folderA])
        XCTAssertEqual(added, 2)
        XCTAssertEqual(store.activeDrawer.items.count, 2)

        // Reorder items inside drawer.
        store.moveItem(inDrawerAt: store.activeDrawerIndex, from: 0, to: 1)
        XCTAssertEqual(store.activeDrawer.items.first?.path, folderB.standardizedFileURL.path)

        // Reload from disk and verify persistence round-trip.
        let reloaded = DockStore(configURL: configURL, localizer: localizer)
        XCTAssertEqual(reloaded.drawers.count, initialCount + 1)
        XCTAssertEqual(reloaded.activeDrawer.name, "Studio")
        XCTAssertEqual(reloaded.activeDrawer.items.count, 2)
        XCTAssertEqual(reloaded.activeDrawer.items.first?.path, folderB.standardizedFileURL.path)

        // Delete drawer and verify safe bounds.
        reloaded.deleteDrawer(id: created.id)
        XCTAssertEqual(reloaded.drawers.count, initialCount)
        XCTAssertLessThan(reloaded.activeDrawerIndex, reloaded.drawers.count)
    }

    func testSwitchDrawerBounds() {
        let configURL = tempDir.appendingPathComponent("config2.json")
        let store = DockStore(configURL: configURL, localizer: Localizer())
        store.selectDrawer(at: 0)

        XCTAssertFalse(store.switchDrawer(by: -1))
        XCTAssertTrue(store.switchDrawer(by: 1))
        XCTAssertEqual(store.activeDrawerIndex, 1)
    }
}
