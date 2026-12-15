import Foundation

public enum AppLanguage: String, CaseIterable, Codable, Sendable {
    case system
    case en
    case fr
}

@MainActor
public final class Localizer: ObservableObject {
    public static let shared = Localizer()

    @Published public private(set) var currentCode: String = "en"
    @Published public var selectedLanguage: AppLanguage = .system {
        didSet {
            reload()
        }
    }

    private var translations: [String: String] = [:]
    private var fallbackTranslations: [String: String] = [:]
    private let localesDirectory: URL?

    public init(localesDirectory: URL? = nil) {
        self.localesDirectory = localesDirectory
        self.fallbackTranslations = Self.loadDictionary(code: "en", customDir: localesDirectory) ?? [:]
        reload()
    }

    public func setLanguage(_ language: AppLanguage) {
        if selectedLanguage != language {
            selectedLanguage = language
        } else {
            reload()
        }
    }

    public func reload() {
        let code = resolveLanguageCode(for: selectedLanguage)
        currentCode = code
        translations = Self.loadDictionary(code: code, customDir: localesDirectory) ?? fallbackTranslations
    }

    public func tr(_ key: String) -> String {
        if let value = translations[key], !value.isEmpty {
            return value
        }
        if let fallback = fallbackTranslations[key], !fallback.isEmpty {
            return fallback
        }
        return key
    }

    public func tr(_ key: String, _ args: CVarArg...) -> String {
        let format = tr(key)
        return String(format: format, locale: Locale(identifier: currentCode), arguments: args)
    }

    public func trPlural(one oneKey: String, other otherKey: String, count: Int) -> String {
        let key = count == 1 ? oneKey : otherKey
        return tr(key, count)
    }

    private func resolveLanguageCode(for language: AppLanguage) -> String {
        switch language {
        case .en:
            return "en"
        case .fr:
            return "fr"
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            if preferred.hasPrefix("fr") {
                return "fr"
            }
            return "en"
        }
    }

    public static func discoverLocalesDirectory() -> URL? {
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("locales", isDirectory: true)
            if FileManager.default.fileExists(atPath: bundled.path) {
                return bundled
            }
        }

        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("locales", isDirectory: true)
        if FileManager.default.fileExists(atPath: cwd.path) {
            return cwd
        }

        // Fallback relative to source tree during swift test / swift run
        let sourceFile = URL(fileURLWithPath: #filePath)
        let repoRoot = sourceFile
            .deletingLastPathComponent() // Localization
            .deletingLastPathComponent() // DockDockCore
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // repo root
        let devLocales = repoRoot.appendingPathComponent("locales", isDirectory: true)
        if FileManager.default.fileExists(atPath: devLocales.path) {
            return devLocales
        }

        return nil
    }

    public static func loadDictionary(code: String, customDir: URL? = nil) -> [String: String]? {
        guard let dir = customDir ?? discoverLocalesDirectory() else {
            return nil
        }
        let fileURL = dir.appendingPathComponent("\(code).json")
        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return try? JSONDecoder().decode([String: String].self, from: data)
    }
}
