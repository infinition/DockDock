import AppKit
import Foundation

public enum HapticIntensity: String, CaseIterable, Codable, Sendable {
    case light
    case medium
    case strong

    public var feedbackPattern: NSHapticFeedbackManager.FeedbackPattern {
        switch self {
        case .light:
            return .alignment
        case .medium:
            return .generic
        case .strong:
            return .levelChange
        }
    }
}

@MainActor
public enum HapticFeedback {
    public static func trigger(enabled: Bool, intensity: HapticIntensity) {
        guard enabled else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(intensity.feedbackPattern, performanceTime: .now)
    }

    public static func preview(intensity: HapticIntensity) {
        NSHapticFeedbackManager.defaultPerformer.perform(intensity.feedbackPattern, performanceTime: .now)
    }
}
