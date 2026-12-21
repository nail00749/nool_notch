import AppKit
import Foundation

protocol YouTubeMusicSafariControlling: Sendable {
    func openOrFocus(query: String?) async
    func readState() async -> YouTubeMusicSafariState
    func perform(_ action: YouTubeMusicSafariAction) async -> YouTubeMusicSafariActionResult
}

struct YouTubeMusicSafariBridge: YouTubeMusicSafariControlling {
    static let safariBundleIdentifier = "com.apple.Safari"
    private static let scriptTimeoutSeconds: TimeInterval = 5

    func openOrFocus(query: String?) async {
        let targetURL = YouTubeMusicURLBuilder.url(forSearchQuery: query)
        let hasQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false

        // Prefer installed Safari Web App for YouTube Music when opening home without a search query.
        if !hasQuery, let webAppURL = await MainActor.run(body: { Self.findYouTubeMusicSafariWebApp() }) {
            let launched = await MainActor.run { () -> Bool in
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: webAppURL, configuration: config)
                return true
            }
            if launched { return }
        }

        let safariRunning = await MainActor.run {
            !NSRunningApplication.runningApplications(withBundleIdentifier: Self.safariBundleIdentifier)
                .filter { !$0.isTerminated }
                .isEmpty
        }

        if safariRunning {
            let scriptResult = await Self.runOsaScript(
                script: Self.focusOrOpenTabScript,
                arguments: [targetURL.absoluteString, hasQuery ? "1" : "0"]
            )
            if scriptResult.status == 0 {
                return
            }
        }

        await MainActor.run {
            if let safariURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.safariBundleIdentifier) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.open([targetURL], withApplicationAt: safariURL, configuration: config)
            } else {
                NSWorkspace.shared.open(targetURL)
            }
        }
    }

    func readState() async -> YouTubeMusicSafariState {
        let safariRunning = await MainActor.run {
            !NSRunningApplication.runningApplications(withBundleIdentifier: Self.safariBundleIdentifier)
                .filter { !$0.isTerminated }
                .isEmpty
        }
        guard safariRunning else { return .safariNotRunning }

        let result = await Self.runOsaScript(script: Self.readStateAppleScript, arguments: [Self.readStateJavaScript])
        guard result.status == 0 else {
            return YouTubeMusicSafariErrorClassifier.classify(
                status: result.status,
                stdout: result.stdout,
                stderr: result.stderr
            )
        }

        let trimmed = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "NO_TAB" || trimmed.isEmpty {
            return .tabNotOpen
        }
        guard let snapshot = YouTubeMusicPayloadParser.parse(trimmed) else {
            return .failed("Не удалось прочитать состояние вкладки YouTube Music.")
        }
        return .loaded(snapshot)
    }

    func perform(_ action: YouTubeMusicSafariAction) async -> YouTubeMusicSafariActionResult {
        let safariRunning = await MainActor.run {
            !NSRunningApplication.runningApplications(withBundleIdentifier: Self.safariBundleIdentifier)
                .filter { !$0.isTerminated }
                .isEmpty
        }
        guard safariRunning else { return .failed("Safari не запущен.") }

        let js = Self.actionJavaScript(for: action)
        let result = await Self.runOsaScript(script: Self.readStateAppleScript, arguments: [js])
        guard result.status == 0 else {
            switch YouTubeMusicSafariErrorClassifier.classify(
                status: result.status,
                stdout: result.stdout,
                stderr: result.stderr
            ) {
            case .tabNotOpen:
                return .tabNotOpen
            case .automationPermissionRequired:
                return .automationPermissionRequired
            case .javaScriptFromAppleEventsDisabled:
                return .javaScriptFromAppleEventsDisabled
            case .failed(let message):
                return .failed(message)
            default:
                return .failed("Не удалось выполнить команду в Safari.")
            }
        }

        let trimmed = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "NO_TAB" { return .tabNotOpen }
        if trimmed == "OK" { return .performed }
        return .failed("Элемент управления не найден на странице YouTube Music.")
    }

    @MainActor
    private static func findYouTubeMusicSafariWebApp() -> URL? {
        // Check running Safari Web Apps first
        for app in NSWorkspace.shared.runningApplications {
            guard let bundleID = app.bundleIdentifier,
                  bundleID.hasPrefix("com.apple.Safari.WebApp."),
                  let name = app.localizedName?.lowercased(),
                  name.contains("youtube music"),
                  let url = app.bundleURL else {
                continue
            }
            return url
        }

        let userApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        let candidate = userApps.appendingPathComponent("YouTube Music.app")
        if FileManager.default.fileExists(atPath: candidate.path) {
            return candidate
        }
        return nil
    }

    private struct ScriptOutput: Sendable {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    private static func runOsaScript(script: String, arguments: [String]) async -> ScriptOutput {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            let outPipe = Pipe()
            let errPipe = Pipe()
            let inPipe = Pipe()

            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-"] + arguments
            process.standardInput = inPipe
            process.standardOutput = outPipe
            process.standardError = errPipe

            do {
                try process.run()
            } catch {
                return ScriptOutput(status: -1, stdout: "", stderr: error.localizedDescription)
            }

            if let scriptData = script.data(using: .utf8) {
                inPipe.fileHandleForWriting.write(scriptData)
            }
            try? inPipe.fileHandleForWriting.close()

            let deadline = Date().addingTimeInterval(Self.scriptTimeoutSeconds)
            while process.isRunning && Date() < deadline {
                if Task.isCancelled {
                    process.terminate()
                    return ScriptOutput(status: -3, stdout: "", stderr: "Отменено.")
                }
                try? await Task.sleep(for: .milliseconds(30))
            }
            if process.isRunning {
                process.terminate()
                return ScriptOutput(status: -2, stdout: "", stderr: "Превышено время ожидания ответа от Safari.")
            }

            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            return ScriptOutput(
                status: process.terminationStatus,
                stdout: String(decoding: outData.prefix(512_000), as: UTF8.self),
                stderr: String(decoding: errData.prefix(64_000), as: UTF8.self)
            )
        }.value
    }

    private static let focusOrOpenTabScript = """
    on run argv
        set targetURL to item 1 of argv
        set forceNavigate to item 2 of argv
        tell application "Safari"
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set tabURL to URL of t
                        if tabURL starts with "https://music.youtube.com" then
                            if forceNavigate is "1" then
                                set URL of t to targetURL
                            end if
                            set current tab of w to t
                            set index of w to 1
                            activate
                            return "FOCUSED"
                        end if
                    end try
                end repeat
            end repeat
            if (count of windows) = 0 then
                make new document with properties {URL:targetURL}
            else
                tell front window
                    set current tab to (make new tab with properties {URL:targetURL})
                end tell
            end if
            activate
            return "OPENED"
        end tell
    end run
    """

    private static let readStateAppleScript = """
    on run argv
        set jsCode to item 1 of argv
        tell application "Safari"
            repeat with w in windows
                repeat with t in tabs of w
                    try
                        set tabURL to URL of t
                        if tabURL starts with "https://music.youtube.com" then
                            return do JavaScript jsCode in t
                        end if
                    end try
                end repeat
            end repeat
        end tell
        return "NO_TAB"
    end run
    """

    private static let readStateJavaScript = """
    (function() {
      var bar = document.querySelector('ytmusic-player-bar');
      var titleEl = bar ? bar.querySelector('.title.ytmusic-player-bar') : null;
      var bylineEl = bar ? bar.querySelector('.byline.ytmusic-player-bar') : null;
      var mediaMeta = (navigator.mediaSession && navigator.mediaSession.metadata) ? navigator.mediaSession.metadata : null;
      var title = (titleEl && titleEl.textContent ? titleEl.textContent.trim() : '') || (mediaMeta && mediaMeta.title ? mediaMeta.title : '');
      var artist = (bylineEl && bylineEl.textContent ? bylineEl.textContent.trim() : '') || (mediaMeta && mediaMeta.artist ? mediaMeta.artist : '');
      var video = document.querySelector('video');
      var isPlaying = !!(video && !video.paused && !video.ended);
      var likeRenderer = bar ? bar.querySelector('ytmusic-like-button-renderer') : null;
      var likeStatus = likeRenderer ? (likeRenderer.getAttribute('like-status') || 'INDIFFERENT') : 'INDIFFERENT';
      var rows = Array.prototype.slice.call(document.querySelectorAll('ytmusic-player-queue #contents ytmusic-player-queue-item'));
      var limit = 40;
      var queue = [];
      for (var i = 0; i < Math.min(rows.length, limit); i++) {
        var row = rows[i];
        var qTitle = row.querySelector('.song-title');
        var qArtist = row.querySelector('.byline');
        var qDur = row.querySelector('.duration');
        var t = qTitle && qTitle.textContent ? qTitle.textContent.trim() : '';
        if (!t) continue;
        queue.push({
          index: i,
          title: t,
          artist: qArtist && qArtist.textContent ? qArtist.textContent.trim() : '',
          duration: qDur && qDur.textContent ? qDur.textContent.trim() : '',
          selected: row.hasAttribute('selected')
        });
      }
      return JSON.stringify({
        title: title,
        artist: artist,
        isPlaying: isPlaying,
        likeStatus: likeStatus,
        queue: queue,
        truncated: rows.length > limit
      });
    })();
    """

    private static func actionJavaScript(for action: YouTubeMusicSafariAction) -> String {
        switch action {
        case .togglePlayPause:
            return """
            (function() {
              var btn = document.querySelector('#play-pause-button');
              if (btn) { btn.click(); return 'OK'; }
              var video = document.querySelector('video');
              if (video) { if (video.paused) { video.play(); } else { video.pause(); } return 'OK'; }
              return 'MISS';
            })();
            """
        case .ensurePlaying:
            return """
            (function() {
              var video = document.querySelector('video');
              if (video && !video.paused && !video.ended) return 'OK';
              var bar = document.querySelector('ytmusic-player-bar');
              var hasTrack = !!(bar && bar.querySelector('.title.ytmusic-player-bar') && bar.querySelector('.title.ytmusic-player-bar').textContent.trim());
              if (hasTrack) {
                var btn = document.querySelector('#play-pause-button');
                if (btn) { btn.click(); return 'OK'; }
                if (video) { video.play(); return 'OK'; }
              }
              var quickPlay = document.querySelector('ytmusic-responsive-list-item-renderer ytmusic-play-button-renderer, ytmusic-two-row-item-renderer ytmusic-play-button-renderer');
              if (quickPlay) { quickPlay.click(); return 'OK'; }
              var fallbackBtn = document.querySelector('#play-pause-button');
              if (fallbackBtn) { fallbackBtn.click(); return 'OK'; }
              return 'MISS';
            })();
            """
        case .nextTrack:
            return """
            (function() {
              var btn = document.querySelector('.next-button.ytmusic-player-bar');
              if (btn) { btn.click(); return 'OK'; }
              return 'MISS';
            })();
            """
        case .previousTrack:
            return """
            (function() {
              var btn = document.querySelector('.previous-button.ytmusic-player-bar');
              if (btn) { btn.click(); return 'OK'; }
              return 'MISS';
            })();
            """
        case .toggleLike:
            return """
            (function() {
              var btn = document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer #button-shape-like button')
                || document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer .like button')
                || document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer [aria-label*="Like"], ytmusic-player-bar ytmusic-like-button-renderer [aria-label*="Нравится"]');
              if (btn) { btn.click(); return 'OK'; }
              return 'MISS';
            })();
            """
        case .playQueueItem(let index):
            let safeIndex = max(0, index)
            return """
            (function() {
              var rows = document.querySelectorAll('ytmusic-player-queue #contents ytmusic-player-queue-item');
              var row = rows[\(safeIndex)];
              if (!row) return 'MISS';
              var target = row.querySelector('ytmusic-play-button-renderer') || row.querySelector('.left-items') || row;
              target.click();
              return 'OK';
            })();
            """
        }
    }
}
