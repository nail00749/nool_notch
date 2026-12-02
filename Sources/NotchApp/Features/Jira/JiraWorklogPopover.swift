import SwiftUI

struct JiraDurationWheel: View {
    let title: String
    let unit: String
    let values: [Int]
    @Binding var selection: Int
    var rowHeight: CGFloat = 40
    var accentColor: Color = .signalMint
    var valueFontSize: CGFloat = 15

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrollPosition: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 9, weight: .semibold, design: .default))
                .foregroundStyle(.secondary)

            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(accentColor.opacity(0.12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(accentColor.opacity(0.18), lineWidth: 1)
                    }
                    .frame(height: rowHeight)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(values, id: \.self) { value in
                            Button {
                                select(value)
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text(String(format: "%02d", value))
                                        .monospacedDigit()
                                    Text(unit)
                                        .font(.system(size: 9, weight: .semibold, design: .default))
                                        .foregroundStyle(.secondary)
                                }
                                .font(.system(size: valueFontSize, weight: .semibold, design: .default))
                                .foregroundStyle(value == selection ? .primary : .secondary)
                                .opacity(value == selection ? 1 : 0.42)
                                .scaleEffect(value == selection ? 1 : 0.88)
                                .frame(maxWidth: .infinity, minHeight: rowHeight)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(value)
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.vertical, rowHeight, for: .scrollContent)
                .scrollPosition(id: $scrollPosition, anchor: .center)
                .scrollTargetBehavior(.viewAligned)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.18),
                            .init(color: .black, location: 0.82),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .frame(height: rowHeight * 3)
            .background(
                Color.primary.opacity(0.045),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(selection) \(unit)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                adjust(by: 1)
            case .decrement:
                adjust(by: -1)
            @unknown default:
                break
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { direction in
            switch direction {
            case .up:
                adjust(by: -1)
            case .down:
                adjust(by: 1)
            default:
                break
            }
        }
        .onAppear {
            scrollPosition = selection
        }
        .onChange(of: scrollPosition) { _, newValue in
            guard let newValue, values.contains(newValue) else { return }
            selection = newValue
        }
        .onChange(of: selection) { oldValue, newValue in
            guard oldValue != newValue else { return }
            NotchHaptics.wheelSelectionChanged()
            guard scrollPosition != newValue else { return }
            scrollPosition = newValue
        }
    }

    private func adjust(by offset: Int) {
        guard let currentIndex = values.firstIndex(of: selection) else { return }
        let newIndex = min(max(currentIndex + offset, values.startIndex), values.index(before: values.endIndex))
        select(values[newIndex])
    }

    private func select(_ value: Int) {
        guard values.contains(value) else { return }
        if reduceMotion {
            selection = value
            scrollPosition = value
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                selection = value
                scrollPosition = value
            }
        }
    }
}

struct JiraWorklogPopover: View {
    @ObservedObject var model: NotchViewModel
    let issue: JiraIssue
    @Binding var isSubmitting: Bool
    let onSuccess: () -> Void

    @State private var hours = 1
    @State private var minutes = 0
    @State private var description = ""
    @State private var errorMessage: String?
    @FocusState private var isDescriptionFocused: Bool

    init(
        model: NotchViewModel,
        issue: JiraIssue,
        isSubmitting: Binding<Bool>,
        initialDraft: JiraWorklogDraft = JiraWorklogDraft(
            hours: 1,
            minutes: 0,
            description: ""
        ),
        onSuccess: @escaping () -> Void
    ) {
        self.model = model
        self.issue = issue
        _isSubmitting = isSubmitting
        _hours = State(initialValue: initialDraft.hours)
        _minutes = State(initialValue: initialDraft.minutes)
        _description = State(initialValue: initialDraft.description)
        self.onSuccess = onSuccess
    }

    private var draft: JiraWorklogDraft {
        JiraWorklogDraft(
            hours: hours,
            minutes: minutes,
            description: description
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                JiraWorklogIcon(size: 13)
                    .foregroundStyle(NotchPalette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Списать время")
                        .font(.system(size: 12, weight: .semibold, design: .default))
                    Text(issue.key)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                JiraDurationWheel(
                    title: "Часы",
                    unit: "ч",
                    values: JiraWorklogDurationOptions.hourValues,
                    selection: $hours
                )
                JiraDurationWheel(
                    title: "Минуты",
                    unit: "мин",
                    values: JiraWorklogDurationOptions.minuteValues,
                    selection: $minutes
                )
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Что сделано")
                    .font(.system(size: 9, weight: .semibold, design: .default))
                    .foregroundStyle(.secondary)

                ZStack(alignment: .topLeading) {
                    if description.isEmpty {
                        Text("Кратко опишите выполненную работу")
                            .font(.system(size: 10, weight: .medium, design: .default))
                            .foregroundStyle(.secondary.opacity(0.7))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 9)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $description)
                        .font(.system(size: 10, weight: .medium, design: .default))
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .focused($isDescriptionFocused)
                        .accessibilityLabel("Что сделано")
                        .accessibilityHint("Кратко опишите выполненную работу")
                }
                .frame(height: 76)
                .background(
                    Color.primary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 9, weight: .medium, design: .default))
                    .foregroundStyle(Color.signalCoral)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: submit) {
                HStack(spacing: 7) {
                    if isSubmitting {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "clock.badge.checkmark")
                    }
                    Text(isSubmitting ? "Списываю…" : "Списать время")
                }
                .font(.system(size: 10, weight: .semibold, design: .default))
                .foregroundStyle(draft.isValid ? Color.white : .secondary)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(
                    draft.isValid ? NotchPalette.accent : Color.primary.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
            }
            .buttonStyle(NotchButtonStyle())
            .disabled(!draft.isValid || isSubmitting)
        }
        .padding(14)
        .frame(width: 290)
        .onAppear { isDescriptionFocused = true }
    }

    private func submit() {
        guard draft.isValid, !isSubmitting else { return }
        let submittedDraft = draft
        isSubmitting = true
        errorMessage = nil

        Task {
            let result = await model.submitJiraWorklog(
                issueKey: issue.key,
                draft: submittedDraft
            )
            switch result {
            case .success:
                onSuccess()
            case .failure(let error):
                errorMessage = error.safeRussianMessage
                isSubmitting = false
            }
        }
    }
}
