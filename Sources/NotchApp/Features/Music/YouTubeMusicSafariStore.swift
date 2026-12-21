import Combine
import Foundation

@MainActor
final class YouTubeMusicSafariStore: ObservableObject {
    private static let controlEnabledKey = "music.youtube.safariControlEnabled.v1"

    @Published var isControlEnabled: Bool {
        didSet {
            guard oldValue != isControlEnabled else { return }
            defaults.set(isControlEnabled, forKey: Self.controlEnabledKey)
            statusMessage = nil
            if isControlEnabled {
                if isAnyActive {
                    startPollingAndRefresh()
                }
            } else {
                stopTasks()
                state = .idle
            }
        }
    }

    @Published private(set) var state: YouTubeMusicSafariState = .idle
    @Published private(set) var isBusy = false
    @Published private(set) var statusMessage: String?

    private let bridge: any YouTubeMusicSafariControlling
    private let defaults: UserDefaults
    private let pollNanoseconds: UInt64
    private var notchActive = false
    private var dockDetailsActive = false
    private var isAnyActive: Bool { notchActive || dockDetailsActive }
    private var generation: UInt64 = 0
    private var task: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?

    init(
        bridge: any YouTubeMusicSafariControlling = YouTubeMusicSafariBridge(),
        defaults: UserDefaults = .standard,
        pollNanoseconds: UInt64 = 5_000_000_000
    ) {
        self.bridge = bridge
        self.defaults = defaults
        self.pollNanoseconds = pollNanoseconds
        self.isControlEnabled = defaults.bool(forKey: Self.controlEnabledKey)
    }

    deinit {
        task?.cancel()
        pollTask?.cancel()
    }

    func setActive(_ value: Bool) {
        guard notchActive != value else { return }
        notchActive = value
        syncActivity()
    }

    func setDockDetailsActive(_ value: Bool) {
        guard dockDetailsActive != value else { return }
        dockDetailsActive = value
        syncActivity()
    }

    private func syncActivity() {
        if isAnyActive {
            if isControlEnabled && pollTask == nil {
                startPollingAndRefresh()
            }
        } else {
            stopTasks()
            state = .idle
            statusMessage = nil
        }
    }

    func openYouTubeMusic(query: String? = nil) {
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedQuery = (trimmed?.isEmpty == false) ? trimmed : nil
        Task { [weak self, bridge] in
            await bridge.openOrFocus(query: normalizedQuery)
            guard let self, self.isAnyActive, self.isControlEnabled else { return }
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            self.refresh()
        }
    }

    func openAndPlay() {
        Task { [weak self, bridge] in
            guard let self else { return }
            if self.isControlEnabled {
                let directResult = await bridge.perform(.ensurePlaying)
                if directResult == .performed {
                    if self.isAnyActive {
                        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                        self.refresh()
                    }
                    return
                }
            }
            await bridge.openOrFocus(query: nil)
            guard self.isControlEnabled else { return }
            do { try await Task.sleep(for: .milliseconds(900)) } catch { return }
            _ = await bridge.perform(.ensurePlaying)
            if self.isAnyActive {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                self.refresh()
            }
        }
    }

    func refresh() {
        guard isAnyActive, isControlEnabled, !isBusy else { return }
        invalidateRequest()
        let requestGeneration = generation
        if case .loaded = state {} else {
            state = .loading
        }
        task = Task { [weak self, bridge] in
            let nextState = await bridge.readState()
            guard let self, !Task.isCancelled, self.isAnyActive, self.isControlEnabled,
                  self.generation == requestGeneration else { return }
            self.state = nextState
            self.task = nil
        }
    }

    func perform(_ action: YouTubeMusicSafariAction) {
        guard isControlEnabled, !isBusy else { return }
        invalidateRequest()
        statusMessage = nil
        isBusy = true
        let requestGeneration = generation
        task = Task { [weak self, bridge] in
            let result = await bridge.perform(action)
            guard let self, !Task.isCancelled, self.isControlEnabled,
                  self.generation == requestGeneration else { return }
            switch result {
            case .performed:
                if self.isAnyActive {
                    do { try await Task.sleep(for: .milliseconds(250)) } catch {
                        self.isBusy = false
                        self.task = nil
                        return
                    }
                    guard self.isAnyActive, self.generation == requestGeneration else { return }
                    self.isBusy = false
                    self.task = nil
                    self.refresh()
                    return
                }
            case .tabNotOpen:
                self.state = .tabNotOpen
            case .automationPermissionRequired:
                self.state = .automationPermissionRequired
            case .javaScriptFromAppleEventsDisabled:
                self.state = .javaScriptFromAppleEventsDisabled
            case .failed(let message):
                self.statusMessage = message
            }
            self.isBusy = false
            self.task = nil
        }
    }

    private func startPollingAndRefresh() {
        stopTasks()
        refresh()
        let interval = pollNanoseconds
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: interval) } catch { return }
                guard let self, self.isAnyActive, self.isControlEnabled else { return }
                if self.task == nil && !self.isBusy {
                    self.refresh()
                }
            }
        }
    }

    private func stopTasks() {
        invalidateRequest()
        pollTask?.cancel()
        pollTask = nil
    }

    private func invalidateRequest() {
        generation &+= 1
        task?.cancel()
        task = nil
        isBusy = false
    }
}
