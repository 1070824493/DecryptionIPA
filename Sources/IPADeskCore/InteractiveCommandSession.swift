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
        try process.run()
        // 父进程不再持有从端。按顺序交付 PTY 输出和退出事件，避免漏掉退出前的最后一行错误。
        try? slave.close()
        DispatchQueue.global(qos: .userInitiated).async { [weak self, master, process] in
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = read(master.fileDescriptor, &buffer, buffer.count)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { break }
                let text = String(decoding: buffer.prefix(count), as: UTF8.self)
                DispatchQueue.main.async { [weak self] in self?.onOutput?(text) }
            }
            process.waitUntilExit()
            DispatchQueue.main.async { [weak self] in self?.onTermination?(process.terminationStatus) }
        }
    }

    public func send(_ value: String) throws {
        guard started, process.isRunning else { throw InteractiveSessionError.notRunning }
        try master.write(contentsOf: Data((value + "\n").utf8))
    }

    public func cancel() {
        if process.isRunning { process.terminate() }
    }
}

public enum InteractiveSessionError: LocalizedError {
    case notRunning
    public var errorDescription: String? { "The sign-in process is no longer running." }
}
