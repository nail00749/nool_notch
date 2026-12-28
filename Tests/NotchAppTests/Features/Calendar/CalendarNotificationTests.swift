import Foundation
import XCTest
@testable import NotchApp

@MainActor
final class CalendarNotificationTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        suiteName = "nool.calendar.notification.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
    }

    func testSettingsPersistMultipleDefaultAndPerCalendarTimings() {
        let settings = CalendarNotificationSettings(defaults: defaults)
        XCTAssertTrue(settings.notificationsEnabled)
        XCTAssertEqual(settings.defaultLeadTimings, [.fiveMinutes])

        settings.defaultLeadTimings = [.atStart, .fifteenMinutes]
        settings.setPreference(.custom([.atStart, .thirtyMinutes, .fiveMinutes]), for: "ics:yandex-work")
        settings.setPreference(.disabled, for: "ek:holidays")

        let reloaded = CalendarNotificationSettings(defaults: defaults)
        XCTAssertEqual(reloaded.defaultLeadTimings, [.fifteenMinutes, .atStart])
        XCTAssertEqual(reloaded.effectiveLeadTimings(for: "ics:yandex-work"), [.thirtyMinutes, .fiveMinutes, .atStart])
        XCTAssertEqual(reloaded.effectiveLeadTimings(for: "ek:holidays"), [])
        XCTAssertEqual(reloaded.effectiveLeadTimings(for: "ek:other"), [.fifteenMinutes, .atStart])
    }

    func testSettingsMigrateLegacySingleLeadMinutesAndOverrides() throws {
        defaults.set(10, forKey: CalendarNotificationSettings.defaultLeadMinutesKey)
        let legacyJSON = #"{"ics:work":{"custom":{"_0":15}},"ek:muted":{"disabled":{}}}"#
        defaults.set(Data(legacyJSON.utf8), forKey: CalendarNotificationSettings.overridesKey)

        let settings = CalendarNotificationSettings(defaults: defaults)
        XCTAssertEqual(settings.defaultLeadTimings, [.tenMinutes])
        XCTAssertEqual(settings.effectiveLeadTimings(for: "ics:work"), [.fifteenMinutes])
        XCTAssertEqual(settings.effectiveLeadTimings(for: "ek:muted"), [])
        XCTAssertEqual(settings.effectiveLeadTimings(for: "ek:other"), [.tenMinutes])
    }

    func testToggleDefaultAndCustomTimingsBehavior() {
        let settings = CalendarNotificationSettings(defaults: defaults)
        // Default starts with [.fiveMinutes]; cannot remove the last remaining default timing.
        settings.toggleDefaultLeadTiming(.fiveMinutes)
        XCTAssertEqual(settings.defaultLeadTimings, [.fiveMinutes])

        settings.toggleDefaultLeadTiming(.fifteenMinutes)
        settings.toggleDefaultLeadTiming(.atStart)
        XCTAssertEqual(settings.defaultLeadTimings, [.fifteenMinutes, .fiveMinutes, .atStart])

        settings.toggleDefaultLeadTiming(.fiveMinutes)
        XCTAssertEqual(settings.defaultLeadTimings, [.fifteenMinutes, .atStart])

        // Per-calendar custom toggles: starting from useDefault creates custom([timing]).
        settings.toggleCustomTiming(.fifteenMinutes, for: "ics:work")
        XCTAssertEqual(settings.preference(for: "ics:work"), .custom([.fifteenMinutes]))

        settings.toggleCustomTiming(.atStart, for: "ics:work")
        XCTAssertEqual(settings.preference(for: "ics:work"), .custom([.fifteenMinutes, .atStart]))

        // Removing all custom timings transitions to .disabled.
        settings.toggleCustomTiming(.fifteenMinutes, for: "ics:work")
        settings.toggleCustomTiming(.atStart, for: "ics:work")
        XCTAssertEqual(settings.preference(for: "ics:work"), .disabled)
    }

    func testSchedulerFiresMultipleTimingsSequentiallyWithoutDuplicates() async {
        let settings = CalendarNotificationSettings(defaults: defaults)
        settings.defaultLeadTimings = [.fifteenMinutes, .atStart]

        let delivery = FakeCalendarNotificationDelivery()
        let scheduler = CalendarNotificationScheduler(settings: settings, delivery: delivery)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let event = makeEvent(id: "e-multi", title: "Синк", calendarID: "ics:yandex", startsIn: 20 * 60, now: now)

        // 20 min before: nothing due yet.
        scheduler.evaluate(events: [event], at: now)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(delivery.delivered.isEmpty)

        // 15 min before: first reminder fires.
        scheduler.evaluate(events: [event], at: now.addingTimeInterval(5 * 60))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(delivery.delivered.count, 1)
        XCTAssertTrue(delivery.delivered[0].body.contains("Через 15 мин"))

        // 10 min before: no duplicate for 15 min threshold, atStart not due yet.
        scheduler.evaluate(events: [event], at: now.addingTimeInterval(10 * 60))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(delivery.delivered.count, 1)

        // At start (+5s): second reminder fires.
        scheduler.evaluate(events: [event], at: now.addingTimeInterval(20 * 60 + 5))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(delivery.delivered.count, 2)
        XCTAssertTrue(delivery.delivered[1].body.contains("Начинается сейчас"))

        // +15s after start: no duplicate.
        scheduler.evaluate(events: [event], at: now.addingTimeInterval(20 * 60 + 15))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(delivery.delivered.count, 2)
    }

    func testSchedulerDoesNotDoubleFireSkippedThresholdsOnLateWake() async {
        let settings = CalendarNotificationSettings(defaults: defaults)
        settings.defaultLeadTimings = [.fifteenMinutes, .fiveMinutes, .atStart]

        let delivery = FakeCalendarNotificationDelivery()
        let scheduler = CalendarNotificationScheduler(settings: settings, delivery: delivery)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        // Event starts in 3 minutes — both 15m and 5m thresholds are already due.
        let event = makeEvent(id: "e-late", title: "Дейли", calendarID: "ics:yandex", startsIn: 3 * 60, now: now)

        scheduler.evaluate(events: [event], at: now)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(delivery.delivered.count, 1)
        XCTAssertTrue(delivery.delivered[0].body.contains("Через 3 мин"))

        // Next tick must not fire the skipped 15m threshold.
        scheduler.evaluate(events: [event], at: now.addingTimeInterval(15))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(delivery.delivered.count, 1)

        // At event start, the .atStart reminder still fires.
        scheduler.evaluate(events: [event], at: now.addingTimeInterval(3 * 60 + 5))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(delivery.delivered.count, 2)
        XCTAssertTrue(delivery.delivered[1].body.contains("Начинается сейчас"))
    }

    func testSchedulerRespectsPerCalendarLeadTimeAndDeduplicates() async {
        let settings = CalendarNotificationSettings(defaults: defaults)
        settings.defaultLeadTimings = [.fiveMinutes]
        settings.setPreference(.custom([.fifteenMinutes]), for: "ics:yandex")
        settings.setPreference(.disabled, for: "ek:muted")

        let delivery = FakeCalendarNotificationDelivery()
        let scheduler = CalendarNotificationScheduler(settings: settings, delivery: delivery)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let yandexEvent = makeEvent(id: "e1", title: "Дейли", calendarID: "ics:yandex", startsIn: 10 * 60, now: now)
        let defaultEvent = makeEvent(id: "e2", title: "1:1", calendarID: "ek:default", startsIn: 10 * 60, now: now)
        let mutedEvent = makeEvent(id: "e3", title: "Праздник", calendarID: "ek:muted", startsIn: 2 * 60, now: now)

        scheduler.evaluate(events: [yandexEvent, defaultEvent, mutedEvent], at: now)
        for _ in 0..<20 { await Task.yield() }

        XCTAssertEqual(delivery.delivered.map(\.title), ["Дейли"])

        // Second evaluation at the same window must not duplicate.
        scheduler.evaluate(events: [yandexEvent, defaultEvent, mutedEvent], at: now.addingTimeInterval(30))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(delivery.delivered.count, 1)

        // Advance 6 minutes: defaultEvent is now 4 minutes away (<= 5 min), muted stays silent.
        scheduler.evaluate(events: [yandexEvent, defaultEvent, mutedEvent], at: now.addingTimeInterval(6 * 60))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(delivery.delivered.map(\.title), ["Дейли", "1:1"])
    }

    func testGlobalDisableSuppressesAllNotifications() async {
        let settings = CalendarNotificationSettings(defaults: defaults)
        settings.notificationsEnabled = false

        let delivery = FakeCalendarNotificationDelivery()
        let scheduler = CalendarNotificationScheduler(settings: settings, delivery: delivery)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let event = makeEvent(id: "e1", title: "Встреча", calendarID: "ics:yandex", startsIn: 120, now: now)

        scheduler.evaluate(events: [event], at: now)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(delivery.delivered.isEmpty)
    }

    func testMeetingReminderUsesEarliestSelectedLeadTime() {
        let settings = CalendarNotificationSettings(defaults: defaults)
        settings.defaultLeadTimings = [.fiveMinutes]
        settings.setPreference(.custom([.fifteenMinutes, .atStart]), for: "ics:yandex")
        settings.setPreference(.custom([.atStart]), for: "ics:instant")
        settings.setPreference(.disabled, for: "ek:muted")

        XCTAssertEqual(settings.compactReminderLeadTime(for: "ics:yandex"), 15 * 60)
        XCTAssertEqual(settings.compactReminderLeadTime(for: "ics:instant"), MeetingReminder.leadTime)
        XCTAssertNil(settings.compactReminderLeadTime(for: "ek:muted"))

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let muted = makeEvent(id: "muted", title: "Muted", calendarID: "ek:muted", startsIn: 60, now: now)
        let yandex = makeEvent(id: "yandex", title: "Yandex", calendarID: "ics:yandex", startsIn: 12 * 60, now: now)

        let reminder = MeetingReminder.select(from: [muted, yandex], at: now) { event in
            settings.compactReminderLeadTime(for: event.calendarID)
        }
        XCTAssertEqual(reminder?.event.id, "yandex")
    }

    private func makeEvent(
        id: String,
        title: String,
        calendarID: String,
        startsIn seconds: TimeInterval,
        now: Date
    ) -> CalendarEvent {
        CalendarEvent(
            id: id,
            title: title,
            startDate: now.addingTimeInterval(seconds),
            endDate: now.addingTimeInterval(seconds + 1_800),
            isAllDay: false,
            calendarTitle: calendarID,
            calendarID: calendarID
        )
    }
}

@MainActor
private final class FakeCalendarNotificationDelivery: CalendarNotificationDelivering {
    var delivered: [CalendarEventNotification] = []

    func isAuthorized() async -> Bool { true }
    func requestAuthorization() async -> Bool { true }
    func deliver(_ notification: CalendarEventNotification) async {
        delivered.append(notification)
    }
}
