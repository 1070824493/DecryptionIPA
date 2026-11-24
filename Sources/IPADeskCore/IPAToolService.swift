import Foundation

public struct StoreAccount: Decodable, Sendable {
    public let email: String
    public let name: String?
    public let success: Bool
}

public struct IPAToolService: Sendable {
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
    public func beginLogin(email: String) throws -> InteractiveCommandSession {
        try InteractiveCommandSession(
            executable: locator.url(for: .ipatool),
            arguments: ["auth", "login", "--email", email]
        )
    }

    @MainActor
    public func download(appID: Int, output: URL, onOutput: (@MainActor (String) -> Void)? = nil) async throws -> CommandResult {
        try await CommandRunner().run(
            executable: locator.url(for: .ipatool),
            arguments: [
                "--non-interactive", "download", "--app-id", String(appID), "--platform", "iphone",
                "--output", output.path
            ],
            onOutput: onOutput
        )
    }
}
