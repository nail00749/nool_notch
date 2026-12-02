import SwiftUI

/// The opened panel: Control Center-like tiles plus a volume slider.
struct DockTogglesPanel: View {
    let controls: DockToggleControls
    @ObservedObject private var store: SystemTogglesStore
    @ObservedObject private var appearance: DisplaySystemSettingsModel
    @ObservedObject private var keepAwake: DisplayKeepAwakeModel

    init(controls: DockToggleControls) {
        self.controls = controls
        store = controls.store
        appearance = controls.appearance
        keepAwake = controls.keepAwake
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow { tile(.wifi); tile(.bluetooth) }
                GridRow { tile(.darkMode); tile(.keepAwake) }
            }
            soundRow
            if let error = store.errorMessage ?? appearance.errorMessage ?? keepAwake.errorMessage {
                Text(error).font(.system(size: 10)).foregroundStyle(Color.signalAmber).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12).frame(width: 330).preferredColorScheme(.dark)
        .onAppear { store.beginViewing() }
        .onDisappear { store.endViewing() }
    }

    private func tile(_ toggle: DockSystemToggle) -> some View {
        let state = controls.state(of: toggle)
        return Button { controls.perform(toggle) } label: {
            HStack(spacing: 9) {
                ZStack {
                    Circle().fill(state.isOn == true ? Color.accentColor : .white.opacity(0.12))
                    Image(systemName: state.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }.frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(toggle.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    Text(state.status).font(.system(size: 10)).foregroundStyle(.white.opacity(0.56))
                }.lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(!state.isEnabled)
        .opacity(state.isEnabled ? 1 : 0.45)
        .animation(.easeOut(duration: 0.15), value: state.isOn)
        .accessibilityLabel("\(toggle.title): \(state.status)")
    }

    private var soundRow: some View {
        let state = controls.state(of: .sound)
        let audio = store.audio
        return HStack(spacing: 9) {
            Button { controls.perform(.sound) } label: {
                Image(systemName: state.symbol).font(.system(size: 13, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(.white.opacity(0.12)))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain).disabled(!state.isEnabled)
            .accessibilityLabel(audio?.isMuted == true ? "Включить звук" : "Выключить звук")
            Slider(value: Binding(get: { audio?.isMuted == true ? 0 : audio?.volume ?? 0 },
                                  set: { store.setVolume($0) }), in: 0...1)
                .controlSize(.small)
                .disabled(audio?.canSetVolume != true)
                .accessibilityLabel("Громкость")
            Text(state.status).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.56))
                .frame(width: 44, alignment: .trailing)
        }
        .padding(8)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }
}
