import AppKit
import Foundation
import UniformTypeIdentifiers

final class DockDragProvider: NSItemProvider {
    init(id: String) {
        super.init()
        registerObject(id as NSString, visibility: .ownProcess)
    }
}

/// The system spring-loading preference (Accessibility › Pointer Control and Finder); nil when off.
enum DockSpringLoading {
    static var delay: Duration? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "com.apple.springing.enabled") as? Bool ?? true else { return nil }
        let seconds = (defaults.object(forKey: "com.apple.springing.delay") as? NSNumber)?.doubleValue ?? 0.5
        return .milliseconds(Int(min(2, max(0.1, seconds)) * 1_000))
    }
}

@MainActor
enum DockFileDrop {
    @discardableResult static func load(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) -> Bool {
        let candidates = Array(providers.lazy.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }.prefix(128))
        guard !candidates.isEmpty else { return false }
        Task { @MainActor in
            // Start requests together: a malformed provider cannot multiply the
            // two-second deadline by the number of files in the drag.
            let requests = candidates.map { provider in
                Task { @MainActor in await loadURL(from: provider) }
            }
            var urls: [URL] = []
            await withTaskCancellationHandler {
                for request in requests {
                    if let url = await request.value { urls.append(url) }
                }
            } onCancel: {
                for request in requests { request.cancel() }
            }
            if !Task.isCancelled, !urls.isEmpty { completion(urls) }
        }
        return true
    }

    private static func loadURL(from provider: NSItemProvider) async -> URL? {
        let gate = DockFileDropLoadGate()
        return await withTaskCancellationHandler {
            guard !Task.isCancelled else { return nil }
            return await withCheckedContinuation { continuation in
                guard gate.install(continuation) else { return }
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 2) {
                    gate.finish(nil)
                }
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url = (item as? URL) ?? (item as? Data).flatMap {
                        URL(dataRepresentation: $0, relativeTo: nil)
                    }
                    gate.finish(url?.isFileURL == true ? url : nil)
                }
            }
        } onCancel: {
            gate.finish(nil)
        }
    }
}

/// Foundation may call back late, twice, or never. Only the first completion,
/// cancellation, or timeout may resume the continuation; all state is locked.
private final class DockFileDropLoadGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL?, Never>?
    private var finished = false
    private var result: URL?

    func install(_ continuation: CheckedContinuation<URL?, Never>) -> Bool {
        lock.lock()
        if finished {
            let result = result
            lock.unlock()
            continuation.resume(returning: result)
            return false
        }
        self.continuation = continuation
        lock.unlock()
        return true
    }

    func finish(_ result: URL?) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        self.result = result
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: result)
    }
}
