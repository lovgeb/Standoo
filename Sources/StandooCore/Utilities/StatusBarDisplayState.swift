import Foundation

public struct StatusBarDisplayState: Equatable {
    public let symbolName: String?
    public let title: String
    public let appearsDisabled: Bool

    public init(symbolName: String?, title: String, appearsDisabled: Bool) {
        self.symbolName = symbolName
        self.title = title
        self.appearsDisabled = appearsDisabled
    }

    public static func compute(
        mode: MenuBarDisplayMode,
        state: EngineState,
        secondsUntilNextBreak: Int
    ) -> StatusBarDisplayState {
        let resolvedSymbol: String
        switch state {
        case .stopped:
            resolvedSymbol = "eye.slash"
        case .manualPaused:
            resolvedSymbol = "pause.circle"
        case .smartPaused:
            resolvedSymbol = "moon.zzz"
        case .onBreak(let session):
            resolvedSymbol = session.kind.symbolName
        case .idleAway, .outsideOfficeHours:
            resolvedSymbol = "eye.circle"
        case .preBreakWarning:
            resolvedSymbol = "eye.trianglebadge.exclamationmark"
        case .running, .holdingForInput:
            resolvedSymbol = "eye"
        }

        let symbolName: String?
        let title: String

        if mode == .timeOnly {
            symbolName = nil
            title = TimeFormatting.formatCompactMenuBar(secondsUntilNextBreak)
        } else {
            symbolName = resolvedSymbol
            if mode == .iconAndTime {
                switch state {
                case .running, .preBreakWarning, .holdingForInput, .onBreak:
                    title = " " + TimeFormatting.formatCompactMenuBar(secondsUntilNextBreak)
                case .manualPaused:
                    title = " Paused"
                case .stopped:
                    title = ""
                case .smartPaused:
                    title = " Smart"
                case .idleAway:
                    title = " Away"
                case .outsideOfficeHours:
                    title = ""
                }
            } else {
                title = ""
            }
        }

        let appearsDisabled = (state == .stopped || state == .outsideOfficeHours)
        return StatusBarDisplayState(
            symbolName: symbolName,
            title: title,
            appearsDisabled: appearsDisabled
        )
    }
}
