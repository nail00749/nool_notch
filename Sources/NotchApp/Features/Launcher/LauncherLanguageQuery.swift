import Foundation

enum LauncherLanguageCode: String, CaseIterable, Hashable, Sendable {
    case auto
    case ru, en, de, fr, es, it, pt, ja, zh, ko, tr, uk, pl, ar

    var shortTitle: String {
        self == .auto ? "AUTO" : rawValue.uppercased()
    }

    var apiCode: String {
        self == .zh ? "zh-CN" : rawValue
    }

    fileprivate var aliases: [String] {
        switch self {
        case .auto: []
        case .ru: ["ru", "rus", "russian", "рус", "русский", "русском", "русского", "ру"]
        case .en: ["en", "eng", "english", "англ", "английский", "английском", "английского", "инглиш"]
        case .de: ["de", "ger", "deu", "german", "нем", "немецкий", "немецком"]
        case .fr: ["fr", "fra", "french", "фр", "французский", "французском"]
        case .es: ["es", "spa", "spanish", "исп", "испанский", "испанском"]
        case .it: ["it", "ita", "italian", "ит", "итальянский", "итальянском"]
        case .pt: ["pt", "por", "portuguese", "порт", "португальский", "португальском"]
        case .ja: ["ja", "jp", "jpn", "japanese", "яп", "японский", "японском"]
        case .zh: ["zh", "cn", "chi", "chinese", "кит", "китайский", "китайском"]
        case .ko: ["ko", "kor", "korean", "кор", "корейский", "корейском"]
        case .tr: ["tr", "tur", "turkish", "тур", "турецкий", "турецком"]
        case .uk: ["uk", "ua", "ukr", "ukrainian", "укр", "украинский", "украинском"]
        case .pl: ["pl", "pol", "polish", "пол", "польский", "польском"]
        case .ar: ["ar", "ara", "arabic", "араб", "арабский", "арабском"]
        }
    }

    static func parse(_ raw: String) -> Self? {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,:"))
        guard !token.isEmpty else { return nil }
        return allCases.first { $0 != .auto && $0.aliases.contains(token) }
    }
}

struct LauncherLanguageQuery: Hashable, Sendable {
    enum Mode: Hashable, Sendable {
        case translate(source: LauncherLanguageCode, target: LauncherLanguageCode)
        case define
    }

    let mode: Mode
    let text: String
    let isExplicit: Bool

    init(mode: Mode, text: String, isExplicit: Bool = true) {
        self.mode = mode
        self.text = text
        self.isExplicit = isExplicit
    }

    var isSingleWord: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= 40
            && trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
    }

    static func containsCyrillic(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x0400...0x04FF).contains(scalar.value) || (0x0500...0x052F).contains(scalar.value)
        }
    }

    static func parse(_ input: String) -> Self? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, trimmed.count <= 240 else { return nil }

        // 1. Dictionary / meaning triggers
        let definePrefixes = [
            "что значит ", "что такое ", "значение слова ", "значение ",
            "определение слова ", "определение ", "словарь ",
            "define ", "def ", "meaning of ", "meaning ", "dict "
        ]
        if let rest = stripPrefix(trimmed, prefixes: definePrefixes) {
            let cleaned = cleanLookupText(rest)
            guard !cleaned.isEmpty else { return nil }
            return Self(mode: .define, text: cleaned)
        }

        // 2. Explicit translation prefixes ("переведи ...", "tr ...", "translate ...")
        let translatePrefixes = [
            "переведи ", "перевод ", "перевести ", "translate ", "tr ", "t: ", "t:"
        ]
        if let rest = stripPrefix(trimmed, prefixes: translatePrefixes) {
            return parseTranslateBody(rest)
        }

        // 3. Explicit target prefix ("на английский ...", "en: ...", "ru: ...")
        if let rest = stripPrefix(trimmed, prefixes: ["на ", "to ", "in "]) {
            if let (target, body) = extractLeadingLanguage(rest) {
                let cleaned = cleanLookupText(body)
                guard !cleaned.isEmpty else { return nil }
                return Self(mode: .translate(source: .auto, target: target), text: cleaned)
            }
        }
        if let colonIndex = trimmed.firstIndex(of: ":") {
            let prefix = String(trimmed[..<colonIndex])
            if let target = LauncherLanguageCode.parse(prefix) {
                let body = cleanLookupText(String(trimmed[trimmed.index(after: colonIndex)...]))
                guard !body.isEmpty else { return nil }
                return Self(mode: .translate(source: .auto, target: target), text: body)
            }
        }

        // 4. Explicit arrow suffix ("hello -> ru", "привет -> en")
        if let arrow = parseArrowSuffix(trimmed) {
            // Avoid intercepting currency queries like "100 usd -> rub"
            if LauncherCurrencyQuery.parse(trimmed, defaultTarget: .RUB) != nil { return nil }
            return arrow
        }

        // 5. Automatic translation & definition for plain words and phrases
        return parseAutomatic(trimmed)
    }

    private static func parseAutomatic(_ text: String) -> Self? {
        let cleaned = cleanLookupText(text)
        guard cleaned.count >= 2, cleaned.count <= 200 else { return nil }
        guard cleaned.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else { return nil }
        if cleaned.hasPrefix("/") || cleaned.hasPrefix("~/") || cleaned.contains("://")
            || cleaned.lowercased().hasPrefix("www.") || cleaned.contains("@") {
            return nil
        }
        if LauncherCalculator.evaluate(cleaned) != nil { return nil }
        if LauncherCurrencyQuery.parse(cleaned, defaultTarget: .RUB) != nil { return nil }

        let isCyrillic = containsCyrillic(cleaned)
        let source: LauncherLanguageCode = isCyrillic ? .ru : .auto
        let target: LauncherLanguageCode = isCyrillic ? .en : .ru
        return Self(mode: .translate(source: source, target: target), text: cleaned, isExplicit: false)
    }

    private static func parseTranslateBody(_ body: String) -> Self? {
        var remaining = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remaining.isEmpty else { return nil }

        var explicitTarget: LauncherLanguageCode?

        // Leading "на английский ..." / "to en ..."
        if let afterPrep = stripPrefix(remaining, prefixes: ["на ", "to ", "in "]),
           let (target, rest) = extractLeadingLanguage(afterPrep) {
            explicitTarget = target
            remaining = rest
        } else if let arrow = parseArrowSuffix(remaining) {
            return arrow
        } else if let (bodyWithoutSuffix, target) = extractTrailingPrepositionLanguage(remaining) {
            explicitTarget = target
            remaining = bodyWithoutSuffix
        }

        let cleaned = cleanLookupText(remaining)
        guard !cleaned.isEmpty else { return nil }

        if let explicitTarget {
            return Self(mode: .translate(source: .auto, target: explicitTarget), text: cleaned)
        }
        let target: LauncherLanguageCode = containsCyrillic(cleaned) ? .en : .ru
        let source: LauncherLanguageCode = containsCyrillic(cleaned) ? .ru : .auto
        return Self(mode: .translate(source: source, target: target), text: cleaned)
    }

    private static func parseArrowSuffix(_ text: String) -> Self? {
        for separator in [" -> ", "->", " → ", "→"] {
            guard let range = text.range(of: separator, options: .backwards) else { continue }
            let left = cleanLookupText(String(text[..<range.lowerBound]))
            let right = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !left.isEmpty, let target = LauncherLanguageCode.parse(right) else { continue }
            return Self(mode: .translate(source: .auto, target: target), text: left)
        }
        return nil
    }

    private static func extractLeadingLanguage(_ text: String) -> (LauncherLanguageCode, String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let space = trimmed.firstIndex(where: \.isWhitespace) else { return nil }
        let firstWord = String(trimmed[..<space])
        guard let lang = LauncherLanguageCode.parse(firstWord) else { return nil }
        let rest = String(trimmed[space...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return nil }
        return (lang, rest)
    }

    private static func extractTrailingPrepositionLanguage(_ text: String) -> (String, LauncherLanguageCode)? {
        let lower = text.lowercased()
        for prep in [" на ", " to ", " in "] {
            guard let range = lower.range(of: prep, options: .backwards) else { continue }
            let suffix = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !suffix.contains(" "), let lang = LauncherLanguageCode.parse(suffix) else { continue }
            let head = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !head.isEmpty else { continue }
            return (head, lang)
        }
        return nil
    }

    private static func stripPrefix(_ text: String, prefixes: [String]) -> String? {
        let lower = text.lowercased().replacingOccurrences(of: "ё", with: "е")
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                let start = text.index(text.startIndex, offsetBy: prefix.count)
                return String(text[start...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private static func cleanLookupText(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?\"«»'"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
