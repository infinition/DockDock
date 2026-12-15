import Foundation

public struct DockSettings: Codable, Sendable, Equatable {
    public var iconSize: Double
    public var magnificationEnabled: Bool
    public var magnificationScale: Double
    public var autoHideOnMouseLeave: Bool
    public var hideDelay: Double
    public var verticalScrollThreshold: Double
    public var horizontalScrollThreshold: Double
    public var naturalHorizontalSwipe: Bool
    public var invertVerticalReveal: Bool
    public var showDrawerBar: Bool
    public var showRunningIndicators: Bool
    public var gapAboveNativeDock: Double
    public var language: AppLanguage
    public var launchAtLogin: Bool

    public init(
        iconSize: Double = 50,
        magnificationEnabled: Bool = true,
        magnificationScale: Double = 1.45,
        autoHideOnMouseLeave: Bool = true,
        hideDelay: Double = 0.50,
        verticalScrollThreshold: Double = 16,
        horizontalScrollThreshold: Double = 34,
        naturalHorizontalSwipe: Bool = true,
        invertVerticalReveal: Bool = false,
        showDrawerBar: Bool = true,
        showRunningIndicators: Bool = true,
        gapAboveNativeDock: Double = 10,
        language: AppLanguage = .system,
        launchAtLogin: Bool = false
    ) {
        self.iconSize = iconSize
        self.magnificationEnabled = magnificationEnabled
        self.magnificationScale = magnificationScale
        self.autoHideOnMouseLeave = autoHideOnMouseLeave
        self.hideDelay = hideDelay
        self.verticalScrollThreshold = verticalScrollThreshold
        self.horizontalScrollThreshold = horizontalScrollThreshold
        self.naturalHorizontalSwipe = naturalHorizontalSwipe
        self.invertVerticalReveal = invertVerticalReveal
        self.showDrawerBar = showDrawerBar
        self.showRunningIndicators = showRunningIndicators
        self.gapAboveNativeDock = gapAboveNativeDock
        self.language = language
        self.launchAtLogin = launchAtLogin
    }

    public mutating func clamp() {
        iconSize = min(max(iconSize, 32), 72)
        magnificationScale = min(max(magnificationScale, 1.10), 1.85)
        hideDelay = min(max(hideDelay, 0.15), 2.50)
        verticalScrollThreshold = min(max(verticalScrollThreshold, 6), 60)
        horizontalScrollThreshold = min(max(horizontalScrollThreshold, 12), 100)
        gapAboveNativeDock = min(max(gapAboveNativeDock, 2), 32)
    }
}

public struct DockConfiguration: Codable, Sendable, Equatable {
    public var version: Int
    public var settings: DockSettings
    public var drawers: [DockDrawer]
    public var activeDrawerIndex: Int

    public init(
        version: Int = 1,
        settings: DockSettings = DockSettings(),
        drawers: [DockDrawer] = [],
        activeDrawerIndex: Int = 0
    ) {
        self.version = version
        self.settings = settings
        self.drawers = drawers
        self.activeDrawerIndex = activeDrawerIndex
    }
}
