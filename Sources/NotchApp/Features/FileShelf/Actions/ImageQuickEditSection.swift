import AppKit
import SwiftUI

struct ImageQuickEditSection: View {
    @ObservedObject var store: FileActionStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            previewCard
            transformCard
            adjustmentsCard
            formatCard
        }
    }

    private var previewCard: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.38))

            if let image = store.imagePreview {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(10)
            } else {
                ProgressView()
                    .controlSize(.small)
            }

            if let size = store.imagePreviewSize {
                Text("\(Int(size.width)) × \(Int(size.height))")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .padding(10)
            }
        }
        .frame(height: 196)
        .frame(maxWidth: .infinity)
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        }
    }

    private var transformCard: some View {
        card(title: "Поворот и обрезка", icon: "crop.rotate") {
            HStack(spacing: 8) {
                Button {
                    store.options.imageEdit.rotationSteps -= 1
                } label: {
                    Label("−90°", systemImage: "rotate.left")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.options.imageEdit.rotationSteps += 1
                } label: {
                    Label("+90°", systemImage: "rotate.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.options.imageEdit.flipHorizontal.toggle()
                } label: {
                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(store.options.imageEdit.flipHorizontal ? NotchPalette.accent : nil)
                .help("Отразить по горизонтали")

                Button {
                    store.options.imageEdit.flipVertical.toggle()
                } label: {
                    Image(systemName: "arrow.up.and.down.righttriangle.up.righttriangle.down")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(store.options.imageEdit.flipVertical ? NotchPalette.accent : nil)
                .help("Отразить по вертикали")

                Spacer(minLength: 0)

                if !store.options.imageEdit.isDefault {
                    Button("Сбросить", action: store.resetImageEdit)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }

            HStack(spacing: 8) {
                Text("Пропорции")
                    .font(.system(size: 12))
                    .foregroundStyle(NotchPalette.secondary)
                Picker("Пропорции", selection: $store.options.imageEdit.cropAspect) {
                    ForEach(ImageCropAspect.allCases) { aspect in
                        Text(aspect.title).tag(aspect)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    private var adjustmentsCard: some View {
        card(title: "Цвет и свет", icon: "slider.horizontal.3") {
            sliderRow(title: "Яркость", value: $store.options.imageEdit.brightness, range: -0.4...0.4) {
                String(format: "%+.0f%%", $0 * 100)
            }
            sliderRow(title: "Контраст", value: $store.options.imageEdit.contrast, range: 0.5...1.8) {
                String(format: "%.0f%%", $0 * 100)
            }
            sliderRow(title: "Насыщенность", value: $store.options.imageEdit.saturation, range: 0...2.0) {
                String(format: "%.0f%%", $0 * 100)
            }
            Toggle("Чёрно-белое", isOn: $store.options.imageEdit.grayscale)
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
        }
    }

    private var formatCard: some View {
        card(title: "Формат и качество", icon: "dial.medium") {
            Picker("Формат", selection: $store.options.imageEdit.outputFormat) {
                ForEach(ImageQuickEditFormat.allCases) { format in
                    Text(format.title).tag(format)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if store.options.imageEdit.outputFormat != .png {
                HStack(spacing: 12) {
                    Text("Качество")
                        .font(.system(size: 12))
                        .foregroundStyle(NotchPalette.secondary)
                    Slider(value: qualityBinding, in: 0.1...1, step: 0.05)
                        .tint(NotchPalette.accent)
                    Text("\(Int(store.options.jpegQuality * 100))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .frame(width: 38, alignment: .trailing)
                }
            }
        }
    }

    private var qualityBinding: Binding<Double> {
        Binding(
            get: { store.options.jpegQuality },
            set: { store.options.jpegQuality = min(max($0, 0.1), 1) }
        )
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: (Double) -> String
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(NotchPalette.secondary)
                .frame(width: 92, alignment: .leading)
            Slider(value: value, in: range)
                .tint(NotchPalette.accent)
            Text(format(value.wrappedValue))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func card<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(NotchPalette.text)
            content()
        }
        .padding(14)
        .background(NotchPalette.raised.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
