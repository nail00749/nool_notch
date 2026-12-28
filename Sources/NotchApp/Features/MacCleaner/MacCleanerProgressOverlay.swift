import SwiftUI

/// Animated CleanMyMac-style cleaning & post-clean disk rescan overlay.
struct MacCleanerProgressOverlay: View {
    @ObservedObject var store: MacCleanerStore
    @State private var orbitAngle: Double = 0
    @State private var pulseScale: CGFloat = 1.0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isRescanPhase: Bool {
        !store.isCleaning && store.isPostCleanRescanning
    }

    private var progressValue: Double {
        isRescanPhase ? max(0.08, store.scanProgress) : max(0.06, store.cleanProgress)
    }

    private var displayedBytes: UInt64 {
        isRescanPhase ? (store.lastCleanReport?.freedBytes ?? store.cleanFreedSoFarBytes) : store.cleanFreedSoFarBytes
    }

    private var modalBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.088, green: 0.098, blue: 0.122)
            : Color(nsColor: .windowBackgroundColor)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(colorScheme == .dark ? 0.58 : 0.34)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                animatedRing

                VStack(spacing: 6) {
                    Text(isRescanPhase ? "Очистка завершена" : "Идёт очистка Mac…")
                        .font(.system(size: 18, weight: .bold))

                    Text(MacCleanerByteFormatter.string(displayedBytes))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(NotchPalette.accent)
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.22), value: displayedBytes)

                    Text(isRescanPhase ? "Освобождено · пересканируем диск для точного объёма…" : statusSubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(NotchPalette.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 340)
                }

                VStack(spacing: 6) {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(NotchPalette.track)
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [NotchPalette.accent.opacity(0.85), NotchPalette.accent],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(10, proxy.size.width * min(max(progressValue, 0), 1)))
                                .animation(.easeOut(duration: 0.25), value: progressValue)
                        }
                    }
                    .frame(height: 6)

                    HStack {
                        Text(isRescanPhase
                            ? (store.scanStatusText.isEmpty ? "Обновление данных диска…" : store.scanStatusText)
                            : (store.cleanCurrentItemTitle.isEmpty ? "Подготовка…" : store.cleanCurrentItemTitle))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text("\(Int((progressValue * 100).rounded()))%")
                            .monospacedDigit()
                            .fontWeight(.semibold)
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(NotchPalette.secondary)
                }
                .frame(width: 340)
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 28)
            .frame(width: 420)
            .background(modalBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(NotchPalette.accentBorder, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.45), radius: 30, y: 16)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) {
                orbitAngle = 360
            }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) {
                pulseScale = 1.08
            }
        }
    }

    private var animatedRing: some View {
        ZStack {
            Circle()
                .fill(NotchPalette.accent.opacity(0.10))
                .frame(width: 112, height: 112)
                .scaleEffect(reduceMotion ? 1.0 : pulseScale)

            Circle()
                .stroke(NotchPalette.track, lineWidth: 6)
                .frame(width: 92, height: 92)

            Circle()
                .trim(from: 0, to: min(max(progressValue, 0.05), 1))
                .stroke(
                    NotchPalette.accent,
                    style: StrokeStyle(lineWidth: 6, lineCap: .round)
                )
                .frame(width: 92, height: 92)
                .rotationEffect(.degrees(-90))
                .shadow(color: NotchPalette.accent.opacity(0.55), radius: 8)
                .animation(.easeOut(duration: 0.28), value: progressValue)

            if !reduceMotion {
                Circle()
                    .trim(from: 0, to: 0.22)
                    .stroke(
                        AngularGradient(
                            colors: [.clear, NotchPalette.accent.opacity(0.85)],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .frame(width: 108, height: 108)
                    .rotationEffect(.degrees(orbitAngle))
            }

            Image(systemName: isRescanPhase ? "checkmark" : "bubbles.and.sparkles")
                .font(.system(size: isRescanPhase ? 30 : 28, weight: .semibold))
                .foregroundStyle(NotchPalette.accent)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 120, height: 120)
    }

    private var statusSubtitle: String {
        if store.cleanTotalCount > 0 {
            return "Обработано \(store.cleanCurrentIndex) из \(store.cleanTotalCount)"
        }
        return "Удаление выбранных файлов…"
    }
}
