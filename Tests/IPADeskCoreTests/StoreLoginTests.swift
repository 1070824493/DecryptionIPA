import Foundation
import Testing
@testable import IPADeskCore

struct StoreLoginTests {
    private var repositoryTools: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".tools/bin")
    }

    @Test func repositoryAssetsPopulateAnEmptyCacheAndRepairOneFile() throws {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: cache) }
        func prepare() throws -> String {
            try LoginDependencies.prepare(version: LoginAsset.toolVersion, tools: repositoryTools, cache: cache)
        }
        let count = LoginAsset.apple.count
        #expect(try prepare().contains("本次安装 \(count) 项"))
        #expect(try prepare().contains("本次安装 0 项"))
        let directory = cache.appendingPathComponent(LoginAsset.cacheDirectory)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(Set(files) == Set(LoginAsset.apple.map(\.name)))
        let damaged = directory.appendingPathComponent(try #require(files.first))
        try Data("damaged".utf8).write(to: damaged)
        #expect(try prepare().contains("本次安装 1 项"))
    }

    @Test func explicitPasswordErrorsTakePrecedenceOverAmbiguousCodePrompts() {
        #expect(LoginInputRequest.detect(in: "invalid credentials\nenter 2FA code: ") == .credentialsRejected)
        #expect(LoginInputRequest.detect(in: "账号或密码不正确\nenter auth code: ") == .credentialsRejected)
        #expect(LoginInputRequest.detect(in: "enter 2FA co") == nil)
        #expect(LoginInputRequest.detect(in: "enter 2FA code: ") == .verificationCode)
        let error = IPAToolService.loginFailure(output: "Your Apple Account or password is incorrect.",
                                               status: 1, verifyingCode: true, waitingForPassword: false)
        #expect(error.contains("账号或密码"))
        #expect(!error.contains("验证码"))
    }

    @Test func internalPackageRejectsMissingOrUnrelatedFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let tools = root.appendingPathComponent("Tools")
        let source = tools.appendingPathComponent(LoginAsset.bundleDirectory)
        let cache = root.appendingPathComponent("Cache")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: tools.appendingPathComponent("Unicorn"),
                                                  withDestinationURL: repositoryTools.appendingPathComponent("Unicorn"))
        try Data("unrelated".utf8).write(to: source.appendingPathComponent("cookies"))
        #expect(LoginAsset.apple.count == 7)
        #expect(throws: StoreLoginError.assetIntegrity("AppleMediaServices")) {
            try LoginDependencies.prepare(version: "2.8.3", tools: tools, cache: cache)
        }
        #expect(!FileManager.default.fileExists(atPath: cache.appendingPathComponent(LoginAsset.cacheDirectory).path))
    }

    @Test func staticAssetIgnoresExtraFilesAndRejectsSymbolicLinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = root.appendingPathComponent("cache")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let asset = LoginAsset(name: "example", size: 3, digest: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        let extra = root.appendingPathComponent("other")
        let file = root.appendingPathComponent(asset.name)
        try Data("abc".utf8).write(to: extra)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: extra)
        #expect(throws: LoginAsset.InstallError.invalidSource) { try asset.install(from: root, into: cache) }
        try FileManager.default.removeItem(at: file)
        try Data("abc".utf8).write(to: file)
        #expect(try asset.install(from: root, into: cache))
        #expect(try !asset.install(from: root, into: cache))
        #expect(try FileManager.default.contentsOfDirectory(atPath: cache.path) == ["example"])
    }

    @Test func offlineRuntimeInstallsOnceAndRepairsCorruptCache() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let tools = root.appendingPathComponent("Tools")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: tools.appendingPathComponent("Unicorn"),
                                                  withDestinationURL: repositoryTools.appendingPathComponent("Unicorn"))
        let missing = root.appendingPathComponent("no-bundle")
        let destination = root.appendingPathComponent(LoginDependencies.relativePath)
        let first = try LoginDependencies.prepare(version: "2.8.3", tools: tools, cache: root)
        #expect(first.contains("从 App 安装"))
        #expect(first.contains("仍需下载"))
        let original = try Data(contentsOf: destination)
        let cached = try LoginDependencies.prepare(version: "2.8.3", tools: missing, cache: root)
        #expect(cached.contains("本地缓存已校验"))

        var damaged = original
        damaged[0] ^= 1
        try damaged.write(to: destination)
        _ = try LoginDependencies.prepare(version: "2.8.3", tools: tools, cache: root)
        #expect(try Data(contentsOf: destination) == original)
    }

    @Test func invalidBundledRuntimeIsNeverInstalled() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Unicorn")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("invalid".utf8).write(to: folder.appendingPathComponent("libunicorn.2.dylib"))
        #expect(throws: StoreLoginError.runtimeIntegrity) {
            try LoginDependencies.prepare(version: "2.8.3", tools: root, cache: root)
        }
        _ = try LoginDependencies.prepare(version: "different", tools: root, cache: root)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(LoginDependencies.relativePath).path))
    }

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
            return try #require(StoreLoginEndpoint.configured(in: data, detailed: false).first?.host)
        }
        #expect(try host("https://auth.itunes.apple.com/auth/v1/native/fast") == "auth.itunes.apple.com")
        #expect(try host("https://p12-buy.itunes.apple.com/", nested: true) == "p12-buy.itunes.apple.com")
        for address in ["https://auth.itunes.apple.com.example.org", "http://buy.itunes.apple.com/",
                        "https://user@buy.itunes.apple.com/", "https://auth.itunes.apple.com:8080/"] {
            #expect(throws: StoreLoginError.invalidConfiguration) { try host(address) }
        }
        #expect(throws: StoreLoginError.invalidConfiguration) {
            try StoreLoginEndpoint.configured(in: Data("<html>Sign in to Wi-Fi</html>".utf8), detailed: false)
        }
    }

    @Test func ipatoolAndNetworkChecksIgnoreInheritedProxies() {
        let proxyKeys = ["HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy"]
        var inherited = Dictionary(uniqueKeysWithValues: proxyKeys.map { ($0, "http://secret@localhost:7890") })
        inherited["NO_PROXY"] = "localhost"
        inherited["no_proxy"] = "example.org"
        inherited["HOME"] = "/home/test"
        let child = inherited.merging(IPAToolService.directEnvironment) { _, override in override }
        for key in proxyKeys { #expect(child[key] == "") }
        #expect(child["NO_PROXY"] == "*")
        #expect(child["no_proxy"] == "*")
        #expect(child["HOME"] == inherited["HOME"])
        #expect(!child.values.contains(where: { $0.contains("secret") }))
        let options = StoreLoginNetwork.probeArguments(.configuration)
        #expect(Array(options.prefix(5)) == ["-q", "--proxy", "", "--noproxy", "*"])
    }

    @Test func probeDistinguishesAnonymousHTTPFromProxyAndTransportFailures() throws {
        func response(_ status: Int32, _ codes: String, step: StoreLoginNetwork.Step = .authentication) throws -> String {
            let result = CommandResult(status: status, output: "body\n" + codes)
            return try StoreLoginNetwork.response(result, head: step == .authentication).body
        }
        #expect(try response(0, "200 000", step: .configuration) == "body")
        #expect(try response(0, "403 200") == "")
        #expect(throws: StoreLoginError.http(403)) { try response(0, "403 200", step: .configuration) }
        #expect(throws: StoreLoginError.proxyAuth) { try response(56, "000 407") }
        #expect(throws: StoreLoginError.connection) { try response(7, "000 000") }
        #expect(throws: StoreLoginError.timeout) { try response(28, "000 200") }
        #expect(throws: StoreLoginError.tls) { try response(60, "000 200") }
        #expect(throws: StoreLoginError.dns) { try response(6, "000 000") }
        #expect(throws: StoreLoginError.http(503)) { try response(0, "503 200") }
    }

    @Test func loginFailuresIdentifyStepWithoutEchoingTerminalContent() {
        let examples = [
            ("get Store authentication bag: dial tcp: lookup init.itunes.apple.com: no such host", "获取登录配置", "DNS"),
            ("prepare Apple authentication: x509: unknown authority", "准备设备认证", "安全连接"),
            ("prepare Apple authentication: load anisette assets: open remote image: timeout", "分段读取 Apple 固件", "超时"),
            ("prepare Apple authentication: download Unicorn 2.1.4: timeout", "准备 Unicorn 运行库", "超时"),
            ("prepare Apple authentication: send anisette provisioning request: timeout", "连接 Apple 设备认证服务", "超时"),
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
