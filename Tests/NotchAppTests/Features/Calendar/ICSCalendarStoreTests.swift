import Foundation
import XCTest
@testable import NotchApp

@MainActor
final class ICSCalendarStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nool-ics-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testNormalizesWebcalURLAndMasksPrivateTokenInDisplayLocation() throws {
        let normalized = try ICSCalendarStore.normalizeSubscriptionURL(
            "webcal://calendar.yandex.ru/export/ics.xml?private_token=secret123&tz_id=Europe/Moscow"
        )
        XCTAssertEqual(normalized.scheme, "https")
        XCTAssertEqual(normalized.host, "calendar.yandex.ru")

        let source = ICSCalendarSource(
            id: UUID(),
            name: "Яндекс",
            kind: .subscription(urlString: normalized.absoluteString),
            isEnabled: true,
            lastSyncedAt: nil,
            lastError: nil,
            cachedEventCount: 0
        )
        XCTAssertEqual(source.displayLocation, "calendar.yandex.ru/export/ics.xml")
        XCTAssertFalse(source.displayLocation.contains("secret123"))
    }

    func testAddSubscriptionPersistsAcrossReloadAndLoadsEvents() async throws {
        let payload = sampleICS(title: "Встреча из Яндекса", calName: "Яндекс Личный")
        let store = ICSCalendarStore(directoryURL: tempDir) { _ in
            Data(payload.utf8)
        }

        let source = try await store.addSubscription(
            urlString: "https://calendar.yandex.ru/export/ics.xml?private_token=abc"
        )
        XCTAssertEqual(source.name, "Яндекс Личный")
        XCTAssertEqual(source.cachedEventCount, 1)
        XCTAssertTrue(store.hasEnabledSources)

        let reloaded = ICSCalendarStore(directoryURL: tempDir) { _ in
            Data(payload.utf8)
        }
        XCTAssertEqual(reloaded.sources.count, 1)
        XCTAssertEqual(reloaded.sources.first?.name, "Яндекс Личный")

        let now = Date()
        let events = reloaded.loadEvents(
            requests: reloaded.activeEventRequests(),
            from: now.addingTimeInterval(-3_600),
            to: now.addingTimeInterval(86_400 * 7)
        )
        XCTAssertEqual(events.map(\.title), ["Встреча из Яндекса"])
        XCTAssertEqual(events.first?.calendarTitle, "Яндекс Личный")
    }

    func testImportLocalFileToggleAndRemove() async throws {
        let fileURL = tempDir.appendingPathComponent("work.ics")
        try sampleICS(title: "Локальное событие", calName: nil).write(to: fileURL, atomically: true, encoding: .utf8)

        let store = ICSCalendarStore(directoryURL: tempDir)
        let source = try await store.importFile(from: fileURL)
        XCTAssertEqual(source.name, "work")
        XCTAssertFalse(source.isSubscription)
        XCTAssertEqual(store.activeEventRequests().count, 1)

        store.setEnabled(false, for: source.id)
        XCTAssertFalse(store.hasEnabledSources)
        XCTAssertTrue(store.activeEventRequests().isEmpty)

        store.remove(id: source.id)
        XCTAssertTrue(store.sources.isEmpty)
    }

    func testCalendarEventProviderUsesICSSourcesWithoutSystemPermission() async throws {
        let payload = sampleICS(title: "Яндекс Созвон", calName: "Яндекс")
        let store = ICSCalendarStore(directoryURL: tempDir) { _ in
            Data(payload.utf8)
        }
        _ = try await store.addSubscription(urlString: "https://calendar.yandex.ru/export/ics.xml?private_token=xyz")

        let provider = CalendarEventProvider(icsStore: store)
        XCTAssertTrue(provider.canLoadWithoutPrompt)

        let state = await provider.loadUpcomingEvents()
        guard case .loaded(let snapshot) = state else {
            return XCTFail("Expected loaded state from ICS source, got \(state)")
        }
        XCTAssertTrue(snapshot.upcomingEvents.contains(where: { $0.title == "Яндекс Созвон" }))
    }

    private func sampleICS(title: String, calName: String?) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let start = formatter.string(from: Date().addingTimeInterval(3_600))
        let end = formatter.string(from: Date().addingTimeInterval(7_200))

        var lines = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0"
        ]
        if let calName {
            lines.append("X-WR-CALNAME:\(calName)")
        }
        lines.append(contentsOf: [
            "BEGIN:VEVENT",
            "UID:test-\(UUID().uuidString)",
            "DTSTART:\(start)",
            "DTEND:\(end)",
            "SUMMARY:\(title)",
            "END:VEVENT",
            "END:VCALENDAR"
        ])
        return lines.joined(separator: "\r\n")
    }
}
