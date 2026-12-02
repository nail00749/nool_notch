import NoolCoolingCore
import SwiftUI

/// Slider edits apply after a short pause; polling and draft selection never
/// issue hardware commands. A curve remains an explicit, validated draft.
struct CoolingPanel: View {
    @ObservedObject var store: CoolingStore
    @State private var selectedFanID: Int?
    @State private var linked = false
    @State private var mode: CoolingControlMode = .automatic
    @State private var percent = 50.0
    @State private var duration = 180.0
    @State private var sensorID = ""
    @State private var curve = Self.defaultCurve
    @State private var showSensors = false
    @State private var manualSourceID = UUID()

    static let defaultCurve: [CoolingCurvePoint] = [
        .init(temperature: 45, percent: 0), .init(temperature: 60, percent: 30),
        .init(temperature: 75, percent: 65), .init(temperature: 90, percent: 100)
    ]

    private var fans: [CoolingFan] { store.snapshot?.fans ?? [] }
    private var sensors: [CoolingSensor] { store.snapshot?.sensors ?? [] }
    private var curveSensors: [CoolingSensor] { sensors.filter(\.controlEligible) }
    private var selectedFan: CoolingFan? { fans.first { $0.id == selectedFanID } }
    private var fanIDs: [Int] { linked ? fans.filter(\.controlSupported).map(\.id) : selectedFan.map { [$0.id] } ?? [] }
    private var controllable: Bool { store.canControl && !fanIDs.isEmpty && (linked || selectedFan?.controlSupported == true) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    serviceNotice
                    if fans.isEmpty { emptyFans } else {
                        fanOverview
                        CoolingControlsSection(
                            store: store,
                            fans: fans,
                            selectedFan: selectedFan,
                            curveSensors: curveSensors,
                            fanIDs: fanIDs,
                            controllable: controllable,
                            manualSourceID: manualSourceID,
                            linked: $linked,
                            mode: $mode,
                            percent: $percent,
                            duration: $duration,
                            sensorID: $sensorID,
                            curve: $curve
                        )
                    }
                    if !sensors.isEmpty {
                        CoolingTemperaturesSection(
                            sensors: sensors,
                            history: store.history,
                            sensorID: sensorID,
                            showSensors: $showSensors
                        )
                    }
                }
                .padding(24)
            }
            footer
        }
        .background(NotchPalette.surface)
        .foregroundStyle(NotchPalette.text)
        .frame(minWidth: 530, minHeight: 540)
        .onAppear { store.startObserving(); synchronizeSelection() }
        .onDisappear { store.cancelPendingManual(sourceID: manualSourceID); store.stopObserving() }
        .onChange(of: mode) { _, _ in store.cancelPendingManual(sourceID: manualSourceID) }
        .onChange(of: selectedFanID) { _, _ in store.cancelPendingManual(sourceID: manualSourceID) }
        .onChange(of: fans.map(\.id)) { _, _ in
            store.cancelPendingManual(sourceID: manualSourceID)
            synchronizeSelection()
        }
        .onChange(of: curveSensors.map(\.id)) { _, _ in
            if !curveSensors.contains(where: { $0.id == sensorID }) { sensorID = curveSensors.first?.id ?? "" }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "fanblades.fill")
                .font(.system(size: 21, weight: .medium)).foregroundStyle(.teal)
                .frame(width: 42, height: 42)
                .background(.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                Text("Охлаждение").font(.system(size: 20, weight: .semibold))
                Text("Вентиляторы и температура Mac").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Button { mode = .automatic; store.allAutomatic() } label: {
                Label("Всё в авто", systemImage: "arrow.counterclockwise")
            }
            .controlSize(.small).disabled(!store.canControl)
            .help("Вернуть все вентиляторы под управление macOS")
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
    }

    @ViewBuilder private var serviceNotice: some View {
        if store.status != .enabled || store.message != nil || store.snapshot?.notice != nil {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: store.status == .requiresApproval ? "lock.shield" : "info.circle")
                    .foregroundStyle(.secondary).font(.system(size: 15)).padding(.top, 1)
                VStack(alignment: .leading, spacing: 7) {
                    Text(store.message ?? store.snapshot?.notice ?? "Для изменения оборотов включите управление охлаждением.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if store.status == .requiresApproval {
                        Button("Разрешить в настройках macOS") { store.openApprovalSettings() }
                            .controlSize(.small)
                    } else if store.status == .notInstalled {
                        Button("Включить управление") { store.enableControl() }
                            .controlSize(.small).disabled(store.isBusy)
                    }
                }
                Spacer(minLength: 0)
                if store.isBusy { ProgressView().controlSize(.small) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var fanOverview: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: min(2, max(1, fans.count))), spacing: 12) {
            ForEach(fans) { fan in
                if linked {
                    CoolingFanOverview(fan: fan)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(Self.fanName(fan)), \(Self.rpm(fan.currentRPM)) оборотов в минуту, \(Self.modeTitle(fan.mode))")
                } else {
                    Button {
                        selectedFanID = fan.id
                        loadDraft(fan)
                    } label: {
                        CoolingFanOverview(fan: fan, selected: selectedFanID == fan.id)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(Self.fanName(fan)), \(Self.rpm(fan.currentRPM)) оборотов в минуту, \(Self.modeTitle(fan.mode))")
                    .accessibilityAddTraits(selectedFanID == fan.id ? .isSelected : [])
                }
            }
        }
    }

    private var emptyFans: some View {
        VStack(spacing: 10) {
            Image(systemName: "fanblades").font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
            Text(store.snapshot == nil ? "Считываем датчики…" : "Вентиляторы не обнаружены")
                .font(.system(size: 14, weight: .medium))
            Text(store.snapshot == nil ? "Показания появятся через несколько секунд." : "На Mac без активного охлаждения доступен только мониторинг температур.")
                .font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.vertical, 28)
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "checkmark.shield").foregroundStyle(.secondary)
            Text("При потере связи управление возвращается macOS.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if store.isBusy { ProgressView().controlSize(.mini) }
            Menu {
                Button("Разрешения macOS") { store.openApprovalSettings() }
                Button("Отключить управление") { store.uninstallControl() }
                    .disabled(store.status != .enabled && store.status != .requiresApproval)
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Настройки управления охлаждением")
        }.padding(.horizontal, 24).padding(.vertical, 12).background(NotchPalette.raised.opacity(0.45))
    }

    private func synchronizeSelection() {
        guard selectedFan == nil, let fan = fans.first else { return }
        selectedFanID = fan.id
        loadDraft(fan)
    }

    private func loadDraft(_ fan: CoolingFan) {
        mode = fan.mode
        percent = fan.targetPercent ?? 50
        sensorID = fan.sensorID.flatMap { id in curveSensors.contains(where: { $0.id == id }) ? id : nil }
            ?? curveSensors.first?.id ?? ""
        curve = fan.curve ?? Self.defaultCurve
    }

    static func rpm(_ value: Double) -> String { value.isFinite && value >= 0 ? String(format: "%.0f", value) : "—" }
    static func temperature(_ value: Double) -> String { value.isFinite ? String(format: "%.1f °C", value) : "—" }
    static func fanName(_ fan: CoolingFan) -> String {
        switch fan.name.lowercased() { case "left": "Левый"; case "right": "Правый"; default: fan.name }
    }
    static func modeTitle(_ mode: CoolingControlMode) -> String {
        switch mode { case .automatic: "Авто"; case .manual: "Вручную"; case .boost: "Охладить"; case .curve: "Кривая" }
    }
}
