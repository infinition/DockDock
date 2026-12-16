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

    func testSwitchDrawerInfiniteWrapAround() {
        let configURL = tempDir.appendingPathComponent("config2.json")
        let store = DockStore(configURL: configURL, localizer: Localizer())
        store.addDrawer(name: "Third")
        let count = store.drawers.count
        XCTAssertGreaterThanOrEqual(count, 3)

        // Wrap backward from first drawer to last drawer
        store.selectDrawer(at: 0)
        XCTAssertTrue(store.switchDrawer(by: -1))
        XCTAssertEqual(store.activeDrawerIndex, count - 1)

        // Wrap forward from last drawer back to first drawer
        XCTAssertTrue(store.switchDrawer(by: 1))
        XCTAssertEqual(store.activeDrawerIndex, 0)

        // Normal forward step
        XCTAssertTrue(store.switchDrawer(by: 1))
        XCTAssertEqual(store.activeDrawerIndex, 1)
    }

    func testCloudMirrorSyncAndReload() throws {
        let localURL = tempDir.appendingPathComponent("local/config.json")
        let fakeCloudRoot = tempDir.appendingPathComponent("CloudDocs", isDirectory: true)
        let cloudURL = fakeCloudRoot.appendingPathComponent("DockDock/config.json")
        try FileManager.default.createDirectory(at: fakeCloudRoot, withIntermediateDirectories: true)

        let store = DockStore(configURL: localURL, cloudConfigURL: cloudURL, localizer: Localizer())
        XCTAssertTrue(store.isUsingICloudSync)
        store.addDrawer(name: "CloudDrawer")

        XCTAssertTrue(FileManager.default.fileExists(atPath: cloudURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: localURL.path))

        // Simulate a fresh Mac loading only from the synced cloud file.
        let freshLocalURL = tempDir.appendingPathComponent("freshLocal/config.json")
        let secondMac = DockStore(configURL: freshLocalURL, cloudConfigURL: cloudURL, localizer: Localizer())
        XCTAssertTrue(secondMac.drawers.contains(where: { $0.name == "CloudDrawer" }))
        store.stopCloudWatcher()
        secondMac.stopCloudWatcher()
    }

    func testSettingsMigrationAndClamping() throws {
        // Legacy JSON with magnificationEnabled only (no hoverEffect / glassClarity / hapticIntensity).
        let legacyJSON = """
        {
          "iconSize": 50,
          "magnificationEnabled": false,
          "magnificationScale": 1.4,
          "autoHideOnMouseLeave": true,
          "hideDelay": 0.5,
          "verticalScrollThreshold": 16,
          "horizontalScrollThreshold": 34,
          "naturalHorizontalSwipe": true,
          "invertVerticalReveal": false,
          "showDrawerBar": false,
          "showRunningIndicators": true,
          "gapAboveNativeDock": 10,
          "language": "en",
          "launchAtLogin": false
        }
        """.data(using: .utf8)!

        var decoded = try JSONDecoder().decode(DockSettings.self, from: legacyJSON)
        XCTAssertEqual(decoded.hoverEffect, .none)
        XCTAssertEqual(decoded.glassClarity, 0.92, accuracy: 0.001)
        XCTAssertTrue(decoded.hapticFeedbackEnabled)
        XCTAssertEqual(decoded.hapticIntensity, .medium)

        decoded.glassClarity = 1.8
        decoded.clamp()
        XCTAssertEqual(decoded.glassClarity, 1.0, accuracy: 0.001)
    }
}
