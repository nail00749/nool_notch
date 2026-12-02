import SwiftUI

struct AISessionsPanel: View {
    @ObservedObject var model: NotchViewModel
    var embedded = false

    @State private var showsRecentSessions = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 9) {
            sessionContent
                .padding(.horizontal, embedded ? 0 : 15)
                .frame(maxWidth: .infinity, alignment: .top)

            if let notice = healthNotice {
                HStack(spacing: 6) {
                    Circle()
                        .fill(notice.color)
                        .frame(width: 4, height: 4)
                    Text(notice.message)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 9, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.4))
                .padding(.horizontal, embedded ? 2 : 17)
            }
        }
    }

    @ViewBuilder
    private var sessionContent: some View {
        if embedded {
            sessionGroups
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                sessionGroups
            }
        }
    }

    private var sessionGroups: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Сейчас", systemImage: "waveform.path")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchPalette.text.opacity(0.72))

                ForEach([InboxGroup.attention, .active]) { group in
                    let sessions = group.sessions(from: model.aiSessions)
                    if !sessions.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            groupHeader(group, count: sessions.count)
                            sessionRows(sessions)
                        }
                    }
                }

                if !model.aiSessions.contains(where: { $0.status.isActive }) {
                    Label("Сейчас нет активных сессий", systemImage: "checkmark.circle")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(NotchPalette.text.opacity(0.4))
                        .padding(.vertical, 4)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NotchPalette.text.opacity(0.035), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            let recent = InboxGroup.recent.sessions(from: model.aiSessions)
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            showsRecentSessions.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            groupHeader(.recent, count: recent.count)
                            Image(systemName: showsRecentSessions ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(NotchPalette.secondary)
                        }
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(NotchButtonStyle())
                    .disabled(model.isTransientSurfaceVisible)
                    .accessibilityLabel("Недавние сессии, \(recent.count)")
                    .accessibilityValue(showsRecentSessions ? "Развёрнуто" : "Свёрнуто")

                    if showsRecentSessions { sessionRows(recent) }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, showsRecentSessions ? 12 : 0)
                .background(NotchPalette.text.opacity(0.025), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .padding(.bottom, 4)
    }

    private func groupHeader(_ group: InboxGroup, count: Int) -> some View {
        HStack(spacing: 7) {
            Image(systemName: group.icon)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(group.color)
            Text(group.title)
            Text("\(count)")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(group.color)
            Spacer(minLength: 0)
        }
        .font(.system(size: 9, weight: .medium))
        .foregroundStyle(NotchPalette.text.opacity(0.38))
    }

    private func sessionRows(_ sessions: [AISession]) -> some View {
        ForEach(sessions) { session in
            AISessionRow(
                model: model,
                session: session,
                sourceName: model.aiSourceName(for: session),
                isResponding: model.respondingAISessionIDs.contains(session.id),
                responseError: model.aiResponseErrors[session.id],
                onOpen: { model.openAISession(session) },
                onRespond: { model.respondToAISession(session, response: $0) }
            )
        }
    }

    private var healthNotice: (message: String, color: Color)? {
        let notices = model.aiSourceHealth.compactMap { sourceID, health -> (String, Color)? in
            let sourceName = model.aiSourceNames[sourceID] ?? sourceID
            switch health {
            case .live:
                return nil
            case .stale(let message):
                return ("\(sourceName): \(message ?? "данные могут быть неактуальны")", .signalAmber)
            case .unavailable(let message):
                return ("\(sourceName): \(message ?? "источник недоступен")", .signalCoral)
            }
        }
        if notices.count == 1 { return notices[0] }
        if notices.count > 1 { return ("Некоторые источники агентов недоступны", .signalAmber) }
        return model.aiSourceNames.isEmpty ? ("Нет подключённых источников агентов", .signalCoral) : nil
    }
}

private enum InboxGroup: CaseIterable, Identifiable {
    case attention
    case active
    case recent

    var id: Self { self }

    var title: String {
        switch self {
        case .attention: "Нужно внимание"
        case .active: "В работе"
        case .recent: "Недавние"
        }
    }

    var icon: String {
        switch self {
        case .attention: "exclamationmark.circle.fill"
        case .active: "waveform.path"
        case .recent: "clock.arrow.circlepath"
        }
    }

    var color: Color {
        switch self {
        case .attention: .signalAmber
        case .active: .signalMint
        case .recent: NotchPalette.text.opacity(0.4)
        }
    }

    func sessions(from sessions: [AISession]) -> [AISession] {
        sessions.filter { session in
            switch self {
            case .attention: session.status.needsAttention
            case .active: session.status == .running
            case .recent: session.status.isActive == false
            }
        }
    }
}
