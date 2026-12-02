import SwiftUI

enum QuotaEdgePanelLayout {
    static let railWidth: CGFloat = 70
    static let rowHeight: CGFloat = 60
    static let verticalPadding: CGFloat = 40
    static let triggerHitWidth: CGFloat = 8
    static let triggerIndicatorWidth: CGFloat = 2
    static let triggerIndicatorHeight: CGFloat = 72
    static let screenTopInset: CGFloat = 72
    static let detailGap: CGFloat = 6
    static let detailScreenMargin: CGFloat = 8
    static let detailContentWidth: CGFloat = 220
    static let detailMaximumHeight: CGFloat = 156
    static let detailShadowPadding: CGFloat = 12

    static var detailWindowSize: CGSize {
        CGSize(
            width: detailContentWidth + detailShadowPadding * 2,
            height: detailMaximumHeight + detailShadowPadding * 2
        )
    }

    static func railSize(providerCount: Int) -> CGSize {
        CGSize(
            width: railWidth,
            height: verticalPadding * 2 + CGFloat(max(providerCount, 0)) * rowHeight
        )
    }

    static func railFrame(
        in screenFrame: CGRect,
        edge: QuotaPanelEdge,
        providerCount: Int
    ) -> CGRect {
        let size = railSize(providerCount: providerCount)
        return CGRect(
            x: edge == .left ? screenFrame.minX : screenFrame.maxX - size.width,
            y: max(screenFrame.minY, screenFrame.maxY - screenTopInset - size.height),
            width: size.width,
            height: size.height
        )
    }

    static func triggerFrame(
        in screenFrame: CGRect,
        edge: QuotaPanelEdge,
        providerCount: Int
    ) -> CGRect {
        let railFrame = railFrame(
            in: screenFrame,
            edge: edge,
            providerCount: providerCount
        )
        return CGRect(
            x: edge == .left
                ? screenFrame.minX
                : screenFrame.maxX - triggerHitWidth,
            y: railFrame.minY,
            width: triggerHitWidth,
            height: railFrame.height
        )
    }

    static func detailFrame(
        in screenFrame: CGRect,
        railFrame: CGRect,
        edge: QuotaPanelEdge,
        providerIndex: Int
    ) -> CGRect {
        let size = detailWindowSize
        let rowCenterFromTop = verticalPadding
            + (CGFloat(max(providerIndex, 0)) + 0.5) * rowHeight
        let rowCenterY = railFrame.maxY - rowCenterFromTop
        let unclampedY = rowCenterY - size.height / 2
        let minimumY = screenFrame.minY + detailScreenMargin
        let maximumY = screenFrame.maxY - size.height - detailScreenMargin
        let x = edge == .left
            ? railFrame.maxX + detailGap
            : railFrame.minX - detailGap - size.width
        return CGRect(
            x: x,
            y: min(max(unclampedY, minimumY), max(minimumY, maximumY)),
            width: size.width,
            height: size.height
        )
    }
}

enum QuotaEdgeVisibilityDecision: Equatable {
    case show
    case waitForGracePeriod
    case hide
}

enum QuotaEdgeVisibilityPolicy {
    static func showsRail(triggerHovered: Bool, railHovered: Bool) -> Bool {
        triggerHovered || railHovered
    }

    static func decision(
        triggerHovered: Bool,
        railHovered: Bool,
        hideScheduled: Bool
    ) -> QuotaEdgeVisibilityDecision {
        if showsRail(triggerHovered: triggerHovered, railHovered: railHovered) {
            return .show
        }
        return hideScheduled ? .waitForGracePeriod : .hide
    }
}
