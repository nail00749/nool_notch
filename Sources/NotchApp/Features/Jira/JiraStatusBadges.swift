import SwiftUI

struct JiraWorklogIcon: View {
    static let symbolNames = ["clock", "plus.circle.fill"]

    var size: CGFloat = 12

    var body: some View {
        ZStack {
            Image(systemName: Self.symbolNames[0])
                .font(.system(size: size, weight: .semibold))

            Image(systemName: Self.symbolNames[1])
                .font(.system(size: size * 0.56, weight: .bold))
                .offset(x: size * 0.42, y: size * 0.42)
        }
        .frame(width: size * 1.55, height: size * 1.55)
        .accessibilityHidden(true)
    }
}

struct JiraStatusBadge: View {
    let status: JiraStatus
    var showsCurrentMark = false

    private var color: Color {
        JiraStatusVisuals.color(for: status)
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(
                systemName: showsCurrentMark
                    ? "checkmark"
                    : JiraStatusVisuals.iconName(for: status)
            )
            .font(.system(size: 8, weight: .bold))

            Text(status.name)
                .lineLimit(1)
        }
        .font(.system(size: 9, weight: .semibold, design: .default))
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(color.opacity(0.13), in: Capsule())
        .help("Текущий статус: \(status.name)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Текущий статус: \(status.name)")
    }
}
