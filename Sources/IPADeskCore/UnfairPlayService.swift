import Foundation

public struct DoctorReport: Decodable, Sendable {
    public struct Checks: Decodable, Sendable {
        public let modelValid: Bool
        public let nativeStateAccessible: Bool

        enum CodingKeys: String, CodingKey {
            case modelValid = "model_valid"
            case nativeStateAccessible = "native_state_accessible"
        }
    }

    public struct Model: Decodable, Sendable {
        public let path: String
        public let selectorID: String
        public let sha256: String

        enum CodingKeys: String, CodingKey {
            case path
            case selectorID = "selector_id"
            case sha256
        }
    }

    public let ready: Bool
    public let decryptReady: Bool
    public let checks: Checks
    public let models: [Model]

    enum CodingKeys: String, CodingKey {
        case ready
        case decryptReady = "decrypt_ready"
        case checks
        case models
    }
}

public struct VerificationReport: Decodable, Sendable {
    public let success: Bool
    public let plaintextVerified: Bool
    public let encryptedImages: Int
    public let decryptedPages: Int

    enum CodingKeys: String, CodingKey {
        case success
        case plaintextVerified = "plaintext_verified"
        case encryptedImages = "encrypted_images"
        case decryptedPages = "decrypted_pages"
    }
}

public struct UnfairPlayService: Sendable {
    private let locator: ToolLocator

    public init(locator: ToolLocator = ToolLocator()) {
        self.locator = locator
    }

    @MainActor
    public func doctor(modelDirectory: URL) async throws -> DoctorReport {
        let result = try await run(["doctor", "--model", modelDirectory.path])
        guard result.succeeded else { throw UnfairPlayError.commandFailed(result.output) }
        return try Self.decodeJSON(DoctorReport.self, from: result.output)
    }

    @MainActor
    public func setup(enrollment: URL, ipa: URL, modelDirectory: URL, onOutput: (@MainActor (String) -> Void)? = nil) async throws -> CommandResult {
        try await CommandRunner().run(
            executable: locator.url(for: .unfairplay),
            arguments: ["setup", "--enrollment", enrollment.path, "--ipa", ipa.path, "--model-dir", modelDirectory.path],
            environment: ["UNFAIRPLAY_MODEL_DIR": modelDirectory.path],
            onOutput: onOutput
        )
    }

    @MainActor
    public func verify(ipa: URL, modelDirectory: URL) async throws -> VerificationReport {
        let result = try await run(["verify", "--input", ipa.path, "--model", modelDirectory.path], modelDirectory: modelDirectory)
        guard result.succeeded else { throw UnFairPlayVerifyError.commandFailed(result.output) }
        return try Self.decodeJSON(VerificationReport.self, from: result.output)
    }

    @MainActor
    public func decrypt(
        ipa: URL,
        output: URL,
        report: URL,
        modelDirectory: URL,
        onOutput: (@MainActor (String) -> Void)? = nil
    ) async throws -> CommandResult {
        try await CommandRunner().run(
            executable: locator.url(for: .unfairplay),
            arguments: [
                "decrypt", "--input", ipa.path, "--output", output.path,
                "--report", report.path, "--model", modelDirectory.path,
                "--strip-account-data"
            ],
            environment: ["UNFAIRPLAY_MODEL_DIR": modelDirectory.path],
            onOutput: onOutput
        )
    }

    @MainActor
    private func run(_ arguments: [String], modelDirectory: URL? = nil) async throws -> CommandResult {
        try await CommandRunner().run(
            executable: locator.url(for: .unfairplay),
            arguments: arguments,
            environment: modelDirectory.map { ["UNFAIRPLAY_MODEL_DIR": $0.path] } ?? [:]
        )
    }

    private static func decodeJSON<T: Decodable>(_ type: T.Type, from output: String) throws -> T {
        guard let start = output.firstIndex(of: "{"), let end = output.lastIndex(of: "}") else {
            throw UnfairPlayError.invalidReport
        }
        let json = String(output[start...end])
        guard let data = json.data(using: .utf8) else { throw UnfairPlayError.invalidReport }
        return try JSONDecoder().decode(type, from: data)
    }
}

public enum UnfairPlayError: LocalizedError {
    case commandFailed(String)
    case invalidReport

    public static func isSelectorMismatch(_ output: String) -> Bool {
        let normalized = output.lowercased()
        return normalized.contains("selector") &&
            (normalized.contains("match") || normalized.contains("mismatch"))
    }

    public var errorDescription: String? {
        switch self {
        case .commandFailed:
            "UnFairPlay could not process this IPA. Confirm that it was downloaded with the signed-in Apple Account and retry."
        case .invalidReport:
            "UnFairPlay returned an invalid report."
        }
    }
}

private enum UnFairPlayVerifyError: LocalizedError {
    case commandFailed(String)
    var errorDescription: String? {
        switch self {
        case .commandFailed(let output) where UnfairPlayError.isSelectorMismatch(output):
            "The current model selector does not match this IPA. Complete enrollment setup for this app and retry."
        case .commandFailed:
            "This IPA could not be verified against the available enrollment model."
        }
    }
}
