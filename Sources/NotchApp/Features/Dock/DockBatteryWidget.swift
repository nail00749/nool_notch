import AppKit
import SwiftUI

struct DockBatteryWidget: View {
    let span: Int
    @ObservedObject var store: DeviceBatteryStore

    init(span: Int, store: DeviceBatteryStore = .shared) {
        self.span = span
        self.store = store
    }

    private var shown: [DeviceBattery] {
        Array(store.devices.prefix(DockMiniWidgetLayout.gaugeCount(span: span, available: store.devices.count)))
    }

    var body: some View {
        HStack(spacing: 4) {
            if shown.isEmpty {
                DockMiniGauge(fraction: nil, color: .white.opacity(0.5),
                              value: store.hasLoaded ? "нет" : "…") {
                    Image(systemName: "battery.0percent").font(.system(size: 11, weight: .medium))
                }
            } else if shown.count == 1, span > 1, let device = shown.first {
                // A lone device gets its name and details instead of empty space.
                gauge(device).frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    Text(device.detail ?? "")
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.56)).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(shown) { device in gauge(device) }
            }
        }
        .padding(.horizontal, 6).dockWidgetSurface()
        .dockTapTarget("Заряд устройств") { Self.openBluetoothSettings() }
        .help(Self.tooltip(store.devices))
        .onAppear { store.beginViewing() }
        .onDisappear { store.endViewing() }
    }

    private func gauge(_ device: DeviceBattery) -> some View {
        DockMiniGauge(fraction: device.fraction,
                      color: DockMiniWidgetLayout.levelColor(remaining: device.fraction),
                      value: "\(device.percent)%") {
            ZStack(alignment: .topTrailing) {
                Image(systemName: device.kind.symbol).font(.system(size: 11, weight: .medium))
                if device.isCharging {
                    Image(systemName: "bolt.fill").font(.system(size: 6)).offset(x: 5, y: -4)
                }
            }
        }
    }

    static func tooltip(_ devices: [DeviceBattery]) -> String {
        guard devices.isEmpty == false else { return "Заряд устройств: нет данных" }
        return devices.map { device in
            "\(device.name): \(device.percent)%" + (device.detail.map { " (\($0))" } ?? "")
        }.joined(separator: "\n")
    }

    private static func openBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }
}
