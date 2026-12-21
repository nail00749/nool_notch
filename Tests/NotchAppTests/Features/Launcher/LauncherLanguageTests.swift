import Foundation
import XCTest
@testable import NotchApp

@MainActor
final class LauncherLanguageTests: XCTestCase {
    func testParseTranslateTriggersAndAutoDirection() {
        XCTAssertEqual(
            LauncherLanguageQuery.parse("переведи serendipity"),
            LauncherLanguageQuery(mode: .translate(source: .auto, target: .ru), text: "serendipity")
        )
        XCTAssertEqual(
            LauncherLanguageQuery.parse("перевод привет мир"),
            LauncherLanguageQuery(mode: .translate(source: .ru, target: .en), text: "привет мир")
        )
        XCTAssertEqual(
            LauncherLanguageQuery.parse("tr hello world"),
            LauncherLanguageQuery(mode: .translate(source: .auto, target: .ru), text: "hello world")
        )
        XCTAssertEqual(
            LauncherLanguageQuery.parse("переведи на немецкий доброе утро"),
            LauncherLanguageQuery(mode: .translate(source: .auto, target: .de), text: "доброе утро")
        )
        XCTAssertEqual(
            LauncherLanguageQuery.parse("на английский спасибо"),
            LauncherLanguageQuery(mode: .translate(source: .auto, target: .en), text: "спасибо")
        )
        XCTAssertEqual(
            LauncherLanguageQuery.parse("en: добрый вечер"),
            LauncherLanguageQuery(mode: .translate(source: .auto, target: .en), text: "добрый вечер")
        )
        XCTAssertEqual(
            LauncherLanguageQuery.parse("hello -> fr"),
            LauncherLanguageQuery(mode: .translate(source: .auto, target: .fr), text: "hello")
        )
    }

    func testParseDefineTriggers() {
        XCTAssertEqual(
            LauncherLanguageQuery.parse("значение эмпатия"),
            LauncherLanguageQuery(mode: .define, text: "эмпатия")
        )
        XCTAssertEqual(
            LauncherLanguageQuery.parse("что значит resilience?"),
            LauncherLanguageQuery(mode: .define, text: "resilience")
        )
        XCTAssertEqual(
            LauncherLanguageQuery.parse("define ephemeral"),
            LauncherLanguageQuery(mode: .define, text: "ephemeral")
        )
        XCTAssertEqual(
            LauncherLanguageQuery.parse("словарь когнитивный"),
            LauncherLanguageQuery(mode: .define, text: "когнитивный")
        )
    }

    func testParseAutomaticWordsAndPhrases() {
        XCTAssertEqual(
            LauncherLanguageQuery.parse("serendipity"),
            LauncherLanguageQuery(mode: .translate(source: .auto, target: .ru), text: "serendipity", isExplicit: false)
        )
        XCTAssertEqual(
            LauncherLanguageQuery.parse("доброе утро"),
            LauncherLanguageQuery(mode: .translate(source: .ru, target: .en), text: "доброе утро", isExplicit: false)
        )
    }

    func testDoesNotTriggerOnPathsURLsMathOrCurrency() {
        XCTAssertNil(LauncherLanguageQuery.parse("/Users/test"))
        XCTAssertNil(LauncherLanguageQuery.parse("~/Documents"))
        XCTAssertNil(LauncherLanguageQuery.parse("https://example.com"))
        XCTAssertNil(LauncherLanguageQuery.parse("test@example.com"))
        XCTAssertNil(LauncherLanguageQuery.parse("24 * 7"))
        XCTAssertNil(LauncherLanguageQuery.parse("100 usd -> rub"))
        XCTAssertNil(LauncherLanguageQuery.parse("100 usd"))
        XCTAssertNil(LauncherLanguageQuery.parse("a"))
    }

    func testAutomaticTranslationStaysBelowMatchingAppsAndAboveFiles() {
        let app = LauncherResult(id: "app:notes", title: "Notes", subtitle: "/Applications/Notes.app",
                                 payload: .application(URL(fileURLWithPath: "/Applications/Notes.app")))
        let file = LauncherResult(id: "file:notes", title: "notes.txt", subtitle: "/tmp/notes.txt",
                                  payload: .file(URL(fileURLWithPath: "/tmp/notes.txt")))
        let card = LauncherLanguageCardData(
            kind: .translation, badge: "EN → RU", queryText: "notes",
            primaryText: "заметки", phonetic: nil, details: [], sourceLabel: "Test"
        )
        let translation = LauncherResult(id: "language:translation:0:notes", title: "заметки",
                                         subtitle: "EN → RU", payload: .language(card))

        let results = LauncherModel.searchResults(
            [app, file], clipboard: [], query: "notes", category: .all,
            language: [translation], languageIsExplicit: false
        )
        XCTAssertEqual(results.map(\.id), [app.id, translation.id, file.id])
    }

    func testDecodeGoogleTranslateResponse() throws {
        let json = """
        [
          [["привет", "hello", null, null, 10]],
          [["междометие", ["привет", "здравствуйте", "алло"]]],
          "en"
        ]
        """
        let data = try XCTUnwrap(json.data(using: .utf8))
        let card = DefaultLauncherLanguageClient.decodeGoogleTranslate(
            data,
            queryText: "hello",
            requestedSource: .auto,
            target: .ru
        )
        XCTAssertEqual(card?.kind, .translation)
        XCTAssertEqual(card?.badge, "EN → RU")
        XCTAssertEqual(card?.primaryText, "привет")
        XCTAssertEqual(card?.details, ["междометие: привет, здравствуйте, алло"])
    }

    func testDecodeFreeDictionaryResponse() throws {
        let json = """
        [
          {
            "word": "ephemeral",
            "phonetic": "/ɪˈfɛm.ə.ɹəl/",
            "meanings": [
              {
                "partOfSpeech": "adjective",
                "definitions": [
                  { "definition": "Lasting for a very short time." },
                  { "definition": "Short-lived; transitory." }
                ]
              }
            ]
          }
        ]
        """
        let data = try XCTUnwrap(json.data(using: .utf8))
        let card = DefaultLauncherLanguageClient.decodeFreeDictionary(data, queryText: "ephemeral")
        XCTAssertEqual(card?.kind, .definition)
        XCTAssertEqual(card?.phonetic, "/ɪˈfɛm.ə.ɹəl/")
        XCTAssertEqual(card?.primaryText, "(adjective) Lasting for a very short time.")
        XCTAssertEqual(card?.details, ["(adjective) Short-lived; transitory."])
    }

    func testStoreCachesAndPublishesIntoLauncherModel() async throws {
        let fakeCard = LauncherLanguageCardData(
            kind: .translation,
            badge: "EN → RU",
            queryText: "resilience",
            primaryText: "устойчивость",
            phonetic: nil,
            details: ["существительное: стойкость, гибкость"],
            sourceLabel: "Test"
        )
        let spy = SpyLanguageLookup(cards: [fakeCard])
        let store = LauncherLanguageStore(lookup: spy, debounceNanoseconds: 0)

        let suiteName = "launcher-lang-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = LauncherModel(
            settings: LauncherSettings(defaults: defaults),
            modules: AppModuleStore(defaults: nil),
            language: store,
            searchDebounce: .zero
        )

        model.query = "переведи resilience"
        for _ in 0..<80 where !model.results.contains(where: {
            if case .language(let card) = $0.payload { return card == fakeCard }
            return false
        }) {
            try await Task.sleep(for: .milliseconds(10))
        }

        XCTAssertEqual(model.results.first?.title, "устойчивость")
        XCTAssertEqual(spy.callCount, 1)

        // Second lookup of same query hits cache without calling lookup again.
        store.update(input: "")
        store.update(input: "переведи resilience")
        XCTAssertEqual(store.results.first?.title, "устойчивость")
        XCTAssertEqual(spy.callCount, 1)
    }
}

private final class SpyLanguageLookup: LauncherLanguageLookup, @unchecked Sendable {
    let cards: [LauncherLanguageCardData]
    private let lock = NSLock()
    private var count = 0

    var callCount: Int {
        lock.withLock { count }
    }

    init(cards: [LauncherLanguageCardData]) {
        self.cards = cards
    }

    func lookup(_ query: LauncherLanguageQuery) async throws -> [LauncherLanguageCardData] {
        lock.withLock { count += 1 }
        return cards
    }
}
