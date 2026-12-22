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

    func testSettingsPersistPerCalendarOverridesAndDefaults() {
        let settings = CalendarNotificationSettings(defaults: defaults)
        XCTAssertTrue(settings.notificationsEnabled)
        XCTAssertEqual(settings.defaultLeadMinutes, .fiveMinutes)

        settings.defaultLeadMinutes = .tenMinutes
        settings.setPreference(.custom(.thirtyMinutes), for: "ics:yandex-work")
        settings.setPreference(.disabled, for: "ek:holidays")

        let reloaded = CalendarNotificationSettings(defaults: defaults)
        XCTAssertEqual(reloaded.defaultLeadMinutes, .tenMinutes)
        XCTAssertEqual(reloaded.effectiveLeadMinutes(for: "ics:yandex-work"), .thirtyMinutes)
        XCTAssertNil(reloaded.effectiveLeadMinutes(for: "ek:holidays"))
        XCTAssertEqual(reloaded.effectiveLeadMinutes(for: "ek:other"), .tenMinutes)
    }

    func testSchedulerRespectsPerCalendarLeadTimeAndDeduplicates() async {
        let settings = CalendarNotificationSettings(defaults: defaults)
        settings.defaultLeadMinutes = .fiveMinutes
        settings.setPreference(.custom(.fifteenMinutes), for: "ics:yandex")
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

    func testAtStartLeadTimeTriggersOnlyAtEventStart() async {
        let settings = CalendarNotificationSettings(defaults: defaults)
        settings.setPreference(.custom(.atStart), for: "ics:instant")

        let delivery = FakeCalendarNotificationDelivery()
        let scheduler = CalendarNotificationScheduler(settings: settings, delivery: delivery)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let event = makeEvent(id: "e-start", title: "Старт", calendarID: "ics:instant", startsIn: 60, now: now)

        scheduler.evaluate(events: [event], at: now)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertTrue(delivery.delivered.isEmpty)

        scheduler.evaluate(events: [event], at: now.addingTimeInterval(65))
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(delivery.delivered.map(\.title), ["Старт"])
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

    func testMeetingReminderUsesPerCalendarLeadTime() {
        let settings = CalendarNotificationSettings(defaults: defaults)
        settings.defaultLeadMinutes = .fiveMinutes
        settings.setPreference(.custom(.fifteenMinutes), for: "ics:yandex")
        settings.setPreference(.disabled, for: "ek:muted")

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
