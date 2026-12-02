import AppKit
import SwiftUI

@MainActor
final class DockSystemLoadStore: ObservableObject {
    static let shared = DockSystemLoadStore()

    @Published private(set) var snapshot: SystemMetricsSnapshot?
    @Published private(set) var history = SystemMetricsHistory()

    private let sampler: any SystemMetricsSampling
    private let interval: TimeInterval
    private var viewers = 0
    private var asleep = false
    private var pollingTask: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    init(sampler: any SystemMetricsSampling = SystemMetricsSampler(), interval: TimeInterval = 2) {
        self.sampler = sampler
        self.interval = interval
    }

    func beginViewing() {
        viewers += 1
        guard viewers == 1 else { return }
        let center = NSWorkspace.shared.notificationCenter
        let events: [(Notification.Name, Bool)] = [
            (NSWorkspace.willSleepNotification, true), (NSWorkspace.didWakeNotification, false),
            (NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)
        ]
        observers = events.map { name, sleeping in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.asleep = sleeping
                    self?.reconcile()
                }
            }
        }
        reconcile()
    }

    func endViewing() {
        guard viewers > 0 else { return }
        viewers -= 1
        guard viewers == 0 else { return }
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
        reconcile()
    }

    private func reconcile() {
        pollingTask?.cancel()
        pollingTask = nil
        history = SystemMetricsHistory()
        guard viewers > 0, asleep == false else { return }
        let sampler = sampler
        let interval = interval
        pollingTask = Task { @MainActor [weak self] in
            // Rates need two samples; restart them after any pause.
            await sampler.reset()
            while Task.isCancelled == false {
                let next = await sampler.sample()
                guard Task.isCancelled == false else { return }
                self?.snapshot = next
                self?.history.append(next)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }
}

struct DockSystemLoadWidget: View {
    let span: Int
    @ObservedObject var store: DockSystemLoadStore
    let interactionChanged: (Bool) -> Void
    let arrowEdge: Edge
    let dismissalEpoch: Int
    @StateObject private var hover: DockSystemLoadHoverState
    @StateObject private var details: DockSystemLoadDetailState

    init(span: Int, store: DockSystemLoadStore = .shared,
         interactionChanged: @escaping (Bool) -> Void = { _ in },
         arrowEdge: Edge = .top, dismissalEpoch: Int = 0,
         hover: DockSystemLoadHoverState = DockSystemLoadHoverState(),
         details: DockSystemLoadDetailState = DockSystemLoadDetailState()) {
        self.span = span
        self.store = store
        self.interactionChanged = interactionChanged
        self.arrowEdge = arrowEdge
        self.dismissalEpoch = dismissalEpoch
        _hover = StateObject(wrappedValue: hover)
        _details = StateObject(wrappedValue: details)
    }

    static func metrics(span: Int) -> [SystemMonitorMetric] {
        switch span {
        case ...1: [.cpu]
        case 2: [.cpu, .memory]
        default: [.cpu, .memory, .disk, .network]
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Self.metrics(span: span)) { metric in
                let reading = SystemMetricReading(metric: metric, snapshot: store.snapshot)
                DockMiniGauge(fraction: reading.fraction,
                              color: reading.fraction.map(DockMiniWidgetLayout.loadColor) ?? .white.opacity(0.7),
                              value: metric == .network ? Self.compactRate(store.snapshot?.network) : reading.value) {
                    DockSystemLoadActivityIcon(
                        metric: metric,
                        color: reading.fraction.map(DockMiniWidgetLayout.loadColor) ?? .white.opacity(0.7),
                        hasSample: metric == .network ? store.snapshot?.network != nil : reading.fraction != nil,
                        receivedBytesPerSecond: store.snapshot?.network?.receivedBytesPerSecond ?? 0,
                        sentBytesPerSecond: store.snapshot?.network?.sentBytesPerSecond ?? 0
                    )
                    .frame(width: 28, height: 28)
                }
            }
        }
        .padding(.horizontal, 6).dockWidgetSurface()
        .dockTapTarget("Сводка нагрузки системы") { hover.open() }
        .onHover { hover.widgetHovered($0) }
        .dockPopover(isPresented: Binding(get: { hover.isPresented }, set: { hover.presentationChanged($0) }),
                     arrowEdge: arrowEdge) {
            DockSystemLoadSummary(snapshot: store.snapshot, history: store.history.samples, details: details,
                                  hoverChanged: { hover.panelHovered($0) })
        }
        .onChange(of: hover.isPresented) { _, visible in
            if !visible { details.reset() }
            interactionChanged(visible)
        }
        .onChange(of: dismissalEpoch) { _, _ in hover.dismiss() }
        .onChange(of: arrowEdge) { _, _ in hover.dismiss() }
        .onAppear { store.beginViewing() }
        .onDisappear { details.reset(); hover.dismiss(); interactionChanged(false); store.endViewing() }
    }

    /// Download rate in at most four characters plus unit, e.g. "1.2M", "640K".
    static func compactRate(_ rate: SystemNetworkRate?) -> String {
        guard let value = rate?.receivedBytesPerSecond, value.isFinite, value >= 0 else { return "—" }
        if value >= 1_000_000 { return String(format: "↓%.1fM", value / 1_000_000) }
        if value >= 1_000 { return String(format: "↓%.0fK", value / 1_000) }
        return String(format: "↓%.0fB", value)
    }
}

/// Delayed hover bridges the small gap to the popover without keeping hidden
/// Dock surfaces alive. Sampling remains owned by the visible widget.
@MainActor
final class DockSystemLoadHoverState: ObservableObject {
    @Published private(set) var isPresented = false
    private var widgetIsHovered = false
    private var panelIsHovered = false
    private var suppressedUntilExit = false
    private var pending: Task<Void, Never>?
    private let openDelay: Duration
    private let closeDelay: Duration

    init(openDelay: Duration = .milliseconds(300), closeDelay: Duration = .milliseconds(240)) {
        self.openDelay = openDelay
        self.closeDelay = closeDelay
    }

    func widgetHovered(_ inside: Bool) {
        widgetIsHovered = inside
        if !inside { suppressedUntilExit = false }
        reconcile()
    }

    func panelHovered(_ inside: Bool) {
        panelIsHovered = inside
        reconcile()
    }

    func open() {
        pending?.cancel()
        suppressedUntilExit = false
        isPresented = true
    }

    func presentationChanged(_ visible: Bool) {
        if visible { open() } else { dismiss() }
    }

    func dismiss() {
        pending?.cancel()
        pending = nil
        isPresented = false
        panelIsHovered = false
        suppressedUntilExit = widgetIsHovered
    }

    private func reconcile() {
        pending?.cancel()
        pending = nil
        if panelIsHovered || (widgetIsHovered && isPresented) { return }
        let opening = widgetIsHovered && !suppressedUntilExit
        guard opening || isPresented else { return }
        let delay = opening ? openDelay : closeDelay
        pending = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self else { return }
            if opening {
                guard self.widgetIsHovered, !self.suppressedUntilExit else { return }
                self.isPresented = true
            } else {
                guard !self.widgetIsHovered, !self.panelIsHovered else { return }
                self.isPresented = false
            }
            self.pending = nil
        }
    }
}
