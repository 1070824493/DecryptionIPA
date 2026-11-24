import Foundation

public struct IPAInspectionResult: Sendable {
    public let appName: String
    public let executableName: String
    public let encryptionIdentifiers: [UInt32]

    public var mainExecutableDecrypted: Bool {
        !encryptionIdentifiers.isEmpty && encryptionIdentifiers.allSatisfy { $0 == 0 }
    }
}

public enum IPAArchiveError: LocalizedError {
    case archiveInvalid
    case rootAppMissing
    case executableMissing
    case invalidMetadata

    public var errorDescription: String? {
        switch self {
        case .archiveInvalid: "The output IPA is not a valid ZIP archive."
        case .rootAppMissing: "The IPA does not contain a root Payload app."
        case .executableMissing: "The app executable could not be found."
        case .invalidMetadata: "The app Info.plist is invalid."
        }
    }
}

public struct IPAArchiveInspector: Sendable {
    public init() {}

    @MainActor
    public func inspect(_ ipa: URL) async throws -> IPAInspectionResult {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ipadesk-inspect-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }

        let ditto = URL(fileURLWithPath: "/usr/bin/ditto")
        let command = try await CommandRunner().run(
            executable: ditto,
            arguments: ["-x", "-k", ipa.path, folder.path]
        )
        guard command.succeeded else { throw IPAArchiveError.archiveInvalid }

        let payload = folder.appendingPathComponent("Payload", isDirectory: true)
        let apps = (try? FileManager.default.contentsOfDirectory(at: payload, includingPropertiesForKeys: [.isDirectoryKey]))?
            .filter { $0.pathExtension == "app" } ?? []
        guard let app = apps.first else { throw IPAArchiveError.rootAppMissing }

        let infoURL = app.appendingPathComponent("Info.plist")
        guard let infoData = try? Data(contentsOf: infoURL),
              let info = try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
              let executable = info["CFBundleExecutable"] as? String else {
            throw IPAArchiveError.invalidMetadata
        }

        let executableURL = app.appendingPathComponent(executable)
        guard let executableData = try? Data(contentsOf: executableURL, options: [.mappedIfSafe]) else {
            throw IPAArchiveError.executableMissing
        }
        return IPAInspectionResult(
            appName: info["CFBundleDisplayName"] as? String ?? info["CFBundleName"] as? String ?? app.deletingPathExtension().lastPathComponent,
            executableName: executable,
            encryptionIdentifiers: try MachOEncryptionInspector.encryptionIdentifiers(in: executableData)
        )
    }
}
