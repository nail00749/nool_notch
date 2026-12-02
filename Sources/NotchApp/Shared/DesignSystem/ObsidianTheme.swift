import AppKit
import SwiftUI

/// Obsidian Glass design tokens shared by Dock and Launcher surfaces.
enum ObsidianTheme {
    /// Signature `#5EF5B8` mint accent shared with Notch.
    static let mint = Color(red: 0.369, green: 0.961, blue: 0.722)
    static let mintNS = NSColor(srgbRed: 0.369, green: 0.961, blue: 0.722, alpha: 1)

    /// Deep obsidian-graphite tint layered over `.hudWindow` vibrancy.
    static let obsidianBase = Color(red: 0.045, green: 0.052, blue: 0.068)
    static let obsidianOpaque = Color(red: 0.075, green: 0.082, blue: 0.10)
    static let obsidianElevated = Color.white.opacity(0.065)
    static let obsidianHover = Color.white.opacity(0.095)

    /// Primary & secondary ink on Obsidian Glass.
    static let textPrimary = Color.white.opacity(0.94)
    static let textSecondary = Color.white.opacity(0.56)
    static let textMuted = Color.white.opacity(0.38)

    /// Luminous 1px top-to-bottom specular border.
    static let borderGradient = LinearGradient(
        colors: [
            Color.white.opacity(0.22),
            Color.white.opacity(0.10),
            Color.white.opacity(0.05)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    static let subtleBorder = Color.white.opacity(0.10)
    static let mintBorder = mint.opacity(0.42)
    static let mintSurface = mint.opacity(0.14)
}

/// `.hudWindow` + `.darkAqua` vibrancy backing for Obsidian Glass panels.
struct ObsidianVisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blendingMode
        view.appearance = NSAppearance(named: .darkAqua)
    }
}

/// Complete Obsidian Glass container surface (vibrancy + deep obsidian tint + 1px luminous stroke).
struct ObsidianGlassSurface: View {
    var cornerRadius: CGFloat = 20
    var tintOpacity: Double = 0.62
    var showsTopHighlight: Bool = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if reduceTransparency {
                ObsidianTheme.obsidianOpaque
            } else {
                ObsidianVisualEffectView(material: .hudWindow)
                ObsidianTheme.obsidianBase.opacity(tintOpacity)
            }
            if showsTopHighlight {
                LinearGradient(
                    colors: [Color.white.opacity(0.07), .clear],
                    startPoint: .top,
                    endPoint: UnitPoint(x: 0.5, y: 0.35)
                )
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(ObsidianTheme.borderGradient, lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Smoothly animates the height of a top-anchored Obsidian Glass card inside a fixed-frame NSPanel,
/// keeping the top edge and text field coordinates completely stationary during expansion/collapse.
struct ObsidianAnimatedHeightModifier: ViewModifier, @preconcurrency Animatable {
    var height: CGFloat
    var cornerRadius: CGFloat = 20
    var tintOpacity: Double = 0.72

    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .frame(maxWidth: .infinity, alignment: .top)
            .frame(height: height, alignment: .top)
            .background {
                ObsidianGlassSurface(cornerRadius: cornerRadius, tintOpacity: tintOpacity)
            }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.48), radius: 18, y: 10)
    }
}

/// Crisp keyboard shortcut keycap pill (`↵`, `⌘↵`, `⌘K`, `Esc`, etc.).
struct ObsidianKeycap: View {
    let text: String
    var accented: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(accented ? ObsidianTheme.mint : ObsidianTheme.textPrimary.opacity(0.85))
            .padding(.horizontal, 5.5)
            .frame(minWidth: 20, minHeight: 18)
            .background(
                accented ? ObsidianTheme.mint.opacity(0.14) : Color.white.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(
                        accented ? ObsidianTheme.mint.opacity(0.36) : Color.white.opacity(0.14),
                        lineWidth: 0.7
                    )
            }
    }
}

/// Thin translucent luminous divider (horizontal or vertical).
struct ObsidianDivider: View {
    enum Axis {
        case horizontal
        case vertical
    }

    var axis: Axis = .horizontal
    var length: CGFloat? = nil

    var body: some View {
        switch axis {
        case .horizontal:
            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(width: length, height: 1)
        case .vertical:
            LinearGradient(
                colors: [
                    Color.white.opacity(0.02),
                    Color.white.opacity(0.18),
                    Color.white.opacity(0.02)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: 1, height: length ?? 32)
        }
    }
}
