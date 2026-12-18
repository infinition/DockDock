import AppKit
import Foundation
import Testing
@testable import DockDockCore

@MainActor
struct OverlaySpaceManagerTests {
    final class MockState: @unchecked Sendable {
        var nextSpaceID: UInt64 = 100
        var createdSpaces: [UInt64] = []
        var added: [(Int, UInt64)] = []
        var removed: [(Int, UInt64)] = []
        var destroyed: [UInt64] = []
    }

    @Test
    func lazyCreationIdempotentAttachAndReleaseRecreation() {
        let state = MockState()
        let backend = OverlaySpaceManager.Backend(
            createSpace: {
                let id = state.nextSpaceID
                state.nextSpaceID += 1
                state.createdSpaces.append(id)
                return id
            },
            addWindow: { win, space in
                state.added.append((win, space))
            },
            removeWindow: { win, space in
                state.removed.append((win, space))
            },
            destroySpace: { space in
                state.destroyed.append(space)
            }
        )

        let manager = OverlaySpaceManager(backendProvider: { backend })

        #expect(!manager.isStationarySpaceActive)
        #expect(!manager.attach(windowNumber: 0))
        #expect(!manager.attach(windowNumber: -1))
        #expect(state.createdSpaces.isEmpty)

        #expect(manager.attach(windowNumber: 42))
        #expect(manager.isStationarySpaceActive)
        #expect(state.createdSpaces == [100])
        #expect(state.added.count == 1)
        #expect(state.added[0] == (42, 100))

        #expect(manager.attach(windowNumber: 99))
        #expect(state.createdSpaces == [100])
        #expect(state.added.count == 2)
        #expect(state.added[1] == (99, 100))

        manager.detach(windowNumber: 42)
        #expect(state.removed.count == 1)
        #expect(state.removed[0] == (42, 100))

        #expect(manager.release())
        #expect(!manager.isStationarySpaceActive)
        #expect(state.destroyed == [100])
        #expect(!manager.release())

        // Subsequent attach recreates a fresh Space
        #expect(manager.attach(windowNumber: 77))
        #expect(state.createdSpaces == [100, 101])
        #expect(state.added.last! == (77, 101))
        #expect(manager.release())
    }

    @Test
    func gracefulFallbackWhenSkyLightUnavailable() {
        let manager = OverlaySpaceManager(backendProvider: { nil })
        #expect(!manager.attach(windowNumber: 123))
        #expect(!manager.isStationarySpaceActive)
        #expect(!manager.release())
    }

    @Test
    func realSkyLightIntegrationSmokeTest() {
        _ = NSApplication.shared
        let panel = DockPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80))
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!panel.collectionBehavior.contains(.stationary))

        let manager = OverlaySpaceManager()
        let attached = manager.attach(panel)
        #expect(attached, "Expected SkyLight stationary Space attachment to succeed on this macOS host")
        #expect(manager.isStationarySpaceActive)

        manager.detach(panel)
        #expect(manager.release())
        #expect(!manager.isStationarySpaceActive)
    }
}
