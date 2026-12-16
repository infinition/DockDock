import Foundation

public struct DockSettings: Codable, Sendable, Equatable {
    public var matchNativeDockSize: Bool
    public var iconSize: Double
    public var magnificationEnabled: Bool
    public var magnificationScale: Double
    public var autoHideOnMouseLeave: Bool
    public var hideDelay: Double
    public var verticalScrollThreshold: Double
    public var horizontalScrollThreshold: Double
    public var naturalHorizontalSwipe: Bool
    public var invertVerticalReveal: Bool
    public var scrollDownToShowDesktop: Bool
    public var scrollUpAgainToFillWindow: Bool
    public var showDrawerBar: Bool
    public var showRunningIndicators: Bool
    public var gapAboveNativeDock: Double
    public var language: AppLanguage
    public var launchAtLogin: Bool
    public var iCloudSyncEnabled: Bool

    public init(
        matchNativeDockSize: Bool = true,
        iconSize: Double = 54,
        magnificationEnabled: Bool = true,
        magnificationScale: Double = 1.38,
        autoHideOnMouseLeave: Bool = true,
        hideDelay: Double = 0.55,
        verticalScrollThreshold: Double = 16,
        horizontalScrollThreshold: Double = 34,
        naturalHorizontalSwipe: Bool = true,
        invertVerticalReveal: Bool = false,
        scrollDownToShowDesktop: Bool = true,
        scrollUpAgainToFillWindow: Bool = true,
        showDrawerBar: Bool = false,
        showRunningIndicators: Bool = true,
        gapAboveNativeDock: Double = 10,
        language: AppLanguage = .system,
        launchAtLogin: Bool = false,
        iCloudSyncEnabled: Bool = true
    ) {
        self.matchNativeDockSize = matchNativeDockSize
        self.iconSize = iconSize
        self.magnificationEnabled = magnificationEnabled
        self.magnificationScale = magnificationScale
        self.autoHideOnMouseLeave = autoHideOnMouseLeave
        self.hideDelay = hideDelay
        self.verticalScrollThreshold = verticalScrollThreshold
        self.horizontalScrollThreshold = horizontalScrollThreshold
        self.naturalHorizontalSwipe = naturalHorizontalSwipe
        self.invertVerticalReveal = invertVerticalReveal
        self.scrollDownToShowDesktop = scrollDownToShowDesktop
        self.scrollUpAgainToFillWindow = scrollUpAgainToFillWindow
        self.showDrawerBar = showDrawerBar
        self.showRunningIndicators = showRunningIndicators
        self.gapAboveNativeDock = gapAboveNativeDock
        self.language = language
        self.launchAtLogin = launchAtLogin
        self.iCloudSyncEnabled = iCloudSyncEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case matchNativeDockSize
        case iconSize
        case magnificationEnabled
        case magnificationScale
        case autoHideOnMouseLeave
        case hideDelay
        case verticalScrollThreshold
        case horizontalScrollThreshold
        case naturalHorizontalSwipe
        case invertVerticalReveal
        case scrollDownToShowDesktop
        case scrollUpAgainToFillWindow
        case showDrawerBar
        case showRunningIndicators
        case gapAboveNativeDock
        case language
        case launchAtLogin
        case iCloudSyncEnabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DockSettings()
        matchNativeDockSize = try c.decodeIfPresent(Bool.self, forKey: .matchNativeDockSize) ?? defaults.matchNativeDockSize
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? defaults.iconSize
        magnificationEnabled = try c.decodeIfPresent(Bool.self, forKey: .magnificationEnabled) ?? defaults.magnificationEnabled
        magnificationScale = try c.decodeIfPresent(Double.self, forKey: .magnificationScale) ?? defaults.magnificationScale
        autoHideOnMouseLeave = try c.decodeIfPresent(Bool.self, forKey: .autoHideOnMouseLeave) ?? defaults.autoHideOnMouseLeave
        hideDelay = try c.decodeIfPresent(Double.self, forKey: .hideDelay) ?? defaults.hideDelay
        verticalScrollThreshold = try c.decodeIfPresent(Double.self, forKey: .verticalScrollThreshold) ?? defaults.verticalScrollThreshold
        horizontalScrollThreshold = try c.decodeIfPresent(Double.self, forKey: .horizontalScrollThreshold) ?? defaults.horizontalScrollThreshold
        naturalHorizontalSwipe = try c.decodeIfPresent(Bool.self, forKey: .naturalHorizontalSwipe) ?? defaults.naturalHorizontalSwipe
        invertVerticalReveal = try c.decodeIfPresent(Bool.self, forKey: .invertVerticalReveal) ?? defaults.invertVerticalReveal
        scrollDownToShowDesktop = try c.decodeIfPresent(Bool.self, forKey: .scrollDownToShowDesktop) ?? defaults.scrollDownToShowDesktop
        scrollUpAgainToFillWindow = try c.decodeIfPresent(Bool.self, forKey: .scrollUpAgainToFillWindow) ?? defaults.scrollUpAgainToFillWindow
        showDrawerBar = try c.decodeIfPresent(Bool.self, forKey: .showDrawerBar) ?? defaults.showDrawerBar
        showRunningIndicators = try c.decodeIfPresent(Bool.self, forKey: .showRunningIndicators) ?? defaults.showRunningIndicators
        gapAboveNativeDock = try c.decodeIfPresent(Double.self, forKey: .gapAboveNativeDock) ?? defaults.gapAboveNativeDock
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? defaults.language
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? defaults.launchAtLogin
        iCloudSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .iCloudSyncEnabled) ?? defaults.iCloudSyncEnabled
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
