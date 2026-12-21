import AppKit
import Darwin
import Foundation
import NotchCore

/// Hybrid Google Antigravity / Gemini quota provider.
/// 1. Primary path: official `agy usage --json` CLI subcommand (with `agy -p "/usage" --output-format json` fallback).
/// 2. Fallback path: local Antigravity IDE `language_server_macos` (`GetUserStatus` on `127.0.0.1`) when running.
/// Built-in `agy acp --login` sign-in window is used when authentication is required.
struct GoogleQuotaProvider: QuotaProvider, QuotaProviderAccountManaging, Sendable {
    let id = "google-antigravity"
    let displayName = "Google Antigravity"
    let sourceURL = URL(string: "https://antigravity.google/")

    func loadSnapshot() async -> QuotaSnapshot {
        let now = Date()
        if let cached = await GoogleQuotaGate.shared.cachedSnapshot(at: now) {
            return cached
        }

        do {
            let snapshot = try await fetchHybridSnapshot(now: now)
            await GoogleQuotaGate.shared.recordSuccess(snapshot, at: now)
            return snapshot
        } catch let error as GoogleQuotaError {
            if let stale = await GoogleQuotaGate.shared.staleSnapshot(for: error) {
                return stale
            }
            return error.snapshot(sourceURL: sourceURL)
        } catch {
            return .unavailable(
                providerID: id,
                providerName: displayName,
                sourceURL: sourceURL,
                message: "Не удалось загрузить лимиты Google Antigravity."
            )
        }
    }

    @MainActor
    func beginAuthentication(onUpdate: @escaping @MainActor () -> Void) {
        AgyAuthenticationSession.shared.begin(onUpdate: onUpdate)
    }

    @MainActor
    func switchAccount(onUpdate: @escaping @MainActor () -> Void) {
        AgyAuthenticationSession.shared.switchAccount(onUpdate: onUpdate)
    }

    @MainActor
    func signOut(onUpdate: @escaping @MainActor () -> Void) {
        AgyAuthenticationSession.shared.signOut(onUpdate: onUpdate)
    }

    private func fetchHybridSnapshot(now: Date) async throws -> QuotaSnapshot {
        do {
            return try await AgyQuotaClient.loadSnapshot(
                providerID: id,
                providerName: displayName,
                sourceURL: sourceURL,
                now: now
            )
        } catch let agyError as GoogleQuotaError {
            if let localSnapshot = try? await AntigravityLocalQuotaClient.loadSnapshot(
                providerID: id,
                providerName: displayName,
                sourceURL: sourceURL,
                now: now
            ) {
                return localSnapshot
            }
            if agyError == .authenticationRequired,
               let authError = await GoogleQuotaGate.shared.currentAuthError() {
                throw GoogleQuotaError.authenticationFailed(authError)
            }
            throw agyError
        }
    }
}

actor GoogleQuotaGate {
    static let shared = GoogleQuotaGate()
    static let minimumInterval: TimeInterval = 180

    private var lastSnapshot: QuotaSnapshot?
    private var lastFetchAt: Date?
    private var lastAuthError: String?

    func cachedSnapshot(at date: Date) -> QuotaSnapshot? {
        if let lastFetchAt, let lastSnapshot,
           date.timeIntervalSince(lastFetchAt) < Self.minimumInterval {
            return lastSnapshot
        }
        return nil
    }

    func recordSuccess(_ snapshot: QuotaSnapshot, at date: Date) {
        lastSnapshot = snapshot
        lastFetchAt = date
        lastAuthError = nil
    }

    func invalidateCache() {
        lastFetchAt = nil
    }

    func reset() {
        lastSnapshot = nil
        lastFetchAt = nil
        lastAuthError = nil
    }

    func recordAuthError(_ message: String) {
        lastAuthError = message
    }

    func clearAuthError() {
        lastAuthError = nil
    }

    func currentAuthError() -> String? {
        lastAuthError
    }

    func staleSnapshot(for error: GoogleQuotaError) -> QuotaSnapshot? {
        switch error {
        case .authenticationRequired, .authenticationFailed, .cliUnavailable:
            lastSnapshot = nil
            return nil
        case .serviceUnavailable, .invalidResponse, .noLimits:
            guard let lastSnapshot else { return nil }
            return QuotaSnapshot(
                providerID: lastSnapshot.providerID,
                providerName: lastSnapshot.providerName,
                windows: lastSnapshot.windows,
                connection: .stale,
                updatedAt: lastSnapshot.updatedAt,
                sourceURL: lastSnapshot.sourceURL,
                message: "Показаны последние лимиты: \(error.shortReason)."
            )
        }
    }
}

enum GoogleQuotaError: Error, Equatable {
    case authenticationRequired
    case authenticationFailed(String)
    case cliUnavailable
    case invalidResponse(String? = nil)
    case noLimits
    case serviceUnavailable(String? = nil)

    var shortReason: String {
        switch self {
        case .authenticationRequired:
            "требуется вход"
        case .authenticationFailed(let reason):
            reason
        case .cliUnavailable:
            "agy не найден"
        case .invalidResponse(let detail):
            detail ?? "неизвестный формат ответа"
        case .noLimits:
            "лимиты не найдены"
        case .serviceUnavailable(let detail):
            detail ?? "таймаут или сбой сервиса"
        }
    }

    func snapshot(sourceURL: URL?) -> QuotaSnapshot {
        switch self {
        case .authenticationRequired:
            return .requiresAuthentication(
                providerID: "google-antigravity",
                providerName: "Google Antigravity",
                sourceURL: sourceURL,
                message: "Нажмите «Войти», чтобы авторизовать Google Antigravity (agy)."
            )
        case .authenticationFailed(let reason):
            return .requiresAuthentication(
                providerID: "google-antigravity",
                providerName: "Google Antigravity",
                sourceURL: sourceURL,
                message: "Ошибка входа Google: \(reason)"
            )
        case .cliUnavailable:
            return .unavailable(
                providerID: "google-antigravity",
                providerName: "Google Antigravity",
                sourceURL: sourceURL,
                message: "Не найден agy CLI (установите Gemini.app или Antigravity)."
            )
        case .invalidResponse(let detail):
            return .unavailable(
                providerID: "google-antigravity",
                providerName: "Google Antigravity",
                sourceURL: sourceURL,
                message: detail.map { "Не удалось распознать вывод agy usage: \($0)" }
                    ?? "Не удалось распознать вывод agy usage."
            )
        case .noLimits:
            return .unavailable(
                providerID: "google-antigravity",
                providerName: "Google Antigravity",
                sourceURL: sourceURL,
                message: "В ответе agy usage не найдены активные квоты моделей."
            )
        case .serviceUnavailable(let detail):
            return .unavailable(
                providerID: "google-antigravity",
                providerName: "Google Antigravity",
                sourceURL: sourceURL,
                message: detail ?? "Не удалось получить ответ от Antigravity CLI."
            )
        }
    }
}

// MARK: - Executable Discovery

enum AgyPaths {
    static func cleanEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        for key in Array(env.keys) {
            if key.hasPrefix("ANTIGRAVITY_") || key.hasPrefix("AGY_") || key == "GEMINI_HOME" {
                env.removeValue(forKey: key)
            }
        }
        if env["LANG"] == nil {
            env["LANG"] = "en_US.UTF-8"
        }
        return env
    }

    static func executable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates = [
            "/Applications/Gemini.app/Contents/Helpers/agy",
            "\(home)/Applications/Gemini.app/Contents/Helpers/agy",
            "/Applications/Antigravity.app/Contents/Resources/app/bin/agy",
            "\(home)/.gemini/antigravity/bin/agy",
            "\(home)/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy"
        ]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            candidates += path.split(separator: ":").map { "\($0)/agy" }
        }
        return candidates
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
            .map(URL.init(fileURLWithPath:))
    }
}

// MARK: - Agy Login Window (`agy acp --login`)

@MainActor
private final class AgyAuthenticationSession: NSObject, NSWindowDelegate {
    static let shared = AgyAuthenticationSession()

    private var loginProcess: Process?
    private var stdinPipe: Pipe?
    private var outputCollector: AuthURLCollector?
    private var submitTimeoutTask: Task<Void, Never>?
    private var window: AgyLoginPanel?
    private var authURL: URL?
    private var statusLabel: NSTextField?
    private var codeField: NSTextField?
    private var submitButton: NSButton?
    private var onUpdate: (@MainActor () -> Void)?
    private var isSubmitting = false

    func switchAccount(onUpdate: @escaping @MainActor () -> Void) {
        cleanupWindowAndProcess()
        Task {
            await AgyQuotaClient.logout()
            await GoogleQuotaGate.shared.reset()
            await MainActor.run {
                self.begin(onUpdate: onUpdate)
            }
        }
    }

    func signOut(onUpdate: @escaping @MainActor () -> Void) {
        cleanupWindowAndProcess()
        Task {
            await AgyQuotaClient.logout()
            await GoogleQuotaGate.shared.reset()
            await MainActor.run {
                onUpdate()
            }
        }
    }

    func begin(onUpdate: @escaping @MainActor () -> Void) {
        self.onUpdate = onUpdate
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        guard let executableURL = AgyPaths.executable() else {
            Task {
                await GoogleQuotaGate.shared.recordAuthError("не найден бинарник agy")
                onUpdate()
            }
            return
        }

        let process = Process()
        let stdin = Pipe()
        let stdout = Pipe()
        process.executableURL = executableURL
        process.arguments = ["acp", "--login"]
        process.environment = AgyPaths.cleanEnvironment()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stdout

        let urlCollector = AuthURLCollector()
        stdout.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if let extracted = urlCollector.appendAndExtractURL(data) {
                Task { @MainActor in
                    AgyAuthenticationSession.shared.didReceiveAuthURL(extracted)
                }
            }
        }
        self.outputCollector = urlCollector

        do {
            try process.run()
            self.loginProcess = process
            self.stdinPipe = stdin
            self.isSubmitting = false
            Task { await GoogleQuotaGate.shared.clearAuthError() }
            presentLoginWindow()
        } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            Task {
                await GoogleQuotaGate.shared.recordAuthError(error.localizedDescription)
                onUpdate()
            }
        }
    }

    private func didReceiveAuthURL(_ url: URL) {
        guard authURL == nil else { return }
        authURL = url
        statusLabel?.stringValue = "Браузер открыт. После входа в Google скопируйте код со страницы и вставьте его ниже:"
        NSWorkspace.shared.open(url)
    }

    private func presentLoginWindow() {
        let panel = AgyLoginPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 210),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Вход в Google Antigravity"
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.delegate = self
        panel.center()

        let content = NSView(frame: panel.contentRect(forFrameRect: panel.frame))

        let titleLabel = NSTextField(labelWithString: "Авторизация индивидуального аккаунта Google")
        titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        titleLabel.frame = NSRect(x: 20, y: 166, width: 420, height: 22)
        content.addSubview(titleLabel)

        let status = NSTextField(wrappingLabelWithString: "Запускаю agy acp --login и открываю страницу входа Google…")
        status.font = .systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        status.frame = NSRect(x: 20, y: 118, width: 420, height: 42)
        content.addSubview(status)
        self.statusLabel = status

        let field = NSTextField(frame: NSRect(x: 20, y: 76, width: 420, height: 28))
        field.placeholderString = "Вставьте код авторизации или URL со страницы antigravity.google…"
        field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.target = self
        field.action = #selector(submitCode)
        content.addSubview(field)
        self.codeField = field

        let pasteButton = NSButton(title: "Вставить из буфера", target: self, action: #selector(pasteFromClipboard))
        pasteButton.bezelStyle = .rounded
        pasteButton.frame = NSRect(x: 16, y: 20, width: 155, height: 32)
        content.addSubview(pasteButton)

        let reopenButton = NSButton(title: "Открыть ссылку", target: self, action: #selector(reopenBrowser))
        reopenButton.bezelStyle = .rounded
        reopenButton.frame = NSRect(x: 173, y: 20, width: 125, height: 32)
        content.addSubview(reopenButton)

        let submit = NSButton(title: "Войти", target: self, action: #selector(submitCode))
        submit.bezelStyle = .rounded
        submit.keyEquivalent = "\r"
        submit.frame = NSRect(x: 350, y: 20, width: 94, height: 32)
        content.addSubview(submit)
        self.submitButton = submit

        panel.contentView = content
        self.window = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    @objc private func pasteFromClipboard() {
        if let str = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !str.isEmpty {
            codeField?.stringValue = str
        }
    }

    @objc private func reopenBrowser() {
        if let authURL {
            NSWorkspace.shared.open(authURL)
        }
    }

    @objc private func submitCode() {
        guard !isSubmitting else { return }
        let code = (codeField?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            statusLabel?.textColor = .systemOrange
            statusLabel?.stringValue = "Сначала скопируйте код авторизации из браузера и вставьте его в поле."
            return
        }
        guard let process = loginProcess, let stdin = stdinPipe else {
            cleanupWindowAndProcess()
            return
        }

        isSubmitting = true
        submitButton?.isEnabled = false
        codeField?.isEnabled = false
        statusLabel?.textColor = .secondaryLabelColor
        statusLabel?.stringValue = "Проверяю код авторизации в Antigravity…"

        let payload = Data((code + "\n").utf8)
        let updateCallback = self.onUpdate
        let collector = self.outputCollector

        process.terminationHandler = { terminatedProcess in
            let status = terminatedProcess.terminationStatus
            let detail = collector?.lastErrorLine()
            Task {
                if status == 0 {
                    await GoogleQuotaGate.shared.clearAuthError()
                    await GoogleQuotaGate.shared.invalidateCache()
                    await MainActor.run {
                        AgyAuthenticationSession.shared.finishSuccess(onUpdate: updateCallback)
                    }
                } else {
                    let message = detail ?? "код отклонён или сессия истекла (код \(status))"
                    await GoogleQuotaGate.shared.recordAuthError(message)
                    await MainActor.run {
                        AgyAuthenticationSession.shared.finishFailure(message: message, onUpdate: updateCallback)
                    }
                }
            }
        }

        try? stdin.fileHandleForWriting.write(contentsOf: payload)
        try? stdin.fileHandleForWriting.close()

        submitTimeoutTask?.cancel()
        submitTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled, let self, self.isSubmitting else { return }
            if let running = self.loginProcess, running.isRunning {
                running.terminate()
            }
        }
    }

    private func finishSuccess(onUpdate: (@MainActor () -> Void)?) {
        submitTimeoutTask?.cancel()
        submitTimeoutTask = nil
        cleanupWindowAndProcess()
        onUpdate?()
    }

    private func finishFailure(message: String, onUpdate: (@MainActor () -> Void)?) {
        submitTimeoutTask?.cancel()
        submitTimeoutTask = nil
        isSubmitting = false
        cleanupWindowAndProcess()
        onUpdate?()
    }

    func windowWillClose(_ notification: Notification) {
        let callback = onUpdate
        window = nil
        cleanupProcessOnly()
        callback?()
    }

    private func cleanupWindowAndProcess() {
        let currentWindow = window
        window = nil
        currentWindow?.delegate = nil
        currentWindow?.close()
        cleanupProcessOnly()
    }

    private func cleanupProcessOnly() {
        submitTimeoutTask?.cancel()
        submitTimeoutTask = nil
        outputCollector = nil
        authURL = nil
        statusLabel = nil
        codeField = nil
        submitButton = nil
        isSubmitting = false
        loginProcess?.terminationHandler = nil
        if let stdout = loginProcess?.standardOutput as? Pipe {
            stdout.fileHandleForReading.readabilityHandler = nil
        }
        try? stdinPipe?.fileHandleForWriting.close()
        if let process = loginProcess, process.isRunning {
            process.terminate()
        }
        loginProcess = nil
        stdinPipe = nil
    }
}

private final class AgyLoginPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
           let editor = firstResponder as? NSTextView, editor.isFieldEditor {
            switch event.keyCode {
            case 0: editor.selectAll(nil)
            case 8: editor.copy(nil)
            case 9: editor.paste(nil)
            case 7: editor.cut(nil)
            default: return super.performKeyEquivalent(with: event)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class AuthURLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = ""
    private var emitted = false

    func appendAndExtractURL(_ data: Data) -> URL? {
        lock.lock()
        defer { lock.unlock() }
        guard let chunk = String(data: data, encoding: .utf8) else { return nil }
        if buffer.count < 32_768 {
            buffer += chunk
        }
        guard !emitted,
              let range = buffer.range(
                  of: #"https://accounts\.google\.com/\S+"#,
                  options: .regularExpression
              ) else {
            return nil
        }
        let candidate = String(buffer[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard candidate.contains("state="), let url = URL(string: candidate) else {
            return nil
        }
        emitted = true
        return url
    }

    func lastErrorLine() -> String? {
        lock.lock()
        defer { lock.unlock() }
        let lines = buffer.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return lines.last { line in
            let lower = line.lowercased()
            return lower.contains("couldn't log in") || lower.contains("error") || lower.contains("failed") || lower.contains("cancelled")
        }
    }
}

// MARK: - Agy CLI `usage` Client

enum AgyQuotaClient {
    struct CommandOutput: Sendable {
        let stdout: Data
        let stderr: Data
        let exitCode: Int32
    }

    static func loadSnapshot(
        providerID: String,
        providerName: String,
        sourceURL: URL?,
        now: Date
    ) async throws -> QuotaSnapshot {
        guard let executableURL = AgyPaths.executable() else {
            throw GoogleQuotaError.cliUnavailable
        }

        let result = try await Task.detached(priority: .utility) {
            do {
                let windows = try fetchWindows(executableURL: executableURL, now: now)
                let email = currentAccountEmail(executableURL: executableURL)
                return (windows, email)
            } catch let error as GoogleQuotaError {
                if case .serviceUnavailable(let detail) = error,
                   let email = currentAccountEmail(executableURL: executableURL) {
                    let message = detail.map { "\(email) · \($0)" } ?? email
                    throw GoogleQuotaError.serviceUnavailable(message)
                }
                throw error
            }
        }.value

        let windows = result.0
        guard !windows.isEmpty else {
            throw GoogleQuotaError.noLimits
        }

        let statusMessage = result.1.map { "Antigravity CLI · \($0)" } ?? "Antigravity CLI (agy usage)"
        return QuotaSnapshot(
            providerID: providerID,
            providerName: providerName,
            windows: windows,
            connection: .live,
            updatedAt: now,
            sourceURL: sourceURL,
            message: statusMessage
        )
    }

    static func logout() async {
        guard let executableURL = AgyPaths.executable() else { return }
        await Task.detached(priority: .utility) {
            _ = try? runUsageCommand(
                executableURL: executableURL,
                arguments: ["logout"],
                timeout: 10
            )
        }.value
    }

    static func currentAccountEmail(executableURL: URL) -> String? {
        guard let output = try? runUsageCommand(
            executableURL: executableURL,
            arguments: ["login", "--status"],
            timeout: 4
        ), output.exitCode == 0 else {
            return nil
        }
        let text = String(decoding: output.stdout, as: UTF8.self)
            + "\n"
            + String(decoding: output.stderr, as: UTF8.self)
        return parseAccountEmail(from: text)
    }

    static func parseAccountEmail(from text: String) -> String? {
        let stripped = AgyUsageParser.stripANSI(text)
        guard let range = stripped.range(
            of: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#,
            options: .regularExpression
        ) else {
            return nil
        }
        return String(stripped[range])
    }

    private static func fetchWindows(executableURL: URL, now: Date) throws -> [QuotaWindow] {
        let primary = try runUsageCommand(
            executableURL: executableURL,
            arguments: ["usage", "--json"],
            timeout: 12
        )

        if primary.exitCode == 0 {
            return try parseCommandOutput(primary.stdout, now: now)
        }

        if isUnsupportedUsageSubcommand(stdout: primary.stdout, stderr: primary.stderr) {
            let fallback = try runUsageCommand(
                executableURL: executableURL,
                arguments: ["-p", "/usage", "--output-format", "json"],
                timeout: 14
            )
            if fallback.exitCode == 0 {
                return try parseCommandOutput(fallback.stdout, now: now)
            }
            throw classifyFailure(stdout: fallback.stdout, stderr: fallback.stderr, exitCode: fallback.exitCode)
        }

        throw classifyFailure(stdout: primary.stdout, stderr: primary.stderr, exitCode: primary.exitCode)
    }

    static func parseCommandOutput(_ data: Data, now: Date = Date()) throws -> [QuotaWindow] {
        do {
            let jsonWindows = try AgyUsageParser.parseJSONWindows(from: data, now: now)
            if !jsonWindows.isEmpty {
                return jsonWindows
            }
            throw GoogleQuotaError.noLimits
        } catch let error as GoogleQuotaError {
            switch error {
            case .authenticationRequired, .noLimits, .serviceUnavailable:
                throw error
            case .invalidResponse, .authenticationFailed, .cliUnavailable:
                break
            }
        } catch {
            // Fall through to plain-text parser if stdout is not JSON.
        }

        let text = String(decoding: data, as: UTF8.self)
        if containsAuthError(text) {
            throw GoogleQuotaError.authenticationRequired
        }
        let textWindows = try AgyUsageParser.parseWindows(from: text, now: now)
        guard !textWindows.isEmpty else {
            throw GoogleQuotaError.invalidResponse(extractErrorDetail(from: text))
        }
        return textWindows
    }

    static func classifyFailure(stdout: Data, stderr: Data, exitCode: Int32? = nil) -> GoogleQuotaError {
        let stderrText = String(decoding: stderr, as: UTF8.self)
        let stdoutText = String(decoding: stdout, as: UTF8.self)
        let combined = [stderrText, stdoutText].joined(separator: "\n")

        if containsAuthError(combined) {
            return .authenticationRequired
        }
        if let detail = extractErrorDetail(from: stderrText) ?? extractErrorDetail(from: stdoutText) {
            return .serviceUnavailable(detail)
        }
        if let exitCode {
            return .serviceUnavailable("agy usage завершился с кодом \(exitCode).")
        }
        return .serviceUnavailable()
    }

    static func extractErrorDetail(from raw: String) -> String? {
        let stripped = AgyUsageParser.stripANSI(raw)
        let lines = stripped
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard var line = lines.first(where: { $0.lowercased().hasPrefix("error:") }) ?? lines.first else {
            return nil
        }

        if line.lowercased().hasPrefix("error:") {
            line = String(line.dropFirst("error:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !line.isEmpty else { return nil }
        if line.count > 220 {
            line = String(line.prefix(219)) + "…"
        }
        return line
    }

    static func containsAuthError(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("please sign in")
            || lower.contains("not signed in")
            || lower.contains("not logged in")
            || lower.contains("authentication required")
            || lower.contains("select login method")
            || lower.contains("login required")
            || lower.contains("unauthenticated")
            || lower.contains("no credentials")
            || lower.contains("run agy login")
            || lower.contains("run 'agy login'")
            || lower.contains("please visit the url to log in")
            || lower.contains("open this link in a browser to log in")
    }

    static func isUnsupportedUsageSubcommand(stdout: Data, stderr: Data) -> Bool {
        let combined = (
            String(decoding: stdout, as: UTF8.self) + "\n" + String(decoding: stderr, as: UTF8.self)
        ).lowercased()
        return combined.contains("unknown command")
            || combined.contains("unknown subcommand")
            || combined.contains("unrecognized command")
            || combined.contains("flag provided but not defined")
    }

    private static func runUsageCommand(
        executableURL: URL,
        arguments: [String],
        timeout: TimeInterval
    ) throws -> CommandOutput {
        let process = Process()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.executableURL = executableURL
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = AgyPaths.cleanEnvironment()
        env["NO_COLOR"] = "1"
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdoutBuffer = LockedDataBox()
        let stderrBuffer = LockedDataBox()
        let readGroup = DispatchGroup()
        let exitSemaphore = DispatchSemaphore(value: 0)

        process.terminationHandler = { _ in
            exitSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
            throw GoogleQuotaError.serviceUnavailable("Не удалось запустить agy: \(error.localizedDescription)")
        }

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            stdoutBuffer.set(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            stderrBuffer.set(stderrPipe.fileHandleForReading.readDataToEndOfFile())
            readGroup.leave()
        }

        let waitResult = exitSemaphore.wait(timeout: .now() + timeout)
        if waitResult == .timedOut {
            if process.isRunning {
                process.terminate()
                if exitSemaphore.wait(timeout: .now() + 0.5) == .timedOut, process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
            _ = readGroup.wait(timeout: .now() + 0.5)
            throw GoogleQuotaError.serviceUnavailable("Превышено время ожидания ответа agy usage.")
        }

        _ = readGroup.wait(timeout: .now() + 1.0)
        return CommandOutput(
            stdout: stdoutBuffer.get(),
            stderr: stderrBuffer.get(),
            exitCode: process.terminationStatus
        )
    }
}

private final class LockedDataBox: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func set(_ newData: Data) {
        lock.lock()
        data = newData
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

// MARK: - `agy usage` JSON & Text Parser

enum AgyUsageParser {
    private enum ModelGroup {
        case gemini
        case partner
    }

    private struct JSONEnvelope: Decodable {
        struct CommandPayload: Decodable {
            let status: String?
            let error: String?
            let message: String?
            let data: UsageData?
        }

        struct UsageData: Decodable {
            let groups: [UsageGroup]?
        }

        struct UsageGroup: Decodable {
            let id: String?
            let name: String?
            let title: String?
            let label: String?
            let models: [String]?
            let buckets: [UsageBucket]?
            let quotaBuckets: [UsageBucket]?
            let windows: [UsageBucket]?

            enum CodingKeys: String, CodingKey {
                case id, name, title, label, models, buckets, windows
                case quotaBuckets = "quota_buckets"
            }

            var resolvedBuckets: [UsageBucket] {
                buckets ?? quotaBuckets ?? windows ?? []
            }
        }

        struct UsageBucket: Decodable {
            let id: String?
            let name: String?
            let title: String?
            let label: String?
            let window: String?
            let windowType: String?
            let remainingFraction: Double?
            let remainingFractionCamel: Double?
            let remainingPercent: Double?
            let remainingPercentCamel: Double?
            let remaining: Double?
            let limit: Double?
            let resetTime: String?
            let resetTimeCamel: String?
            let refreshesAt: String?
            let refreshesAtCamel: String?
            let resetIn: String?
            let refreshesIn: String?

            enum CodingKeys: String, CodingKey {
                case id, name, title, label, window, remaining, limit
                case windowType = "window_type"
                case remainingFraction = "remaining_fraction"
                case remainingFractionCamel = "remainingFraction"
                case remainingPercent = "remaining_percent"
                case remainingPercentCamel = "remainingPercent"
                case resetTime = "reset_time"
                case resetTimeCamel = "resetTime"
                case refreshesAt = "refreshes_at"
                case refreshesAtCamel = "refreshesAt"
                case resetIn = "reset_in"
                case refreshesIn = "refreshes_in"
            }

            var resolvedRemainingPercent: Double? {
                if let fraction = remainingFraction ?? remainingFractionCamel {
                    return fraction * 100
                }
                if let percent = remainingPercent ?? remainingPercentCamel {
                    return percent
                }
                if let remaining, let limit, limit > 0 {
                    return (remaining / limit) * 100
                }
                return nil
            }

            func resolvedResetAt(now: Date) -> Date? {
                let isoCandidates = [resetTime, resetTimeCamel, refreshesAt, refreshesAtCamel]
                for raw in isoCandidates {
                    if let parsed = GoogleQuotaMapper.parseISO8601(raw),
                       parsed.timeIntervalSince1970 > 0 {
                        return parsed
                    }
                }
                let relativeCandidates = [resetIn, refreshesIn]
                for raw in relativeCandidates {
                    if let raw, let parsed = AgyUsageParser.parseRelativeReset(from: "resets in \(raw)", now: now) {
                        return parsed
                    }
                }
                return nil
            }
        }

        let status: String?
        let error: String?
        let message: String?
        let command: CommandPayload?
        let data: UsageData?
        let groups: [UsageGroup]?

        var resolvedGroups: [UsageGroup]? {
            command?.data?.groups ?? data?.groups ?? groups
        }

        var errorText: String? {
            let candidates = [command?.error, error, command?.message, message]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return candidates.first
        }

        var isErrorStatus: Bool {
            command?.status?.lowercased() == "error" || status?.lowercased() == "error"
        }
    }

    static func parseJSONWindows(from data: Data, now: Date = Date()) throws -> [QuotaWindow] {
        let trimmed = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GoogleQuotaError.invalidResponse("пустой ответ")
        }

        let envelope = try JSONDecoder().decode(JSONEnvelope.self, from: Data(trimmed.utf8))

        if envelope.isErrorStatus {
            if let errorText = envelope.errorText, AgyQuotaClient.containsAuthError(errorText) {
                throw GoogleQuotaError.authenticationRequired
            }
            throw GoogleQuotaError.serviceUnavailable(envelope.errorText.flatMap(AgyQuotaClient.extractErrorDetail(from:)))
        }

        if let errorText = envelope.errorText,
           envelope.resolvedGroups == nil,
           AgyQuotaClient.containsAuthError(errorText) {
            throw GoogleQuotaError.authenticationRequired
        }

        guard let groups = envelope.resolvedGroups else {
            throw GoogleQuotaError.invalidResponse()
        }

        var resultsByID: [String: QuotaWindow] = [:]
        for group in groups {
            let groupKind = detectModelGroup(group: group)
            for bucket in group.resolvedBuckets {
                guard let percent = bucket.resolvedRemainingPercent else { continue }
                guard let windowKind = detectBucketWindowKind(bucket: bucket) else { continue }
                let effectiveGroup = detectModelGroup(group: group, bucket: bucket, fallback: groupKind)
                let resetAt = bucket.resolvedResetAt(now: now)
                recordWindow(
                    group: effectiveGroup,
                    kind: windowKind,
                    percent: percent,
                    resetAt: resetAt,
                    into: &resultsByID
                )
            }
        }

        let windows = finalizeWindows(from: resultsByID)
        guard !windows.isEmpty else {
            throw GoogleQuotaError.noLimits
        }
        return windows
    }

    private static func detectModelGroup(
        group: JSONEnvelope.UsageGroup,
        bucket: JSONEnvelope.UsageBucket? = nil,
        fallback: ModelGroup = .gemini
    ) -> ModelGroup {
        let groupText = [group.name, group.title, group.label, group.id]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
        let modelsText = (group.models ?? []).joined(separator: " ").lowercased()
        let bucketText = [bucket?.id, bucket?.name, bucket?.label]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()

        if groupText.contains("gemini") || modelsText.contains("gemini") {
            return .gemini
        }
        if groupText.contains("claude")
            || groupText.contains("gpt")
            || groupText.contains("partner")
            || groupText.contains("3p")
            || groupText.contains("third")
            || modelsText.contains("claude")
            || modelsText.contains("gpt")
            || bucketText.contains("3p")
            || bucketText.contains("partner")
            || bucketText.contains("claude")
            || bucketText.contains("gpt") {
            return .partner
        }
        return fallback
    }

    private static func detectBucketWindowKind(bucket: JSONEnvelope.UsageBucket) -> String? {
        let combined = [bucket.window, bucket.windowType, bucket.id, bucket.name, bucket.label, bucket.title]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()

        if combined.contains("5h")
            || combined.contains("5hr")
            || combined.contains("five hour")
            || combined.contains("five_hour")
            || combined.contains("five-hour")
            || combined.contains("5 hour")
            || combined.contains("5-hour") {
            return "5h"
        }
        if combined.contains("7d")
            || combined.contains("weekly")
            || combined.contains("week")
            || combined.contains("seven day")
            || combined.contains("seven_day")
            || combined.contains("seven-day")
            || combined.contains("7 day")
            || combined.contains("7-day") {
            return "7d"
        }
        return nil
    }

    private static func finalizeWindows(from resultsByID: [String: QuotaWindow]) -> [QuotaWindow] {
        // Show Gemini's primary 5h and 7d windows cleanly (matching Codex/Claude mini-rings).
        let results = Array(resultsByID.values)
        let geminiWindows = results.filter { $0.id == "google-5h" || $0.id == "google-7d" }
        let selected = geminiWindows.isEmpty ? results : geminiWindows
        let priority = ["google-5h": 0, "google-7d": 1, "google-partner-5h": 2, "google-partner-7d": 3]
        return selected.sorted { (priority[$0.id] ?? 99) < (priority[$1.id] ?? 99) }
    }

    static func stripANSI(_ raw: String) -> String {
        var out = ""
        out.reserveCapacity(raw.count)
        var i = raw.startIndex
        while i < raw.endIndex {
            let ch = raw[i]
            if ch == "\u{1B}" {
                let next = raw.index(after: i)
                guard next < raw.endIndex else { break }
                let marker = raw[next]
                if marker == "[" {
                    var j = raw.index(after: next)
                    while j < raw.endIndex {
                        let c = raw[j]
                        if c.isASCII, let scalar = c.unicodeScalars.first,
                           (0x40...0x7E).contains(scalar.value) {
                            if c == "C" { out.append(" ") }
                            i = raw.index(after: j)
                            break
                        }
                        j = raw.index(after: j)
                    }
                    if j >= raw.endIndex { break }
                } else if marker == "]" {
                    var j = raw.index(after: next)
                    while j < raw.endIndex {
                        if raw[j] == "\u{07}" {
                            i = raw.index(after: j)
                            break
                        }
                        if raw[j] == "\u{1B}" {
                            let afterEsc = raw.index(after: j)
                            i = afterEsc < raw.endIndex ? raw.index(after: afterEsc) : raw.endIndex
                            break
                        }
                        j = raw.index(after: j)
                    }
                    if j >= raw.endIndex { break }
                } else {
                    i = raw.index(after: next)
                }
            } else if ch == "\r\n" {
                out.append("\n")
                i = raw.index(after: i)
            } else if ch == "\r" {
                i = raw.index(after: i)
            } else {
                out.append(ch)
                i = raw.index(after: i)
            }
        }
        return out
    }

    static func parseWindows(from rawText: String, now: Date = Date()) throws -> [QuotaWindow] {
        let stripped = stripANSI(rawText)
        let relevantText: String
        if let firstGeminiRange = stripped.range(of: "GEMINI MODELS", options: [.caseInsensitive]) {
            relevantText = String(stripped[firstGeminiRange.lowerBound...])
        } else {
            relevantText = stripped
        }

        let lines = relevantText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var currentGroup: ModelGroup = .gemini
        var pendingWindowKind: String?
        var resultsByID: [String: QuotaWindow] = [:]

        for index in lines.indices {
            let line = lines[index]
            let upper = line.uppercased()

            if upper.contains("GEMINI MODELS") {
                currentGroup = .gemini
                pendingWindowKind = nil
                continue
            }
            if upper.contains("CLAUDE") && upper.contains("MODELS")
                || upper.contains("PARTNER MODELS")
                || (upper.hasSuffix("MODELS") && !upper.contains("GEMINI") && !upper.contains("WITHIN THIS GROUP")) {
                currentGroup = .partner
                pendingWindowKind = nil
                continue
            }

            if let kind = detectWindowKind(in: line) {
                pendingWindowKind = kind
                if let percent = extractPercentage(from: line) {
                    let reset = (index + 1 < lines.count) ? parseRelativeReset(from: lines[index + 1], now: now) : nil
                    recordWindow(group: currentGroup, kind: kind, percent: percent, resetAt: reset, into: &resultsByID)
                    pendingWindowKind = nil
                }
                continue
            }

            if let kind = pendingWindowKind, let percent = extractPercentage(from: line) {
                var reset: Date?
                if let sameLineReset = parseRelativeReset(from: line, now: now) {
                    reset = sameLineReset
                } else if index + 1 < lines.count {
                    reset = parseRelativeReset(from: lines[index + 1], now: now)
                }
                recordWindow(group: currentGroup, kind: kind, percent: percent, resetAt: reset, into: &resultsByID)
                pendingWindowKind = nil
            }
        }

        return finalizeWindows(from: resultsByID)
    }

    private static func recordWindow(
        group: ModelGroup,
        kind: String,
        percent: Double,
        resetAt: Date?,
        into resultsByID: inout [String: QuotaWindow]
    ) {
        let id: String
        let label: String
        switch group {
        case .gemini:
            id = "google-\(kind)"
            label = kind
        case .partner:
            id = "google-partner-\(kind)"
            label = "Partner · \(kind)"
        }
        let clamped = min(max(percent, 0), 100)
        let rounded = (clamped * 10).rounded() / 10
        let effectiveResetAt = resetAt ?? resultsByID[id]?.resetAt
        resultsByID[id] = QuotaWindow(
            id: id,
            label: label,
            limit: 100,
            remaining: rounded,
            resetAt: effectiveResetAt,
            unit: .percentage
        )
    }

    private static func detectWindowKind(in line: String) -> String? {
        let lower = line.lowercased()
        guard lower.contains("limit") else { return nil }
        if lower.contains("five hour") || lower.contains("5 hour") || lower.contains("5-hour") || lower.contains("5h") {
            return "5h"
        }
        if lower.contains("weekly") || lower.contains("seven day") || lower.contains("7 day") || lower.contains("7-day") || lower.contains("7d") {
            return "7d"
        }
        return nil
    }

    static func extractPercentage(from line: String) -> Double? {
        guard let range = line.range(
            of: #"([0-9]{1,3}(?:\.[0-9]+)?)%"#,
            options: .regularExpression
        ) else {
            return nil
        }
        let numberPart = line[range].dropLast()
        return Double(numberPart)
    }

    static func parseRelativeReset(from line: String, now: Date) -> Date? {
        let lower = line.lowercased()
        guard lower.contains("reset") || lower.contains("refresh") else { return nil }

        var totalSeconds: TimeInterval = 0
        var matched = false

        let patterns: [(String, TimeInterval)] = [
            (#"(\d+)\s*d(?:ays?)?"#, 86_400),
            (#"(\d+)\s*h(?:ours?|rs?)?"#, 3_600),
            (#"(\d+)\s*m(?:in(?:ute)?s?)?"#, 60)
        ]

        for (pattern, unitSeconds) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let nsRange = NSRange(lower.startIndex..<lower.endIndex, in: lower)
            if let match = regex.firstMatch(in: lower, range: nsRange),
               let valRange = Range(match.range(at: 1), in: lower),
               let value = Double(lower[valRange]) {
                totalSeconds += value * unitSeconds
                matched = true
            }
        }

        return matched && totalSeconds > 0 ? now.addingTimeInterval(totalSeconds) : nil
    }
}

// MARK: - Local Antigravity Language Server (`GetUserStatus`)

enum AntigravityLocalQuotaClient {
    struct ServerTarget: Equatable, Sendable {
        let pid: Int
        let csrfToken: String
        let ports: [Int]
    }

    static func loadSnapshot(
        providerID: String,
        providerName: String,
        sourceURL: URL?,
        now: Date
    ) async throws -> QuotaSnapshot {
        let target = try await Task.detached(priority: .utility) {
            try discoverServerTarget()
        }.value

        let body = try JSONSerialization.data(withJSONObject: [
            "metadata": [
                "ideName": "antigravity",
                "extensionName": "antigravity",
                "locale": "en"
            ]
        ])

        for port in target.ports {
            for scheme in ["https", "http"] {
                guard let url = URL(
                    string: "\(scheme)://127.0.0.1:\(port)/exa.language_server_pb.LanguageServerService/GetUserStatus"
                ) else { continue }

                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.timeoutInterval = 4
                request.httpBody = body
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue(target.csrfToken, forHTTPHeaderField: "X-Codeium-Csrf-Token")
                request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")

                guard let (data, response) = try? await loopbackSession.data(for: request),
                      let http = response as? HTTPURLResponse,
                      http.statusCode == 200 else {
                    continue
                }

                let windows = try GoogleQuotaMapper.windows(fromLocalUserStatusData: data)
                guard !windows.isEmpty else { throw GoogleQuotaError.noLimits }

                return QuotaSnapshot(
                    providerID: providerID,
                    providerName: providerName,
                    windows: windows,
                    connection: .live,
                    updatedAt: now,
                    sourceURL: sourceURL,
                    message: "Локальный Antigravity language server"
                )
            }
        }

        throw GoogleQuotaError.serviceUnavailable()
    }

    private static let loopbackSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        return URLSession(
            configuration: config,
            delegate: LoopbackSelfSignedDelegate(),
            delegateQueue: nil
        )
    }()

    static func discoverServerTarget() throws -> ServerTarget {
        let psOutput = runCommand("/bin/ps", arguments: ["-axo", "pid=,command="])
        guard let parsed = parseServerProcess(from: psOutput) else {
            throw GoogleQuotaError.serviceUnavailable()
        }

        var ports = parsed.ports
        let lsofOutput = runCommand(
            "/usr/sbin/lsof",
            arguments: ["-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-p", String(parsed.pid)]
        )
        for port in parseListeningPorts(from: lsofOutput) where !ports.contains(port) {
            ports.append(port)
        }

        guard !ports.isEmpty else {
            throw GoogleQuotaError.serviceUnavailable()
        }

        return ServerTarget(pid: parsed.pid, csrfToken: parsed.csrfToken, ports: ports)
    }

    static func parseServerProcess(from psOutput: String) -> (pid: Int, csrfToken: String, ports: [Int])? {
        for rawLine in psOutput.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.contains("language_server_macos") || line.contains("language_server") else {
                continue
            }
            guard let csrfToken = extractFlagValue("--csrf_token", from: line)
                ?? extractFlagValue("--csrf-token", from: line),
                  !csrfToken.isEmpty else {
                continue
            }
            let scanner = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard let pidToken = scanner.first, let pid = Int(pidToken) else {
                continue
            }
            var ports: [Int] = []
            for flag in ["--extension_server_port", "--server_port", "--port"] {
                if let rawPort = extractFlagValue(flag, from: line),
                   let port = Int(rawPort),
                   port > 0,
                   !ports.contains(port) {
                    ports.append(port)
                }
            }
            return (pid: pid, csrfToken: csrfToken, ports: ports)
        }
        return nil
    }

    static func parseListeningPorts(from lsofOutput: String) -> [Int] {
        var ports: [Int] = []
        for line in lsofOutput.split(whereSeparator: \.isNewline) {
            guard line.contains("LISTEN") else { continue }
            for token in line.split(whereSeparator: \.isWhitespace) {
                guard let colonIndex = token.lastIndex(of: ":") else { continue }
                let afterColon = token[token.index(after: colonIndex)...]
                if let port = Int(afterColon), port > 0, !ports.contains(port) {
                    ports.append(port)
                }
            }
        }
        return ports
    }

    private static func extractFlagValue(_ flag: String, from line: String) -> String? {
        let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        for (index, token) in tokens.enumerated() {
            if token.hasPrefix("\(flag)=") {
                return String(token.dropFirst(flag.count + 1))
            }
            if token == flag, index + 1 < tokens.count {
                return tokens[index + 1]
            }
        }
        return nil
    }

    private static func runCommand(_ path: String, arguments: [String]) -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0, data.count <= 1_000_000 else { return "" }
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}

private final class LoopbackSelfSignedDelegate: NSObject, URLSessionDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let host = challenge.protectionSpace.host
        guard (host == "127.0.0.1" || host == "localhost"),
              challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

// MARK: - Local Server Mapping

enum GoogleQuotaMapper {
    private struct LocalUserStatusResponse: Decodable {
        struct UserStatus: Decodable {
            struct CascadeModelConfigData: Decodable {
                let clientModelConfigs: [ModelConfig]?
            }
            let cascadeModelConfigData: CascadeModelConfigData?
        }
        let userStatus: UserStatus?
    }

    private struct ModelConfig: Decodable {
        let label: String?
        let modelOrAlias: ModelOrAlias?
        let quotaInfo: QuotaInfo?
    }

    private struct ModelOrAlias: Decodable {
        let model: String?
    }

    private struct QuotaInfo: Decodable {
        let remainingFraction: Double?
        let resetTime: String?
    }

    struct RawModelQuota: Sendable {
        let identifier: String
        let label: String
        let remainingFraction: Double
        let resetAt: Date?
    }

    static func windows(fromLocalUserStatusData data: Data) throws -> [QuotaWindow] {
        let decoded = try JSONDecoder().decode(LocalUserStatusResponse.self, from: data)
        let configs = decoded.userStatus?.cascadeModelConfigData?.clientModelConfigs ?? []
        let raw = configs.compactMap { config -> RawModelQuota? in
            guard let fraction = config.quotaInfo?.remainingFraction else { return nil }
            let identifier = config.modelOrAlias?.model ?? config.label ?? ""
            let label = config.label ?? identifier
            guard !label.isEmpty else { return nil }
            return RawModelQuota(
                identifier: identifier,
                label: label,
                remainingFraction: fraction,
                resetAt: parseISO8601(config.quotaInfo?.resetTime)
            )
        }
        return aggregateWindows(from: raw)
    }

    static func aggregateWindows(from items: [RawModelQuota]) -> [QuotaWindow] {
        guard !items.isEmpty else { return [] }

        var pro: [RawModelQuota] = []
        var flash: [RawModelQuota] = []
        var partner: [RawModelQuota] = []

        for item in items {
            let key = (item.identifier + " " + item.label).lowercased()
            if key.contains("gemini") && key.contains("flash") {
                flash.append(item)
            } else if key.contains("gemini") && key.contains("pro") {
                pro.append(item)
            } else if key.contains("claude") || key.contains("gpt") {
                partner.append(item)
            }
        }

        var windows: [QuotaWindow] = []
        if let proWindow = makeBucketWindow(id: "google-gemini-pro", label: "Pro", items: pro) {
            windows.append(proWindow)
        }
        if let flashWindow = makeBucketWindow(id: "google-gemini-flash", label: "Flash", items: flash) {
            windows.append(flashWindow)
        }
        if let partnerWindow = makeBucketWindow(id: "google-antigravity-partner", label: "Partner", items: partner) {
            windows.append(partnerWindow)
        }

        if !windows.isEmpty {
            return windows
        }

        return items.prefix(3).enumerated().map { index, item in
            let clamped = min(max(item.remainingFraction, 0), 1)
            return QuotaWindow(
                id: "google-model-\(index)",
                label: item.label,
                limit: 100,
                remaining: (clamped * 100).rounded(),
                resetAt: item.resetAt,
                unit: .percentage
            )
        }
    }

    private static func makeBucketWindow(
        id: String,
        label: String,
        items: [RawModelQuota]
    ) -> QuotaWindow? {
        guard !items.isEmpty else { return nil }
        let minFraction = items.map(\.remainingFraction).min() ?? 0
        let clamped = min(max(minFraction, 0), 1)
        let earliestReset = items.compactMap(\.resetAt).min()
        return QuotaWindow(
            id: id,
            label: label,
            limit: 100,
            remaining: (clamped * 100).rounded(),
            resetAt: earliestReset,
            unit: .percentage
        )
    }

    static func parseISO8601(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: string)
    }
}
