import Foundation
import Testing
@testable import IPADeskCore

struct CommandRunnerCancellationTests {
    @MainActor
    @Test func cancelledTaskDoesNotLaunchCommand() async {
        let task = Task {
            try await CommandRunner().run(
                executable: URL(fileURLWithPath: "/usr/bin/true"),
                arguments: []
            )
        }
        task.cancel()

        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
    }

    @MainActor
    @Test func cancellingRunningCommandWaitsForItsExit() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let marker = directory.appendingPathComponent("process-id")

        let task = Task {
            try await CommandRunner().run(
                executable: URL(fileURLWithPath: "/bin/sh"),
                arguments: ["-c", #"echo "$$" > "$1"; exec /bin/sleep 5"#, "test", marker.path]
            )
        }
        defer { task.cancel() }

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        var observedPID: Int32?
        while clock.now < deadline {
            if let contents = try? String(contentsOf: marker, encoding: .utf8),
               contents.last == "\n", let value = Int32(contents.dropLast()) {
                observedPID = value
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        let pid = try #require(observedPID)
        try #require(pid > 0)
        try #require(kill(pid, 0) == 0)
        task.cancel()

        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        #expect(kill(pid, 0) == -1)
    }
}
