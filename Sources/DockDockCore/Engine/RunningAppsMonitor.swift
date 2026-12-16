import AppKit
import Foundation

@MainActor
public final class RunningAppsMonitor: ObservableObject {
    @Published public private(set) var runningAppPaths: Set<String> = []
    public private(set) var lastExternalFrontmostApp: NSRunningApplication?
    public var onChange: (() -> Void)?

    private var observers: [NSObjectProtocol] = []

    public init() {
        refresh()
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            lastExternalFrontmostApp = front
        }
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refresh()
                }
            }
            observers.append(token)
        }

        let activateToken = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let activated = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor in
                if let app = activated, app.bundleIdentifier != Bundle.main.bundleIdentifier {
                    self?.lastExternalFrontmostApp = app
                }
            }
        }
        observers.append(activateToken)
    }

    public func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for token in observers {
            center.removeObserver(token)
        }
        observers.removeAll()
    }

    public func refresh() {
        var paths = Set<String>()
        for app in NSWorkspace.shared.runningApplications {
            if let url = app.bundleURL {
                paths.insert(url.standardizedFileURL.path)
            }
        }
        if paths != runningAppPaths {
            runningAppPaths = paths
            onChange?()
        }
    }

    public func isRunning(path: String) -> Bool {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        return runningAppPaths.contains(standardized)
    }

    public func runningApplication(for path: String) -> NSRunningApplication? {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        return NSWorkspace.shared.runningApplications.first {
            $0.bundleURL?.standardizedFileURL.path == standardized
        }
    }
}
