import Foundation
import CryptoKit

public struct AccountProfilePaths: Sendable {
    public let identifier: String
    public let root: URL
    public let models: URL
    public let enrollmentSnapshot: URL
}

public struct AppPaths: Sendable {
    public let root: URL
    // These shared paths are retained for one-time migration from older releases.
    public let models: URL
    public let enrollmentSnapshot: URL
    public let jobs: URL
    public let downloads: URL

    public init(fileManager: FileManager = .default) throws {
        let support = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("IPA Desk", isDirectory: true)

        root = support
        models = support.appendingPathComponent("Models", isDirectory: true)
        enrollmentSnapshot = support.appendingPathComponent("enrollment.snapshot")
        jobs = fileManager.temporaryDirectory.appendingPathComponent("com.ipadesk.app-jobs", isDirectory: true)
        downloads = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)

        for directory in [root, models, jobs] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }
    }

    public func accountProfile(for email: String, fileManager: FileManager = .default) throws -> AccountProfilePaths {
        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(with: Locale(identifier: "en_US_POSIX"))
        guard !normalizedEmail.isEmpty else { throw AppPathsError.emptyAccountEmail }

        let identifier = SHA256.hash(data: Data(normalizedEmail.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        let accountsRoot = root.appendingPathComponent("Accounts", isDirectory: true)
        let profileRoot = accountsRoot.appendingPathComponent(identifier, isDirectory: true)
        let profileModels = profileRoot.appendingPathComponent("Models", isDirectory: true)

        for directory in [accountsRoot, profileRoot, profileModels] {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        }

        return AccountProfilePaths(
            identifier: identifier,
            root: profileRoot,
            models: profileModels,
            enrollmentSnapshot: profileRoot.appendingPathComponent("enrollment.snapshot")
        )
    }
}

public enum AppPathsError: LocalizedError {
    case emptyAccountEmail

    public var errorDescription: String? {
        "A signed-in Apple Account email is required to locate its model profile."
    }
}

public enum PackagedTool: String, Sendable {
    case ipatool
    case unfairplay
}

public struct ToolLocator: Sendable {
    public init() {}

    public func url(for tool: PackagedTool) throws -> URL {
        var candidates: [URL] = []

        if let override = ProcessInfo.processInfo.environment["IPADESK_TOOLS_DIR"] {
            candidates.append(URL(fileURLWithPath: override, isDirectory: true).appendingPathComponent(tool.rawValue))
        }
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("Tools/\(tool.rawValue)"))
        }
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".tools/bin/\(tool.rawValue)"))

        if let url = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) {
            return url
        }
        throw ToolLocatorError.missing(tool.rawValue)
    }
}

public enum ToolLocatorError: LocalizedError {
    case missing(String)

    public var errorDescription: String? {
        switch self {
        case .missing(let name): "The bundled \(name) tool is missing or not executable."
        }
    }
}
