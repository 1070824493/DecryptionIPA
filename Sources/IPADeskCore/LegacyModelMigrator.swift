import Foundation

public struct LegacyModelMigrationResult: Equatable, Sendable {
    public let modelFilesImported: Int
    public let enrollmentSnapshotImported: Bool
}

public enum LegacyModelMigrator {
    public static func migrate(
        from sourceDirectory: URL,
        to modelsDirectory: URL,
        enrollmentSnapshot: URL,
        additionalSnapshots: [URL] = [],
        fileManager: FileManager = .default
    ) throws -> LegacyModelMigrationResult {
        guard fileManager.fileExists(atPath: sourceDirectory.path) else {
            return LegacyModelMigrationResult(modelFilesImported: 0, enrollmentSnapshotImported: false)
        }

        try fileManager.createDirectory(at: modelsDirectory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        try fileManager.createDirectory(at: enrollmentSnapshot.deletingLastPathComponent(),
                                        withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: modelsDirectory.path)

        let sourceFiles = try fileManager.contentsOfDirectory(
            at: sourceDirectory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        )
        var importedModels = 0

        for source in sourceFiles where source.pathExtension == "bin" && isRegularFile(source) {
            let destination = modelsDirectory.appendingPathComponent(source.lastPathComponent)
            guard !fileManager.fileExists(atPath: destination.path) else { continue }
            try fileManager.copyItem(at: source, to: destination)
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
            importedModels += 1
        }

        var importedSnapshot = false
        if !fileManager.fileExists(atPath: enrollmentSnapshot.path) {
            let snapshots = (
                sourceFiles.filter { $0.pathExtension == "snapshot" && isRegularFile($0) }
                    + additionalSnapshots.filter(isRegularFile)
            )
            .sorted { modificationDate(of: $0) > modificationDate(of: $1) }

            if let latestSnapshot = snapshots.first {
                try fileManager.copyItem(at: latestSnapshot, to: enrollmentSnapshot)
                try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: enrollmentSnapshot.path)
                importedSnapshot = true
            }
        }

        return LegacyModelMigrationResult(
            modelFilesImported: importedModels,
            enrollmentSnapshotImported: importedSnapshot
        )
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else {
            return false
        }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    private static func modificationDate(of url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}
