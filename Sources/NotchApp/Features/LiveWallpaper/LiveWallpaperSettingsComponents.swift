import AppKit
import SwiftUI

/// The frame sizes the poster; the image fills it and is clipped, so wide clips never widen the layout.
struct LiveWallpaperPosterView: View {
    @ObservedObject var controller: LiveWallpaperController
    let fileName: String?
    let cornerRadius: CGFloat

    var body: some View {
        Group {
            if let preset = fileName.flatMap(LiveWallpaperScenePreset.init(key:)) {
                presetPoster(preset)
            } else {
                filePoster(fileName)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Built-in scenes use their bundled poster art when available, or their gradient and symbol.
    @ViewBuilder
    private func presetPoster(_ preset: LiveWallpaperScenePreset) -> some View {
        if let image = bundledPosterImage(for: preset) {
            Rectangle()
                .fill(Color.black)
                .overlay {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
        } else {
            let (top, bottom) = preset.gradient
            LinearGradient(colors: [Color(red: top.x, green: top.y, blue: top.z),
                                    Color(red: bottom.x, green: bottom.y, blue: bottom.z)],
                           startPoint: .top, endPoint: .bottom)
                .overlay {
                    Image(systemName: preset.symbolName)
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(.white.opacity(0.85))
                        .shadow(color: .white.opacity(0.5), radius: 8)
                }
        }
    }

    private func bundledPosterImage(for preset: LiveWallpaperScenePreset) -> NSImage? {
        switch preset {
        case .cogitator: LiveWallpaperCogitatorArt.posterImage
        case .darkPortal: LiveWallpaperDarkPortalArt.posterImage
        default: nil
        }
    }

    private func filePoster(_ fileName: String?) -> some View {
        Rectangle()
            .fill(Color.black.opacity(0.35))
            .overlay {
                if let fileName, let image = controller.thumbnails[fileName] {
                    Image(nsImage: image).resizable().scaledToFill()
                } else if let fileName, case .wallpaperEngine = controller.item(named: fileName)?.content {
                    Image(systemName: "sparkles.tv")
                        .font(.system(size: 24))
                        .foregroundStyle(NotchPalette.secondary)
                } else if fileName != nil {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "photo").foregroundStyle(NotchPalette.secondary)
                }
            }
    }
}

struct LiveWallpaperSettingsSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let valueLabel: String

    var body: some View {
        VStack(spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text(valueLabel).foregroundStyle(NotchPalette.accent).monospacedDigit()
            }
            Slider(value: $value, in: range).accessibilityLabel(title).frame(minHeight: 28)
        }
    }
}

@MainActor
extension LiveWallpaperController {
    func preferenceBinding<T>(_ keyPath: WritableKeyPath<LiveWallpaperPreferences, T>) -> Binding<T> {
        Binding(get: { self.preferences[keyPath: keyPath] }, set: { value in
            var preferences = self.preferences
            preferences[keyPath: keyPath] = value
            self.setPreferences(preferences)
        })
    }

    func scenePreferenceBinding<T>(_ keyPath: WritableKeyPath<LiveWallpaperSceneSettings, T>) -> Binding<T> {
        Binding(get: { self.preferences.scene[keyPath: keyPath] }, set: { value in
            var preferences = self.preferences
            preferences.scene[keyPath: keyPath] = value
            self.setPreferences(preferences)
        })
    }

    func overlayPreferenceBinding<T>(_ keyPath: WritableKeyPath<LiveWallpaperOverlaySettings, T>) -> Binding<T> {
        Binding(get: { self.preferences.overlay[keyPath: keyPath] }, set: { value in
            var preferences = self.preferences
            preferences.overlay[keyPath: keyPath] = value
            self.setPreferences(preferences)
        })
    }
}
