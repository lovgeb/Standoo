import CoreGraphics
import Foundation
import Observation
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
        case .topLeft: self = .topLeading
        case .topCenter: self = .top
        case .topRight: self = .topTrailing
        case .centerLeft: self = .leading
        case .center: self = .center
        case .centerRight: self = .trailing
        case .bottomLeft: self = .bottomLeading
        case .bottomCenter: self = .bottom
        case .bottomRight: self = .bottomTrailing
        }
    }

    public var isHorizontallyCentered: Bool {
        self == .center || self == .top || self == .bottom
    }

    public var isLeading: Bool {
        self == .leading || self == .topLeading || self == .bottomLeading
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
    // Audio-visual phase lock (REA 01 §3.2.2 & Motion Spec Ch. 7)
    public static let customSoundDelay: TimeInterval = 0.545

    // Solver-anchored custom reminder durations (40-step bisection, REA 04 §3.3)
    public static let spring06T995: TimeInterval = solveCriticallyDampedTime(response: 0.6, threshold: 0.995)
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
            let baseScale: CGFloat =
                spec.kind == .custom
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
@Observable
public final class ReminderHold: Identifiable {
    public let id: String
    @ObservationIgnored public var duration: TimeInterval
    public var isReleased: Bool = false
    public var isMinimized: Bool = false
    public var parkedSlot: Double = 0
    public var isSteppedAside: Bool = false
    public var isPointerOver: Bool = false
    @ObservationIgnored public var pointerLeft: Date?
    @ObservationIgnored public var settledActions: [() -> Void] = []
    @ObservationIgnored public var settleWork: DispatchWorkItem?
    public var wasTicked: Bool = false
    @ObservationIgnored public var onRelease: ((Bool) -> Void)?
    @ObservationIgnored public var isPreview: Bool
    @ObservationIgnored public var isSilent: Bool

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

    public func setPointerOver(_ over: Bool) {
        guard isPointerOver != over else { return }
        isPointerOver = over
        if over {
            settleWork?.cancel()
            settleWork = nil
        } else {
            pointerLeft = Date()
        }
    }

    public func release(ticked: Bool) {
        guard !isReleased else { return }
        settleWork?.cancel()
        settleWork = nil
        wasTicked = ticked
        isReleased = true
        onRelease?(ticked)
    }

    public func cancelPending() {
        settleWork?.cancel()
        settleWork = nil
        settledActions.removeAll()
    }
}

/// Computes symmetric parked slots and capsule unfolding geometry for active wellness overlays.
public enum MomentOrchestratorHelpers {
    /// Symmetric horizontal parking slot formula: `index - (count - 1) * 0.5`.
    public static func parkedSlot(index: Int, count: Int) -> Double {
        guard count > 0 else { return 0 }
        return Double(index) - Double(count - 1) * 0.5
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
        let expNeg8 = 0.00033546262790251185  // exp(-8.0)
        return -0.125 * log(exp(-8.0 * x) + expNeg8)
    }
}
