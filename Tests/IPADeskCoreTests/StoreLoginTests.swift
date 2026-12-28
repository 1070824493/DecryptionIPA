import Foundation
import Testing
@testable import IPADeskCore

struct StoreLoginTests {
    @Test func loginPromptsDistinguishStorageFromApplePasswordAndSupportRetries() {
        #expect(LoginInputRequest.detect(in: "enter pass") == nil)
        #expect(LoginInputRequest.detect(in: "enter password: ") == .password)
        #expect(LoginInputRequest.detect(in: "enter 2FA code: ") == .verificationCode)
        #expect(LoginInputRequest.detect(in: "invalid 2FA code, please try again: ") == .retryCode)
        let prompt = "enter passphrase to unlock /Users/private/.ipatool (this is separate from your Apple ID password): "
        #expect(LoginInputRequest.detect(in: prompt) == .unlockStorage)
        #expect(!LoginInputRequest.unlockMessage.contains("private"))
    }

    @Test func diagnosticsRejectUntrustedVersionAndErrorDetails() throws {
        let valid = CommandResult(status: 0, output: "ipatool version 2.8.3\n")
        #expect(try LoginCompatibility.parseVersion(valid) == "2.8.3")
        let extra = CommandResult(status: 0, output: valid.output + "private@example.com")
        #expect(throws: StoreLoginError.tool) { try LoginCompatibility.parseVersion(extra) }
        let error = NSError(domain: "/Users/private", code: 7, userInfo: [
            NSLocalizedDescriptionKey: "https://private:123456@127.0.0.1"
        ])
        let report = IPAToolService.safeLoginError(error)
        #expect(report.contains("7"))
        #expect(!report.contains("private"))
        #expect(!report.contains("123456"))
        #expect(!report.contains("127.0.0.1"))
    }

    @Test func stateDirectoryCheckIsReadOnlyAndHandlesXDG() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let env = ["HOME": root.path, "XDG_STATE_HOME": root.appendingPathComponent("state").path]
        #expect(LoginCompatibility.canUseStateDirectory(env))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        try Data().write(to: root.appendingPathComponent("state"))
        #expect(!LoginCompatibility.canUseStateDirectory(env))
        try FileManager.default.createDirectory(at: root.appendingPathComponent(".ipatool"), withIntermediateDirectories: false)
        #expect(LoginCompatibility.canUseStateDirectory(env))
    }

    @Test func configurationOnlyAcceptsAppleAuthenticationHosts() throws {
        func host(_ url: String, nested: Bool = false) throws -> String {
            let fields = ["authenticateAccount": url]
            let plist: [String: Any] = nested ? ["urlBag": fields] : fields
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            return try StoreLoginNetwork.authenticationHost(in: data)
        }
        #expect(try host("https://auth.itunes.apple.com/auth/v1/native/fast") == "auth.itunes.apple.com")
        #expect(try host("https://p12-buy.itunes.apple.com/", nested: true) == "p12-buy.itunes.apple.com")
        for address in ["https://auth.itunes.apple.com.example.org", "http://buy.itunes.apple.com/",
                        "https://user@buy.itunes.apple.com/", "https://auth.itunes.apple.com:8080/"] {
            #expect(throws: StoreLoginError.invalidConfiguration) { try host(address) }
        }
        #expect(throws: StoreLoginError.invalidConfiguration) {
            try StoreLoginNetwork.authenticationHost(in: Data("<html>Sign in to Wi-Fi</html>".utf8))
        }
    }

    @Test func proxySelectionIsPerHostAndKeepsAddressesPrivate() {
        let env = ["HTTPS_PROXY": "socks5://secret@localhost:7890", "https_proxy": "http://localhost:8888",
                   "NO_PROXY": "*.itunes.apple.com:80, init.itunes.apple.com:443", "ALL_PROXY": "http://localhost:9999"]
        let config = StoreLoginNetwork.Route(host: "init.itunes.apple.com", environment: env, systemProxy: true)
        #expect(config.environment["https_proxy"] == "")
        #expect(config.environment["ALL_PROXY"] == "")
        let auth = StoreLoginNetwork.Route(host: "auth.itunes.apple.com", environment: env, systemProxy: true)
        #expect(auth.environment["https_proxy"] == "socks5h://secret@localhost:7890")
        #expect(!auth.label.contains("secret"))
        let system = StoreLoginNetwork.Route(host: "auth.itunes.apple.com", environment: [:], systemProxy: true)
        #expect(system.label.contains("系统代理"))
        #expect(system.environment["https_proxy"] == "")
    }

    @Test func probeDistinguishesAnonymousHTTPFromProxyAndTransportFailures() throws {
        func response(_ status: Int32, _ codes: String, step: StoreLoginNetwork.Step = .authentication) throws -> String {
            let result = CommandResult(status: status, output: "body\n" + codes)
            return try StoreLoginNetwork.response(result, step: step, usingProxy: true)
        }
        #expect(try response(0, "200 000", step: .configuration) == "body")
        #expect(try response(0, "403 200") == "")
        #expect(throws: StoreLoginError.http(403)) { try response(0, "403 200", step: .configuration) }
        #expect(throws: StoreLoginError.proxyAuth) { try response(56, "000 407") }
        #expect(throws: StoreLoginError.proxy) { try response(7, "000 000") }
        #expect(throws: StoreLoginError.timeout) { try response(28, "000 200") }
        #expect(throws: StoreLoginError.tls) { try response(60, "000 200") }
        #expect(throws: StoreLoginError.dns) { try response(6, "000 000") }
        #expect(throws: StoreLoginError.http(503)) { try response(0, "503 200") }
    }

    @Test func loginFailuresIdentifyStepWithoutEchoingTerminalContent() {
        let examples = [
            ("get Store authentication bag: dial tcp: lookup init.itunes.apple.com: no such host", "获取登录配置", "DNS"),
            ("prepare Apple authentication: x509: unknown authority", "准备设备认证", "安全连接"),
            ("sign-in request failed: client.timeout exceeded", "Apple 账号认证", "超时"),
            ("sign-in request failed: HTTP 429", "Apple 账号认证", "HTTP 429"),
            ("2FA verification request failed: proxyconnect tcp", "双重认证", "代理"),
            ("apple did not complete verification; try a fresh 2FA code", "双重认证", "六位"),
            ("account is disabled", "Apple 账号认证", "停用"),
            ("failed to save account in keychain", "保存钥匙串会话", "钥匙串"),
            ("keychain passphrase is required", "解锁本机凭据存储", "解锁口令"),
            ("failed to create state directory: permission denied", "初始化本地目录", "权限"),
            ("invalid or expired 2FA code", "双重认证", "六位"),
            ("get Store machine identity: failed", "设备标识", "网络接口"),
            ("unrecognized", "Apple 账号认证", "未识别")
        ]
        for (output, stage, reason) in examples {
            let message = IPAToolService.loginFailure(
                output: output + " private@example.com 123456", status: 1,
                verifyingCode: false, waitingForPassword: false
            )
            #expect(message.contains(stage))
            #expect(message.contains(reason))
            #expect(!message.contains("private"))
            #expect(!message.contains("123456"))
        }
    }

    @Test @MainActor func interactiveLoginDeliversFinalErrorBeforeExit() async throws {
        let session = try InteractiveCommandSession(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "printf 'enter password: '; read -r value; printf 'sign-in request failed: timeout' >&2; exit 1"]
        )
        var output = ""
        var status: Int32?
        session.onOutput = { [weak session] chunk in
            output += chunk
            if chunk.contains("password") { try? session?.send("dummy") }
        }
        session.onTermination = { status = $0 }
        try session.start()
        defer { session.cancel() }
        let deadline = ContinuousClock.now + .seconds(3)
        while status == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(status == 1)
        #expect(output.hasSuffix("sign-in request failed: timeout"))
        #expect(!output.contains("dummy"))
    }
}
