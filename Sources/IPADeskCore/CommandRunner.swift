import Foundation

public struct CommandResult: Sendable {
    public let status: Int32
    public let output: String
    public var succeeded: Bool { status == 0 }
}

@MainActor
public final class CommandRunner {
    private var process: Process?
    private var continuation: CheckedContinuation<CommandResult, Error>?
    private var pipe: Pipe?
    private var output = ""
    private var onOutput: (@MainActor (String) -> Void)?

    public init() {}

    public func run(
        executable: URL,
        arguments: [String],
        environment: [String: String] = [:],
        onOutput: (@MainActor (String) -> Void)? = nil
    ) async throws -> CommandResult {
        try Task.checkCancellation()
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        process.standardOutput = pipe
        process.standardError = pipe

        self.process = process
        self.pipe = pipe
        self.output = ""
        self.onOutput = onOutput

        let result = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                    let data = handle.availableData
                    guard !data.isEmpty else { return }
                    let text = String(decoding: data, as: UTF8.self)
                    Task { @MainActor [weak self] in self?.receive(text) }
                }
                process.terminationHandler = { [weak self] process in
                    Task { @MainActor [weak self] in self?.finish(status: process.terminationStatus) }
                }

                do {
                    try process.run()
                } catch {
                    pipe.fileHandleForReading.readabilityHandler = nil
                    self.continuation = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard self?.process === process else { return }
                self?.cancel()
            }
        }
        try Task.checkCancellation()
        return result
    }

    public func cancel() {
        guard let process, process.isRunning else { return }
        process.terminate()
    }

    private func receive(_ text: String) {
        output += text
        onOutput?(text)
    }

    private func finish(status: Int32) {
        guard let continuation else { return }
        self.continuation = nil
        pipe?.fileHandleForReading.readabilityHandler = nil
        if let pipe,
           let remaining = try? pipe.fileHandleForReading.readToEnd(),
           !remaining.isEmpty {
            receive(String(decoding: remaining, as: UTF8.self))
        }
        continuation.resume(returning: CommandResult(status: status, output: output))
        process = nil
        pipe = nil
        onOutput = nil
    }
}
