import Combine
import SwiftUI

@MainActor
final class CleaningModeState: ObservableObject {
    @Published var blockMode: CleaningKeyboardBlockMode = .inactive
    @Published var blockedPressCount = 0
    @Published var pulseToken = 0
    @Published var isVisible = false
}

struct CleaningModeView: View {
    @ObservedObject var state: CleaningModeState
    let onUnlock: () -> Void
    let onOpenAccessibilitySettings: () -> Void

    @State private var isHolding = false
    @State private var holdProgress: CGFloat = 0
    @State private var isHovered = false
    @State private var isPulsing = false
    @State private var holdTask: Task<Void, Never>?

    private let holdDuration: TimeInterval = 1.2

    var body: some View {
        ZStack {
            Color.black
                .opacity(state.isVisible ? 0.96 : 0)
                .ignoresSafeArea()
                .animation(.easeOut(duration: 0.24), value: state.isVisible)

            VStack(spacing: 18) {
                lockButton

                VStack(spacing: 6) {
                    Text(isHolding ? "Разблокировка…" : "Режим чистки")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(isHolding || isHovered ? 0.88 : 0.45))

                    Text(subtitleText)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(isHovered || isHolding ? 0.56 : 0.26))
                        .multilineTextAlignment(.center)
                }

                if state.blockMode == .windowOnly {
                    accessibilityHint
                }
            }
            .padding(32)
            .opacity(state.isVisible ? 1 : 0)
            .scaleEffect(state.isVisible ? 1 : 0.96)
            .animation(.easeOut(duration: 0.24), value: state.isVisible)
        }
        .onChange(of: state.pulseToken) { _, _ in
            triggerBlockedPulse()
        }
        .onDisappear {
            cancelHold()
        }
    }

    private var subtitleText: String {
        if isHolding {
            return "Не отпускайте замочек"
        }
        if state.blockedPressCount > 0 {
            return "Клавиатура заблокирована · удерживайте замочек для выхода"
        }
        return "Удерживайте замочек 1.2 сек для выхода (или ⌃⌥⌘L)"
    }

    private var lockButton: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(isHolding ? 0.12 : (isHovered ? 0.08 : 0.04)))
                .frame(width: 96, height: 96)

            Circle()
                .strokeBorder(
                    Color.white.opacity(isPulsing ? 0.42 : (isHovered ? 0.22 : 0.11)),
                    lineWidth: isPulsing ? 2 : 1.25
                )
                .frame(width: 96, height: 96)
                .allowsHitTesting(false)

            Circle()
                .trim(from: 0, to: holdProgress)
                .stroke(
                    NotchPalette.accent,
                    style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .frame(width: 96, height: 96)
                .allowsHitTesting(false)

            Image(systemName: holdProgress >= 0.98 ? "lock.open.fill" : "lock.fill")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(
                    isHolding
                        ? NotchPalette.accent
                        : Color.white.opacity(isPulsing ? 0.92 : (isHovered ? 0.80 : 0.42))
                )
                .scaleEffect(isHolding ? 0.92 : (isPulsing ? 1.08 : 1))
                .animation(.easeOut(duration: 0.16), value: isHolding)
                .animation(.easeOut(duration: 0.16), value: isPulsing)
        }
        .contentShape(Circle())
        .onHover { isHovered = $0 }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let distance = hypot(value.translation.width, value.translation.height)
                    if distance > 72 {
                        cancelHold()
                    } else if !isHolding {
                        beginHold()
                    }
                }
                .onEnded { _ in
                    cancelHold()
                }
        )
        .accessibilityLabel("Разблокировать экран и клавиатуру")
        .accessibilityHint("Удерживайте для выхода из режима чистки")
    }

    private var accessibilityHint: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.shield")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.signalAmber.opacity(0.85))
            Text("Для блокировки системных клавиш разрешите Accessibility")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.42))
            Button("Открыть") {
                onOpenAccessibilitySettings()
            }
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(NotchPalette.accent)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.05), in: Capsule())
        .padding(.top, 6)
    }

    private func beginHold() {
        cancelHold()
        isHolding = true
        let startTime = Date()
        holdTask = Task { @MainActor in
            while !Task.isCancelled {
                let elapsed = Date().timeIntervalSince(startTime)
                let progress = min(1, CGFloat(elapsed / holdDuration))
                holdProgress = progress
                if progress >= 1 {
                    isHolding = false
                    onUnlock()
                    return
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func cancelHold() {
        holdTask?.cancel()
        holdTask = nil
        isHolding = false
        withAnimation(.easeOut(duration: 0.18)) {
            holdProgress = 0
        }
    }

    private func triggerBlockedPulse() {
        isPulsing = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(220))
            isPulsing = false
        }
    }
}
