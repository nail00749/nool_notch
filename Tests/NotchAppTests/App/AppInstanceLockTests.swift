import Foundation
import XCTest
@testable import NotchApp

final class AppInstanceLockTests: XCTestCase {
    func testPreventsSecondInstanceWhileLockIsHeldAndAllowsReacquireAfterRelease() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nool-instance-lock-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let lockURL = dir.appendingPathComponent("app-instance.lock")

        let first = AppInstanceLock.acquire(lockURL: lockURL)
        XCTAssertNotNil(first)

        let second = AppInstanceLock.acquire(lockURL: lockURL)
        XCTAssertNil(second)

        first?.release()

        let third = AppInstanceLock.acquire(lockURL: lockURL)
        XCTAssertNotNil(third)
        third?.release()
    }
}
