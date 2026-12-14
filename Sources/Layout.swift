import Foundation

enum DockPlacementMode: String, Equatable, Codable {
    case outsideRight
    case outsideLeft
    case insideFallback
}

struct DockPlacement: Equatable {
    var frame: CGRect
    var mode: DockPlacementMode
    var isOutsideDocument: Bool { mode != .insideFallback }
}

/// AppKit screen points; an external display may have a negative origin.
enum BubbleLayout {
    static let edgeMargin: CGFloat = 8
    static let dockGap: CGFloat = 12
    static let dockTopInset: CGFloat = 20
    static let minimumDocumentWidthForYield: CGFloat = 840
    static let wideDocumentYieldThreshold: CGFloat = 1080

    /// Primary 1.0.0 zero-occlusion layout: dock cleanly outside the target app window
    /// (right first, then left). Fall back to a safe interior corner only when neither side fits.
    static func docked(document: CGRect, target: CGRect?, screen: CGRect, size: CGSize) -> DockPlacement {
        let limits = screen.insetBy(dx: edgeMargin, dy: edgeMargin)
        let width = min(size.width, limits.width)
        let height = min(size.height, limits.height)
        let clampedSize = CGSize(width: width, height: height)

        if !document.isEmpty {
            let idealY = document.maxY - height - dockTopInset
            let y = max(limits.minY, min(idealY, limits.maxY - height))

            let rightX = document.maxX + dockGap
            if rightX >= limits.minX && rightX + width <= limits.maxX {
                let frame = CGRect(x: rightX, y: y, width: width, height: height)
                return DockPlacement(frame: frame, mode: .outsideRight)
            }

            let leftX = document.minX - dockGap - width
            if leftX >= limits.minX && leftX + width <= limits.maxX {
                let frame = CGRect(x: leftX, y: y, width: width, height: height)
                return DockPlacement(frame: frame, mode: .outsideLeft)
            }
        }

        // Safe interior fallback (native macOS fullscreen or cramped display):
        // stay in the upper-right safe zone away from the left sidebar, bottom composer, and target.
        let safeHost = document.isEmpty ? limits : document.intersection(limits)
        let host = safeHost.isEmpty ? limits : safeHost
        let topY = host.maxY - height - 56
        let bottomY = host.minY + 16
        let rightX = host.maxX - width - 16
        let leftX = host.minX + 16
        let centerRightX = host.midX + 12

        let interiorCandidates = [
            CGRect(x: rightX, y: topY, width: width, height: height),
            CGRect(x: centerRightX, y: topY, width: width, height: height),
            CGRect(x: rightX, y: bottomY, width: width, height: height),
            CGRect(x: leftX, y: topY, width: width, height: height)
        ].map { fit($0, in: screen) }

        if let target, !target.isEmpty {
            let visibleTarget = target.intersection(document.isEmpty ? screen : document).intersection(screen)
            if !visibleTarget.isEmpty {
                let targetGuard = visibleTarget.insetBy(dx: -8, dy: -8)
                if let clear = interiorCandidates.first(where: { !$0.intersects(targetGuard) }) {
                    return DockPlacement(frame: clear, mode: .insideFallback)
                }
                let preferAvoidingRight = !document.isEmpty && visibleTarget.midX < document.minX + document.width * 0.45
                let placed = place(
                    target: visibleTarget,
                    obstacle: visibleTarget,
                    screen: screen,
                    size: clampedSize,
                    preferAvoidingRight: preferAvoidingRight
                )
                return DockPlacement(frame: placed, mode: .insideFallback)
            }
        }

        return DockPlacement(frame: interiorCandidates[0], mode: .insideFallback)
    }

    /// Computes a gentle, one-time shift/narrowing of a wide normal window so the companion panel
    /// can dock cleanly on the outside right without overlapping. Returns nil if outside docking
    /// already fits, the window is too narrow, or yielding would shrink it below 840pt.
    static func gentleYieldFrame(
        document: CGRect,
        screen: CGRect,
        panelWidth: CGFloat,
        gap: CGFloat = dockGap,
        minDocumentWidth: CGFloat = minimumDocumentWidthForYield,
        wideThreshold: CGFloat = wideDocumentYieldThreshold
    ) -> CGRect? {
        guard !document.isEmpty, document.width >= wideThreshold else { return nil }
        let limits = screen.insetBy(dx: edgeMargin, dy: edgeMargin)
        let slotNeeded = panelWidth + gap
        if document.maxX + slotNeeded <= limits.maxX || document.minX - slotNeeded >= limits.minX {
            return nil
        }
        let maxRight = limits.maxX - slotNeeded
        let targetMinX = floor(max(limits.minX, min(document.minX, maxRight - document.width)))
        let targetWidth = floor(min(document.width, maxRight - targetMinX))
        guard targetWidth >= minDocumentWidth else { return nil }
        guard targetMinX + targetWidth + slotNeeded <= limits.maxX + 0.5 else { return nil }
        return CGRect(x: targetMinX, y: document.minY, width: targetWidth, height: document.height)
    }

    /// Picks the display containing the largest portion of `rect` (prevents cross-monitor drift).
    static func screenIndex(for rect: CGRect, in screens: [CGRect]) -> Int? {
        guard !rect.isEmpty, !screens.isEmpty else { return nil }
        var bestIndex: Int?
        var bestArea: CGFloat = 0
        for (idx, frame) in screens.enumerated() {
            let overlap = frame.intersection(rect)
            let area = overlap.isEmpty ? 0 : overlap.width * overlap.height
            if area > bestArea {
                bestArea = area
                bestIndex = idx
            }
        }
        return bestIndex
    }

    static func controller(document: CGRect, target: CGRect, screen: CGRect, size: CGSize) -> CGRect {
        docked(document: document, target: target, screen: screen, size: size).frame
    }

    static func fit(_ rect: CGRect, in screen: CGRect) -> CGRect {
        let limits = screen.insetBy(dx: edgeMargin, dy: edgeMargin)
        let width = min(rect.width, limits.width)
        let height = min(rect.height, limits.height)
        return CGRect(
            x: max(limits.minX, min(rect.minX, limits.maxX - width)),
            y: max(limits.minY, min(rect.minY, limits.maxY - height)),
            width: width,
            height: height
        )
    }

    static func place(target: CGRect, obstacle: CGRect, screen: CGRect, size: CGSize, avoiding: [CGRect] = [], preferAvoidingRight: Bool = false) -> CGRect {
        let gap: CGFloat = 14
        let right = CGRect(x: obstacle.maxX + gap, y: target.midY - size.height / 2, width: size.width, height: size.height)
        let left = CGRect(x: obstacle.minX - size.width - gap, y: target.midY - size.height / 2, width: size.width, height: size.height)
        let below = CGRect(x: target.minX, y: obstacle.minY - size.height - gap, width: size.width, height: size.height)
        let above = CGRect(x: target.minX, y: obstacle.maxY + gap, width: size.width, height: size.height)
        let belowCentered = CGRect(x: target.midX - size.width / 2, y: obstacle.minY - size.height - gap, width: size.width, height: size.height)
        let aboveCentered = CGRect(x: target.midX - size.width / 2, y: obstacle.maxY + gap, width: size.width, height: size.height)
        let candidates = preferAvoidingRight
            ? [below, left, above, right]
            : [right, left, belowCentered, aboveCentered]
        let fitted = candidates.map { fit($0, in: screen) }
        let safe = fitted.filter { candidate in
            !candidate.intersects(obstacle.insetBy(dx: -6, dy: -6)) && !avoiding.contains(where: { $0.intersects(candidate) })
        }
        if let first = safe.first { return first }
        // Tiny screens: avoid at least the actual click target; choose least overlapping candidate.
        let clear = fitted.filter { !$0.intersects(target.insetBy(dx: -8, dy: -8)) }
        let options = clear.isEmpty ? fitted : clear
        return options.min {
            let a = $0.intersection(obstacle), b = $1.intersection(obstacle)
            return a.width * a.height < b.width * b.height
        } ?? fitted[0]
    }
}
