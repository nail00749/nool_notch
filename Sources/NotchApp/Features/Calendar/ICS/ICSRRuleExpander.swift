import Foundation

struct ICSRRule: Equatable, Sendable {
    enum Frequency: String, Equatable, Sendable {
        case daily = "DAILY"
        case weekly = "WEEKLY"
        case monthly = "MONTHLY"
        case yearly = "YEARLY"
    }

    struct ByDay: Equatable, Sendable {
        /// Optional ordinal prefix (e.g. `1MO` = first Monday, `-1FR` = last Friday).
        let ordinal: Int?
        /// Gregorian weekday (1 = Sunday ... 7 = Saturday).
        let weekday: Int
    }

    let frequency: Frequency
    let interval: Int
    let count: Int?
    let until: Date?
    let byDay: [ByDay]
    let byMonthDay: [Int]
    let byMonth: [Int]
    /// First day of week (1 = Sunday ... 7 = Saturday), RFC 5545 default is Monday (2).
    let weekStart: Int

    static func parse(_ rawValue: String) -> ICSRRule? {
        var frequency: Frequency?
        var interval = 1
        var count: Int?
        var until: Date?
        var byDay: [ByDay] = []
        var byMonthDay: [Int] = []
        var byMonth: [Int] = []
        var weekStart = 2

        for part in rawValue.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            let key = pair[0].uppercased()
            let value = String(pair[1])

            switch key {
            case "FREQ":
                frequency = Frequency(rawValue: value.uppercased())
            case "INTERVAL":
                if let parsed = Int(value), parsed >= 1 {
                    interval = parsed
                }
            case "COUNT":
                if let parsed = Int(value), parsed >= 1 {
                    count = parsed
                }
            case "UNTIL":
                until = ICSCalendarParser.parseDateValue(value, timeZone: TimeZone(secondsFromGMT: 0), isAllDay: value.count == 8)?.date
            case "BYDAY":
                byDay = value.split(separator: ",").compactMap { Self.parseByDay(String($0)) }
            case "BYMONTHDAY":
                byMonthDay = value.split(separator: ",").compactMap { Int($0) }.filter { $0 != 0 && abs($0) <= 31 }
            case "BYMONTH":
                byMonth = value.split(separator: ",").compactMap { Int($0) }.filter { (1...12).contains($0) }
            case "WKST":
                if let wd = Self.weekdayNumber(from: value) {
                    weekStart = wd
                }
            default:
                continue
            }
        }

        guard let frequency else { return nil }
        return ICSRRule(
            frequency: frequency,
            interval: interval,
            count: count,
            until: until,
            byDay: byDay,
            byMonthDay: byMonthDay,
            byMonth: byMonth,
            weekStart: weekStart
        )
    }

    private static func parseByDay(_ token: String) -> ByDay? {
        let upper = token.trimmingCharacters(in: .whitespaces).uppercased()
        guard upper.count >= 2 else { return nil }
        let dayCode = String(upper.suffix(2))
        guard let weekday = weekdayNumber(from: dayCode) else { return nil }
        let prefix = String(upper.dropLast(2))
        if prefix.isEmpty {
            return ByDay(ordinal: nil, weekday: weekday)
        }
        guard let ordinal = Int(prefix), ordinal != 0 else { return nil }
        return ByDay(ordinal: ordinal, weekday: weekday)
    }

    static func weekdayNumber(from code: String) -> Int? {
        switch code.uppercased() {
        case "SU": 1
        case "MO": 2
        case "TU": 3
        case "WE": 4
        case "TH": 5
        case "FR": 6
        case "SA": 7
        default: nil
        }
    }
}

enum ICSRRuleExpander {
    private static let maxIterations = 2_500

    static func expand(
        startDate: Date,
        duration: TimeInterval,
        rule: ICSRRule,
        timeZone: TimeZone,
        in range: DateInterval
    ) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = rule.weekStart

        let effectiveEnd = min(range.end, rule.until ?? range.end)
        guard startDate <= effectiveEnd else { return [] }

        let timeComponents = calendar.dateComponents([.hour, .minute, .second], from: startDate)
        var results: [Date] = []
        var totalGenerated = 0
        var stepIndex = 0

        while stepIndex < maxIterations {
            let candidates = occurrenceCandidates(
                for: stepIndex,
                startDate: startDate,
                timeComponents: timeComponents,
                rule: rule,
                calendar: calendar
            )

            if candidates.isEmpty {
                stepIndex += 1
                continue
            }

            var reachedPastEnd = false
            for candidate in candidates {
                if candidate < startDate { continue }
                if let until = rule.until, candidate > until {
                    reachedPastEnd = true
                    break
                }
                if candidate >= range.end {
                    reachedPastEnd = true
                    break
                }

                totalGenerated += 1
                if let count = rule.count, totalGenerated > count {
                    reachedPastEnd = true
                    break
                }

                let candidateEnd = candidate.addingTimeInterval(duration)
                if candidateEnd > range.start && candidate < range.end {
                    results.append(candidate)
                }
            }

            if reachedPastEnd { break }
            if let count = rule.count, totalGenerated >= count { break }

            // Safety check when a period produces dates past the query range.
            if let earliest = candidates.first, earliest >= range.end {
                break
            }

            stepIndex += 1
        }

        return results
    }

    private static func occurrenceCandidates(
        for stepIndex: Int,
        startDate: Date,
        timeComponents: DateComponents,
        rule: ICSRRule,
        calendar: Calendar
    ) -> [Date] {
        let offset = stepIndex * rule.interval

        switch rule.frequency {
        case .daily:
            guard let date = calendar.date(byAdding: .day, value: offset, to: startDate) else { return [] }
            if !rule.byDay.isEmpty {
                let weekday = calendar.component(.weekday, from: date)
                guard rule.byDay.contains(where: { $0.weekday == weekday }) else { return [] }
            }
            return [date]

        case .weekly:
            guard let weekAnchor = calendar.date(byAdding: .weekOfYear, value: offset, to: startDate) else {
                return []
            }
            if rule.byDay.isEmpty {
                return [weekAnchor]
            }
            guard let weekInterval = calendar.dateInterval(of: .weekOfYear, for: weekAnchor) else {
                return [weekAnchor]
            }
            let targetWeekdays = Set(rule.byDay.map(\.weekday))
            var matches: [Date] = []
            for dayOffset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: dayOffset, to: weekInterval.start) else {
                    continue
                }
                let weekday = calendar.component(.weekday, from: day)
                if targetWeekdays.contains(weekday),
                   let combined = combine(day: day, time: timeComponents, calendar: calendar) {
                    matches.append(combined)
                }
            }
            return matches.sorted()

        case .monthly:
            guard let monthAnchor = calendar.date(byAdding: .month, value: offset, to: startDate) else {
                return []
            }
            return monthlyCandidates(
                in: monthAnchor,
                startDate: startDate,
                timeComponents: timeComponents,
                rule: rule,
                calendar: calendar
            )

        case .yearly:
            guard let yearAnchor = calendar.date(byAdding: .year, value: offset, to: startDate) else {
                return []
            }
            if rule.byMonth.isEmpty && rule.byDay.isEmpty && rule.byMonthDay.isEmpty {
                return [yearAnchor]
            }
            let year = calendar.component(.year, from: yearAnchor)
            let months = rule.byMonth.isEmpty
                ? [calendar.component(.month, from: startDate)]
                : rule.byMonth.sorted()
            var matches: [Date] = []
            for month in months {
                guard let monthStart = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else {
                    continue
                }
                matches.append(contentsOf: monthlyCandidates(
                    in: monthStart,
                    startDate: startDate,
                    timeComponents: timeComponents,
                    rule: rule,
                    calendar: calendar
                ))
            }
            return matches.sorted()
        }
    }

    private static func monthlyCandidates(
        in monthAnchor: Date,
        startDate: Date,
        timeComponents: DateComponents,
        rule: ICSRRule,
        calendar: Calendar
    ) -> [Date] {
        guard let dayRange = calendar.range(of: .day, in: .month, for: monthAnchor) else {
            return []
        }
        let year = calendar.component(.year, from: monthAnchor)
        let month = calendar.component(.month, from: monthAnchor)
        let totalDays = dayRange.count

        if !rule.byMonthDay.isEmpty {
            var matches: [Date] = []
            for rawDay in rule.byMonthDay {
                let day = rawDay > 0 ? rawDay : (totalDays + 1 + rawDay)
                guard (1...totalDays).contains(day),
                      let date = calendar.date(from: DateComponents(
                        year: year,
                        month: month,
                        day: day,
                        hour: timeComponents.hour,
                        minute: timeComponents.minute,
                        second: timeComponents.second
                      )) else { continue }
                matches.append(date)
            }
            return matches.sorted()
        }

        if !rule.byDay.isEmpty {
            var matches: [Date] = []
            for byDay in rule.byDay {
                var weekdayDates: [Date] = []
                for day in 1...totalDays {
                    guard let date = calendar.date(from: DateComponents(
                        year: year,
                        month: month,
                        day: day,
                        hour: timeComponents.hour,
                        minute: timeComponents.minute,
                        second: timeComponents.second
                      )) else { continue }
                    if calendar.component(.weekday, from: date) == byDay.weekday {
                        weekdayDates.append(date)
                    }
                }
                if let ordinal = byDay.ordinal {
                    let index = ordinal > 0 ? ordinal - 1 : weekdayDates.count + ordinal
                    if weekdayDates.indices.contains(index) {
                        matches.append(weekdayDates[index])
                    }
                } else {
                    matches.append(contentsOf: weekdayDates)
                }
            }
            return matches.sorted()
        }

        let startDay = calendar.component(.day, from: startDate)
        guard startDay <= totalDays,
              let date = calendar.date(from: DateComponents(
                year: year,
                month: month,
                day: startDay,
                hour: timeComponents.hour,
                minute: timeComponents.minute,
                second: timeComponents.second
              )) else { return [] }
        return [date]
    }

    private static func combine(day: Date, time: DateComponents, calendar: Calendar) -> Date? {
        var comps = calendar.dateComponents([.year, .month, .day], from: day)
        comps.hour = time.hour
        comps.minute = time.minute
        comps.second = time.second
        return calendar.date(from: comps)
    }
}
