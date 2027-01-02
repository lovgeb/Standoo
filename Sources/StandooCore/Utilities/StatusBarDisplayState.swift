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
        secondsUntilNextBreak: Int,
        now: Date = Date()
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
        case .idleAway:
            resolvedSymbol = "eye.circle"
        case .outsideOfficeHours:
            resolvedSymbol = "clock.badge.xmark"
        case .preBreakWarning:
            resolvedSymbol = "eye.trianglebadge.exclamationmark"
        case .holdingForInput:
            resolvedSymbol = "hand.raised"
        case .running:
            resolvedSymbol = "eye"
        }

        let symbolName: String? = (mode == .timeOnly) ? nil : resolvedSymbol
        let title = MenuBarStateFormatter.title(
            mode: mode,
            state: state,
            secondsUntilNextBreak: secondsUntilNextBreak,
            now: now
        )

        let appearsDisabled = (state == .stopped || state == .outsideOfficeHours)
        return StatusBarDisplayState(
            symbolName: symbolName,
            title: title,
            appearsDisabled: appearsDisabled
        )
    }
}
