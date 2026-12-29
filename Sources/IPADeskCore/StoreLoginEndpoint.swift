import Foundation

/// 仅使用 ipatool 2.8.3 已知的 HTTPS 主机和路径。探测和报错共用这份清单。
struct StoreLoginEndpoint: Sendable, Equatable {
    let title: String
    let host: String
    let path: String

    var address: String { host + path }
    var method: String { self == .configuration || self == .certificate ? "GET" : "HEAD" }

    static let configuration = Self(title: "登录配置", host: "init.itunes.apple.com", path: "/bag.xml")
    static let start = Self(title: "开始设备注册", host: "gsa.apple.com", path: "/grandslam/MidService/startMachineProvisioning")
    static let finish = Self(title: "完成设备注册", host: "gsa.apple.com", path: "/grandslam/MidService/finishMachineProvisioning")
    static let store = Self(title: "商店设备注册", host: "auth.itunes.apple.com", path: "/auth/v1/otp/1.5/finish")
    static let certificate = Self(title: "获取认证证书", host: "s.mzstatic.com", path: "/sap/setupCert.plist")
    static let setup = Self(title: "初始化设备认证", host: "fpinit.itunes.apple.com", path: "/v1/signSapSetup/legacy")
    static let deviceChecks: [Self] = [.start, .finish, .store, .certificate, .setup]

    /// 不将配置或终端输出中的任意 URL、查询参数和设备标识带到请求及诊断中。
    static func known(_ address: String) -> Self? {
        guard let url = URLComponents(string: address), url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, url.port == nil || url.port == 443,
              let host = url.host?.lowercased() else { return nil }
        let path = url.percentEncodedPath.lowercased()
        if let endpoint = ([configuration] + deviceChecks).first(where: {
            $0.host == host && $0.path.lowercased() == path
        }) { return endpoint }
        let isNative = host == "auth.itunes.apple.com"
        let isStore = host == "buy.itunes.apple.com" || host.wholeMatch(of: /p[0-9]{1,5}-buy\.itunes\.apple\.com/) != nil
        let canonical: String
        if isNative && ["/auth/v1/native", "/auth/v1/native/", "/auth/v1/native/fast", "/auth/v1/native/fast/"].contains(path) {
            canonical = path
        } else if isStore && ["/webobjects/mzfinance.woa/wa/authenticate", "/webobjects/mzfinance.woa/wa/authenticate/"].contains(path) {
            canonical = "/WebObjects/MZFinance.woa/wa/authenticate/"
        } else if (isStore || isNative) && (path == "/" || path.isEmpty) {
            canonical = "/"
        } else {
            return nil
        }
        return Self(title: "账号认证", host: host, path: canonical)
    }

    /// Go 的网络错误通常包含请求 URL。仅展示确认过的接口，不猜测超时发生在哪个阶段。
    static func reported(in text: String) -> Self? {
        for match in text.matches(of: #/https://[^\s"<>\\?#]+/#).reversed() {
            if let endpoint = known(String(match.output)) { return endpoint }
        }
        return nil
    }

    static func configured(in data: Data, detailed: Bool) throws -> [Self] {
        guard let bag = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw StoreLoginError.invalidConfiguration
        }
        let nested = bag["urlBag"] as? [String: Any]
        func value(_ key: String) -> String? { (nested?[key] ?? bag[key]) as? String }
        guard let address = value("authenticateAccount"), let auth = known(address),
              auth != .configuration, !deviceChecks.contains(auth) else { throw StoreLoginError.invalidConfiguration }
        // 保留自动预检原有的主机检查，避免向实际认证路径重复发送请求而触发限流。
        if !detailed { return [Self(title: "认证服务器", host: auth.host, path: "/")] }
        // 仅在配置指向已知地址时对证书和初始化路径发请求。
        return [auth] + [("sign-sap-setup-cert", certificate), ("sign-sap-setup", setup)].compactMap { key, expected in
            guard let address = value(key), known(address) == expected else { return nil }
            return expected
        }
    }
}
