import SwiftUI

struct AISessionAttentionControls: View {
    let request: AISessionAttentionRequest
    let statusColor: Color
    let isResponding: Bool
    @Binding var answers: [String: String]
    let onRespond: (AISessionResponse) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: request.kind == .approval ? "lock.shield" : "text.bubble")
                    .foregroundStyle(statusColor)
                Text(request.title)
                    .lineLimit(1)
                if isResponding {
                    Spacer(minLength: 4)
                    ProgressView()
                        .controlSize(.small)
                        .tint(NotchPalette.text.opacity(0.7))
                }
            }
            .font(.system(size: 10, weight: .bold, design: .default))
            .foregroundStyle(NotchPalette.text.opacity(0.82))

            if let detail = request.detail, detail.isEmpty == false {
                Text(detail)
                    .font(.system(size: 9, weight: .medium, design: request.kind == .approval ? .monospaced : .rounded))
                    .foregroundStyle(NotchPalette.text.opacity(0.58))
                    .lineLimit(3)
                    .textSelection(.enabled)
            }

            if let context = request.context, context.isEmpty == false {
                Label(URL(fileURLWithPath: context).lastPathComponent, systemImage: "folder")
                    .font(.system(size: 8, weight: .medium, design: .default))
                    .foregroundStyle(NotchPalette.text.opacity(0.32))
            }

            switch request.kind {
            case .approval:
                approvalButtons
            case .input:
                inputControls
            }
        }
        .padding(8)
        .background(NotchPalette.text.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }

    private var approvalButtons: some View {
        HStack(spacing: 6) {
            ActionButton(title: "Отклонить", color: .signalCoral, disabled: isResponding) {
                onRespond(.deny)
            }
            ActionButton(title: "Разрешить", color: .signalMint, disabled: isResponding) {
                onRespond(.approveOnce)
            }
            if request.supportsSessionApproval {
                ActionButton(title: "На сессию", color: .signalCyan, disabled: isResponding) {
                    onRespond(.approveForSession)
                }
            }
        }
    }

    private var inputControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(request.questions) { question in
                VStack(alignment: .leading, spacing: 5) {
                    if request.questions.count > 1 {
                        Text(question.prompt)
                            .font(.system(size: 9, weight: .medium, design: .default))
                            .foregroundStyle(NotchPalette.text.opacity(0.52))
                    }

                    if question.options.isEmpty == false {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(question.options, id: \.self) { option in
                                    Button(option) { answers[question.id] = option }
                                        .buttonStyle(AnswerOptionStyle(isSelected: answers[question.id] == option))
                                }
                            }
                        }
                    }

                    if question.allowsFreeform || question.options.isEmpty {
                        TextField(
                            question.title,
                            text: Binding(
                                get: { answers[question.id, default: ""] },
                                set: { answers[question.id] = $0 }
                            )
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 10, weight: .medium, design: .default))
                        .foregroundStyle(NotchPalette.text.opacity(0.86))
                        .padding(.horizontal, 9)
                        .frame(minHeight: 34)
                        .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 8))
                        .onSubmit { submitAnswers() }
                    }
                }
            }

            ActionButton(
                title: "Ответить",
                color: .signalMint,
                disabled: isResponding || hasAllAnswers == false
            ) {
                submitAnswers()
            }
        }
    }

    private func submitAnswers() {
        guard hasAllAnswers else { return }
        onRespond(.answers(answers))
    }

    private var hasAllAnswers: Bool {
        request.questions.allSatisfy {
            answers[$0.id]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        }
    }
}

private struct ActionButton: View {
    let title: String
    let color: Color
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9, weight: .bold, design: .default))
                .foregroundStyle(disabled ? NotchPalette.text.opacity(0.28) : color)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(color.opacity(disabled ? 0.04 : 0.12), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(NotchButtonStyle())
        .disabled(disabled)
    }
}

private struct AnswerOptionStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 9, weight: .semibold, design: .default))
            .foregroundStyle(isSelected ? Color.black : NotchPalette.text.opacity(0.58))
            .padding(.horizontal, 9)
            .frame(minHeight: 30)
            .background(
                isSelected ? Color.signalCyan : NotchPalette.text.opacity(configuration.isPressed ? 0.1 : 0.055),
                in: Capsule()
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
