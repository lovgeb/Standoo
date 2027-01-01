import CoreGraphics
import Foundation
@preconcurrency import StandooCore
import SwiftUI

/// 9-point spatial screen anchor matching LookAway `MomentPlacement` (REA 01 §4.1 & §4.3).
public enum MomentAnchor: Int, CaseIterable, Sendable {
    case center = 0
    case leading = 1
    case trailing = 2
    case top = 3
    case bottom = 4
    case topLeading = 5
    case topTrailing = 6
    case bottomLeading = 7
    case bottomTrailing = 8

    public init(from position: ReminderPosition) {
        switch position {
        case .center: self = .center
        case .topCenter: self = .top
        case .bottomCenter: self = .bottom
        case .topRight: self = .topTrailing
        case .bottomRight: self = .bottomTrailing
        }
    }

    public var alignment: Alignment {
        switch self {
        case .center: return .center
        case .leading: return .leading
        case .trailing: return .trailing
        case .top: return .top
        case .bottom: return .bottom
        case .topLeading: return .topLeading
        case .topTrailing: return .topTrailing
        case .bottomLeading: return .bottomLeading
        case .bottomTrailing: return .bottomTrailing
        }
    }

    public var unitPoint: UnitPoint {
        switch self {
        case .center: return .center
        case .leading: return .leading
        case .trailing: return .trailing
        case .top: return .top
        case .bottom: return .bottom
        case .topLeading: return .topLeading
        case .topTrailing: return .topTrailing
        case .bottomLeading: return .bottomLeading
        case .bottomTrailing: return .bottomTrailing
        }
    }

    public var isHorizontallyCentered: Bool {
        self == .center || self == .top || self == .bottom
    }

    public var isLeading: Bool {
        self == .leading || self == .topLeading || self == .bottomLeading
    }

    public var isTrailing: Bool {
        self == .trailing || self == .topTrailing || self == .bottomTrailing
    }

    public var isVerticallyCentered: Bool {
        self == .center || self == .leading || self == .trailing
    }

    public var isTop: Bool {
        self == .top || self == .topLeading || self == .topTrailing
    }
}

/// Exact scale tables from LookAway REA 01 §4.1 (`0x100dd34f0`).
public enum MomentScaleTable {
    public static func customScale(for size: ReminderSize) -> CGFloat {
        switch size {
        case .small: return 0.65
        case .medium: return 0.825
        case .large: return 1.0
        }
    }

    /// Standard built-in reminders map at `5/6` of the custom scale factor.
    public static func builtInScale(for size: ReminderSize) -> CGFloat {
        customScale(for: size) / 1.2
    }
}

/// LookAway orchestration timing thresholds (REA 01 §3.1).
public enum MomentTimingConstants {
    public static let recentLookbackSeconds: TimeInterval = 8.0
    public static let combineWaitSeconds: TimeInterval = 3.0
    public static let combineMicroSpacing: TimeInterval = 0.1
    public static let shortScanWindow: TimeInterval = 60.0
    public static let longScanWindow: TimeInterval = 600.0
    public static let sessionResetAwaySeconds: TimeInterval = 3600.0
    public static let autoDismissSeconds: TimeInterval = 3.5
    public static let holdGateSeconds: TimeInterval = 3.4
    public static let sameTypeHoldReplaceSeconds: TimeInterval = 6.5
    public static let behindHeldQueueDelaySeconds: TimeInterval = 5.0
    public static let minimizedDrainStaggerSeconds: TimeInterval = 0.45
    public static let idleCleanupSeconds: TimeInterval = 3.0
    public static let breakAvoidanceOffsetSeconds: TimeInterval = 8.0
    public static let darkeningRestoreSeconds: TimeInterval = 6.0

    // Audio-visual phase locks (REA 01 §3.2.2 & Motion Spec Ch. 7)
    public static let blinkSoundDelay: TimeInterval = 0.65
    public static let postureSoundDelay: TimeInterval = 0.85
    public static let standUpSoundDelay: TimeInterval = 0.72
    public static let customSoundDelay: TimeInterval = 0.545

    // Solver-anchored custom reminder durations (40-step bisection, REA 04 §3.3)
    public static let spring06T995: TimeInterval = solveCriticallyDampedTime(response: 0.6, threshold: 0.995)
    public static let spring06T95: TimeInterval = solveCriticallyDampedTime(response: 0.6, threshold: 0.95)
    public static let spring05T75: TimeInterval = solveCriticallyDampedTime(response: 0.5, threshold: 0.75)
    public static let customTotalHoldAnchor: TimeInterval = spring06T995 + 2.29

    /// 40-step bisection solver for critically damped spring step response `1 - (1 + w*t)e^(-w*t) = p`.
    public static func solveCriticallyDampedTime(
        response: Double,
        threshold: Double,
        upperBound: Double = 1.2
    ) -> Double {
        let omega = (2.0 * .pi) / response
        var lo = 0.0
        var hi = upperBound
        for _ in 0..<40 {
            let mid = 0.5 * (lo + hi)
            let y = 1.0 - (1.0 + omega * mid) * exp(-omega * mid)
            if y < threshold {
                lo = mid
            } else {
                hi = mid
            }
        }
        return hi
    }

    /// 40-step bisection inverse mapping for cubic bezier `B_x(t) = x`, returning `B_y(t)`.
    public static func solveCubicBezierY(
        x: Double,
        c1x: Double,
        c1y: Double,
        c2x: Double,
        c2y: Double
    ) -> Double {
        let clampedX = min(1.0, max(0.0, x))
        func bezier(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
            let u = 1.0 - t
            return 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t
        }
        var lo = 0.0
        var hi = 1.0
        for _ in 0..<40 {
            let mid = 0.5 * (lo + hi)
            if bezier(mid, c1x, c2x) < clampedX {
                lo = mid
            } else {
                hi = mid
            }
        }
        return bezier(0.5 * (lo + hi), c1y, c2y)
    }
}

/// View-layer break-avoidance & staggered interval helpers matching `StandooCore.ReminderGathering` (REA 01 §3.1).
public enum MomentBreakAvoidance {
    /// Returns true if an upcoming reminder should defer because a screen break
    /// starts within `breakAvoidanceOffsetSeconds` (`-8 s`).
    public static func shouldAvoidBreak(
        nextBreakSecondsRemaining: Int,
        avoidanceSeconds: Int = Int(MomentTimingConstants.breakAvoidanceOffsetSeconds)
    ) -> Bool {
        nextBreakSecondsRemaining >= 0 && nextBreakSecondsRemaining <= avoidanceSeconds
    }

    /// Returns the adjusted wellness interval if it collides with the break cycle (`-8 s`).
    public static func staggeredInterval(
        reminderIntervalSeconds: TimeInterval,
        breakIntervalSeconds: TimeInterval
    ) -> TimeInterval {
        if abs(reminderIntervalSeconds - breakIntervalSeconds) < 1.0 {
            return max(52.0, reminderIntervalSeconds - MomentTimingConstants.breakAvoidanceOffsetSeconds)
        }
        return reminderIntervalSeconds
    }

    /// Deduplicates queued reminders by `sourceId` while preserving arrival order.
    public static func deduplicate(_ items: [DueWellnessReminder]) -> [DueWellnessReminder] {
        var seen: Set<String> = []
        var result: [DueWellnessReminder] = []
        for item in items where seen.insert(item.sourceId).inserted {
            result.append(item)
        }
        return result
    }
}

/// Dual-round autoscale & 24 pt horizontal collision avoidance layout engine (REA 01 §4.3).
@MainActor
public final class MomentPlacementEngine {
    public struct ItemSpec: Equatable, Sendable {
        public let sourceId: String
        public let kind: WellnessReminderKind
        public let anchor: MomentAnchor
        public let size: ReminderSize
        public let preferredWidth: CGFloat?

        public init(
            sourceId: String,
            kind: WellnessReminderKind,
            anchor: MomentAnchor,
            size: ReminderSize,
            preferredWidth: CGFloat? = nil
        ) {
            self.sourceId = sourceId
            self.kind = kind
            self.anchor = anchor
            self.size = size
            self.preferredWidth = preferredWidth
        }
    }

    public struct PlacedItem: Equatable, Sendable {
        public let sourceId: String
        public let frame: CGRect
        public let scaleFactor: CGFloat
        public let anchor: MomentAnchor
    }

    public struct PlacementResult: Equatable, Sendable {
        public let items: [PlacedItem]
        public let autoScale: CGFloat

        public func item(for sourceId: String) -> PlacedItem? {
            items.first { $0.sourceId == sourceId }
        }
    }

    public static let minSeparation: CGFloat = 24.0
    public static let customEdgeClamp: CGFloat = 8.0
    public static let containerInset: CGFloat = 12.0

    private var scaleCache: [String: CGFloat] = [:]

    public init() {}

    public func place(
        specs: [ItemSpec],
        in safeFrame: CGRect
    ) -> PlacementResult {
        guard !specs.isEmpty else {
            return PlacementResult(items: [], autoScale: 1.0)
        }

        let insetFrame = safeFrame.insetBy(dx: Self.containerInset, dy: Self.containerInset)
        let cacheKey = "\(Int(insetFrame.width))x\(Int(insetFrame.height)):\(specs.count)"

        // Dual-round autoscale from 1.0 down to 0.50 in steps of -0.05.
        var chosenScale: CGFloat = 0.50
        var chosenItems: [PlacedItem] = []
        var found = false

        // Round 1: direct placement without collision resolution.
        var candidate: CGFloat = 1.0
        while candidate >= 0.499 {
            let placed = computeRawFrames(specs: specs, in: insetFrame, autoScale: candidate)
            if fitsWithoutOverlap(placed, in: insetFrame) {
                chosenScale = candidate
                chosenItems = placed
                found = true
                break
            }
            candidate -= 0.05
        }

        // Round 2: enable 24 pt horizontal push-apart collision avoidance.
        if !found {
            candidate = 1.0
            while candidate >= 0.499 {
                let raw = computeRawFrames(specs: specs, in: insetFrame, autoScale: candidate)
                let resolved = resolveCollisions(raw, in: insetFrame, specs: specs)
                if resolved.allSatisfy({ insetFrame.contains($0.frame) }) {
                    chosenScale = candidate
                    chosenItems = resolved
                    found = true
                    break
                }
                candidate -= 0.05
            }
        }

        if !found {
            let fallbackScale: CGFloat = scaleCache[cacheKey] ?? 0.50
            let raw = computeRawFrames(specs: specs, in: insetFrame, autoScale: fallbackScale)
            chosenItems = resolveCollisions(raw, in: insetFrame, specs: specs)
            chosenScale = fallbackScale
        } else {
            scaleCache[cacheKey] = chosenScale
        }

        return PlacementResult(items: chosenItems, autoScale: chosenScale)
    }

    private func computeRawFrames(
        specs: [ItemSpec],
        in bounds: CGRect,
        autoScale: CGFloat
    ) -> [PlacedItem] {
        specs.map { spec in
            let baseScale: CGFloat = spec.kind == .custom
                ? MomentScaleTable.customScale(for: spec.size)
                : MomentScaleTable.builtInScale(for: spec.size)
            let effectiveScale = baseScale * autoScale
            let margin = 60.0 * effectiveScale

            let boxSize: CGSize
            switch spec.kind {
            case .blink:
                boxSize = CGSize(width: 120.0 * effectiveScale, height: 60.0 * effectiveScale)
            case .posture:
                boxSize = CGSize(width: 120.0 * effectiveScale, height: 120.0 * effectiveScale)
            case .standUp:
                boxSize = CGSize(width: 136.0 * effectiveScale, height: 136.0 * effectiveScale)
            case .custom:
                let maxDimW = min(500.0, max(120.0, bounds.width * effectiveScale - 200.0))
                let targetW = min(maxDimW, max(220.0, spec.preferredWidth ?? 340.0)) * autoScale
                let targetH = min(140.0, max(64.0, 76.0 * effectiveScale))
                boxSize = CGSize(width: targetW, height: targetH)
            }

            let x: CGFloat
            if spec.anchor.isHorizontallyCentered {
                x = bounds.midX - boxSize.width * 0.5
            } else if spec.anchor.isLeading {
                x = bounds.minX + margin
            } else {
                x = bounds.maxX - boxSize.width - margin
            }

            let y: CGFloat
            if spec.anchor.isVerticallyCentered {
                y = bounds.midY - boxSize.height * 0.5
            } else if spec.anchor.isTop {
                y = bounds.minY + margin
            } else {
                y = bounds.maxY - boxSize.height - margin
            }

            let clampedX = min(max(bounds.minX, x), max(bounds.minX, bounds.maxX - boxSize.width))
            let clampedY = min(max(bounds.minY, y), max(bounds.minY, bounds.maxY - boxSize.height))
            return PlacedItem(
                sourceId: spec.sourceId,
                frame: CGRect(x: clampedX, y: clampedY, width: boxSize.width, height: boxSize.height),
                scaleFactor: effectiveScale,
                anchor: spec.anchor
            )
        }
    }

    private func fitsWithoutOverlap(_ items: [PlacedItem], in bounds: CGRect) -> Bool {
        for i in 0..<items.count {
            if !bounds.contains(items[i].frame) { return false }
            for j in (i + 1)..<items.count
            where items[i].frame.insetBy(dx: -Self.minSeparation * 0.5, dy: 0).intersects(
                items[j].frame.insetBy(dx: -Self.minSeparation * 0.5, dy: 0)
            ) {
                return false
            }
        }
        return true
    }

    private func resolveCollisions(
        _ items: [PlacedItem],
        in bounds: CGRect,
        specs: [ItemSpec]
    ) -> [PlacedItem] {
        guard items.count >= 2 else { return items }
        var result = items
        let customFrame = result.first(where: { item in
            specs.first(where: { $0.sourceId == item.sourceId })?.kind == .custom
        })?.frame

        for i in 0..<(result.count - 1) {
            for j in (i + 1)..<result.count {
                var a = result[i].frame
                var b = result[j].frame
                let verticallyClose = abs(a.midY - b.midY) < max(a.height, b.height) * 0.85
                guard verticallyClose else { continue }

                let gap = max(b.minX - a.maxX, a.minX - b.maxX)
                guard gap < Self.minSeparation else { continue }

                let anchor = result[i].anchor
                if anchor.isHorizontallyCentered {
                    let mid = (a.midX + b.midX) * 0.5
                    let halfGap = Self.minSeparation * 0.5
                    a.origin.x = mid - halfGap - a.width
                    b.origin.x = mid + halfGap
                } else if anchor.isLeading {
                    var targetBX = a.maxX + Self.minSeparation
                    if let custom = customFrame, custom != a, custom != b {
                        let maxBX = custom.minX - Self.customEdgeClamp - b.width
                        targetBX = min(targetBX, max(a.maxX + Self.customEdgeClamp, maxBX))
                    }
                    b.origin.x = targetBX
                } else {
                    var targetAX = b.minX - Self.minSeparation - a.width
                    if let custom = customFrame, custom != a, custom != b {
                        let minAX = custom.maxX + Self.customEdgeClamp
                        targetAX = max(targetAX, min(b.minX - Self.customEdgeClamp - a.width, minAX))
                    }
                    a.origin.x = targetAX
                }

                a.origin.x = min(max(bounds.minX, a.origin.x), max(bounds.minX, bounds.maxX - a.width))
                b.origin.x = min(max(bounds.minX, b.origin.x), max(bounds.minX, bounds.maxX - b.width))

                result[i] = PlacedItem(
                    sourceId: result[i].sourceId,
                    frame: a,
                    scaleFactor: result[i].scaleFactor,
                    anchor: result[i].anchor
                )
                result[j] = PlacedItem(
                    sourceId: result[j].sourceId,
                    frame: b,
                    scaleFactor: result[j].scaleFactor,
                    anchor: result[j].anchor
                )
            }
        }
        return result
    }
}

/// Shared Hold coordinator across concurrent custom reminders (REA 04 §3.1, 13 fields).
@MainActor
public final class ReminderHold: ObservableObject, Identifiable {
    public let id: String
    public var duration: TimeInterval
    @Published public var isReleased: Bool = false
    @Published public var isMinimized: Bool = false
    @Published public var parkedSlot: Double = 0
    @Published public var isSteppedAside: Bool = false
    @Published public var isPointerOver: Bool = false
    public var pointerLeft: Date?
    public var settledActions: [() -> Void] = []
    private let settleTimer = PausableDismissTimer()
    @Published public var wasTicked: Bool = false
    public var onRelease: ((Bool) -> Void)?
    public var isPreview: Bool
    public var isSilent: Bool

    public init(
        id: String,
        duration: TimeInterval = MomentTimingConstants.customTotalHoldAnchor,
        isPreview: Bool = false,
        isSilent: Bool = false,
        onRelease: ((Bool) -> Void)? = nil
    ) {
        self.id = id
        self.duration = duration
        self.isPreview = isPreview
        self.isSilent = isSilent
        self.onRelease = onRelease
    }

    public func parkOffsetX(compactSize: CGFloat, parkSpacing: CGFloat) -> CGFloat {
        CGFloat(parkedSlot) * (compactSize + parkSpacing)
    }

    public func setPointerOver(_ over: Bool) {
        guard isPointerOver != over else { return }
        isPointerOver = over
        if over {
            settleTimer.pause(reason: "hover")
        } else {
            pointerLeft = Date()
            settleTimer.resume(reason: "hover")
        }
    }

    public func setFocused(_ focused: Bool) {
        if focused {
            settleTimer.pause(reason: "focus")
        } else {
            settleTimer.resume(reason: "focus")
        }
    }

    public func scheduleSettle(after delay: TimeInterval, action: @escaping () -> Void) {
        settleTimer.cancel()
        guard !isReleased else { return }
        settleTimer.start(duration: delay) { [weak self] in
            guard let self, !self.isReleased else { return }
            action()
        }
        if isPointerOver {
            settleTimer.pause(reason: "hover")
        }
    }

    public func release(ticked: Bool) {
        guard !isReleased else { return }
        settleTimer.cancel()
        wasTicked = ticked
        isReleased = true
        onRelease?(ticked)
    }

    public func cancelPending() {
        settleTimer.cancel()
        settledActions.removeAll()
    }
}

/// Coordinates light spots for `MomentBackdropView` darkening cutouts (REA 02 §4.3).
public struct MomentLightSpot: Equatable, Identifiable, Sendable {
    public let id: String
    public let center: CGPoint
    public let radius: CGFloat
    public let weight: CGFloat

    public init(id: String, center: CGPoint, radius: CGFloat, weight: CGFloat = 1.0) {
        self.id = id
        self.center = center
        self.radius = radius
        self.weight = weight
    }
}

/// Computes symmetric parked slots and light anchors for active wellness overlays.
public enum MomentOrchestratorHelpers {
    /// Symmetric horizontal parking slot formula: `index - (count - 1) * 0.5`.
    public static func parkedSlot(index: Int, count: Int) -> Double {
        guard count > 0 else { return 0 }
        return Double(index) - Double(count - 1) * 0.5
    }

    /// Generates light cutout anchors matching REA 02 / 03:
    /// - Custom wide pill: up to 4 distributed spots
    /// - Posture / StandUp tall capsule: 2 vertical endcap spots
    /// - Blink pill: 1 centered horizontal spot
    public static func lightSpots(
        sourceId: String,
        kind: WellnessReminderKind,
        frame: CGRect
    ) -> [MomentLightSpot] {
        switch kind {
        case .blink:
            return [
                MomentLightSpot(
                    id: "\(sourceId)-c",
                    center: CGPoint(x: frame.midX, y: frame.midY),
                    radius: max(frame.width, 120) * 1.45,
                    weight: 1.0
                )
            ]
        case .posture, .standUp:
            let offset = min(36, frame.height * 0.25)
            return [
                MomentLightSpot(
                    id: "\(sourceId)-top",
                    center: CGPoint(x: frame.midX, y: frame.midY - offset),
                    radius: max(frame.width, 120) * 1.35,
                    weight: 0.92
                ),
                MomentLightSpot(
                    id: "\(sourceId)-bot",
                    center: CGPoint(x: frame.midX, y: frame.midY + offset),
                    radius: max(frame.width, 120) * 1.35,
                    weight: 0.92
                )
            ]
        case .custom:
            let count = max(1, min(4, Int((frame.width / 96.0).rounded())))
            guard count > 1 else {
                return [
                    MomentLightSpot(
                        id: "\(sourceId)-0",
                        center: CGPoint(x: frame.midX, y: frame.midY),
                        radius: max(frame.width, 140) * 1.4,
                        weight: 1.0
                    )
                ]
            }
            let span = frame.width * 0.68
            let startX = frame.midX - span * 0.5
            let step = span / CGFloat(count - 1)
            return (0..<count).map { idx in
                MomentLightSpot(
                    id: "\(sourceId)-\(idx)",
                    center: CGPoint(x: startX + CGFloat(idx) * step, y: frame.midY),
                    radius: 170,
                    weight: 0.88
                )
            }
        }
    }

    /// Quadratic capsule unfolding (`u = 0.4p + 0.6p^2`) with `softmin_8` height saturation
    /// from LookAway REA 04 §2.1 (`0x10068b18c`).
    public static func unfoldCapsuleSize(
        width fullWidth: CGFloat,
        height fullHeight: CGFloat,
        progress p: CGFloat
    ) -> CGSize {
        let pPos = max(0, p)
        if fullHeight >= fullWidth || fullHeight <= 0 {
            return CGSize(width: fullWidth * pPos, height: fullHeight * pPos)
        }
        let u = 0.4 * pPos + 0.6 * pPos * pPos
        let wOpen = fullWidth * u
        let denom = softmin8(Double(fullWidth / fullHeight))
        guard abs(denom) > 0.0001 else {
            return CGSize(width: wOpen, height: min(wOpen, fullHeight))
        }
        let ratio = softmin8(Double(wOpen / fullHeight)) / denom
        let hOpen = min(wOpen, fullHeight * CGFloat(max(0.0, ratio)))
        return CGSize(width: wOpen, height: hOpen)
    }

    /// LogSumExp smooth minimum at inverse temperature `k = 8`.
    public static func softmin8(_ x: Double) -> Double {
        let expNeg8 = 0.00033546262790251185 // exp(-8.0)
        return -0.125 * log(exp(-8.0 * x) + expNeg8)
    }
}
