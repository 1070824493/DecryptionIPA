import Foundation
import Testing
@testable import IPADeskCore

struct AppPathsTests {
    @Test func jobsUseTemporaryStorageWithoutCreatingPersistentReports() throws {
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileManager = PathsFixtureFileManager(fixture: fixture)
        defer { try? fileManager.removeItem(at: fixture) }

        let paths = try AppPaths(fileManager: fileManager)

        #expect(paths.jobs.deletingLastPathComponent().standardizedFileURL.path == fileManager.temporaryDirectory.standardizedFileURL.path)
        #expect(fileManager.fileExists(atPath: paths.jobs.path))
        #expect(fileManager.fileExists(atPath: paths.models.path))
        #expect(try fileManager.contentsOfDirectory(atPath: paths.root.path) == ["Models"])
        #expect(paths.enrollmentSnapshot.path == paths.root.appendingPathComponent("enrollment.snapshot").path)
    }
}

private final class PathsFixtureFileManager: FileManager, @unchecked Sendable {
    private let fixture: URL

    init(fixture: URL) {
        self.fixture = fixture
        super.init()
    }

    override var temporaryDirectory: URL {
        fixture.appendingPathComponent("Temporary", isDirectory: true)
    }

    override func url(for directory: SearchPathDirectory, in domain: SearchPathDomainMask, appropriateFor url: URL?, create shouldCreate: Bool) throws -> URL {
        fixture.appendingPathComponent("Support", isDirectory: true)
    }
}
