import SwiftUI

enum QuotaProviderIcon: Equatable {
    case asset(String)
    case system(String)
}

struct QuotaProviderAccent: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    var color: Color {
        Color(red: red, green: green, blue: blue)
    }

    static let chatGPT = QuotaProviderAccent(
        red: 16.0 / 255.0,
        green: 163.0 / 255.0,
        blue: 127.0 / 255.0
    )
    static let claude = QuotaProviderAccent(
        red: 217.0 / 255.0,
        green: 119.0 / 255.0,
        blue: 87.0 / 255.0
    )
    static let ollama = QuotaProviderAccent(
        red: 125.0 / 255.0,
        green: 211.0 / 255.0,
        blue: 252.0 / 255.0
    )
    static let google = QuotaProviderAccent(
        red: 66.0 / 255.0,
        green: 133.0 / 255.0,
        blue: 244.0 / 255.0
    )
    static let fallback = QuotaProviderAccent(red: 0.37, green: 0.96, blue: 0.72)
}

enum QuotaProviderRingStyle {
    static let trackLineWidth: CGFloat = 3
    static let activeLineWidth: CGFloat = 3.5
    static let glowRadius: CGFloat = 3
    static let glowOpacity = 0.46
}

struct QuotaProviderVisuals {
    let icon: QuotaProviderIcon
    let accent: QuotaProviderAccent
    let opticalScale: CGFloat

    var color: Color { accent.color }

    init(providerID: String) {
        switch providerID {
        case "chatgpt-subscription":
            icon = .asset("QuotaChatGPT")
            accent = .chatGPT
            opticalScale = 1
        case "claude-code-subscription":
            icon = .asset("QuotaClaude")
            accent = .claude
            opticalScale = 0.92
        case "ollama-cloud":
            icon = .asset("QuotaOllama")
            accent = .ollama
            opticalScale = 0.86
        case "google-antigravity":
            icon = .system("sparkle")
            accent = .google
            opticalScale = 0.9
        default:
            icon = .system("gauge.with.dots.needle.67percent")
            accent = .fallback
            opticalScale = 0.88
        }
    }
}

struct QuotaProviderBrandIcon: View {
    let providerID: String
    let size: CGFloat
    let color: Color

    var body: some View {
        let visuals = QuotaProviderVisuals(providerID: providerID)

        Group {
            switch visuals.icon {
            case let .asset(name):
                Image(name, bundle: .module)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
            case let .system(name):
                Image(systemName: name)
                    .resizable()
                    .scaledToFit()
            }
        }
        .foregroundStyle(color)
        .frame(
            width: size * visuals.opticalScale,
            height: size * visuals.opticalScale
        )
        .accessibilityHidden(true)
    }
}
