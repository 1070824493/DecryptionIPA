import Foundation

public struct AppPaths: Sendable {
    public let root: URL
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
