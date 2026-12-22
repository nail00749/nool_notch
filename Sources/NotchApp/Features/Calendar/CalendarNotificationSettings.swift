import Foundation

enum CalendarReminderLeadMinutes: Int, CaseIterable, Codable, Identifiable, Sendable {
    case atStart = 0
    case fiveMinutes = 5
    case tenMinutes = 10
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case oneHour = 60
    case twoHours = 120

    var id: Int { rawValue }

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
}

enum CalendarNotificationPreference: Equatable, Hashable, Codable, Sendable {
    case useDefault
    case disabled
    case custom(CalendarReminderLeadMinutes)

    var title: String {
        switch self {
        case .useDefault: "По умолчанию"
        case .disabled: "Выкл"
        case .custom(let minutes): minutes.title
        }
    }

    static var pickerOptions: [CalendarNotificationPreference] {
        [.useDefault, .disabled] + CalendarReminderLeadMinutes.allCases.map { .custom($0) }
    }
}

@MainActor
final class CalendarNotificationSettings: ObservableObject {
    static let shared = CalendarNotificationSettings()

    static let notificationsEnabledKey = "calendar.notifications.enabled"
    static let defaultLeadMinutesKey = "calendar.notifications.defaultLeadMinutes"
    static let overridesKey = "calendar.notifications.overrides"

    @Published var notificationsEnabled: Bool {
        didSet {
            defaults.set(notificationsEnabled, forKey: Self.notificationsEnabledKey)
        }
    }

    @Published var defaultLeadMinutes: CalendarReminderLeadMinutes {
        didSet {
            defaults.set(defaultLeadMinutes.rawValue, forKey: Self.defaultLeadMinutesKey)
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

        if let rawDefault = defaults.object(forKey: Self.defaultLeadMinutesKey) as? Int,
           let parsed = CalendarReminderLeadMinutes(rawValue: rawDefault) {
            self.defaultLeadMinutes = parsed
        } else {
            self.defaultLeadMinutes = .fiveMinutes
        }

        if let data = defaults.data(forKey: Self.overridesKey),
           let decoded = try? JSONDecoder().decode([String: CalendarNotificationPreference].self, from: data) {
            self.overrides = decoded
        } else {
            self.overrides = [:]
        }
    }

    func preference(for calendarID: String) -> CalendarNotificationPreference {
        overrides[calendarID] ?? .useDefault
    }

    func setPreference(_ preference: CalendarNotificationPreference, for calendarID: String) {
        if preference == .useDefault {
            overrides.removeValue(forKey: calendarID)
        } else {
            overrides[calendarID] = preference
        }
    }

    func removeOverride(for calendarID: String) {
        overrides.removeValue(forKey: calendarID)
    }

    /// Effective lead minutes for a calendar, or `nil` when notifications are disabled for it.
    func effectiveLeadMinutes(for calendarID: String) -> CalendarReminderLeadMinutes? {
        switch preference(for: calendarID) {
        case .useDefault:
            return defaultLeadMinutes
        case .disabled:
            return nil
        case .custom(let minutes):
            return minutes
        }
    }

    /// Effective lead time for the compact notch reminder (disabled calendars return `nil`).
    func compactReminderLeadTime(for calendarID: String) -> TimeInterval? {
        guard let minutes = effectiveLeadMinutes(for: calendarID) else { return nil }
        return minutes == .atStart ? MeetingReminder.leadTime : minutes.leadTime
    }

    private func saveOverrides() {
        if let data = try? JSONEncoder().encode(overrides) {
            defaults.set(data, forKey: Self.overridesKey)
        }
    }
}
