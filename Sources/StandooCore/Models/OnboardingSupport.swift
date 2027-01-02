import Foundation

public enum OnboardingSkipAction: Equatable {
    case startWithDefaults
    case applyAndFinish
    case saveAndClose

    public static func resolve(isReopenedFromSettings: Bool, hasEdits: Bool) -> OnboardingSkipAction {
        if isReopenedFromSettings {
            return .saveAndClose
        }
        return hasEdits ? .applyAndFinish : .startWithDefaults
    }

    public var buttonTitle: String {
        switch self {
        case .startWithDefaults:
            return "Start with Defaults"
        case .applyAndFinish:
            return "Apply & Finish"
        case .saveAndClose:
            return "Save & Close"
        }
    }

    public var accessibilityLabel: String {
        switch self {
        case .startWithDefaults:
            return "Skip setup and start with defaults"
        case .applyAndFinish:
            return "Apply changes and finish setup"
        case .saveAndClose:
            return "Save settings and close walkthrough"
        }
    }

    public var shouldResetToDefaults: Bool {
        self == .startWithDefaults
    }
}
