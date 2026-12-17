import Foundation

public enum DockHoverEffect: String, CaseIterable, Codable, Sendable {
    case dockWave
    case fixedZoom
    case none
}

public enum BackgroundAppPickerStyle: String, CaseIterable, Codable, Sendable {
    case focusedCard
    case horizontalBar
}

public struct DockSettings: Codable, Sendable, Equatable {
    public var matchNativeDockSize: Bool
    public var iconSize: Double
    public var hoverEffect: DockHoverEffect
    public var magnificationScale: Double
    public var glassClarity: Double
    public var autoHideOnMouseLeave: Bool
    public var hideDelay: Double
    public var verticalScrollThreshold: Double
    public var horizontalScrollThreshold: Double
    public var backgroundAppPickerHorizontalThreshold: Double
    public var naturalHorizontalSwipe: Bool
    public var invertVerticalReveal: Bool
    public var scrollDownToShowDesktop: Bool
    public var scrollDownToSelectBackgroundApp: Bool
    public var confirmBackgroundAppOnSwipeDown: Bool
    public var backgroundAppPickerStyle: BackgroundAppPickerStyle
    public var scrollUpAgainToFillWindow: Bool
    public var scrollUpToggleFullscreenWhenFilled: Bool
    public var hapticFeedbackEnabled: Bool
    public var hapticIntensity: HapticIntensity
    public var showDrawerBar: Bool
    public var showRunningIndicators: Bool
    public var gapAboveNativeDock: Double
    public var language: AppLanguage
    public var launchAtLogin: Bool
    public var iCloudSyncEnabled: Bool

    public var magnificationEnabled: Bool {
        get { hoverEffect != .none }
        set {
            if newValue {
                if hoverEffect == .none { hoverEffect = .dockWave }
            } else {
                hoverEffect = .none
            }
        }
    }

    public init(
        matchNativeDockSize: Bool = true,
        iconSize: Double = 54,
        hoverEffect: DockHoverEffect = .dockWave,
        magnificationScale: Double = 1.45,
        glassClarity: Double = 0.92,
        autoHideOnMouseLeave: Bool = true,
        hideDelay: Double = 0.55,
        verticalScrollThreshold: Double = 16,
        horizontalScrollThreshold: Double = 34,
        backgroundAppPickerHorizontalThreshold: Double = 34,
        naturalHorizontalSwipe: Bool = true,
        invertVerticalReveal: Bool = false,
        scrollDownToShowDesktop: Bool = true,
        scrollDownToSelectBackgroundApp: Bool = true,
        confirmBackgroundAppOnSwipeDown: Bool = true,
        backgroundAppPickerStyle: BackgroundAppPickerStyle = .focusedCard,
        scrollUpAgainToFillWindow: Bool = true,
        scrollUpToggleFullscreenWhenFilled: Bool = true,
        hapticFeedbackEnabled: Bool = true,
        hapticIntensity: HapticIntensity = .medium,
        showDrawerBar: Bool = false,
        showRunningIndicators: Bool = true,
        gapAboveNativeDock: Double = 10,
        language: AppLanguage = .system,
        launchAtLogin: Bool = false,
        iCloudSyncEnabled: Bool = true
    ) {
        self.matchNativeDockSize = matchNativeDockSize
        self.iconSize = iconSize
        self.hoverEffect = hoverEffect
        self.magnificationScale = magnificationScale
        self.glassClarity = glassClarity
        self.autoHideOnMouseLeave = autoHideOnMouseLeave
        self.hideDelay = hideDelay
        self.verticalScrollThreshold = verticalScrollThreshold
        self.horizontalScrollThreshold = horizontalScrollThreshold
        self.backgroundAppPickerHorizontalThreshold = backgroundAppPickerHorizontalThreshold
        self.naturalHorizontalSwipe = naturalHorizontalSwipe
        self.invertVerticalReveal = invertVerticalReveal
        self.scrollDownToShowDesktop = scrollDownToShowDesktop
        self.scrollDownToSelectBackgroundApp = scrollDownToSelectBackgroundApp
        self.confirmBackgroundAppOnSwipeDown = confirmBackgroundAppOnSwipeDown
        self.backgroundAppPickerStyle = backgroundAppPickerStyle
        self.scrollUpAgainToFillWindow = scrollUpAgainToFillWindow
        self.scrollUpToggleFullscreenWhenFilled = scrollUpToggleFullscreenWhenFilled
        self.hapticFeedbackEnabled = hapticFeedbackEnabled
        self.hapticIntensity = hapticIntensity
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
        case hoverEffect
        case magnificationEnabled // legacy migration key
        case magnificationScale
        case glassClarity
        case autoHideOnMouseLeave
        case hideDelay
        case verticalScrollThreshold
        case horizontalScrollThreshold
        case backgroundAppPickerHorizontalThreshold
        case naturalHorizontalSwipe
        case invertVerticalReveal
        case scrollDownToShowDesktop
        case scrollDownToSelectBackgroundApp
        case confirmBackgroundAppOnSwipeDown
        case backgroundAppPickerStyle
        case scrollUpAgainToFillWindow
        case scrollUpToggleFullscreenWhenFilled
        case hapticFeedbackEnabled
        case hapticIntensity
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
        if let decodedEffect = try c.decodeIfPresent(DockHoverEffect.self, forKey: .hoverEffect) {
            hoverEffect = decodedEffect
        } else if let legacyMag = try c.decodeIfPresent(Bool.self, forKey: .magnificationEnabled) {
            hoverEffect = legacyMag ? .dockWave : .none
        } else {
            hoverEffect = defaults.hoverEffect
        }
        magnificationScale = try c.decodeIfPresent(Double.self, forKey: .magnificationScale) ?? defaults.magnificationScale
        glassClarity = try c.decodeIfPresent(Double.self, forKey: .glassClarity) ?? defaults.glassClarity
        autoHideOnMouseLeave = try c.decodeIfPresent(Bool.self, forKey: .autoHideOnMouseLeave) ?? defaults.autoHideOnMouseLeave
        hideDelay = try c.decodeIfPresent(Double.self, forKey: .hideDelay) ?? defaults.hideDelay
        verticalScrollThreshold = try c.decodeIfPresent(Double.self, forKey: .verticalScrollThreshold) ?? defaults.verticalScrollThreshold
        horizontalScrollThreshold = try c.decodeIfPresent(Double.self, forKey: .horizontalScrollThreshold) ?? defaults.horizontalScrollThreshold
        backgroundAppPickerHorizontalThreshold = try c.decodeIfPresent(Double.self, forKey: .backgroundAppPickerHorizontalThreshold) ?? defaults.backgroundAppPickerHorizontalThreshold
        naturalHorizontalSwipe = try c.decodeIfPresent(Bool.self, forKey: .naturalHorizontalSwipe) ?? defaults.naturalHorizontalSwipe
        invertVerticalReveal = try c.decodeIfPresent(Bool.self, forKey: .invertVerticalReveal) ?? defaults.invertVerticalReveal
        scrollDownToShowDesktop = try c.decodeIfPresent(Bool.self, forKey: .scrollDownToShowDesktop) ?? defaults.scrollDownToShowDesktop
        scrollDownToSelectBackgroundApp = try c.decodeIfPresent(Bool.self, forKey: .scrollDownToSelectBackgroundApp) ?? defaults.scrollDownToSelectBackgroundApp
        confirmBackgroundAppOnSwipeDown = try c.decodeIfPresent(Bool.self, forKey: .confirmBackgroundAppOnSwipeDown) ?? defaults.confirmBackgroundAppOnSwipeDown
        backgroundAppPickerStyle = try c.decodeIfPresent(BackgroundAppPickerStyle.self, forKey: .backgroundAppPickerStyle) ?? defaults.backgroundAppPickerStyle
        scrollUpAgainToFillWindow = try c.decodeIfPresent(Bool.self, forKey: .scrollUpAgainToFillWindow) ?? defaults.scrollUpAgainToFillWindow
        scrollUpToggleFullscreenWhenFilled = try c.decodeIfPresent(Bool.self, forKey: .scrollUpToggleFullscreenWhenFilled) ?? defaults.scrollUpToggleFullscreenWhenFilled
        hapticFeedbackEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticFeedbackEnabled) ?? defaults.hapticFeedbackEnabled
        hapticIntensity = try c.decodeIfPresent(HapticIntensity.self, forKey: .hapticIntensity) ?? defaults.hapticIntensity
        showDrawerBar = try c.decodeIfPresent(Bool.self, forKey: .showDrawerBar) ?? defaults.showDrawerBar
        showRunningIndicators = try c.decodeIfPresent(Bool.self, forKey: .showRunningIndicators) ?? defaults.showRunningIndicators
        gapAboveNativeDock = try c.decodeIfPresent(Double.self, forKey: .gapAboveNativeDock) ?? defaults.gapAboveNativeDock
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? defaults.language
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? defaults.launchAtLogin
        iCloudSyncEnabled = try c.decodeIfPresent(Bool.self, forKey: .iCloudSyncEnabled) ?? defaults.iCloudSyncEnabled
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(matchNativeDockSize, forKey: .matchNativeDockSize)
        try c.encode(iconSize, forKey: .iconSize)
        try c.encode(hoverEffect, forKey: .hoverEffect)
        try c.encode(magnificationScale, forKey: .magnificationScale)
        try c.encode(glassClarity, forKey: .glassClarity)
        try c.encode(autoHideOnMouseLeave, forKey: .autoHideOnMouseLeave)
        try c.encode(hideDelay, forKey: .hideDelay)
        try c.encode(verticalScrollThreshold, forKey: .verticalScrollThreshold)
        try c.encode(horizontalScrollThreshold, forKey: .horizontalScrollThreshold)
        try c.encode(backgroundAppPickerHorizontalThreshold, forKey: .backgroundAppPickerHorizontalThreshold)
        try c.encode(naturalHorizontalSwipe, forKey: .naturalHorizontalSwipe)
        try c.encode(invertVerticalReveal, forKey: .invertVerticalReveal)
        try c.encode(scrollDownToShowDesktop, forKey: .scrollDownToShowDesktop)
        try c.encode(scrollDownToSelectBackgroundApp, forKey: .scrollDownToSelectBackgroundApp)
        try c.encode(confirmBackgroundAppOnSwipeDown, forKey: .confirmBackgroundAppOnSwipeDown)
        try c.encode(backgroundAppPickerStyle, forKey: .backgroundAppPickerStyle)
        try c.encode(scrollUpAgainToFillWindow, forKey: .scrollUpAgainToFillWindow)
        try c.encode(scrollUpToggleFullscreenWhenFilled, forKey: .scrollUpToggleFullscreenWhenFilled)
        try c.encode(hapticFeedbackEnabled, forKey: .hapticFeedbackEnabled)
        try c.encode(hapticIntensity, forKey: .hapticIntensity)
        try c.encode(showDrawerBar, forKey: .showDrawerBar)
        try c.encode(showRunningIndicators, forKey: .showRunningIndicators)
        try c.encode(gapAboveNativeDock, forKey: .gapAboveNativeDock)
        try c.encode(language, forKey: .language)
        try c.encode(launchAtLogin, forKey: .launchAtLogin)
        try c.encode(iCloudSyncEnabled, forKey: .iCloudSyncEnabled)
    }

    public mutating func clamp() {
        iconSize = min(max(iconSize, 32), 72)
        magnificationScale = min(max(magnificationScale, 1.10), 1.85)
        glassClarity = min(max(glassClarity, 0.0), 1.0)
        hideDelay = min(max(hideDelay, 0.15), 2.50)
        verticalScrollThreshold = min(max(verticalScrollThreshold, 6), 60)
        horizontalScrollThreshold = min(max(horizontalScrollThreshold, 12), 100)
        backgroundAppPickerHorizontalThreshold = min(max(backgroundAppPickerHorizontalThreshold, 12), 140)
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
