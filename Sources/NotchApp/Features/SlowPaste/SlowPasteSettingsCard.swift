import AppKit
import ApplicationServices
import Carbon
import SwiftUI

struct SlowPasteSettingsCard: View {
    @ObservedObject private var preferences = SlowPastePreferences.shared
    @State private var recordingMonitor: Any?
    @State private var shortcutMessage: String?
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        GroupBox("Медленная вставка (посимвольная печать)") {
            VStack(alignment: .leading, spacing: 11) {
                Toggle("Включить посимвольную вставку из буфера", isOn: $preferences.enabled)
                    .font(.system(size: 12))

                Text("Печатает текст из буфера обмена в любое поле ввода символ за символом — работает с русским/английским текстом, переносами и в полях, где заблокирована обычная вставка. Повторное нажатие или Esc мгновенно останавливают печать.")
                    .font(.caption)
                    .foregroundStyle(NotchPalette.secondary)

                if preferences.enabled {
                    HStack {
                        Text("Горячая клавиша")
                            .font(.system(size: 12))
                        Spacer()
                        Button(preferences.isRecordingShortcut ? "Нажмите сочетание…" : preferences.shortcut.title) {
                            beginRecording()
                        }
                        .font(.system(size: 12, weight: .medium, design: .monospaced))

                        if preferences.shortcut != SlowPastePreferences.defaultShortcut {
                            Button("Сбросить") {
                                endRecording()
                                preferences.shortcut = SlowPastePreferences.defaultShortcut
                                shortcutMessage = nil
                            }
                            .font(.caption)
                        }
                    }

                    if preferences.isRecordingShortcut {
                        Text("Используйте ⌘, ⌥ или ⌃. Escape — отмена.")
                            .font(.caption)
                            .foregroundStyle(NotchPalette.secondary)
                    }

                    if let error = shortcutMessage ?? preferences.hotKeyError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    HStack(spacing: 8) {
                        Text("Скорость")
                            .font(.system(size: 12))
                        Spacer()
                        speedPresetButton("Быстро", ms: 25)
                        speedPresetButton("Естественно", ms: 60)
                        speedPresetButton("Медленно", ms: 120)
                    }

                    HStack(spacing: 10) {
                        Slider(value: $preferences.delayMilliseconds, in: 10...250, step: 5)
                            .tint(NotchPalette.accent)
                        Text("\(Int(preferences.delayMilliseconds.rounded())) мс")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .frame(width: 48, alignment: .trailing)
                    }

                    Toggle("Живой ритм (случайные паузы между символами и после знаков)", isOn: $preferences.humanJitter)
                        .font(.system(size: 12))

                    Toggle("Останавливать печать при переключении окна", isOn: $preferences.stopOnAppSwitch)
                        .font(.system(size: 12))

                    Divider().opacity(0.45)

                    HStack(spacing: 8) {
                        Label(
                            trusted ? "Универсальный доступ разрешён" : "Нужен универсальный доступ",
                            systemImage: trusted ? "checkmark.shield" : "lock.shield"
                        )
                        .font(.caption)
                        .foregroundStyle(trusted ? Color.signalMint : Color.signalAmber)
                        Spacer()
                        if !trusted {
                            Button("Разрешить") {
                                trusted = AXIsProcessTrustedWithOptions(
                                    ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                                )
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            .padding(8)
        }
        .onDisappear { endRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AXIsProcessTrusted()
        }
    }

    private func speedPresetButton(_ title: String, ms: Double) -> some View {
        let selected = abs(preferences.delayMilliseconds - ms) < 3
        return Button(title) {
            preferences.delayMilliseconds = ms
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(selected ? NotchPalette.accent : nil)
    }

    private func beginRecording() {
        endRecording()
        shortcutMessage = nil
        preferences.isRecordingShortcut = true
        recordingMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                endRecording()
                return nil
            }
            if let shortcut = LauncherShortcut.from(event) {
                preferences.shortcut = shortcut
                shortcutMessage = nil
                endRecording()
            } else {
                shortcutMessage = "Добавьте ⌘, ⌥ или ⌃ к клавише."
            }
            return nil
        }
    }

    private func endRecording() {
        if let recordingMonitor {
            NSEvent.removeMonitor(recordingMonitor)
            self.recordingMonitor = nil
        }
        preferences.isRecordingShortcut = false
    }
}
