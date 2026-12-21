import Combine
import Foundation

@MainActor
final class LauncherLanguageStore: ObservableObject {
    @Published private(set) var results: [LauncherResult] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    private(set) var isExplicitQuery = false

    private let lookup: any LauncherLanguageLookup
    private let debounceNanoseconds: UInt64
    private var cache: [LauncherLanguageQuery: [LauncherLanguageCardData]] = [:]
    private var activeQuery: LauncherLanguageQuery?
    private var task: Task<Void, Never>?
    private var generation = 0

    init(
        lookup: any LauncherLanguageLookup = DefaultLauncherLanguageClient(),
        debounceNanoseconds: UInt64 = 260_000_000
    ) {
        self.lookup = lookup
        self.debounceNanoseconds = debounceNanoseconds
    }

    func update(input: String) {
        let parsed = LauncherLanguageQuery.parse(input)
        if parsed == activeQuery {
            if isLoading || !results.isEmpty { return }
        }

        generation += 1
        task?.cancel()
        task = nil
        activeQuery = parsed
        isExplicitQuery = parsed?.isExplicit ?? false
        errorMessage = nil

        guard let parsed else {
            results = []
            isLoading = false
            return
        }

        if let cached = cache[parsed] {
            results = Self.makeResults(from: cached)
            isLoading = false
            return
        }

        results = []
        isLoading = parsed.isExplicit
        let currentGeneration = generation
        let delay = debounceNanoseconds > 0 ? (parsed.isExplicit ? debounceNanoseconds : max(debounceNanoseconds, 320_000_000)) : 0
        task = Task { [weak self, lookup] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            guard !Task.isCancelled else { return }
            do {
                let cards = try await lookup.lookup(parsed)
                guard !Task.isCancelled, let self, self.generation == currentGeneration,
                      self.activeQuery == parsed else { return }
                if self.cache.count >= 64 {
                    self.cache.removeAll(keepingCapacity: true)
                }
                self.cache[parsed] = cards
                self.results = Self.makeResults(from: cards)
                self.errorMessage = nil
                self.isLoading = false
                self.task = nil
            } catch {
                guard !Task.isCancelled, let self, self.generation == currentGeneration else { return }
                self.results = []
                self.isLoading = false
                self.task = nil
                self.errorMessage = parsed.isExplicit ? error.localizedDescription : nil
            }
        }
    }

    func stop() {
        generation += 1
        task?.cancel()
        task = nil
        activeQuery = nil
        isExplicitQuery = false
        results = []
        isLoading = false
        errorMessage = nil
    }

    private static func makeResults(from cards: [LauncherLanguageCardData]) -> [LauncherResult] {
        cards.enumerated().map { index, card in
            let subtitle = "\(card.badge) · \(card.sourceLabel) · Enter — скопировать"
            return LauncherResult(
                id: "language:\(card.kind.rawValue):\(index):\(card.queryText)",
                title: card.primaryText,
                subtitle: subtitle,
                payload: .language(card)
            )
        }
    }
}
