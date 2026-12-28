import Foundation

enum CalendarReminderLeadMinutes: Int, CaseIterable, Codable, Comparable, Identifiable, Sendable {
    case atStart = 0
    case fiveMinutes = 5
    case tenMinutes = 10
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case oneHour = 60
    case twoHours = 120

    var id: Int { rawValue }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var leadTime: TimeInterval {
        TimeInterval(rawValue * 60)
    }

    var title: String {
        switch self {
        case .atStart: "В момент начала"
        case .fiveMinutes: "За 5 мин"
        case .tenMinutes: "За 10 мин"
        case .fifteenMinutes: "За 15 мин"
        case .thirtyMinutes: "За 30 мин"
        case .oneHour: "За 1 час"
        case .twoHours: "За 2 часа"
        }
    }

    var shortTitle: String {
        switch self {
        case .atStart: "В начале"
        case .fiveMinutes: "5 мин"
        case .tenMinutes: "10 мин"
        case .fifteenMinutes: "15 мин"
        case .thirtyMinutes: "30 мин"
        case .oneHour: "1 ч"
        case .twoHours: "2 ч"
        }
    }

    static func normalized(_ timings: some Collection<CalendarReminderLeadMinutes>) -> [CalendarReminderLeadMinutes] {
        Array(Set(timings)).sorted(by: >)
    }

    static func summary(for timings: [CalendarReminderLeadMinutes]) -> String {
        let sorted = normalized(timings)
        guard let first = sorted.first else { return "Выкл" }
        if sorted.count == 1 {
            return first.title
        }
        if sorted.count == 2 {
            return "\(sorted[0].shortTitle), \(sorted[1].shortTitle.lowercased())"
        }
        return "\(sorted[0].shortTitle), \(sorted[1].shortTitle.lowercased()) +\(sorted.count - 2)"
    }

    static func fullSummary(for timings: [CalendarReminderLeadMinutes]) -> String {
        let sorted = normalized(timings)
        guard !sorted.isEmpty else { return "Выкл" }
        return sorted.map(\.title).joined(separator: ", ")
    }
}

enum CalendarNotificationPreference: Equatable, Hashable, Codable, Sendable {
    case useDefault
    case disabled
    case custom([CalendarReminderLeadMinutes])

    static func customNormalized(_ timings: some Collection<CalendarReminderLeadMinutes>) -> Self {
        let sorted = CalendarReminderLeadMinutes.normalized(timings)
        return sorted.isEmpty ? .disabled : .custom(sorted)
    }

    func summary(defaultTimings: [CalendarReminderLeadMinutes]) -> String {
        switch self {
        case .useDefault:
            return "По умолч. (\(CalendarReminderLeadMinutes.summary(for: defaultTimings).lowercased()))"
        case .disabled:
            return "Выкл"
        case .custom(let timings):
            return CalendarReminderLeadMinutes.summary(for: timings)
        }
    }

    func fullSummary(defaultTimings: [CalendarReminderLeadMinutes]) -> String {
        switch self {
        case .useDefault:
            return "По умолчанию: \(CalendarReminderLeadMinutes.fullSummary(for: defaultTimings))"
        case .disabled:
            return "Уведомления выключены"
        case .custom(let timings):
            return CalendarReminderLeadMinutes.fullSummary(for: timings)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case useDefault
        case disabled
        case custom
    }

    private enum CustomCodingKeys: String, CodingKey {
        case value = "_0"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.useDefault) {
            self = .useDefault
        } else if container.contains(.disabled) {
            self = .disabled
        } else if container.contains(.custom) {
            let nested = try container.nestedContainer(keyedBy: CustomCodingKeys.self, forKey: .custom)
            if let list = try? nested.decode([CalendarReminderLeadMinutes].self, forKey: .value) {
                self = .customNormalized(list)
            } else {
                let single = try nested.decode(CalendarReminderLeadMinutes.self, forKey: .value)
                self = .custom([single])
            }
        } else {
            self = .useDefault
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .useDefault:
            _ = container.nestedContainer(keyedBy: CustomCodingKeys.self, forKey: .useDefault)
        case .disabled:
            _ = container.nestedContainer(keyedBy: CustomCodingKeys.self, forKey: .disabled)
        case .custom(let timings):
            var nested = container.nestedContainer(keyedBy: CustomCodingKeys.self, forKey: .custom)
            try nested.encode(CalendarReminderLeadMinutes.normalized(timings), forKey: .value)
        }
    }
}

@MainActor
final class CalendarNotificationSettings: ObservableObject {
    static let shared = CalendarNotificationSettings()

    static let notificationsEnabledKey = "calendar.notifications.enabled"
    static let defaultLeadMinutesKey = "calendar.notifications.defaultLeadMinutes"
    static let defaultLeadTimingsKey = "calendar.notifications.defaultLeadTimings"
    static let overridesKey = "calendar.notifications.overrides"

    @Published var notificationsEnabled: Bool {
        didSet {
            defaults.set(notificationsEnabled, forKey: Self.notificationsEnabledKey)
        }
    }

    @Published var defaultLeadTimings: [CalendarReminderLeadMinutes] {
        didSet {
            let normalized = CalendarReminderLeadMinutes.normalized(defaultLeadTimings)
            if normalized != defaultLeadTimings {
                defaultLeadTimings = normalized
                return
            }
            saveDefaultLeadTimings()
        }
    }

    @Published private(set) var overrides: [String: CalendarNotificationPreference] {
        didSet {
            saveOverrides()
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.object(forKey: Self.notificationsEnabledKey) != nil {
            self.notificationsEnabled = defaults.bool(forKey: Self.notificationsEnabledKey)
        } else {
            self.notificationsEnabled = true
        }

        if let data = defaults.data(forKey: Self.defaultLeadTimingsKey),
           let decoded = try? JSONDecoder().decode([CalendarReminderLeadMinutes].self, from: data),
           !decoded.isEmpty {
            self.defaultLeadTimings = CalendarReminderLeadMinutes.normalized(decoded)
        } else if let rawDefault = defaults.object(forKey: Self.defaultLeadMinutesKey) as? Int,
                  let parsed = CalendarReminderLeadMinutes(rawValue: rawDefault) {
            self.defaultLeadTimings = [parsed]
        } else {
            self.defaultLeadTimings = [.fiveMinutes]
        }

        if let data = defaults.data(forKey: Self.overridesKey),
           let decoded = try? JSONDecoder().decode([String: CalendarNotificationPreference].self, from: data) {
            self.overrides = decoded
        } else {
            self.overrides = [:]
        }
    }

    func toggleDefaultLeadTiming(_ timing: CalendarReminderLeadMinutes) {
        if defaultLeadTimings.contains(timing) {
            guard defaultLeadTimings.count > 1 else { return }
            defaultLeadTimings.removeAll { $0 == timing }
        } else {
            defaultLeadTimings = CalendarReminderLeadMinutes.normalized(defaultLeadTimings + [timing])
        }
    }

    func preference(for calendarID: String) -> CalendarNotificationPreference {
        overrides[calendarID] ?? .useDefault
    }

    func setPreference(_ preference: CalendarNotificationPreference, for calendarID: String) {
        switch preference {
        case .useDefault:
            overrides.removeValue(forKey: calendarID)
        case .disabled:
            overrides[calendarID] = .disabled
        case .custom(let timings):
            overrides[calendarID] = .customNormalized(timings)
        }
    }

    func toggleCustomTiming(_ timing: CalendarReminderLeadMinutes, for calendarID: String) {
        switch preference(for: calendarID) {
        case .custom(var timings):
            if timings.contains(timing) {
                timings.removeAll { $0 == timing }
                setPreference(.customNormalized(timings), for: calendarID)
            } else {
                timings.append(timing)
                setPreference(.customNormalized(timings), for: calendarID)
            }
        case .useDefault, .disabled:
            setPreference(.custom([timing]), for: calendarID)
        }
    }

    func removeOverride(for calendarID: String) {
        overrides.removeValue(forKey: calendarID)
    }

    /// Effective lead timings for a calendar (sorted earliest-first), or empty when disabled.
    func effectiveLeadTimings(for calendarID: String) -> [CalendarReminderLeadMinutes] {
        switch preference(for: calendarID) {
        case .useDefault:
            return defaultLeadTimings
        case .disabled:
            return []
        case .custom(let timings):
            return CalendarReminderLeadMinutes.normalized(timings)
        }
    }

    /// Effective lead time for the compact notch reminder (disabled calendars return `nil`).
    func compactReminderLeadTime(for calendarID: String) -> TimeInterval? {
        let timings = effectiveLeadTimings(for: calendarID)
        guard !timings.isEmpty else { return nil }
        let maxLead = timings.map(\.leadTime).max() ?? 0
        return maxLead > 0 ? maxLead : MeetingReminder.leadTime
    }

    private func saveDefaultLeadTimings() {
        if let data = try? JSONEncoder().encode(defaultLeadTimings) {
            defaults.set(data, forKey: Self.defaultLeadTimingsKey)
        }
    }

    private func saveOverrides() {
        if let data = try? JSONEncoder().encode(overrides) {
            defaults.set(data, forKey: Self.overridesKey)
        }
    }
}
