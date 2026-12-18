import AppKit
import Darwin
import Foundation

/// Manages a dedicated stationary SkyLight Space on macOS so floating overlay panels
/// (DockDock, folder stacks, background app picker) remain pinned in place during
/// 3-finger Space / virtual desktop transitions instead of sliding away or duplicating.
///
/// Uses dynamic dlopen/dlsym lookup against SkyLight.framework and degrades
/// gracefully to standard AppKit .canJoinAllSpaces behavior if any symbol is unavailable.
@MainActor
public final class OverlaySpaceManager {
    public struct Backend: Sendable {
        public let createSpace: @Sendable () -> UInt64?
        public let addWindow: @Sendable (_ windowNumber: Int, _ spaceID: UInt64) -> Void
        public let removeWindow: @Sendable (_ windowNumber: Int, _ spaceID: UInt64) -> Void
        public let destroySpace: @Sendable (_ spaceID: UInt64) -> Void

        public init(
            createSpace: @escaping @Sendable () -> UInt64?,
            addWindow: @escaping @Sendable (_ windowNumber: Int, _ spaceID: UInt64) -> Void,
            removeWindow: @escaping @Sendable (_ windowNumber: Int, _ spaceID: UInt64) -> Void,
            destroySpace: @escaping @Sendable (_ spaceID: UInt64) -> Void
        ) {
            self.createSpace = createSpace
            self.addWindow = addWindow
            self.removeWindow = removeWindow
            self.destroySpace = destroySpace
        }
    }

    public static let shared = OverlaySpaceManager()

    private let backendProvider: @Sendable () -> Backend?
    private var backendLoaded = false
    private var backend: Backend?
    private var spaceID: UInt64?

    public convenience init() {
        self.init(backendProvider: { SkyLightLoader.load() })
    }

    public init(backendProvider: @escaping @Sendable () -> Backend?) {
        self.backendProvider = backendProvider
    }

    /// True when SkyLight symbols loaded and a stationary Space is currently active.
    public var isStationarySpaceActive: Bool {
        spaceID != nil
    }

    /// Attaches a window to the stationary overlay Space.
    /// Returns true if attached via SkyLight, false if unavailable or window has no server ID yet.
    @discardableResult
    public func attach(_ window: NSWindow) -> Bool {
        attach(windowNumber: window.windowNumber)
    }

    /// Attaches a raw window server window number to the stationary overlay Space.
    @discardableResult
    public func attach(windowNumber: Int) -> Bool {
        guard windowNumber > 0 else { return false }
        guard let activeBackend = resolveBackend() else { return false }
        guard let activeSpace = ensureSpace(using: activeBackend) else { return false }
        activeBackend.addWindow(windowNumber, activeSpace)
        return true
    }

    /// Detaches a window from the stationary overlay Space (e.g. when a transient panel is dismissed).
    public func detach(_ window: NSWindow) {
        detach(windowNumber: window.windowNumber)
    }

    /// Detaches a raw window server window number from the stationary overlay Space.
    public func detach(windowNumber: Int) {
        guard windowNumber > 0, let activeBackend = backend, let activeSpace = spaceID else { return }
        activeBackend.removeWindow(windowNumber, activeSpace)
    }

    /// Hides and destroys the stationary Space. Safe to call multiple times; a subsequent
    /// attach recreates the Space if shutdown is cancelled.
    @discardableResult
    public func release() -> Bool {
        guard let activeSpace = spaceID, let activeBackend = backend else { return false }
        spaceID = nil
        activeBackend.destroySpace(activeSpace)
        return true
    }

    private func resolveBackend() -> Backend? {
        if !backendLoaded {
            backendLoaded = true
            backend = backendProvider()
        }
        return backend
    }

    private func ensureSpace(using activeBackend: Backend) -> UInt64? {
        if let existing = spaceID {
            return existing
        }
        guard let created = activeBackend.createSpace(), created != 0 else {
            return nil
        }
        spaceID = created
        return created
    }
}

private enum SkyLightLoader {
    private static let skyLightPath = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
    private static let stationarySpaceLevel: Int32 = Int32.max

    private typealias SLSMainConnectionIDFn = @convention(c) () -> Int32
    private typealias SLSSpaceCreateFn = @convention(c) (Int32, Int32, UnsafeRawPointer?) -> UInt64
    private typealias SLSSpaceSetAbsoluteLevelFn = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias SLSShowSpacesFn = @convention(c) (Int32, CFArray) -> Void
    private typealias SLSAddWindowsToSpacesFn = @convention(c) (Int32, CFArray, CFArray) -> Void
    private typealias SLSRemoveWindowsFromSpacesFn = @convention(c) (Int32, CFArray, CFArray) -> Void
    private typealias SLSHideSpacesFn = @convention(c) (Int32, CFArray) -> Void
    private typealias SLSSpaceDestroyFn = @convention(c) (Int32, UInt64) -> Void

    static func load() -> OverlaySpaceManager.Backend? {
        guard let handle = dlopen(skyLightPath, RTLD_LAZY) else {
            return nil
        }

        func symbol<T>(_ name: String, as type: T.Type) -> T? {
            guard let ptr = dlsym(handle, name) else { return nil }
            return unsafeBitCast(ptr, to: type)
        }

        guard
            let mainConnectionID = symbol("SLSMainConnectionID", as: SLSMainConnectionIDFn.self),
            let spaceCreate = symbol("SLSSpaceCreate", as: SLSSpaceCreateFn.self),
            let spaceSetAbsoluteLevel = symbol("SLSSpaceSetAbsoluteLevel", as: SLSSpaceSetAbsoluteLevelFn.self),
            let showSpaces = symbol("SLSShowSpaces", as: SLSShowSpacesFn.self),
            let addWindowsToSpaces = symbol("SLSAddWindowsToSpaces", as: SLSAddWindowsToSpacesFn.self),
            let hideSpaces = symbol("SLSHideSpaces", as: SLSHideSpacesFn.self),
            let spaceDestroy = symbol("SLSSpaceDestroy", as: SLSSpaceDestroyFn.self)
        else {
            return nil
        }

        let removeWindowsFromSpaces = symbol("SLSRemoveWindowsFromSpaces", as: SLSRemoveWindowsFromSpacesFn.self)

        return OverlaySpaceManager.Backend(
            createSpace: {
                let conn = mainConnectionID()
                let space = spaceCreate(conn, 1, nil)
                guard space != 0 else { return nil }
                _ = spaceSetAbsoluteLevel(conn, space, stationarySpaceLevel)
                let spaces = [NSNumber(value: space)] as CFArray
                showSpaces(conn, spaces)
                return space
            },
            addWindow: { windowNumber, space in
                let conn = mainConnectionID()
                let windows = [NSNumber(value: windowNumber)] as CFArray
                let spaces = [NSNumber(value: space)] as CFArray
                addWindowsToSpaces(conn, windows, spaces)
            },
            removeWindow: { windowNumber, space in
                guard let removeWindowsFromSpaces else { return }
                let conn = mainConnectionID()
                let windows = [NSNumber(value: windowNumber)] as CFArray
                let spaces = [NSNumber(value: space)] as CFArray
                removeWindowsFromSpaces(conn, windows, spaces)
            },
            destroySpace: { space in
                let conn = mainConnectionID()
                let spaces = [NSNumber(value: space)] as CFArray
                hideSpaces(conn, spaces)
                spaceDestroy(conn, space)
            }
        )
    }
}
