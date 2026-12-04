import SwiftUI

/// Single source of truth for the Hardware Black notch silhouette:
/// concave top-corner "ears" that blend into the display bezel + continuous bottom corners.
enum NotchSilhouette {
    private static let cornerControlFactor: CGFloat = 0.58

    static func closedPath(
        in rect: CGRect,
        topEarRadius: CGFloat,
        bottomRadius: CGFloat
    ) -> Path {
        var path = openPerimeterPath(
            in: rect,
            topEarRadius: topEarRadius,
            bottomRadius: bottomRadius,
            inset: 0
        )
        path.closeSubpath()
        return path
    }

    /// Traces the visible notch perimeter from top-left ear around the bottom to top-right ear,
    /// leaving the top bezel edge open so borders and glows never draw a seam along the display top.
    static func openPerimeterPath(
        in rect: CGRect,
        topEarRadius: CGFloat,
        bottomRadius: CGFloat,
        inset: CGFloat = 0
    ) -> Path {
        let clampedInset = max(0, inset)
        let bounds = CGRect(
            x: rect.minX + clampedInset,
            y: rect.minY,
            width: max(0, rect.width - clampedInset * 2),
            height: max(0, rect.height - clampedInset)
        )
        guard bounds.width > 0, bounds.height > 0 else { return Path() }

        let ear = min(max(0, topEarRadius), bounds.width * 0.25, bounds.height * 0.35)
        let leftX = bounds.minX + ear
        let rightX = bounds.maxX - ear
        let innerWidth = max(0, rightX - leftX)
        let bottom = min(max(0, bottomRadius - clampedInset * 0.5), innerWidth / 2, max(0, bounds.height - ear))
        let k = cornerControlFactor

        var path = Path()
        path.move(to: CGPoint(x: bounds.minX, y: bounds.minY))

        if ear > 0 {
            path.addQuadCurve(
                to: CGPoint(x: leftX, y: bounds.minY + ear),
                control: CGPoint(x: leftX, y: bounds.minY)
            )
        }

        path.addLine(to: CGPoint(x: leftX, y: bounds.maxY - bottom))

        if bottom > 0 {
            path.addCurve(
                to: CGPoint(x: leftX + bottom, y: bounds.maxY),
                control1: CGPoint(x: leftX, y: bounds.maxY - bottom * (1 - k)),
                control2: CGPoint(x: leftX + bottom * (1 - k), y: bounds.maxY)
            )
        }

        path.addLine(to: CGPoint(x: rightX - bottom, y: bounds.maxY))

        if bottom > 0 {
            path.addCurve(
                to: CGPoint(x: rightX, y: bounds.maxY - bottom),
                control1: CGPoint(x: rightX - bottom * (1 - k), y: bounds.maxY),
                control2: CGPoint(x: rightX, y: bounds.maxY - bottom * (1 - k))
            )
        }

        path.addLine(to: CGPoint(x: rightX, y: bounds.minY + ear))

        if ear > 0 {
            path.addQuadCurve(
                to: CGPoint(x: bounds.maxX, y: bounds.minY),
                control: CGPoint(x: rightX, y: bounds.minY)
            )
        }

        return path
    }
}

/// Follows the animated SwiftUI viewport inside the stationary AppKit canvas.
struct NotchSurfaceShape: Shape {
    let compactWindowSize: CGSize
    let compactSurfaceHeight: CGFloat
    let expandedHeight: CGFloat
    var expandedSurfaceWidth: CGFloat? = nil
    var holdsExpandedShape = false

    func surfaceRect(in rect: CGRect) -> CGRect {
        let progress = expansionProgress(in: rect)
        let sideInset = NotchLayout.compactHoverHorizontalPadding * (1 - progress)
        let bottomInset = max(0, compactWindowSize.height - compactSurfaceHeight) * (1 - progress)
        let surfaceWidth: CGFloat
        if let expandedSurfaceWidth {
            let compactSurfaceWidth = max(0, compactWindowSize.width - sideInset * 2)
            let targetWidth = max(0, expandedSurfaceWidth)
            surfaceWidth = compactSurfaceWidth + (targetWidth - compactSurfaceWidth) * progress
        } else {
            surfaceWidth = max(0, rect.width - sideInset * 2)
        }
        return CGRect(
            x: rect.midX - surfaceWidth / 2, y: rect.minY,
            width: max(0, surfaceWidth),
            height: max(0, rect.height - bottomInset)
        )
    }

    func path(in rect: CGRect) -> Path {
        let progress = expansionProgress(in: rect)
        let bottomRadius = NotchLayout.compactBottomRadius
            + (NotchLayout.expandedBottomRadius - NotchLayout.compactBottomRadius) * progress
        let topEarRadius = NotchLayout.compactTopEarRadius
            + (NotchLayout.expandedTopEarRadius - NotchLayout.compactTopEarRadius) * progress
        return NotchSilhouette.closedPath(
            in: surfaceRect(in: rect),
            topEarRadius: topEarRadius,
            bottomRadius: bottomRadius
        )
    }

    func perimeterPath(in rect: CGRect, inset: CGFloat = 0.5) -> Path {
        let progress = expansionProgress(in: rect)
        let bottomRadius = NotchLayout.compactBottomRadius
            + (NotchLayout.expandedBottomRadius - NotchLayout.compactBottomRadius) * progress
        let topEarRadius = NotchLayout.compactTopEarRadius
            + (NotchLayout.expandedTopEarRadius - NotchLayout.compactTopEarRadius) * progress
        return NotchSilhouette.openPerimeterPath(
            in: surfaceRect(in: rect),
            topEarRadius: topEarRadius,
            bottomRadius: bottomRadius,
            inset: inset
        )
    }

    private func expansionProgress(in rect: CGRect) -> CGFloat {
        if holdsExpandedShape { return 1 }
        let distance = expandedHeight - compactWindowSize.height
        guard distance > 0 else { return 1 }
        return min(1, max(0, (rect.height - compactWindowSize.height) / distance))
    }
}

/// Open-top perimeter stroke shape matching `NotchSurfaceShape` for clean outlines without a top bezel seam.
struct NotchSurfaceOutlineShape: Shape {
    let surfaceShape: NotchSurfaceShape
    var inset: CGFloat = 0.5

    func path(in rect: CGRect) -> Path {
        surfaceShape.perimeterPath(in: rect, inset: inset)
    }
}

/// Closed compact silhouette shape for clipping compact overlays.
struct CompactNotchSilhouetteShape: Shape {
    func path(in rect: CGRect) -> Path {
        NotchSilhouette.closedPath(
            in: rect,
            topEarRadius: NotchLayout.compactTopEarRadius,
            bottomRadius: NotchLayout.compactBottomRadius
        )
    }
}
