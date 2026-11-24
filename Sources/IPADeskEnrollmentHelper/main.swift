import Foundation
import Security
import Darwin

@objc(EnrollmentExporting) protocol EnrollmentExporting: NSObjectProtocol {
    func exportEnrollment(reply: @escaping (NSData?, String?) -> Void)
}

@main
enum IPADeskEnrollmentHelper {
    static func main() {
        let listener = NSXPCListener.service()
        let delegate = HelperDelegate()
        listener.delegate = delegate
        listener.resume()
        RunLoop.current.run()
    }
}

private final class HelperDelegate: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard let consoleUser = SignedClientVerifier.consoleUserIdentifier,
              connection.effectiveUserIdentifier == consoleUser,
              SignedClientVerifier.isTrusted(pid: connection.processIdentifier) else { return false }
        connection.exportedInterface = NSXPCInterface(with: EnrollmentExporting.self)
        connection.exportedObject = EnrollmentExporter()
        connection.resume()
        return true
    }
}

private final class EnrollmentExporter: NSObject, EnrollmentExporting {
    func exportEnrollment(reply: @escaping (NSData?, String?) -> Void) {
        do {
            reply(try Self.capture() as NSData, nil)
        } catch {
            reply(nil, "Could not read Mac App Store enrollment. Confirm that the native App Store is signed in and an iOS app has been installed and opened.")
        }
    }

    private static func capture() throws -> Data {
        guard let appRoot = applicationBundleRoot() else { throw HelperError.appBundleUnavailable }
        let unfairplay = appRoot.appendingPathComponent("Contents/Resources/Tools/unfairplay")
        guard FileManager.default.isExecutableFile(atPath: unfairplay.path) else { throw HelperError.toolUnavailable }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ipadesk-enrollment-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }

        let output = directory.appendingPathComponent("enrollment.snapshot")
        let process = Process()
        let pipe = Pipe()
        process.executableURL = unfairplay
        process.arguments = ["export-enrollment", "--output", output.path]
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        _ = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw HelperError.captureFailed }

        let data = try Data(contentsOf: output, options: [.mappedIfSafe])
        guard !data.isEmpty else { throw HelperError.emptySnapshot }
        return data
    }

    private static func applicationBundleRoot() -> URL? {
        var candidate = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        while candidate.path != "/" {
            if candidate.pathExtension == "app" { return candidate }
            candidate.deleteLastPathComponent()
        }
        return nil
    }
}

private enum HelperError: Error {
    case appBundleUnavailable
    case toolUnavailable
    case captureFailed
    case emptySnapshot
}

private enum SignedClientVerifier {
    static var consoleUserIdentifier: uid_t? {
        let descriptor = Darwin.open("/dev/console", O_RDONLY)
        guard descriptor >= 0 else { return nil }
        defer { _ = Darwin.close(descriptor) }
        var information = stat()
        guard Darwin.fstat(descriptor, &information) == 0 else { return nil }
        return information.st_uid
    }

    static func isTrusted(pid: pid_t) -> Bool {
        guard let helperInfo = signingInfo(for: selfCode()),
              let team = helperInfo.teamIdentifier,
              let clientInfo = signingInfo(for: guestCode(pid: pid)),
              clientInfo.identifier == "com.ipadesk.app",
              clientInfo.teamIdentifier == team else {
            return false
        }
        return true
    }

    private static func selfCode() -> SecCode? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess else { return nil }
        return code
    }

    private static func guestCode(pid: pid_t) -> SecCode? {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess else { return nil }
        return code
    }

    private static func signingInfo(for code: SecCode?) -> (identifier: String?, teamIdentifier: String?)? {
        guard let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let values = information as? [String: Any] else { return nil }
        return (
            values[kSecCodeInfoIdentifier as String] as? String,
            values[kSecCodeInfoTeamIdentifier as String] as? String
        )
    }
}
