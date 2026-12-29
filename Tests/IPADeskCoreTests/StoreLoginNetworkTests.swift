import Foundation
import Testing
@testable import IPADeskCore

struct StoreLoginNetworkTests {
    private static let configuration = CommandResult(status: 0, output: """
    <plist><dict><key>urlBag</key><dict>
    <key>authenticateAccount</key><string>https://auth.itunes.apple.com/auth/v1/native/fast?guid=private</string>
    <key>sign-sap-setup-cert</key><string>https://s.mzstatic.com/sap/setupCert.plist?token=private</string>
    <key>sign-sap-setup</key><string>https://fpinit.itunes.apple.com/v1/signSapSetup/legacy</string>
    </dict></dict></plist>
    200 000
    """)

    @MainActor @Test func manualCheckKeepsIndependentFailuresInDirectMode() async throws {
        let report = try await StoreLoginNetwork.check(detailed: true, progress: { _ in }) { endpoint in
            let arguments = StoreLoginNetwork.probeArguments(endpoint)
            #expect(!arguments.joined().contains("private"))
            #expect(!arguments.contains("--location"))
            #expect(!arguments.contains("POST"))
            if endpoint == .configuration { return Self.configuration }
            if endpoint == .certificate {
                #expect(!arguments.contains("--head"))
                return CommandResult(status: 0, output: "<plist><dict><key>sign-sap-setup-cert</key><data>YWJj</data></dict></plist>\n200 000")
            }
            #expect(arguments.contains("--head"))
            switch endpoint {
            case .start: return CommandResult(status: 0, output: "\n401 200")
            case .finish: return CommandResult(status: 28, output: "\n000 200")
            case .store: return CommandResult(status: 56, output: "\n000 407")
            default: return CommandResult(status: 0, output: "\n405 200")
            }
        }
        #expect(report.probes.count == 7)
        #expect(report.probes.allSatisfy { $0.detail.contains("直连模式") })
        #expect(report.skipped.isEmpty)
        #expect(report.failures.map(\.endpoint) == [.finish, .store])
        #expect(report.failures.first?.error == .timeout)
        #expect(report.failures.last?.error == .proxyAuth)
        #expect(report.diagnostic.contains("gsa.apple.com/grandslam/MidService/finishMachineProvisioning"))
        #expect(report.diagnostic.contains("HTTP 401"))
        #expect(!report.diagnostic.contains("private"))
    }

    @MainActor @Test func failedConfigurationStillChecksFixedDeviceEndpoints() async throws {
        let report = try await StoreLoginNetwork.check(detailed: true, progress: { _ in }) { endpoint in
            if endpoint == .configuration { return CommandResult(status: 28, output: "\n000 000") }
            return CommandResult(status: 0, output: "\n405 000")
        }
        #expect(report.probes.map(\.endpoint) == [.configuration, .start, .finish, .store])
        #expect(report.failures.map(\.endpoint) == [.configuration])
        #expect(report.skipped.count == 3)
        #expect(report.diagnostic.contains("未检测"))
    }

    @MainActor @Test func automaticPreflightDoesNotProbeDeviceOrLoginPaths() async throws {
        let report = try await StoreLoginNetwork.check(detailed: false, progress: { _ in }) { endpoint in
            if endpoint == .configuration { return Self.configuration }
            return CommandResult(status: 0, output: "\n403 200")
        }
        #expect(report.probes.map(\.address) == ["init.itunes.apple.com/bag.xml", "auth.itunes.apple.com/"])
        #expect(report.skipped.isEmpty)
    }

    @MainActor @Test func noRequestsToUntrustedConfigurationHosts() async throws {
        let report = try await StoreLoginNetwork.check(detailed: true, progress: { _ in }) { endpoint in
            if endpoint == .configuration {
                let body = Self.configuration.output.replacingOccurrences(of: "fpinit.itunes.apple.com", with: "bad.example")
                return CommandResult(status: 0, output: body)
            }
            if endpoint == .certificate { return CommandResult(status: 0, output: "<html>portal</html>\n200 000") }
            return CommandResult(status: 0, output: "\n401 000")
        }
        #expect(report.skipped == [StoreLoginEndpoint.setup.title])
        #expect(report.failures.first?.error == .invalidCertificate)
        #expect(!report.diagnostic.contains("bad.example"))
        #expect(!report.diagnostic.contains("portal"))
    }

    @Test func realLoginErrorsExposeOnlyKnownHostAndPath() {
        for endpoint in StoreLoginEndpoint.deviceChecks + [.configuration] {
            let text = #"Post "https://\#(endpoint.address)?guid=secret&account=user@example.org": context deadline exceeded"#
            let message = IPAToolService.loginFailure(output: text, status: 1, verifyingCode: false, waitingForPassword: false)
            #expect(message.contains(endpoint.address))
            #expect(message.contains("超时"))
            #expect(!message.contains("secret"))
            #expect(!message.contains("@"))
        }
        for text in ["request timeout", "Post https://evil.example/secret: timeout",
                     "Get https://user:secret@gsa.apple.com/grandslam/MidService/startMachineProvisioning timeout"] {
            let message = IPAToolService.loginFailure(output: text, status: 1, verifyingCode: false, waitingForPassword: false)
            #expect(message.contains("未返回具体接口"))
            #expect(!message.contains("secret"))
        }
    }
}
