import Foundation
import XCTest
@testable import NotchApp

final class ICSCalendarParserTests: XCTestCase {
    func testParsesYandexCalendarWithFoldedLinesTimeZoneAndTelemostLink() throws {
        let ics = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//Yandex LLC//Yandex Calendar//EN",
            "X-WR-CALNAME:Яндекс Работа",
            "X-WR-TIMEZONE:Europe/Moscow",
            "BEGIN:VEVENT",
            "UID:yandex-evt-1@yandex.ru",
            "DTSTART;TZID=Europe/Moscow:20261223T100000",
            "DTEND;TZID=Europe/Moscow:20261223T113000",
            "SUMMARY:Дейли\\, команда iOS",
            "DESCRIPTION:Обсуждаем релиз\\nСсылка: https://telemost.yandex.ru/j/12345",
            " 67890",
            "LOCATION:Переговорка 3",
            "END:VEVENT",
            "BEGIN:VEVENT",
            "UID:yandex-cancelled@yandex.ru",
            "DTSTART;TZID=Europe/Moscow:20261223T120000",
            "DTEND;TZID=Europe/Moscow:20261223T130000",
            "SUMMARY:Отменённая встреча",
            "STATUS:CANCELLED",
            "END:VEVENT",
            "END:VCALENDAR"
        ].joined(separator: "\r\n")

        let parsed = try ICSCalendarParser.parse(string: ics)
        XCTAssertEqual(parsed.name, "Яндекс Работа")
        XCTAssertEqual(parsed.timeZoneIdentifier, "Europe/Moscow")

        let range = DateInterval(
            start: utcDate(2026, 12, 23, 0, 0),
            end: utcDate(2026, 12, 24, 0, 0)
        )
        let events = parsed.events(in: range, calendarTitle: "Яндекс Работа", sourceID: UUID())
        XCTAssertEqual(events.count, 1)
        let event = try XCTUnwrap(events.first)
        XCTAssertEqual(event.title, "Дейли, команда iOS")
        XCTAssertEqual(event.calendarTitle, "Яндекс Работа")
        XCTAssertFalse(event.isAllDay)
        // 10:00 MSK = 07:00 UTC, 11:30 MSK = 08:30 UTC
        XCTAssertEqual(event.startDate, utcDate(2026, 12, 23, 7, 0))
        XCTAssertEqual(event.endDate, utcDate(2026, 12, 23, 8, 30))
        XCTAssertEqual(event.joinURL?.absoluteString, "https://telemost.yandex.ru/j/1234567890")
    }

    func testParsesAllDayAndDurationEvents() throws {
        let ics = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:all-day-1
        DTSTART;VALUE=DATE:20261225
        SUMMARY:Выходной
        END:VEVENT
        BEGIN:VEVENT
        UID:duration-1
        DTSTART:20261225T140000Z
        DURATION:PT45M
        SUMMARY:Короткий созвон
        END:VEVENT
        END:VCALENDAR
        """

        let parsed = try ICSCalendarParser.parse(string: ics)
        let range = DateInterval(
            start: utcDate(2026, 12, 24, 0, 0),
            end: utcDate(2026, 12, 27, 0, 0)
        )
        let events = parsed.events(in: range, calendarTitle: "Личный", sourceID: UUID())
        XCTAssertEqual(events.count, 2)

        let allDay = try XCTUnwrap(events.first(where: { $0.title == "Выходной" }))
        XCTAssertTrue(allDay.isAllDay)
        XCTAssertEqual(allDay.endDate.timeIntervalSince(allDay.startDate), 86_400, accuracy: 3_600)

        let timed = try XCTUnwrap(events.first(where: { $0.title == "Короткий созвон" }))
        XCTAssertFalse(timed.isAllDay)
        XCTAssertEqual(timed.endDate.timeIntervalSince(timed.startDate), 45 * 60)
    }

    func testExpandsWeeklyRRuleWithExdateAndRecurrenceOverride() throws {
        let ics = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:standup-1
        DTSTART:20261221T090000Z
        DTEND:20261221T093000Z
        RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT=5
        EXDATE:20261223T090000Z
        SUMMARY:Стендап
        END:VEVENT
        BEGIN:VEVENT
        UID:standup-1
        RECURRENCE-ID:20261225T090000Z
        DTSTART:20261225T110000Z
        DTEND:20261225T113000Z
        SUMMARY:Стендап (перенесён)
        END:VEVENT
        END:VCALENDAR
        """

        let parsed = try ICSCalendarParser.parse(string: ics)
        let range = DateInterval(
            start: utcDate(2026, 12, 21, 0, 0),
            end: utcDate(2027, 1, 1, 0, 0)
        )
        let events = parsed.events(in: range, calendarTitle: "Команда", sourceID: UUID())
        // Expected: Mon Dec 21 (09:00), Wed Dec 23 excluded, Fri Dec 25 overridden to 11:00,
        // Mon Dec 28 (09:00), Wed Dec 30 (09:00) -> 4 events total.
        XCTAssertEqual(events.count, 4)
        XCTAssertEqual(events.map(\.startDate), [
            utcDate(2026, 12, 21, 9, 0),
            utcDate(2026, 12, 25, 11, 0),
            utcDate(2026, 12, 28, 9, 0),
            utcDate(2026, 12, 30, 9, 0)
        ])
        XCTAssertEqual(events[1].title, "Стендап (перенесён)")
    }

    func testRejectsNonICalendarPayload() {
        XCTAssertThrowsError(try ICSCalendarParser.parse(string: "<html>Not a calendar</html>")) { error in
            XCTAssertEqual(error as? ICSCalendarParserError, .notAnICalendar)
        }
    }

    private func utcDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}
