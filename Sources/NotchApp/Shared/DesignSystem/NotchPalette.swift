import AppKit
import SwiftUI

/// Hardware Black + Obsidian design tokens for the Notch surface,
/// with automatic light-appearance fallback for Settings windows.
enum NotchPalette {
    private static let darkMint = NSColor(srgbRed: 0.369, green: 0.961, blue: 0.722, alpha: 1)
    private static let lightMint = NSColor(srgbRed: 0.063, green: 0.608, blue: 0.404, alpha: 1)

    static let surface = Color(nsColor: .windowBackgroundColor)

    static let accent = dynamicColor(dark: darkMint, light: lightMint)

    static let text = dynamicColor(
        dark: NSColor(white: 1, alpha: 0.94),
        light: .labelColor
    )

    static let secondary = dynamicColor(
        dark: NSColor(white: 1, alpha: 0.56),
        light: .secondaryLabelColor
    )

    static let muted = dynamicColor(
        dark: NSColor(white: 1, alpha: 0.36),
        light: .tertiaryLabelColor
    )

    static let raised = dynamicColor(
        dark: NSColor(white: 1, alpha: 0.068),
        light: .controlBackgroundColor
    )

    static let raisedHover = dynamicColor(
        dark: NSColor(white: 1, alpha: 0.115),
        light: NSColor(white: 0, alpha: 0.06)
    )

    static let separator = dynamicColor(
        dark: NSColor(white: 1, alpha: 0.08),
        light: .separatorColor
    )

    static let border = dynamicColor(
        dark: NSColor(white: 1, alpha: 0.11),
        light: .separatorColor
    )

    static let track = dynamicColor(
        dark: NSColor(white: 1, alpha: 0.14),
        light: .quaternaryLabelColor
    )

    static let accentSurface = dynamicColor(
        dark: darkMint.withAlphaComponent(0.14),
        light: lightMint.withAlphaComponent(0.14)
    )

    static let accentBorder = dynamicColor(
        dark: darkMint.withAlphaComponent(0.36),
        light: lightMint.withAlphaComponent(0.34)
    )

    /// Subtle top-to-bottom specular rim for the Hardware Black notch outline.
    static let outlineGradient = LinearGradient(
        colors: [
            Color.white.opacity(0.16),
            Color.white.opacity(0.09),
            Color.white.opacity(0.05)
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    private static func dynamicColor(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        })
    }
}
