import Foundation
import UserNotifications

struct CalendarEventNotification: Equatable, Sendable {
    let identifier: String
    let title: String
    let subtitle: String
    let body: String
}

@MainActor
protocol CalendarNotificationDelivering: AnyObject {
    func isAuthorized() async -> Bool
    func requestAuthorization() async -> Bool
    func deliver(_ notification: CalendarEventNotification) async
}

@MainActor
final class SystemCalendarNotificationDelivery: CalendarNotificationDelivering {
    private func notificationCenter() -> UNUserNotificationCenter? {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return nil }
        return UNUserNotificationCenter.current()
    }

    func isAuthorized() async -> Bool {
        guard let center = notificationCenter() else { return false }
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        default:
            return false
        }
    }

    func requestAuthorization() async -> Bool {
        guard let center = notificationCenter() else { return false }
        return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func deliver(_ notification: CalendarEventNotification) async {
        guard let center = notificationCenter(), await isAuthorized() else { return }

        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.subtitle = notification.subtitle
        content.body = notification.body
        content.sound = .default
        content.userInfo = ["noolCalendarReminder": true]

        let request = UNNotificationRequest(
            identifier: notification.identifier,
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }
}

@MainActor
final class CalendarNotificationScheduler {
    private let settings: CalendarNotificationSettings
    private let delivery: any CalendarNotificationDelivering
    private var deliveredKeys: Set<String> = []
    private var inFlightKeys: Set<String> = []

    init(
        settings: CalendarNotificationSettings = .shared,
        delivery: any CalendarNotificationDelivering = SystemCalendarNotificationDelivery()
    ) {
        self.settings = settings
        self.delivery = delivery
    }

    func evaluate(events: [CalendarEvent], at now: Date) {
        guard settings.notificationsEnabled else { return }

        let activeEventIDs = Set(events.map(\.id))
        deliveredKeys = deliveredKeys.filter { key in
            guard let sep = key.lastIndex(of: "|") else { return false }
            return activeEventIDs.contains(String(key[..<sep]))
        }

        for event in events {
            guard event.isAllDay == false,
                  event.endDate > now else {
                continue
            }

            let timings = settings.effectiveLeadTimings(for: event.calendarID)
            guard !timings.isEmpty else { continue }

            let secondsUntilStart = event.startDate.timeIntervalSince(now)
            let dueTimings = timings.filter { timing in
                if timing == .atStart {
                    return secondsUntilStart <= 0 && secondsUntilStart > -60
                }
                return secondsUntilStart > 0 && secondsUntilStart <= timing.leadTime
            }

            guard let activeTiming = dueTimings.min(by: { $0.rawValue < $1.rawValue }) else {
                continue
            }

            // If multiple thresholds are already due (e.g. app launched or woke up late),
            // mark earlier skipped thresholds as handled so we don't fire duplicate banners.
            for earlierTiming in dueTimings where earlierTiming != activeTiming {
                deliveredKeys.insert("\(event.id)|\(earlierTiming.rawValue)")
            }

            let key = "\(event.id)|\(activeTiming.rawValue)"
            guard !deliveredKeys.contains(key), !inFlightKeys.contains(key) else { continue }

            inFlightKeys.insert(key)
            let notification = Self.makeNotification(
                for: event,
                secondsUntilStart: secondsUntilStart,
                key: key
            )
            let delivery = self.delivery
            Task { @MainActor [weak self] in
                await delivery.deliver(notification)
                guard let self else { return }
                self.inFlightKeys.remove(key)
                self.deliveredKeys.insert(key)
            }
        }
    }

    func reset() {
        deliveredKeys.removeAll()
        inFlightKeys.removeAll()
    }

    private static func makeNotification(
        for event: CalendarEvent,
        secondsUntilStart: TimeInterval,
        key: String
    ) -> CalendarEventNotification {
        let timeRange = "\(event.startDate.formatted(date: .omitted, time: .shortened))–\(event.endDate.formatted(date: .omitted, time: .shortened))"
        let leadText: String
        if secondsUntilStart <= 30 {
            leadText = "Начинается сейчас"
        } else {
            let mins = max(1, Int((secondsUntilStart / 60).rounded()))
            if mins >= 60 {
                let hours = mins / 60
                let rem = mins % 60
                leadText = rem > 0 ? "Через \(hours) ч \(rem) мин" : "Через \(hours) ч"
            } else {
                leadText = "Через \(mins) мин"
            }
        }

        return CalendarEventNotification(
            identifier: "nool-calendar-\(key)",
            title: event.title,
            subtitle: event.calendarTitle,
            body: "\(leadText) · \(timeRange)"
        )
    }
}
