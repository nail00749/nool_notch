import Foundation

@MainActor
protocol QuotaProviderAuthenticating {
    func beginAuthentication(onUpdate: @escaping @MainActor () -> Void)
}

@MainActor
protocol QuotaProviderAccountManaging: QuotaProviderAuthenticating {
    func switchAccount(onUpdate: @escaping @MainActor () -> Void)
    func signOut(onUpdate: @escaping @MainActor () -> Void)
}

extension QuotaProviderAccountManaging {
    func switchAccount(onUpdate: @escaping @MainActor () -> Void) {
        beginAuthentication(onUpdate: onUpdate)
    }
}
