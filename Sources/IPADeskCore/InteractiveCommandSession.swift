import Darwin
import Foundation

@MainActor
public final class InteractiveCommandSession {
    public var onOutput: (@MainActor (String) -> Void)?
    public var onTermination: (@MainActor (Int32) -> Void)?

    private let process = Process()
    private let master: FileHandle
    private let slave: FileHandle
    private var started = false

    public init(executable: URL, arguments: [String], environment: [String: String] = [:]) throws {
        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        guard openpty(&masterFD, &slaveFD, nil, nil, nil) == 0 else {
            throw POSIXError(.init(rawValue: errno) ?? .EIO)
        }

        var terminal = termios()
        if tcgetattr(slaveFD, &terminal) == 0 {
            terminal.c_lflag &= ~tcflag_t(ECHO)
            _ = tcsetattr(slaveFD, TCSANOW, &terminal)
        }

        master = FileHandle(fileDescriptor: masterFD, closeOnDealloc: true)
        slave = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: true)
        process.executableURL = executable
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        process.standardInput = slave
        process.standardOutput = slave
        process.standardError = slave
    }

    public func start() throws {
        guard !started else { return }
        started = true
        master.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let text = String(decoding: data, as: UTF8.self)
            Task { @MainActor [weak self] in self?.onOutput?(text) }
        }
        process.terminationHandler = { [weak self] process in
            Task { @MainActor [weak self] in self?.onTermination?(process.terminationStatus) }
        }
        try process.run()
    }

    public func send(_ value: String) throws {
        guard started, process.isRunning else { throw InteractiveSessionError.notRunning }
        try master.write(contentsOf: Data((value + "\n").utf8))
    }

    public func cancel() {
        if process.isRunning { process.terminate() }
        master.readabilityHandler = nil
    }
}

public enum InteractiveSessionError: LocalizedError {
    case notRunning
    public var errorDescription: String? { "The sign-in process is no longer running." }
}
