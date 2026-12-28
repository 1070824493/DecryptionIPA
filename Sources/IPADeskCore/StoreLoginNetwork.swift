import CFNetwork
import Foundation

/// 与 ipatool 一致，先读取登录配置，再检查配置指定的认证主机。
public enum StoreLoginNetwork {
    public enum Step: String, Equatable, Sendable {
        case configuration = "获取 App Store 登录配置"
        case authentication = "连接 Apple 认证服务器"
    }

    struct Failure: LocalizedError {
        let step: Step
        let route: String
        let cause: StoreLoginError

        var errorDescription: String? {
            "\(step.rawValue)失败 · \(route)\n\(cause.localizedDescription)\n未提交账号和密码。"
        }
    }

    private static var systemProxyEnabled: Bool {
        let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any]
        return ["HTTPSEnable", "SOCKSEnable", "ProxyAutoConfigEnable", "ProxyAutoDiscoveryEnable"]
            .contains { settings?[$0] as? Bool == true }
    }

    public static var proxySummary: String {
        let route = Route(host: "init.itunes.apple.com", environment: ProcessInfo.processInfo.environment,
                          systemProxy: systemProxyEnabled)
        return "配置请求代理设置（\(route.label)）"
    }

    @MainActor
    public static func check(progress: (Step) -> Void) async throws -> String {
        try Task.checkCancellation()
        let systemProxy = systemProxyEnabled
        let environment = ProcessInfo.processInfo.environment
        var step = Step.configuration
        var route = Route(host: "init.itunes.apple.com", environment: environment, systemProxy: systemProxy)
        do {
            progress(step)
            let bag = try await request(route, step: step)
            let host = try authenticationHost(in: Data(bag.utf8))
            let configurationRoute = route.label
            step = .authentication
            route = Route(host: host, environment: environment, systemProxy: systemProxy)
            try Task.checkCancellation()
            progress(step)
            _ = try await request(route, step: step)
            return "登录配置可用（\(configurationRoute)）\n认证服务器可达（\(route.label)）"
        } catch let cause as StoreLoginError {
            throw Failure(step: step, route: route.label, cause: cause)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw Failure(step: step, route: route.label, cause: .probeUnavailable)
        }
    }

    static func authenticationHost(in data: Data) throws -> String {
        struct Bag: Decodable {
            struct Endpoints: Decodable { let authenticateAccount: String? }
            let urlBag: Endpoints?
            let authenticateAccount: String?
        }
        let bag = try? PropertyListDecoder().decode(Bag.self, from: data)
        guard let address = bag?.urlBag?.authenticateAccount ?? bag?.authenticateAccount,
              let url = URLComponents(string: address), url.scheme == "https",
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased(),
              host == "auth.itunes.apple.com" || host == "buy.itunes.apple.com"
                || host.wholeMatch(of: /[a-z0-9-]+-buy\.itunes\.apple\.com/) != nil else {
            throw StoreLoginError.invalidConfiguration
        }
        return host
    }

    // Go 的 HTTPS_PROXY 优先于小写变量，不读取 ALL_PROXY 或系统 PAC。
    // 按 Apple 域名处理 NO_PROXY，避免 curl 对 *.域名、端口和 SOCKS DNS 的不同默认行为。
    struct Route {
        let host: String
        let label: String
        let environment: [String: String]

        init(host: String, environment: [String: String], systemProxy: Bool) {
            self.host = host
            func value(_ key: String) -> String {
                [key, key.lowercased()].compactMap { environment[$0] }.first { !$0.isEmpty } ?? ""
            }
            var proxy = value("HTTPS_PROXY")
            let bypass = value("NO_PROXY").split(separator: ",").contains { entry in
                var domain = entry.trimmingCharacters(in: .whitespaces).lowercased()
                if domain == "*" { return true }
                if domain.hasSuffix(":443") { domain.removeLast(4) }
                if domain.hasPrefix("*.") { domain.removeFirst() }
                if domain.hasPrefix(".") { return host.hasSuffix(domain) }
                return host == domain || host.hasSuffix("." + domain)
            }
            if proxy.isEmpty {
                label = systemProxy ? "系统代理已开，未设 HTTPS_PROXY" : "未设 HTTPS_PROXY"
            } else if bypass {
                label = "按 NO_PROXY 直连"
                proxy = ""
            } else {
                label = "使用 HTTPS_PROXY"
                if proxy.hasPrefix("socks5://") {
                    proxy = "socks5h://" + proxy.dropFirst("socks5://".count)
                }
            }
            self.environment = ["HTTPS_PROXY": proxy, "https_proxy": proxy, "NO_PROXY": "", "no_proxy": "",
                                "ALL_PROXY": "", "all_proxy": ""]
        }
    }

    @MainActor
    private static func request(_ route: Route, step: Step) async throws -> String {
        // 禁用 ~/.curlrc 和重定向。只取公开配置和主机响应，不传账号、GUID 或认证数据。
        var arguments = ["-q", "--silent", "--tlsv1.2", "--max-time", "12",
                         "--max-filesize", "1048576", "--write-out", "\n%{http_code} %{http_connect}"]
        let base = "https://\(route.host)/"
        switch step {
        case .configuration: arguments += ["--header", "Accept: application/xml", base + "bag.xml?ix=6"]
        case .authentication: arguments += ["--head", "--output", "/dev/null", base]
        }
        let result = try await CommandRunner().run(
            executable: URL(fileURLWithPath: "/usr/bin/curl"),
            arguments: arguments,
            environment: route.environment
        )
        return try response(result, step: step, usingProxy: route.environment["HTTPS_PROXY"] != "")
    }

    static func response(_ result: CommandResult, step: Step, usingProxy: Bool) throws -> String {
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
        case 7 where usingProxy: throw StoreLoginError.proxy
        case 28: throw StoreLoginError.timeout
        case 35, 51, 60: throw StoreLoginError.tls
        case 7, 52, 55, 56: throw StoreLoginError.connection
        default: throw StoreLoginError.probe(result.status)
        }
        // 未登录的 HEAD 常返回 403 或 405，已足以证明 TLS 握手和 HTTP 通信成功。
        if step == .authentication, (200..<500).contains(status), status != 429, status != 408 { return "" }
        guard status == 200 else { throw StoreLoginError.http(status) }
        return String(result.output[..<separator])
    }
}
