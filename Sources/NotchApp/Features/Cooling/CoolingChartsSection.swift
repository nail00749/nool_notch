import NoolCoolingCore
import SwiftUI

struct CoolingTemperaturesSection: View {
    let sensors: [CoolingSensor]
    let history: [CoolingSnapshot]
    let sensorID: String
    @Binding var showSensors: Bool

    private var graphSensor: CoolingSensor? { sensors.first { $0.id == sensorID } ?? sensors.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            HStack {
                Label("Температура", systemImage: "thermometer.medium")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("2 минуты").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            CoolingTemperatureHistory(samples: history, sensorID: graphSensor?.id)
                .frame(height: 70)
            let visibleSensors = showSensors ? sensors : Array(sensors.prefix(4))
            ForEach(visibleSensors) { sensor in
                HStack {
                    Text(sensor.name).lineLimit(1)
                    Spacer()
                    Text(CoolingPanel.temperature(sensor.celsius)).fontWeight(.medium).monospacedDigit()
                }.font(.system(size: 11))
            }
            if sensors.count > 4 {
                Button(showSensors ? "Скрыть дополнительные датчики" : "Все датчики (\(sensors.count))") { showSensors.toggle() }
                    .buttonStyle(.plain).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            if let sensor = graphSensor {
                Text("На графике: \(sensor.name)").font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
    }
}

struct CoolingCurveChart: View {
    let points: [CoolingCurvePoint]
    var currentTemperature: Double?

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(x: 22, y: 16, width: max(1, size.width - 40), height: max(1, size.height - 35))
            func position(_ point: CoolingCurvePoint) -> CGPoint {
                .init(x: rect.minX + CGFloat((point.temperature - 20) / 90) * rect.width,
                      y: rect.maxY - CGFloat(point.percent / 100) * rect.height)
            }
            for percent in [0.0, 50, 100] {
                let y = rect.maxY - CGFloat(percent / 100) * rect.height
                var guide = Path(); guide.move(to: .init(x: rect.minX, y: y)); guide.addLine(to: .init(x: rect.maxX, y: y))
                context.stroke(guide, with: .color(.secondary.opacity(0.17)), style: .init(lineWidth: 0.6, dash: [3, 4]))
            }
            let positions = points.filter { $0.temperature.isFinite && $0.percent.isFinite }.map(position)
            if let first = positions.first, let last = positions.last {
                var line = Path(); line.addLines(positions)
                var area = line
                area.addLine(to: .init(x: last.x, y: rect.maxY)); area.addLine(to: .init(x: first.x, y: rect.maxY)); area.closeSubpath()
                context.fill(area, with: .color(.teal.opacity(0.09)))
                context.stroke(line, with: .color(.teal), style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
                for point in positions {
                    context.fill(Path(ellipseIn: .init(x: point.x - 3, y: point.y - 3, width: 6, height: 6)), with: .color(.teal))
                }
            }
            if let currentTemperature, currentTemperature.isFinite {
                let x = rect.minX + CGFloat(min(1, max(0, (currentTemperature - 20) / 90))) * rect.width
                var marker = Path(); marker.move(to: .init(x: x, y: rect.minY)); marker.addLine(to: .init(x: x, y: rect.maxY))
                context.stroke(marker, with: .color(.orange.opacity(0.8)), style: .init(lineWidth: 1, dash: [2, 3]))
            }
            context.draw(Text("20 °C").font(.system(size: 8)).foregroundColor(.secondary), at: .init(x: rect.minX, y: size.height - 4), anchor: .bottomLeading)
            context.draw(Text("110 °C").font(.system(size: 8)).foregroundColor(.secondary), at: .init(x: rect.maxX, y: size.height - 4), anchor: .bottomTrailing)
            context.draw(Text("100%").font(.system(size: 8)).foregroundColor(.secondary), at: .init(x: rect.maxX, y: rect.minY - 2), anchor: .bottomTrailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Температурная кривая: " + points.map { "\(Int($0.temperature)) градусов — \(Int($0.percent)) процентов" }.joined(separator: ", "))
    }
}

private struct CoolingTemperatureHistory: View {
    let samples: [CoolingSnapshot]
    let sensorID: String?

    var body: some View {
        Canvas { context, size in
            let bottom = size.height - 5
            let top: CGFloat = 7
            var guide = Path(); guide.move(to: .init(x: 0, y: top)); guide.addLine(to: .init(x: size.width, y: top))
            context.stroke(guide, with: .color(.secondary.opacity(0.2)), style: .init(lineWidth: 0.6, dash: [3, 4]))
            guard let end = samples.last?.sampledAt, let sensorID else { return }
            let start = end.addingTimeInterval(-120)
            var segments: [[CGPoint]] = []; var points: [CGPoint] = []; var previous: Date?
            for sample in samples where sample.sampledAt >= start {
                guard let value = sample.sensors.first(where: { $0.id == sensorID })?.celsius, value.isFinite else {
                    if !points.isEmpty { segments.append(points); points = [] }; previous = nil; continue
                }
                if let previous, sample.sampledAt.timeIntervalSince(previous) > 10, !points.isEmpty { segments.append(points); points = [] }
                points.append(.init(x: CGFloat(sample.sampledAt.timeIntervalSince(start) / 120) * size.width,
                                    y: bottom - CGFloat(min(1, max(0, value / 120))) * (bottom - top)))
                previous = sample.sampledAt
            }
            if !points.isEmpty { segments.append(points) }
            for points in segments {
                guard let first = points.first, let last = points.last else { continue }
                var line = Path(); line.addLines(points)
                var area = line; area.addLine(to: .init(x: last.x, y: bottom)); area.addLine(to: .init(x: first.x, y: bottom)); area.closeSubpath()
                context.fill(area, with: .linearGradient(.init(colors: [.orange.opacity(0.16), .orange.opacity(0.01)]), startPoint: .zero, endPoint: .init(x: 0, y: bottom)))
                context.stroke(line, with: .color(.orange), style: .init(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
            }
        }
        .overlay(alignment: .topLeading) { Text("120 °C").font(.system(size: 8)).foregroundStyle(.secondary) }
        .overlay {
            if samples.count < 2 { Text("Собираем историю…").font(.system(size: 10)).foregroundStyle(.secondary) }
        }
        .accessibilityLabel("История температуры за две минуты")
    }
}
