import NotchCore
import XCTest
@testable import NotchApp

@MainActor
final class QuotaFeatureModelTests: XCTestCase {
    func testRefreshIsDeduplicatedAndStopRejectsLateResults() async {
        let provider = SuspendedQuotaProvider()
        let model = QuotaFeatureModel(providers: [provider], preferences: MemoryAppPreferences())
        model.refresh()
        model.refresh()
        await provider.waitUntilRequested()
        let initial = model.snapshots
        model.stop()
        await provider.finish()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(model.snapshots, initial)
        model.refresh()
        for _ in 0..<10 { await Task.yield() }
        let requests = await provider.requests
        XCTAssertEqual(requests, 1)
    }

    func testPendingRequestDoesNotRetainQuotaOwner() async {
        let provider = SuspendedQuotaProvider()
        var owner: QuotaFeatureModel? = QuotaFeatureModel(providers: [provider], preferences: MemoryAppPreferences())
        weak var released = owner
        owner?.refresh()
        await provider.waitUntilRequested()
        owner = nil
        XCTAssertNil(released)
        await provider.finish()
    }

    func testSwitchAccountAndSignOutTriggerProviderActionsAndRefresh() async {
        let provider = AccountManagedQuotaProvider()
        let model = QuotaFeatureModel(providers: [provider], preferences: MemoryAppPreferences())

        XCTAssertTrue(model.canBeginAuthentication(for: provider.id))
        XCTAssertTrue(model.canSignOut(for: provider.id))

        model.switchAccount(for: provider.id)
        for _ in 0..<10 { await Task.yield() }
        XCTAssertEqual(provider.switchAccountCalls, 1)
        XCTAssertEqual(model.snapshot(for: provider.id)?.message, "Switched")

        model.signOut(for: provider.id)
        for _ in 0..<10 { await Task.yield() }
        XCTAssertEqual(provider.signOutCalls, 1)
        XCTAssertEqual(model.snapshot(for: provider.id)?.connection, .requiresAuthentication)
    }
}

@MainActor
private final class AccountManagedQuotaProvider: QuotaProvider, QuotaProviderAccountManaging, @unchecked Sendable {
    nonisolated let id = "managed"
    nonisolated let displayName = "Managed"
    nonisolated let sourceURL: URL? = nil

    private(set) var switchAccountCalls = 0
    private(set) var signOutCalls = 0
    private var nextSnapshot: QuotaSnapshot

    init() {
        self.nextSnapshot = .unavailable(
            providerID: "managed",
            providerName: "Managed",
            sourceURL: nil,
            message: "Initial"
        )
    }

    nonisolated func loadSnapshot() async -> QuotaSnapshot {
        await MainActor.run { nextSnapshot }
    }

    func beginAuthentication(onUpdate: @escaping @MainActor () -> Void) {
        onUpdate()
    }

    func switchAccount(onUpdate: @escaping @MainActor () -> Void) {
        switchAccountCalls += 1
        nextSnapshot = QuotaSnapshot(
            providerID: id,
            providerName: displayName,
            windows: [],
            connection: .live,
            updatedAt: Date(),
            sourceURL: nil,
            message: "Switched"
        )
        onUpdate()
    }

    func signOut(onUpdate: @escaping @MainActor () -> Void) {
        signOutCalls += 1
        nextSnapshot = .requiresAuthentication(
            providerID: id,
            providerName: displayName,
            sourceURL: nil,
            message: "Signed out"
        )
        onUpdate()
    }
}

private actor SuspendedQuotaProvider: QuotaProvider {
    nonisolated let id = "delayed"
    nonisolated let displayName = "Delayed"
    nonisolated let sourceURL: URL? = nil
    private(set) var requests = 0
    private var continuation: CheckedContinuation<QuotaSnapshot, Never>?

    func loadSnapshot() async -> QuotaSnapshot {
        requests += 1
        return await withCheckedContinuation { continuation = $0 }
    }

    func waitUntilRequested() async {
        for _ in 0..<100 where continuation == nil { await Task.yield() }
    }

    func finish() {
        continuation?.resume(returning: .unavailable(providerID: id, providerName: displayName,
                                                   sourceURL: nil, message: "Late response"))
        continuation = nil
    }
}
