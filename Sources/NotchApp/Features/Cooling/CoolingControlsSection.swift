import NoolCoolingCore
import SwiftUI

struct CoolingControlsSection: View {
    @ObservedObject var store: CoolingStore
    let fans: [CoolingFan]
    let selectedFan: CoolingFan?
    let curveSensors: [CoolingSensor]
    let fanIDs: [Int]
    let controllable: Bool
    let manualSourceID: UUID
    @Binding var linked: Bool
    @Binding var mode: CoolingControlMode
    @Binding var percent: Double
    @Binding var duration: Double
    @Binding var sensorID: String
    @Binding var curve: [CoolingCurvePoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(linked ? "Общее управление" : selectedFan.map(CoolingPanel.fanName) ?? "Управление")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if fans.count > 1 {
                    Toggle(isOn: linkedBinding) { Label("Связать", systemImage: "link") }
                        .toggleStyle(.checkbox).font(.system(size: 11))
                        .help("Одинаковый процент диапазона для всех доступных вентиляторов")
                }
            }
            Picker("Режим охлаждения", selection: $mode) {
                ForEach(CoolingControlMode.allCases, id: \.self) { mode in
                    Text(CoolingPanel.modeTitle(mode)).tag(mode)
                }
            }.pickerStyle(.segmented).labelsHidden()

            Group {
                switch mode {
                case .automatic: automaticEditor
                case .manual: manualEditor
                case .boost: boostEditor
                case .curve: curveEditor
                }
            }
            .disabled(!controllable || (mode != .manual && store.isBusy))

            if !controllable && store.status == .enabled {
                Text("На этом устройстве изменение оборотов недоступно.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }

    private var automaticEditor: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Скорость выбирает macOS").font(.system(size: 12, weight: .medium))
                Text("Система подстраивает охлаждение под нагрузку и температуру.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            applyButton("Передать macOS")
        }.padding(.vertical, 5)
    }

    private var manualEditor: some View {
        VStack(spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(linked ? "Скорость в диапазоне" : "Целевые обороты").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Text(linked ? "\(Int(percent))%" : selectedFan.map { CoolingPanel.rpm(targetRPM($0)) + " RPM" } ?? "—")
                    .font(.system(size: 23, weight: .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.blue)
            }
            Slider(value: Binding(get: { percent }, set: { value in
                percent = value
                store.scheduleManual(fanIDs: fanIDs, percent: value, sourceID: manualSourceID)
            }), in: 0...100).tint(.blue)
                .accessibilityLabel("Целевая скорость вентилятора")
                .accessibilityValue("\(Int(percent)) процентов диапазона")
            HStack {
                Text(linked ? "Минимум" : selectedFan.map { CoolingPanel.rpm($0.minimumRPM) } ?? "—")
                Spacer()
                Text("\(Int(percent))% диапазона")
                Spacer()
                Text(linked ? "Максимум" : selectedFan.map { CoolingPanel.rpm($0.maximumRPM) } ?? "—")
            }.font(.system(size: 10)).monospacedDigit().foregroundStyle(.secondary)
            HStack {
                Text(linked ? "Каждый вентилятор использует свой диапазон оборотов." : "Показания выше — фактическая скорость.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Text("Применяется автоматически после изменения слайдера.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }

    private var boostEditor: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "snowflake").font(.system(size: 25, weight: .light)).foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Быстро охладить Mac").font(.system(size: 12, weight: .medium))
                    Text("Максимальные обороты на выбранное время, затем автоматический режим.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Picker("Время", selection: $duration) {
                    Text("1 мин").tag(60.0)
                    Text("3 мин").tag(180.0)
                    Text("5 мин").tag(300.0)
                    Text("10 мин").tag(600.0)
                }.frame(width: 175)
                Spacer()
                applyButton("Охладить")
            }
            if let endsAt = selectedFan?.boostEndsAt, endsAt > Date() {
                HStack(spacing: 5) {
                    Image(systemName: "timer")
                    Text("До возврата в авто:")
                    Text(endsAt, style: .timer).monospacedDigit()
                }.font(.system(size: 11)).foregroundStyle(.teal)
            }
        }
    }

    private var curveEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            if curveSensors.isEmpty {
                Text("Для кривой нужен датчик с подтверждённым назначением. Доступные температуры можно просматривать ниже.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                Picker("Датчик", selection: $sensorID) {
                    ForEach(curveSensors) { sensor in Text(sensor.name).tag(sensor.id) }
                }.font(.system(size: 11))
                CoolingCurveChart(points: curve, currentTemperature: curveSensors.first { $0.id == sensorID }?.celsius)
                    .frame(height: 105)
                HStack {
                    Text("Температура").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Скорость в диапазоне").frame(maxWidth: .infinity, alignment: .trailing)
                }.font(.system(size: 10)).foregroundStyle(.secondary)
                ForEach(curve.indices, id: \.self) { index in
                    HStack(spacing: 12) {
                        Stepper(value: $curve[index].temperature, in: temperatureRange(index), step: 1) {
                            Text("\(Int(curve[index].temperature)) °C").monospacedDigit().frame(width: 49, alignment: .leading)
                        }.frame(width: 108)
                        Slider(value: $curve[index].percent, in: percentRange(index))
                            .accessibilityLabel("Скорость при \(Int(curve[index].temperature)) градусах")
                        Text("\(Int(curve[index].percent))%")
                            .monospacedDigit().frame(width: 35, alignment: .trailing)
                    }.font(.system(size: 11))
                }
                HStack {
                    Text("0% — минимальные обороты.")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                    Spacer()
                    applyButton("Применить кривую")
                }
            }
        }
    }

    private func applyButton(_ title: String) -> some View {
        Button(title) {
            store.apply(fanIDs: fanIDs, mode: mode, percent: mode == .manual ? percent : nil,
                        duration: mode == .boost ? duration : nil,
                        sensorID: mode == .curve ? sensorID : nil, curve: mode == .curve ? curve : nil)
        }.buttonStyle(.borderedProminent).controlSize(.small)
            .disabled(fanIDs.isEmpty || (mode == .curve && !curveSensors.contains { $0.id == sensorID }))
    }

    private var linkedBinding: Binding<Bool> {
        Binding(get: { linked }, set: { enabled in
            store.cancelPendingManual(sourceID: manualSourceID)
            linked = enabled
            // This is an explicit user action. Joining an already manual fan
            // applies that same range percentage to every supported fan.
            if enabled, mode == .manual {
                store.scheduleManual(fanIDs: fans.filter(\.controlSupported).map(\.id),
                                     percent: percent, sourceID: manualSourceID)
            }
        })
    }

    private func targetRPM(_ fan: CoolingFan) -> Double {
        fan.minimumRPM + (fan.maximumRPM - fan.minimumRPM) * percent / 100
    }

    private func temperatureRange(_ index: Int) -> ClosedRange<Double> {
        let lower = index == 0 ? 20 : curve[index - 1].temperature + 1
        let upper = index == curve.count - 1 ? 110 : curve[index + 1].temperature - 1
        return lower...max(lower, upper)
    }

    private func percentRange(_ index: Int) -> ClosedRange<Double> {
        let lower = index == 0 ? 0 : curve[index - 1].percent
        let upper = index == curve.count - 1 ? 100 : curve[index + 1].percent
        return lower...max(lower, upper)
    }
}
