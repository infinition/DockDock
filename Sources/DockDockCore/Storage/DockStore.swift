import Foundation
import ServiceManagement

@MainActor
public final class DockStore: ObservableObject {
    private static let iCloudSyncDefaultsKey = "DockDock.iCloudSyncEnabled"

    @Published public var settings: DockSettings {
        didSet {
            var clamped = settings
            clamped.clamp()
            if clamped != settings {
                settings = clamped
                return
            }
            if oldValue.language != settings.language {
                localizer.setLanguage(settings.language)
            }
            if oldValue.launchAtLogin != settings.launchAtLogin {
                syncLaunchAtLogin(enabled: settings.launchAtLogin)
            }
            if oldValue.iCloudSyncEnabled != settings.iCloudSyncEnabled {
                if !usesCustomConfigURL {
                    UserDefaults.standard.set(settings.iCloudSyncEnabled, forKey: Self.iCloudSyncDefaultsKey)
                    refreshCloudWatcher()
                }
            }
            save()
        }
    }

    @Published public var drawers: [DockDrawer] {
        didSet {
            if drawers.isEmpty {
                drawers = [DockDrawer(name: localizer.tr("drawer.default_apps"), items: [])]
            }
            if activeDrawerIndex >= drawers.count {
                activeDrawerIndex = max(0, drawers.count - 1)
            }
            save()
        }
    }

    @Published public var activeDrawerIndex: Int {
        didSet {
            let bounded = max(0, min(activeDrawerIndex, max(0, drawers.count - 1)))
            if bounded != activeDrawerIndex {
                activeDrawerIndex = bounded
                return
            }
            save()
        }
    }

    private let localConfigURL: URL
    private let cloudConfigURL: URL?
    private let usesCustomConfigURL: Bool
    private let localizer: Localizer
    private var isBootstrapping = true
    private var lastSelfWriteTimestamp: TimeInterval = 0
    private var cloudWatcherSource: DispatchSourceFileSystemObject?
    private var cloudWatcherFD: Int32 = -1

    public init(configURL: URL? = nil, cloudConfigURL: URL? = nil, localizer: Localizer = .shared) {
        self.localizer = localizer
        self.usesCustomConfigURL = configURL != nil
        self.localConfigURL = configURL ?? Self.defaultConfigURL()
        self.cloudConfigURL = configURL == nil ? (cloudConfigURL ?? Self.defaultICloudConfigURL()) : cloudConfigURL

        let prefersICloud: Bool
        if usesCustomConfigURL {
            prefersICloud = cloudConfigURL != nil
        } else if UserDefaults.standard.object(forKey: Self.iCloudSyncDefaultsKey) != nil {
            prefersICloud = UserDefaults.standard.bool(forKey: Self.iCloudSyncDefaultsKey)
        } else {
            prefersICloud = Self.isICloudDriveAvailable
        }

        if let loaded = Self.loadBestConfiguration(
            localURL: self.localConfigURL,
            cloudURL: prefersICloud ? self.cloudConfigURL : nil
        ) {
            var s = loaded.settings
            s.clamp()
            self.settings = s
            let loadedDrawers = loaded.drawers.isEmpty
                ? Self.defaultDrawers(localizer: localizer)
                : loaded.drawers
            self.drawers = loadedDrawers
            self.activeDrawerIndex = max(0, min(loaded.activeDrawerIndex, loadedDrawers.count - 1))
        } else {
            var defaultSettings = DockSettings()
            defaultSettings.iCloudSyncEnabled = prefersICloud
            self.settings = defaultSettings
            self.drawers = Self.defaultDrawers(localizer: localizer)
            self.activeDrawerIndex = 0
        }

        localizer.setLanguage(self.settings.language)
        self.isBootstrapping = false
        save()
        refreshCloudWatcher()
    }

    public func stopCloudWatcher() {
        if let source = cloudWatcherSource {
            source.cancel()
            cloudWatcherSource = nil
        }
        cloudWatcherFD = -1
    }

    public var isICloudAvailable: Bool {
        if let cloudURL = cloudConfigURL {
            let root = cloudURL.deletingLastPathComponent().deletingLastPathComponent()
            return FileManager.default.fileExists(atPath: root.path)
        }
        return false
    }

    public var isUsingICloudSync: Bool {
        settings.iCloudSyncEnabled && isICloudAvailable && cloudConfigURL != nil
    }

    public var activeDrawer: DockDrawer {
        drawers[max(0, min(activeDrawerIndex, drawers.count - 1))]
    }

    @discardableResult
    public func switchDrawer(by delta: Int) -> Bool {
        guard drawers.count > 1, delta != 0 else { return false }
        let target = activeDrawerIndex + delta
        guard target >= 0 && target < drawers.count else { return false }
        activeDrawerIndex = target
        return true
    }

    public func selectDrawer(at index: Int) {
        guard index >= 0 && index < drawers.count else { return }
        activeDrawerIndex = index
    }

    @discardableResult
    public func addDrawer(name: String) -> DockDrawer {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmed.isEmpty
            ? localizer.tr("drawer.untitled", drawers.count + 1)
            : trimmed
        let drawer = DockDrawer(name: resolvedName, items: [])
        drawers.append(drawer)
        activeDrawerIndex = drawers.count - 1
        return drawer
    }

    public func renameDrawer(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = drawers.firstIndex(where: { $0.id == id }) else { return }
        drawers[idx].name = trimmed
    }

    public func deleteDrawer(id: UUID) {
        guard drawers.count > 1, let idx = drawers.firstIndex(where: { $0.id == id }) else { return }
        drawers.remove(at: idx)
        if activeDrawerIndex >= drawers.count {
            activeDrawerIndex = drawers.count - 1
        }
    }

    public func moveDrawer(from sourceIndex: Int, to destinationIndex: Int) {
        guard sourceIndex != destinationIndex,
              drawers.indices.contains(sourceIndex),
              drawers.indices.contains(destinationIndex) else { return }
        let activeID = activeDrawer.id
        let drawer = drawers.remove(at: sourceIndex)
        drawers.insert(drawer, at: destinationIndex)
        if let newIdx = drawers.firstIndex(where: { $0.id == activeID }) {
            activeDrawerIndex = newIdx
        }
    }

    @discardableResult
    public func addItems(from urls: [URL], toDrawerAt drawerIndex: Int? = nil, insertAt index: Int? = nil) -> Int {
        let targetDrawerIndex = drawerIndex ?? activeDrawerIndex
        guard drawers.indices.contains(targetDrawerIndex) else { return 0 }

        var existingPaths = Set(drawers[targetDrawerIndex].items.map { $0.path })
        var added = 0
        var insertCursor = index.map { max(0, min($0, drawers[targetDrawerIndex].items.count)) }

        for url in urls {
            let standardized = url.standardizedFileURL
            guard FileManager.default.fileExists(atPath: standardized.path) else { continue }
            guard !existingPaths.contains(standardized.path) else { continue }
            let item = DockItem.from(url: standardized)
            existingPaths.insert(item.path)
            if let cursor = insertCursor {
                drawers[targetDrawerIndex].items.insert(item, at: cursor)
                insertCursor = cursor + 1
            } else {
                drawers[targetDrawerIndex].items.append(item)
            }
            added += 1
        }
        return added
    }

    public func removeItem(id: UUID, fromDrawerAt drawerIndex: Int? = nil) {
        let targetIndex = drawerIndex ?? activeDrawerIndex
        guard drawers.indices.contains(targetIndex) else { return }
        drawers[targetIndex].items.removeAll { $0.id == id }
    }

    public func moveItem(inDrawerAt drawerIndex: Int, from sourceIndex: Int, to destinationIndex: Int) {
        guard drawers.indices.contains(drawerIndex) else { return }
        let items = drawers[drawerIndex].items
        guard sourceIndex != destinationIndex,
              items.indices.contains(sourceIndex),
              destinationIndex >= 0 && destinationIndex < items.count else { return }
        let item = drawers[drawerIndex].items.remove(at: sourceIndex)
        drawers[drawerIndex].items.insert(item, at: destinationIndex)
    }

    public func moveItem(id: UUID, fromDrawerAt sourceDrawerIndex: Int, toDrawerAt destinationDrawerIndex: Int) {
        guard sourceDrawerIndex != destinationDrawerIndex,
              drawers.indices.contains(sourceDrawerIndex),
              drawers.indices.contains(destinationDrawerIndex),
              let itemIndex = drawers[sourceDrawerIndex].items.firstIndex(where: { $0.id == id }) else {
            return
        }
        let item = drawers[sourceDrawerIndex].items.remove(at: itemIndex)
        if !drawers[destinationDrawerIndex].items.contains(where: { $0.path == item.path }) {
            drawers[destinationDrawerIndex].items.append(item)
        }
    }

    public func setFolderDisplayMode(_ mode: FolderDisplayMode, forItemID id: UUID, inDrawerAt drawerIndex: Int? = nil) {
        let targetIndex = drawerIndex ?? activeDrawerIndex
        guard drawers.indices.contains(targetIndex),
              let idx = drawers[targetIndex].items.firstIndex(where: { $0.id == id }) else { return }
        drawers[targetIndex].items[idx].folderDisplayMode = mode
    }

    public func resetToDefaults() {
        isBootstrapping = true
        settings = DockSettings()
        drawers = Self.defaultDrawers(localizer: localizer)
        activeDrawerIndex = 0
        localizer.setLanguage(settings.language)
        isBootstrapping = false
        save()
    }

    public func save() {
        guard !isBootstrapping else { return }
        let config = DockConfiguration(
            version: 1,
            settings: settings,
            drawers: drawers,
            activeDrawerIndex: activeDrawerIndex
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(config) else { return }

        lastSelfWriteTimestamp = ProcessInfo.processInfo.systemUptime
        writeDataAtomically(data, to: localConfigURL)

        if isUsingICloudSync, let cloudURL = cloudConfigURL {
            writeDataAtomically(data, to: cloudURL)
        }
    }

    private func writeDataAtomically(_ data: Data, to url: URL) {
        do {
            let dir = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            // Silently ignore disk/cloud write errors when offline or unprivileged
        }
    }

    private func refreshCloudWatcher() {
        stopCloudWatcher()
        guard isUsingICloudSync, let cloudURL = cloudConfigURL else { return }
        let folder = cloudURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        cloudWatcherFD = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.reloadFromCloudIfExternallyUpdated()
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        cloudWatcherSource = source
        source.resume()
    }

    private func reloadFromCloudIfExternallyUpdated() {
        guard isUsingICloudSync, let cloudURL = cloudConfigURL else { return }
        // Ignore events triggered by our own atomic write.
        guard ProcessInfo.processInfo.systemUptime - lastSelfWriteTimestamp > 1.0 else { return }
        guard let loaded = Self.loadConfiguration(from: cloudURL) else { return }

        isBootstrapping = true
        var clamped = loaded.settings
        clamped.clamp()
        if clamped != settings {
            settings = clamped
            localizer.setLanguage(settings.language)
        }
        if !loaded.drawers.isEmpty && loaded.drawers != drawers {
            drawers = loaded.drawers
            activeDrawerIndex = max(0, min(loaded.activeDrawerIndex, loaded.drawers.count - 1))
        }
        isBootstrapping = false
    }

    private func syncLaunchAtLogin(enabled: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Registration requires signed app bundle in Applications
        }
    }

    public static func defaultConfigURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("DockDock", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    public static var iCloudDriveRootURL: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    public static var isICloudDriveAvailable: Bool {
        FileManager.default.fileExists(atPath: iCloudDriveRootURL.path)
    }

    public static func defaultICloudConfigURL() -> URL {
        iCloudDriveRootURL
            .appendingPathComponent("DockDock", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    private static func loadBestConfiguration(localURL: URL, cloudURL: URL?) -> DockConfiguration? {
        let localConfig = loadConfiguration(from: localURL)
        guard let cloudURL else { return localConfig }
        let cloudConfig = loadConfiguration(from: cloudURL)

        switch (localConfig, cloudConfig) {
        case (nil, nil):
            return nil
        case (let local?, nil):
            return local
        case (nil, let cloud?):
            return cloud
        case (let local?, let cloud?):
            let localDate = modificationDate(of: localURL) ?? .distantPast
            let cloudDate = modificationDate(of: cloudURL) ?? .distantPast
            return cloudDate >= localDate ? cloud : local
        }
    }

    private static func modificationDate(of url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private static func loadConfiguration(from url: URL) -> DockConfiguration? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DockConfiguration.self, from: data)
    }

    public static func defaultDrawers(localizer: Localizer) -> [DockDrawer] {
        let fm = FileManager.default
        let appCandidates = [
            "/System/Applications/Utilities/Terminal.app",
            "/System/Applications/Notes.app",
            "/System/Applications/Calculator.app",
            "/System/Applications/Preview.app",
            "/System/Applications/Utilities/Activity Monitor.app",
            "/System/Applications/System Settings.app"
        ]
        let appItems: [DockItem] = appCandidates
            .filter { fm.fileExists(atPath: $0) }
            .map { DockItem(path: $0, kind: .application, folderDisplayMode: .finder) }

        let home = URL(fileURLWithPath: NSHomeDirectory())
        let folderCandidates: [URL] = [
            URL(fileURLWithPath: "/Applications"),
            home.appendingPathComponent("Desktop"),
            home.appendingPathComponent("Documents"),
            home.appendingPathComponent("Downloads")
        ]
        let folderItems: [DockItem] = folderCandidates
            .filter { fm.fileExists(atPath: $0.path) }
            .map { DockItem(path: $0.path, kind: .folder, folderDisplayMode: .stackGrid) }

        return [
            DockDrawer(name: localizer.tr("drawer.default_apps"), items: appItems),
            DockDrawer(name: localizer.tr("drawer.default_folders"), items: folderItems)
        ]
    }
}
