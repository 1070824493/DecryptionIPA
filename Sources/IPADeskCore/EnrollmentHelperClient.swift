import Foundation
import ServiceManagement

public let enrollmentHelperMachService = "com.ipadesk.app.enrollment"
public let enrollmentHelperLaunchDaemonPlist = "com.ipadesk.app.enrollment.plist"

@objc(EnrollmentExporting) public protocol EnrollmentExporting: NSObjectProtocol {
    func exportEnrollment(reply: @escaping (NSData?, String?) -> Void)
}

public enum EnrollmentHelperState: Equatable, Sendable {
    case unavailable
    case notRegistered
    case requiresApproval
    case enabled
}

@MainActor
public final class EnrollmentHelperClient {
    private let service: SMAppService

    public init() {
        service = SMAppService.daemon(plistName: enrollmentHelperLaunchDaemonPlist)
    }

    public var state: EnrollmentHelperState {
        guard #available(macOS 13.0, *) else { return .unavailable }
        return switch service.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notRegistered: .notRegistered
        case .notFound: .unavailable
        @unknown default: .unavailable
        }
    }

    public func requestRegistration() throws {
        guard #available(macOS 13.0, *) else { throw EnrollmentHelperError.unsupportedOS }
        try service.register()
    }

    public func openApprovalSettings() {
        guard #available(macOS 13.0, *) else { return }
        SMAppService.openSystemSettingsLoginItems()
    }

    public func exportEnrollment() async throws -> Data {
        guard state == .enabled else { throw EnrollmentHelperError.approvalRequired }
        return try await withCheckedThrowingContinuation { continuation in
            let gate = EnrollmentReplyGate(continuation)
            let connection = NSXPCConnection(machServiceName: enrollmentHelperMachService, options: .privileged)
            connection.remoteObjectInterface = NSXPCInterface(with: EnrollmentExporting.self)
            connection.invalidationHandler = {
                gate.fail(EnrollmentHelperError.connectionInterrupted)
            }
            connection.interruptionHandler = {
                gate.fail(EnrollmentHelperError.connectionInterrupted)
            }
            connection.resume()

            guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
                connection.invalidate()
                gate.fail(error)
            }) as? EnrollmentExporting else {
                connection.invalidate()
                gate.fail(EnrollmentHelperError.invalidResponse)
                return
            }

            proxy.exportEnrollment { data, message in
                connection.invalidate()
                if let data {
                    gate.succeed(data as Data)
                } else {
                    gate.fail(EnrollmentHelperError.exportFailed(message ?? "Enrollment export failed."))
                }
            }
        }
    }
}

private final class EnrollmentReplyGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, Error>?

    init(_ continuation: CheckedContinuation<Data, Error>) {
        self.continuation = continuation
    }

    func succeed(_ data: Data) { complete(.success(data)) }
    func fail(_ error: Error) { complete(.failure(error)) }

    private func complete(_ result: Result<Data, Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}

public enum EnrollmentHelperError: LocalizedError {
    case unsupportedOS
    case approvalRequired
    case connectionInterrupted
    case invalidResponse
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedOS:
            "Enrollment export requires macOS 13 or later."
        case .approvalRequired:
            "Allow the IPA Decryption enrollment helper in System Settings, then try again."
        case .connectionInterrupted:
            "The enrollment helper connection was interrupted."
        case .invalidResponse:
            "The enrollment helper returned an invalid response."
        case .exportFailed(let message):
            message
        }
    }
}
