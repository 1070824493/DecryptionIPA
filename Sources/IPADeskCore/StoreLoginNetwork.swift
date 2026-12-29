import CFNetwork
import Foundation

public enum StoreLoginNetwork {
    public enum Step: String, Equatable, Sendable {
        case configuration = "获取 App Store 登录配置"
        case authentication = "连接 Apple 认证服务器"
        case device = "检查 Apple 设备认证接口"
    }

    public struct Probe: Sendable {
        let endpoint: StoreLoginEndpoint
        let route: String
        let milliseconds: Int
        let status: Int?
        let error: StoreLoginError?

        public var title: String { endpoint.title }
        public var address: String { endpoint.address }
        public var failure: String? { error?.localizedDescription }
        public var detail: String {
            let http = status.map { " · HTTP \($0)" } ?? ""
            return "\(endpoint.method)\(http) · \(milliseconds) ms · \(route)"
        }

        var diagnostic: String {
            "\(title) · \(address)\n\(detail) · \(failure ?? "已响应")"
        }
    }

    public struct Report: Sendable {
        public let probes: [Probe]
        let detailed: Bool
        public var failures: [Probe] { probes.filter { $0.error != nil } }
        public var diagnostic: String {
            let details = probes.map(\.diagnostic).joined(separator: "\n")
            guard !skipped.isEmpty else { return details }
            return details + "\n未检测（配置地址不可用）· " + skipped.joined(separator: "、")
        }
        public var skipped: [String] {
            guard detailed else { return [] }
            let missing = ([StoreLoginEndpoint.certificate, .setup]).filter { endpoint in
                !probes.contains { $0.endpoint == endpoint }
            }.map(\.title)
            return probes.first?.error == nil ? missing : ["账号认证"] + missing
        }
    }

    struct Failure: LocalizedError {
        let probe: Probe
        var errorDescription: String? { "\(probe.diagnostic)\n未提交账号和密码。" }
    }

    // 设备注册可能因已缓存的设备状态而跳过。额外探测仅用于手动排查，不阻断正常登录。
    @MainActor
    public static func check(detailed: Bool = false, progress: (Step) -> Void) async throws -> Report {
        try await check(detailed: detailed, progress: progress, request: request)
    }

    typealias Request = @MainActor @Sendable (StoreLoginEndpoint) async throws -> CommandResult

    @MainActor
    static func check(detailed: Bool, progress: (Step) -> Void, request: @escaping Request) async throws -> Report {
        try Task.checkCancellation()
        let route = proxySummary
        progress(.configuration)
        let (configuration, configured) = try await probe(.configuration, detailed: detailed, route: route, request: request)
        if !detailed, configuration.error != nil { throw Failure(probe: configuration) }
        try Task.checkCancellation()
        progress(detailed ? .device : .authentication)
        let endpoints = detailed ? configured + [.start, .finish, .store] : configured
        // 每个接口独立超时。保留所有检测结果，不让第一个错误遮住同一网络的其他失败。
        let results = try await withThrowingTaskGroup(of: Probe.self) { group in
            for endpoint in endpoints {
                group.addTask {
                    try await probe(endpoint, detailed: detailed, route: route, request: request).0
                }
            }
            var collected = [Probe]()
            for try await result in group { collected.append(result) }
            return endpoints.compactMap { target in collected.first { $0.endpoint == target } }
        }
        try Task.checkCancellation()
        let report = Report(probes: [configuration] + results, detailed: detailed)
        if !detailed, let failure = report.failures.first { throw Failure(probe: failure) }
        return report
    }

    @MainActor
    private static func probe(_ endpoint: StoreLoginEndpoint, detailed: Bool, route: String,
                              request: Request) async throws -> (Probe, [StoreLoginEndpoint]) {
        try Task.checkCancellation()
        let start = ContinuousClock.now
        var configured: [StoreLoginEndpoint] = []
        var status: Int?
        var failure: StoreLoginError?
        do {
            let result = try await request(endpoint)
            let response = try response(result, head: endpoint.method == "HEAD")
            status = response.status
            if endpoint == .configuration {
                configured = try StoreLoginEndpoint.configured(in: Data(response.body.utf8), detailed: detailed)
            } else if endpoint == .certificate {
                let plist = try? PropertyListDecoder().decode([String: Data].self, from: Data(response.body.utf8))
                guard plist?["sign-sap-setup-cert"]?.isEmpty == false else { throw StoreLoginError.invalidCertificate }
            }
        } catch let cause as StoreLoginError {
            failure = cause
            if case .http(let code) = cause { status = code }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            failure = .probeUnavailable
        }
        let elapsed = start.duration(to: .now).components
        let ms = Int(elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000)
        return (Probe(endpoint: endpoint, route: route, milliseconds: ms, status: status, error: failure), configured)
    }

    private static var systemProxyEnabled: Bool {
        let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any]
        return ["HTTPEnable", "HTTPSEnable", "SOCKSEnable", "ProxyAutoConfigEnable", "ProxyAutoDiscoveryEnable"]
            .contains { settings?[$0] as? Bool == true }
    }

    public static var proxySummary: String {
        systemProxyEnabled ? "直连模式（Mac 系统代理已开启）" : "直连模式"
    }

    @MainActor
    private static func request(_ endpoint: StoreLoginEndpoint) async throws -> CommandResult {
        try await CommandRunner().run(
            executable: URL(fileURLWithPath: "/usr/bin/curl"),
            arguments: probeArguments(endpoint),
            environment: IPAToolService.directEnvironment
        )
    }

    static func probeArguments(_ endpoint: StoreLoginEndpoint) -> [String] {
        // 禁用 ~/.curlrc 和跳转。认证路径只发匿名 HEAD，不提交账号、GUID 或注册数据。
        var arguments = ["-q", "--proxy", "", "--noproxy", "*", "--silent", "--tlsv1.2", "--max-time", "12",
                         "--max-filesize", "1048576", "--write-out", "\n%{http_code} %{http_connect}"]
        if endpoint.method == "HEAD" { arguments += ["--head", "--output", "/dev/null"] }
        if endpoint == .configuration { arguments += ["--header", "Accept: application/xml"] }
        return arguments + ["https://" + endpoint.address + (endpoint == .configuration ? "?ix=6" : "")]
    }

    static func response(_ result: CommandResult, head: Bool) throws -> (status: Int, body: String) {
        guard let separator = result.output.lastIndex(of: "\n") else { throw StoreLoginError.connection }
        let codes = result.output[separator...].split(whereSeparator: \.isWhitespace)
        guard codes.count == 2, let status = Int(codes[0]), let tunnel = Int(codes[1]) else {
            throw StoreLoginError.connection
        }
        if status == 407 || tunnel == 407 { throw StoreLoginError.proxyAuth }
        if tunnel != 0 && tunnel != 200 { throw StoreLoginError.proxy }
        switch result.status {
        case 0: break
        case 5, 97: throw StoreLoginError.proxy
        case 6: throw StoreLoginError.dns
        case 28: throw StoreLoginError.timeout
        case 35, 51, 60: throw StoreLoginError.tls
        case 7, 52, 55, 56: throw StoreLoginError.connection
        default: throw StoreLoginError.probe(result.status)
        }
        // 未登录的 HEAD 常返回 403 或 405，已足以证明 TLS 握手和 HTTP 通信成功。
        if head, (200..<500).contains(status), status != 429, status != 408 { return (status, "") }
        guard status == 200 else { throw StoreLoginError.http(status) }
        return (status, String(result.output[..<separator]))
    }
}
