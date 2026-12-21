import XCTest
@testable import NotchApp

final class YouTubeMusicSafariTests: XCTestCase {
    func testURLBuilderReturnsHomeForEmptyOrNilQuery() {
        XCTAssertEqual(YouTubeMusicURLBuilder.url(forSearchQuery: nil), URL(string: "https://music.youtube.com")!)
        XCTAssertEqual(YouTubeMusicURLBuilder.url(forSearchQuery: "   \n "), URL(string: "https://music.youtube.com")!)
    }

    func testURLBuilderEncodesSearchQuery() {
        let url = YouTubeMusicURLBuilder.url(forSearchQuery: "  daft punk get lucky ")
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.scheme, "https")
        XCTAssertEqual(components?.host, "music.youtube.com")
        XCTAssertEqual(components?.path, "/search")
        XCTAssertEqual(components?.queryItems?.first?.name, "q")
        XCTAssertEqual(components?.queryItems?.first?.value, "daft punk get lucky")
    }

    func testPayloadParserDecodesTrackLikeAndQueueWithCap() {
        let json = """
        {
          "title": " Instant Crush ",
          "artist": "Daft Punk",
          "isPlaying": true,
          "likeStatus": "LIKE",
          "queue": [
            {"index": 0, "title": "Instant Crush", "artist": "Daft Punk", "duration": "5:37", "selected": true},
            {"index": 1, "title": "Lose Yourself to Dance", "artist": "Daft Punk", "duration": "5:53", "selected": false},
            {"index": 2, "title": "Touch", "artist": "Daft Punk", "duration": "8:18", "selected": false}
          ],
          "truncated": false
        }
        """

        let snapshot = YouTubeMusicPayloadParser.parse(json, maxQueueItems: 2)
        XCTAssertNotNil(snapshot)
        XCTAssertEqual(snapshot?.title, "Instant Crush")
        XCTAssertEqual(snapshot?.artist, "Daft Punk")
        XCTAssertEqual(snapshot?.isPlaying, true)
        XCTAssertEqual(snapshot?.likeStatus, .liked)
        XCTAssertEqual(snapshot?.queue.count, 2)
        XCTAssertEqual(snapshot?.queue.first?.isSelected, true)
        XCTAssertEqual(snapshot?.queueTruncated, true)
    }

    func testErrorClassifierDistinguishesSafariErrors() {
        XCTAssertEqual(
            YouTubeMusicSafariErrorClassifier.classify(status: 0, stdout: "NO_TAB", stderr: ""),
            .tabNotOpen
        )
        XCTAssertEqual(
            YouTubeMusicSafariErrorClassifier.classify(
                status: 1,
                stdout: "",
                stderr: "execution error: Not authorized to send Apple events to Safari. (-1743)"
            ),
            .automationPermissionRequired
        )
        XCTAssertEqual(
            YouTubeMusicSafariErrorClassifier.classify(
                status: 1,
                stdout: "",
                stderr: "Safari got an error: You must enable the 'Allow JavaScript from Apple Events' option in Safari's Develop menu."
            ),
            .javaScriptFromAppleEventsDisabled
        )
        XCTAssertEqual(
            YouTubeMusicSafariErrorClassifier.classify(
                status: 1,
                stdout: "",
                stderr: "execution error: Application isn’t running. (-600)"
            ),
            .safariNotRunning
        )
    }

    @MainActor
    func testStoreDoesNotPollWhenControlDisabledAndLoadsWhenEnabled() async {
        let suiteName = "YouTubeMusicSafariTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let snapshot = YouTubeMusicTabSnapshot(
            title: "Veridis Quo",
            artist: "Daft Punk",
            isPlaying: true,
            likeStatus: .neutral,
            queue: [
                YouTubeMusicQueueItem(index: 0, title: "Veridis Quo", artist: "Daft Punk", duration: "5:45", isSelected: true)
            ],
            queueTruncated: false
        )
        let bridge = FakeYouTubeMusicSafariBridge(stateToReturn: .loaded(snapshot))
        let store = YouTubeMusicSafariStore(bridge: bridge, defaults: defaults, pollNanoseconds: 60_000_000_000)

        XCTAssertFalse(store.isControlEnabled)
        store.setActive(true)
        try? await Task.sleep(for: .milliseconds(50))
        let initialReadCount = await bridge.readCount
        XCTAssertEqual(initialReadCount, 0)
        XCTAssertEqual(store.state, .idle)

        store.isControlEnabled = true
        try? await Task.sleep(for: .milliseconds(80))
        let enabledReadCount = await bridge.readCount
        XCTAssertEqual(enabledReadCount, 1)
        XCTAssertEqual(store.state, .loaded(snapshot))

        store.perform(.toggleLike)
        try? await Task.sleep(for: .milliseconds(350))
        let performedActions = await bridge.performedActions
        XCTAssertEqual(performedActions, [.toggleLike])

        store.setActive(false)
        XCTAssertEqual(store.state, .idle)
    }

    @MainActor
    func testDockDetailsActivityIndependentOfNotchAndOpenAndPlayWorks() async {
        let suiteName = "YouTubeMusicSafariTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let snapshot = YouTubeMusicTabSnapshot(
            title: "Aerodynamic",
            artist: "Daft Punk",
            isPlaying: false,
            likeStatus: .neutral,
            queue: [],
            queueTruncated: false
        )
        let bridge = FakeYouTubeMusicSafariBridge(stateToReturn: .loaded(snapshot))
        let store = YouTubeMusicSafariStore(bridge: bridge, defaults: defaults, pollNanoseconds: 60_000_000_000)
        store.isControlEnabled = true

        store.setDockDetailsActive(true)
        try? await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(store.state, .loaded(snapshot))

        // Notch collapsing must not clear active Dock details state.
        store.setActive(false)
        XCTAssertEqual(store.state, .loaded(snapshot))

        store.openAndPlay()
        try? await Task.sleep(for: .milliseconds(100))
        let actions = await bridge.performedActions
        XCTAssertEqual(actions, [.ensurePlaying])

        store.setDockDetailsActive(false)
        XCTAssertEqual(store.state, .idle)
    }
}

private actor FakeYouTubeMusicSafariBridge: YouTubeMusicSafariControlling {
    var stateToReturn: YouTubeMusicSafariState
    var actionResult: YouTubeMusicSafariActionResult = .performed
    private(set) var readCount = 0
    private(set) var openedQueries: [String?] = []
    private(set) var performedActions: [YouTubeMusicSafariAction] = []

    init(stateToReturn: YouTubeMusicSafariState) {
        self.stateToReturn = stateToReturn
    }

    func openOrFocus(query: String?) async {
        openedQueries.append(query)
    }

    func readState() async -> YouTubeMusicSafariState {
        readCount += 1
        return stateToReturn
    }

    func perform(_ action: YouTubeMusicSafariAction) async -> YouTubeMusicSafariActionResult {
        performedActions.append(action)
        return actionResult
    }
}
