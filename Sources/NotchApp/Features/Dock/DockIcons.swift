import AppKit
import SwiftUI

struct DockApplicationIcon: View {
    @ObservedObject var applications: DockApplicationStore
    let path: String
    let title: String
    let magnification: Double
    var showsLabel = false
    var badge: String? = nil
    var isLaunching = false
    var dimsHidden = true
    var position: DockPosition = .bottom
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    private var running: DockRunningApplication? { applications.running.first { $0.path == path } }
    private var anchor: UnitPoint {
        switch position {
        case .bottom: .bottom
        case .left: .leading
        case .right: .trailing
        }
    }

    private var hoverScale: CGFloat {
        guard hovered, magnification > 0 else { return 1 }
        return 1 + 0.12 + magnification * 0.10
    }

    private var hoverLift: CGSize {
        guard hovered, !reduceMotion, magnification > 0 else { return .zero }
        switch position {
        case .bottom: return CGSize(width: 0, height: -4)
        case .left: return CGSize(width: 4, height: 0)
        case .right: return CGSize(width: -4, height: 0)
        }
    }

    var body: some View {
        let isActive = running?.isActive == true
        let isRunning = running != nil
        VStack(spacing: 4) {
            Image(nsImage: applications.icon(for: path)).resizable().interpolation(.high).scaledToFit()
                .frame(width: DockLayout.iconSize, height: DockLayout.iconSize)
                .opacity(dimsHidden && running?.isHidden == true ? 0.45 : 1)
                .overlay(alignment: .topTrailing) {
                    if let badge {
                        Text(badge).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                            .lineLimit(1).padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(Color(red: 1, green: 0.23, blue: 0.19)))
                            .offset(x: 6, y: -5)
                            .accessibilityLabel("Уведомления: \(badge)")
                    }
                }
                .scaleEffect(hoverScale, anchor: anchor)
                .offset(hoverLift)
                .modifier(DockLaunchBounce(active: isLaunching && !reduceMotion, position: position))
                .shadow(color: .black.opacity(hovered ? 0.42 : 0.28), radius: hovered ? 6 : 3, y: hovered ? 4 : 2)
            Capsule()
                .fill(isActive ? ObsidianTheme.mint : ObsidianTheme.mint.opacity(isRunning ? 0.78 : 0.45))
                .frame(width: isActive ? 14 : 4.5, height: isActive ? 3 : 4.5)
                .shadow(color: isActive ? ObsidianTheme.mint.opacity(0.85) : .clear, radius: 4, y: 0)
                .opacity(isRunning ? 1 : (isLaunching ? 0.6 : 0))
                .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.78), value: isActive)
            if showsLabel {
                Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1)
                    .truncationMode(.tail).foregroundStyle(ObsidianTheme.textPrimary.opacity(0.82))
                    .frame(maxWidth: .infinity).accessibilityHidden(true)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .dockTapTarget(badge.map { "\(title), уведомления: \($0)" } ?? title, action: action)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(isActive ? ObsidianTheme.mint.opacity(0.08) : (hovered ? Color.white.opacity(0.05) : .clear))
            )
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.70), value: hovered)
    }
}

private func dockBounceOffset(_ phase: Double, position: DockPosition) -> CGSize {
    switch position {
    case .bottom: CGSize(width: 0, height: -14 * phase)
    case .left: CGSize(width: 14 * phase, height: 0)
    case .right: CGSize(width: -14 * phase, height: 0)
    }
}

/// Repeats until the launched application appears, away from the Dock edge.
struct DockLaunchBounce: ViewModifier {
    let active: Bool
    let position: DockPosition

    func body(content: Content) -> some View {
        if active {
            content.phaseAnimator([0.0, 1.0]) { view, phase in
                view.offset(dockBounceOffset(phase, position: position))
            } animation: { phase in phase == 1 ? .easeOut(duration: 0.28) : .easeIn(duration: 0.28) }
        } else {
            content
        }
    }
}

/// One bounce per trigger change, e.g. a finished download.
struct DockBounceOnce: ViewModifier {
    let trigger: Int
    let position: DockPosition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.phaseAnimator([0.0, 1.0], trigger: reduceMotion ? 0 : trigger) { view, phase in
            view.offset(dockBounceOffset(phase, position: position))
        } animation: { phase in phase == 1 ? .easeOut(duration: 0.25) : .easeIn(duration: 0.25) }
    }
}

/// Downloads and Trash use the application icon metrics without a running indicator.
struct DockSystemIcon: View {
    let image: NSImage
    let title: String
    let showsLabel: Bool
    var progress: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                .frame(width: DockLayout.iconSize, height: DockLayout.iconSize)
                .scaleEffect(hovered ? 1.12 : 1, anchor: .bottom)
                .offset(y: hovered && !reduceMotion ? -3 : 0)
                .shadow(color: .black.opacity(hovered ? 0.42 : 0.28), radius: hovered ? 6 : 3, y: hovered ? 4 : 2)
                .overlay(alignment: .bottom) {
                    if let progress {
                        ProgressView(value: progress).progressViewStyle(.linear).tint(ObsidianTheme.mint)
                            .frame(width: DockLayout.iconSize - 6).controlSize(.mini)
                            .padding(3).background(.black.opacity(0.55), in: Capsule())
                            .accessibilityLabel("Загрузка: \(Int(progress * 100))%")
                    }
                }
            Capsule().fill(.clear).frame(width: 4, height: 3)
            if showsLabel {
                Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1)
                    .foregroundStyle(ObsidianTheme.textPrimary.opacity(0.82)).accessibilityHidden(true)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.70), value: hovered)
    }
}

struct DockFolderIcon: View {
    let element: DockElement
    @ObservedObject var applications: DockApplicationStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
            ForEach(Array(element.children.prefix(9))) { item in
                Image(nsImage: applications.icon(for: item.applicationPath ?? "")).resizable().scaledToFit().frame(width: 10, height: 10)
            }
        }.padding(5).frame(width: DockLayout.iconSize, height: DockLayout.iconSize, alignment: .topLeading)
            .background(ObsidianTheme.obsidianElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(hovered ? ObsidianTheme.mintBorder : ObsidianTheme.subtleBorder, lineWidth: 0.8)
            }
            .scaleEffect(hovered ? 1.12 : 1, anchor: .bottom)
            .offset(y: hovered && !reduceMotion ? -3 : 0)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.70), value: hovered)
    }
}
