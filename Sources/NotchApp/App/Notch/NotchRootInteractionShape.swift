import SwiftUI

struct NotchRootInteractionShape: Shape {
    let isExpanded: Bool
    let expandedSurfaceShape: NotchSurfaceShape
    let sideControlsTop: CGFloat
    let leadingButtonCount: Int
    let trailingButtonCount: Int
    let excludesLeadingMascotLane: Bool

    func path(in rect: CGRect) -> Path {
        if isExpanded {
            var path = expandedSurfaceShape.path(in: rect)
            for buttonFrame in sideControlFrames(in: rect) {
                path.addEllipse(in: buttonFrame)
            }
            return path
        }

        guard excludesLeadingMascotLane else {
            return Path(rect)
        }

        return Path(CGRect(
            x: rect.minX
                + NotchLayout.compactHoverHorizontalPadding
                + NotchLayout.compactAgentMascotLaneWidth,
            y: rect.minY,
            width: max(
                0,
                rect.width
                    - NotchLayout.compactHoverHorizontalPadding
                    - NotchLayout.compactAgentMascotLaneWidth
            ),
            height: rect.height
        ))
    }

    private func sideControlFrames(in rect: CGRect) -> [CGRect] {
        let size = NotchLayout.expandedSideControlButtonSize
        let leadingX = rect.minX
        let trailingX = rect.maxX - size
        let firstY = rect.minY + sideControlsTop
        return (0..<leadingButtonCount).map { index in
            CGRect(x: leadingX, y: firstY + CGFloat(index) * (size + NotchLayout.expandedSideControlSpacing),
                   width: size, height: size)
        } + (0..<trailingButtonCount).map { index in
            CGRect(x: trailingX, y: firstY + CGFloat(index) * (size + NotchLayout.expandedSideControlSpacing),
                   width: size, height: size)
        }
    }
}
