import Foundation

struct ICSRawEvent: Equatable, Sendable {
    let uid: String
    let summary: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let timeZoneIdentifier: String?
    let location: String?
    let description: String?
    let url: URL?
    let recurrenceRule: ICSRRule?
    let recurrenceID: Date?
    let exceptionDates: Set<Date>
    let isCancelled: Bool
}

struct ICSParsedCalendar: Equatable, Sendable {
    let name: String?
    let timeZoneIdentifier: String?
    let events: [ICSRawEvent]

    func events(
        in range: DateInterval,
        calendarTitle: String,
        sourceID: UUID,
        conferenceDetailsThrough: Date = .distantFuture
    ) -> [CalendarEvent] {
        // Index recurrence overrides by (uid, recurrenceID timestamp) so modified occurrences replace the master.
        var overridesByUID: [String: Set<TimeInterval>] = [:]
        for event in events where event.recurrenceID != nil {
            if let recID = event.recurrenceID {
                overridesByUID[event.uid, default: []].insert(recID.timeIntervalSinceReferenceDate)
            }
        }

        var output: [CalendarEvent] = []
        let fallbackTimeZone = timeZoneIdentifier.flatMap(ICSCalendarParser.resolveTimeZone) ?? .current

        for raw in events {
            guard !raw.isCancelled else { continue }

            let duration = max(0, raw.endDate.timeIntervalSince(raw.startDate))
            let effectiveDuration = duration > 0 ? duration : (raw.isAllDay ? 86_400 : 0)

            if let rule = raw.recurrenceRule, raw.recurrenceID == nil {
                let tz = raw.timeZoneIdentifier.flatMap(ICSCalendarParser.resolveTimeZone) ?? fallbackTimeZone
                let occurrences = ICSRRuleExpander.expand(
                    startDate: raw.startDate,
                    duration: effectiveDuration,
                    rule: rule,
                    timeZone: tz,
                    in: range
                )
                let overridden = overridesByUID[raw.uid] ?? []
                let excluded = Set(raw.exceptionDates.map(\.timeIntervalSinceReferenceDate))

                for occurrenceStart in occurrences {
                    let stamp = occurrenceStart.timeIntervalSinceReferenceDate
                    if overridden.contains(stamp) || excluded.contains(stamp) {
                        continue
                    }
                    let occurrenceEnd = occurrenceStart.addingTimeInterval(effectiveDuration)
                    output.append(makeCalendarEvent(
                        from: raw,
                        startDate: occurrenceStart,
                        endDate: occurrenceEnd,
                        calendarTitle: calendarTitle,
                        sourceID: sourceID,
                        conferenceDetailsThrough: conferenceDetailsThrough
                    ))
                }
            } else {
                let endDate = raw.startDate.addingTimeInterval(effectiveDuration)
                guard endDate > range.start && raw.startDate < range.end else { continue }
                output.append(makeCalendarEvent(
                    from: raw,
                    startDate: raw.startDate,
                    endDate: endDate,
                    calendarTitle: calendarTitle,
                    sourceID: sourceID,
                    conferenceDetailsThrough: conferenceDetailsThrough
                ))
            }
        }

        return output.sorted { $0.startDate < $1.startDate }
    }

    private func makeCalendarEvent(
        from raw: ICSRawEvent,
        startDate: Date,
        endDate: Date,
        calendarTitle: String,
        sourceID: UUID,
        conferenceDetailsThrough: Date
    ) -> CalendarEvent {
        let includeDetails = startDate < conferenceDetailsThrough
        let joinURL = CalendarConferenceLinkResolver.joinURL(
            eventURL: raw.url,
            location: includeDetails ? raw.location : nil,
            notes: includeDetails ? raw.description : nil
        )
        return CalendarEvent(
            id: "ics-\(sourceID.uuidString)-\(raw.uid)-\(startDate.timeIntervalSinceReferenceDate)",
            title: raw.summary.isEmpty ? "Без названия" : raw.summary,
            startDate: startDate,
            endDate: endDate,
            isAllDay: raw.isAllDay,
            calendarTitle: calendarTitle,
            calendarID: "ics:\(sourceID.uuidString)",
            joinURL: joinURL
        )
    }
}

enum ICSCalendarParserError: LocalizedError, Equatable {
    case invalidEncoding
    case notAnICalendar

    var errorDescription: String? {
        switch self {
        case .invalidEncoding:
            "Не удалось прочитать текстовую кодировку ICS-файла."
        case .notAnICalendar:
            "Файл или ссылка не содержат корректный календарь формата ICS (VCALENDAR)."
        }
    }
}

enum ICSCalendarParser {
    struct ParsedDate {
        let date: Date
        let isAllDay: Bool
        let timeZoneIdentifier: String?
    }

    private struct ContentLine {
        let name: String
        let parameters: [String: String]
        let value: String
    }

    static func parse(data: Data) throws -> ICSParsedCalendar {
        let text: String
        if let utf8 = String(data: data, encoding: .utf8) {
            text = utf8
        } else if let latin = String(data: data, encoding: .isoLatin1) {
            text = latin
        } else {
            throw ICSCalendarParserError.invalidEncoding
        }
        return try parse(string: text)
    }

    static func parse(string: String) throws -> ICSParsedCalendar {
        let unfolded = unfoldLines(string)
        guard unfolded.contains(where: { $0.uppercased() == "BEGIN:VCALENDAR" }) else {
            throw ICSCalendarParserError.notAnICalendar
        }

        var calendarName: String?
        var calendarTimeZoneID: String?
        var events: [ICSRawEvent] = []
        var componentStack: [String] = []
        var builder: EventBuilder?

        for line in unfolded {
            guard let parsed = parseContentLine(line) else { continue }

            if parsed.name == "BEGIN" {
                let component = parsed.value.uppercased()
                componentStack.append(component)
                if component == "VEVENT" {
                    builder = EventBuilder()
                }
                continue
            }

            if parsed.name == "END" {
                let component = parsed.value.uppercased()
                if component == "VEVENT", let finished = builder?.build(defaultTimeZoneID: calendarTimeZoneID) {
                    events.append(finished)
                }
                if component == "VEVENT" {
                    builder = nil
                }
                if componentStack.last == component {
                    componentStack.removeLast()
                }
                continue
            }

            if componentStack == ["VCALENDAR"] {
                switch parsed.name {
                case "X-WR-CALNAME":
                    let value = unescape(parsed.value).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !value.isEmpty { calendarName = value }
                case "X-WR-TIMEZONE":
                    let value = parsed.value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !value.isEmpty { calendarTimeZoneID = value }
                default:
                    break
                }
            } else if componentStack.last == "VEVENT" {
                builder?.consume(parsed, defaultTimeZoneID: calendarTimeZoneID)
            }
        }

        return ICSParsedCalendar(
            name: calendarName,
            timeZoneIdentifier: calendarTimeZoneID,
            events: events
        )
    }

    /// RFC 5545 §3.1: CRLF (or LF) followed by a single linear whitespace character is unfolded.
    private static func unfoldLines(_ raw: String) -> [String] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines: [String] = []
        for segment in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            if let first = segment.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1].append(contentsOf: segment.dropFirst())
            } else {
                lines.append(String(segment))
            }
        }
        return lines
    }

    private static func parseContentLine(_ line: String) -> ContentLine? {
        var inQuotes = false
        var colonIndex: String.Index?
        for index in line.indices {
            let char = line[index]
            if char == "\"" {
                inQuotes.toggle()
            } else if char == ":" && !inQuotes {
                colonIndex = index
                break
            }
        }
        guard let colonIndex else { return nil }

        let header = String(line[..<colonIndex])
        let value = String(line[line.index(after: colonIndex)...])
        let parts = splitHeader(header)
        guard let rawName = parts.first, !rawName.isEmpty else { return nil }

        var params: [String: String] = [:]
        for param in parts.dropFirst() {
            let kv = param.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let key = kv[0].trimmingCharacters(in: .whitespaces).uppercased()
            var val = String(kv[1]).trimmingCharacters(in: .whitespaces)
            if val.hasPrefix("\""), val.hasSuffix("\""), val.count >= 2 {
                val = String(val.dropFirst().dropLast())
            }
            params[key] = val
        }

        return ContentLine(name: rawName.uppercased(), parameters: params, value: value)
    }

    private static func splitHeader(_ header: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        for char in header {
            if char == "\"" {
                inQuotes.toggle()
                current.append(char)
            } else if char == ";" && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(char)
            }
        }
        result.append(current)
        return result
    }

    static func unescape(_ value: String) -> String {
        var output = ""
        output.reserveCapacity(value.count)
        var iterator = value.makeIterator()
        while let char = iterator.next() {
            if char == "\\", let next = iterator.next() {
                switch next {
                case "n", "N": output.append("\n")
                case ",": output.append(",")
                case ";": output.append(";")
                case "\\": output.append("\\")
                default:
                    output.append("\\")
                    output.append(next)
                }
            } else {
                output.append(char)
            }
        }
        return output
    }

    static func parseDateValue(
        _ raw: String,
        timeZone: TimeZone?,
        isAllDay: Bool
    ) -> ParsedDate? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if isAllDay || (trimmed.count == 8 && trimmed.allSatisfy(\.isNumber)) {
            guard trimmed.count == 8,
                  let year = Int(trimmed.prefix(4)),
                  let month = Int(trimmed.dropFirst(4).prefix(2)),
                  let day = Int(trimmed.dropFirst(6).prefix(2)) else { return nil }
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = .current
            guard let date = cal.date(from: DateComponents(year: year, month: month, day: day)) else {
                return nil
            }
            return ParsedDate(date: date, isAllDay: true, timeZoneIdentifier: nil)
        }

        let isUTC = trimmed.hasSuffix("Z") || trimmed.hasSuffix("z")
        let clean = isUTC ? String(trimmed.dropLast()) : trimmed
        guard clean.count == 15, clean[clean.index(clean.startIndex, offsetBy: 8)] == "T" else {
            return nil
        }

        let digits = clean.replacingOccurrences(of: "T", with: "")
        guard digits.count == 14,
              let year = Int(digits.prefix(4)),
              let month = Int(digits.dropFirst(4).prefix(2)),
              let day = Int(digits.dropFirst(6).prefix(2)),
              let hour = Int(digits.dropFirst(8).prefix(2)),
              let minute = Int(digits.dropFirst(10).prefix(2)),
              let second = Int(digits.dropFirst(12).prefix(2)) else { return nil }

        let resolvedTZ: TimeZone
        if isUTC {
            resolvedTZ = TimeZone(secondsFromGMT: 0) ?? .current
        } else {
            resolvedTZ = timeZone ?? .current
        }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = resolvedTZ
        guard let date = cal.date(from: DateComponents(
            year: year, month: month, day: day,
            hour: hour, minute: minute, second: second
        )) else { return nil }

        return ParsedDate(date: date, isAllDay: false, timeZoneIdentifier: resolvedTZ.identifier)
    }

    static func parseDuration(_ raw: String) -> TimeInterval? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !trimmed.isEmpty else { return nil }
        var index = trimmed.startIndex
        var sign: Double = 1
        if trimmed[index] == "-" {
            sign = -1
            index = trimmed.index(after: index)
        } else if trimmed[index] == "+" {
            index = trimmed.index(after: index)
        }
        guard index < trimmed.endIndex, trimmed[index] == "P" else { return nil }
        index = trimmed.index(after: index)

        var total: TimeInterval = 0
        var numberBuffer = ""
        var inTime = false
        while index < trimmed.endIndex {
            let char = trimmed[index]
            if char == "T" {
                inTime = true
            } else if char.isNumber {
                numberBuffer.append(char)
            } else if let value = Double(numberBuffer) {
                switch char {
                case "W": total += value * 7 * 86_400
                case "D": total += value * 86_400
                case "H" where inTime: total += value * 3_600
                case "M" where inTime: total += value * 60
                case "S" where inTime: total += value
                default: return nil
                }
                numberBuffer = ""
            } else {
                return nil
            }
            index = trimmed.index(after: index)
        }
        return total * sign
    }

    static func resolveTimeZone(_ identifier: String) -> TimeZone? {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = TimeZone(identifier: trimmed) {
            return direct
        }
        if let mapped = windowsTimeZoneMap[trimmed], let tz = TimeZone(identifier: mapped) {
            return tz
        }
        // Strip leading slash if present (e.g. `/mozilla.org/20050126_1/Europe/Moscow`).
        if let lastSlash = trimmed.range(of: "/", options: .backwards),
           let prevSlash = trimmed[..<lastSlash.lowerBound].range(of: "/", options: .backwards) {
            let suffix = String(trimmed[trimmed.index(after: prevSlash.lowerBound)...])
            if let tz = TimeZone(identifier: suffix) {
                return tz
            }
        }
        return nil
    }

    private static let windowsTimeZoneMap: [String: String] = [
        "Russian Standard Time": "Europe/Moscow",
        "Kaliningrad Standard Time": "Europe/Kaliningrad",
        "Russia Time Zone 3": "Europe/Samara",
        "Ekaterinburg Standard Time": "Asia/Yekaterinburg",
        "N. Central Asia Standard Time": "Asia/Novosibirsk",
        "North Asia Standard Time": "Asia/Krasnoyarsk",
        "North Asia East Standard Time": "Asia/Irkutsk",
        "Yakutsk Standard Time": "Asia/Yakutsk",
        "Vladivostok Standard Time": "Asia/Vladivostok",
        "UTC": "GMT",
        "GMT Standard Time": "Europe/London",
        "W. Europe Standard Time": "Europe/Berlin",
        "Central European Standard Time": "Europe/Warsaw",
        "E. Europe Standard Time": "Europe/Bucharest",
        "FLE Standard Time": "Europe/Kiev",
        "Turkey Standard Time": "Europe/Istanbul",
        "Eastern Standard Time": "America/New_York",
        "Central Standard Time": "America/Chicago",
        "Mountain Standard Time": "America/Denver",
        "Pacific Standard Time": "America/Los_Angeles"
    ]

    private struct EventBuilder {
        var uid: String?
        var summary: String?
        var start: ParsedDate?
        var end: ParsedDate?
        var duration: TimeInterval?
        var location: String?
        var description: String?
        var url: URL?
        var recurrenceRule: ICSRRule?
        var recurrenceID: Date?
        var exceptionDates: Set<Date> = []
        var isCancelled = false

        mutating func consume(_ line: ContentLine, defaultTimeZoneID: String?) {
            let tzID = line.parameters["TZID"] ?? defaultTimeZoneID
            let tz = tzID.flatMap(ICSCalendarParser.resolveTimeZone)
            let isDateOnly = line.parameters["VALUE"]?.uppercased() == "DATE"

            switch line.name {
            case "UID":
                uid = line.value.trimmingCharacters(in: .whitespacesAndNewlines)
            case "SUMMARY":
                summary = ICSCalendarParser.unescape(line.value).trimmingCharacters(in: .whitespacesAndNewlines)
            case "DTSTART":
                start = ICSCalendarParser.parseDateValue(line.value, timeZone: tz, isAllDay: isDateOnly)
            case "DTEND":
                end = ICSCalendarParser.parseDateValue(line.value, timeZone: tz, isAllDay: isDateOnly)
            case "DURATION":
                duration = ICSCalendarParser.parseDuration(line.value)
            case "LOCATION":
                location = ICSCalendarParser.unescape(line.value)
            case "DESCRIPTION":
                description = ICSCalendarParser.unescape(line.value)
            case "URL":
                url = URL(string: line.value.trimmingCharacters(in: .whitespacesAndNewlines))
            case "RRULE":
                recurrenceRule = ICSRRule.parse(line.value)
            case "RECURRENCE-ID":
                recurrenceID = ICSCalendarParser.parseDateValue(line.value, timeZone: tz, isAllDay: isDateOnly)?.date
            case "EXDATE":
                for token in line.value.split(separator: ",") {
                    if let parsed = ICSCalendarParser.parseDateValue(String(token), timeZone: tz, isAllDay: isDateOnly) {
                        exceptionDates.insert(parsed.date)
                    }
                }
            case "STATUS":
                if line.value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "CANCELLED" {
                    isCancelled = true
                }
            default:
                break
            }
        }

        func build(defaultTimeZoneID: String?) -> ICSRawEvent? {
            guard let start else { return nil }
            let resolvedEnd: Date
            if let end, end.date >= start.date {
                resolvedEnd = end.date
            } else if let duration, duration > 0 {
                resolvedEnd = start.date.addingTimeInterval(duration)
            } else if start.isAllDay {
                resolvedEnd = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1, to: start.date)
                    ?? start.date.addingTimeInterval(86_400)
            } else {
                resolvedEnd = start.date.addingTimeInterval(3_600)
            }

            let resolvedUID = (uid?.isEmpty == false ? uid! : UUID().uuidString)
            return ICSRawEvent(
                uid: resolvedUID,
                summary: summary ?? "",
                startDate: start.date,
                endDate: resolvedEnd,
                isAllDay: start.isAllDay,
                timeZoneIdentifier: start.timeZoneIdentifier ?? defaultTimeZoneID,
                location: location,
                description: description,
                url: url,
                recurrenceRule: recurrenceRule,
                recurrenceID: recurrenceID,
                exceptionDates: exceptionDates,
                isCancelled: isCancelled
            )
        }
    }
}
