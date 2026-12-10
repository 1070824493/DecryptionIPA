import Foundation

public struct StoreAccount: Decodable, Sendable {
    public let email: String
    public let name: String?
    public let success: Bool
}

public enum AppStoreDownloadPolicy {
    public static func shouldAutomaticallyAcquireLicense(price: Double?) -> Bool {
        price == 0
    }
}

public struct IPAToolService: Sendable {
    struct PurchasePage: Decodable {
        struct PurchasedApp: Decodable {
            let id: Int
        }

        let count: Int
        let totalCount: Int
        let page: Int
        let apps: [PurchasedApp]

        var appIDs: Set<Int> { Set(apps.map(\.id)) }
    }

    private static let purchasePageSize = 100
    private let locator: ToolLocator

    public init(locator: ToolLocator = ToolLocator()) {
        self.locator = locator
    }

    @MainActor
    public func accountInfo() async -> StoreAccount? {
        do {
            let result = try await CommandRunner().run(
                executable: locator.url(for: .ipatool),
                arguments: ["auth", "info", "--format", "json"]
            )
            guard result.succeeded,
                  let data = result.output.data(using: .utf8),
                  let account = try? JSONDecoder().decode(StoreAccount.self, from: data),
                  account.success else { return nil }
            return account
        } catch {
            return nil
        }
    }

    @MainActor
    public func storefrontIdentifier(for email: String) async throws -> String {
        // ipatool's auth info omits StoreFront. Read its existing session without
        // logging the keychain output, which also contains authentication data.
        let result = try await CommandRunner().run(
            executable: URL(fileURLWithPath: "/usr/bin/security"),
            arguments: ["find-generic-password", "-s", "ipatool-auth.service", "-a", "account", "-w"]
        )
        guard result.succeeded, let data = result.output.data(using: .utf8) else {
            throw AccountRegionError.unavailable
        }
        return try Self.decodeStorefrontIdentifier(from: data, matchingEmail: email)
    }

    static func decodeStorefrontIdentifier(from data: Data, matchingEmail email: String) throws -> String {
        struct Session: Decodable {
            let email: String
            let storeFront: String?
        }
        guard let session = try? JSONDecoder().decode(Session.self, from: data) else {
            throw AccountRegionError.unavailable
        }
        func normalized(_ value: String) -> String {
            value.trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased(with: Locale(identifier: "en_US_POSIX"))
        }
        guard !normalized(email).isEmpty, normalized(session.email) == normalized(email) else {
            throw AccountRegionError.accountMismatch
        }
        let identifier = session.storeFront?.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: CharacterSet(charactersIn: "-,")).first ?? ""
        guard !identifier.isEmpty,
              identifier.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int(identifier), value > 0 else {
            throw AccountRegionError.invalidStorefront
        }
        return String(value)
    }

    @MainActor
    public func logout() async throws {
        let result = try await CommandRunner().run(
            executable: locator.url(for: .ipatool),
            arguments: ["auth", "revoke"]
        )
        guard result.succeeded else {
            throw IPAToolError.logoutFailed(result.output)
        }
    }

    @MainActor
    public func beginLogin(email: String) throws -> InteractiveCommandSession {
        try InteractiveCommandSession(
            executable: locator.url(for: .ipatool),
            arguments: ["auth", "login", "--email", email]
        )
    }

    @MainActor
    public func download(
        appID: Int,
        output: URL,
        using runner: CommandRunner,
        acquireLicenseIfNeeded: Bool = false,
        onOutput: (@MainActor (String) -> Void)? = nil
    ) async throws -> CommandResult {
        try await runner.run(
            executable: locator.url(for: .ipatool),
            arguments: Self.downloadArguments(
                appID: appID,
                output: output,
                acquireLicenseIfNeeded: acquireLicenseIfNeeded
            ),
            onOutput: onOutput
        )
    }

    @MainActor
    public func hasAcquired(appID: Int, using runner: CommandRunner) async throws -> Bool {
        var pageNumber = 1
        while true {
            let result = try await runner.run(
                executable: locator.url(for: .ipatool),
                arguments: Self.purchaseListArguments(page: pageNumber)
            )
            guard result.succeeded,
                  let data = result.output.data(using: .utf8),
                  let page = try? Self.decodePurchasePage(data),
                  page.page == pageNumber else {
                throw IPAToolError.purchaseListFailed
            }
            if page.appIDs.contains(appID) { return true }
            if page.count == 0 || pageNumber * Self.purchasePageSize >= page.totalCount { return false }
            pageNumber += 1
        }
    }

    static func downloadArguments(appID: Int, output: URL, acquireLicenseIfNeeded: Bool) -> [String] {
        var arguments = [
            "--non-interactive", "download", "--app-id", String(appID), "--platform", "iphone",
            "--output", output.path
        ]
        if acquireLicenseIfNeeded {
            arguments.append("--purchase")
        }
        return arguments
    }

    static func purchaseListArguments(page: Int) -> [String] {
        [
            "--non-interactive", "list-purchases", "--platform", "iphone", "--page", String(page),
            "--max-results", String(purchasePageSize), "--format", "json"
        ]
    }

    static func decodePurchasePage(_ data: Data) throws -> PurchasePage {
        try JSONDecoder().decode(PurchasePage.self, from: data)
    }
}

private enum IPAToolError: LocalizedError {
    case logoutFailed(String)
    case purchaseListFailed

    var errorDescription: String? {
        switch self {
        case .logoutFailed(let output):
            let details = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return details.isEmpty ? "ipatool could not revoke the saved App Store session." : details
        case .purchaseListFailed:
            return "ipatool could not read the account's App Store purchase list."
        }
    }
}
