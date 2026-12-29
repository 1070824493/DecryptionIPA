import Foundation

enum StoreLoginError: LocalizedError, Equatable {
    case timeout, dns, proxy, proxyAuth, tls, connection, invalidConfiguration, invalidCertificate
    case http(Int), probe(Int32), probeUnavailable
    case tool, localTimeout(Int), storage, passphrase, invalidSession
    case runtimeIntegrity, runtimeCache
    case assetIntegrity(String), assetCache(String)
    case credentials, disabled, verification, keychain, device, invalidResponse, redirect, unknown

    var errorDescription: String? {
        switch self {
        case .assetIntegrity(let name): "内置认证资源 \(name) 缺失或校验失败，请重新安装完整版。"
        case .assetCache(let name): "无法写入或校验认证资源 \(name)，请检查缓存目录权限和磁盘空间。"
        case .runtimeIntegrity: "内置 Unicorn 运行库缺失或校验失败，请重新安装完整的应用。"
        case .runtimeCache: "无法写入或校验 ipatool 运行库缓存，请检查缓存目录权限和磁盘空间。"
        case .invalidSession: "ipatool 返回的账号信息格式无效，请重新登录。"
        case .tool: "无法确认 ipatool 版本。请检查应用是否完整，或重新安装。"
        case .localTimeout(let seconds): "本机命令等待超过 \(seconds) 秒，请检查钥匙串授权和系统安全提示。"
        case .storage: "无法访问 ipatool 状态目录。请检查当前用户的目录读写权限。"
        case .passphrase: "ipatool 需要单独的存储解锁口令。已停止登录，请检查系统钥匙串是否可用。请勿在此输入 Apple 账号密码。"
        case .probeUnavailable: "无法启动系统网络检查工具，请确认 /usr/bin/curl 可用。"
        case .probe(let code): "网络检查失败（curl 错误码 \(code)）。请检查网络和代理设置。"
        case .timeout: "请求超时。请检查热点或代理，或切换网络后重试。"
        case .dns: "无法解析 Apple 服务地址。请检查 DNS 或切换网络后重试。"
        case .proxy: "代理连接失败。请检查代理是否运行，以及 Apple 域名的分流规则。"
        case .proxyAuth: "代理要求身份验证（HTTP 407）。请先完成代理认证。"
        case .tls: "无法建立安全连接。请检查系统时间和代理的 HTTPS 检查设置。"
        case .connection: "网络连接失败或中断。请检查网络、VPN 或代理后重试。"
        case .invalidConfiguration: "未收到有效的登录配置。请确认热点已联网，检查代理或稍后重试。"
        case .invalidCertificate: "未收到有效的设备认证证书文件，请检查代理或切换网络。"
        case .http(let status) where status == 408 || status == 504: "服务请求超时（HTTP \(status)）。请稍后重试或切换网络。"
        case .http(429): "请求过于频繁（HTTP 429），请稍后重试。"
        case .http(let status) where status >= 500: "服务暂时不可用（HTTP \(status)），请稍后重试。"
        case .http(let status): "服务返回 HTTP \(status)。请检查网络或代理，稍后重试。"
        case .credentials: "账号或密码未通过验证。请核对 Apple Account 和密码。"
        case .disabled: "Apple 提示账号已停用或锁定，请先检查账号状态。"
        case .verification: "双重认证未通过。请使用 Apple 最新发送的六位验证码。"
        case .keychain: "无法读写本机钥匙串。请检查钥匙串是否解锁并允许 ipatool 访问。"
        case .device: "无法读取本机网络接口标识。请确认 Mac 的网络接口可用。"
        case .invalidResponse: "Apple 返回的认证信息不完整。请稍后重试或更换网络。"
        case .redirect: "认证跳转异常。请检查热点登录页和代理设置后重试。"
        case .unknown: "未识别到具体原因，请稍后重试。"
        }
    }

    /// 仅提取已知错误和状态码，原始终端输出可能含账号、验证码及代理凭据。
    static func classify(_ text: String, verifyingCode: Bool) -> Self {
        func contains(_ terms: String...) -> Bool { terms.contains(where: text.contains) }
        if contains("enter passphrase to unlock", "keychain passphrase is required") { return .passphrase }
        if contains("state directory", "legacy state path", "cookies: permission denied") { return .storage }
        if contains("proxy authentication", "http 407") { return .proxyAuth }
        if contains("proxyconnect", "socks connect") { return .proxy }
        if contains("timeout", "timed out", "deadline exceeded") { return .timeout }
        if contains("no such host", "server misbehaving", "dns lookup") { return .dns }
        if contains("x509:", "tls:", "certificate verify failed") { return .tls }
        if contains("keychain", "keyring", "failed to get account", "save apple authentication state", "save store amd state") { return .keychain }
        if contains("machine identity", "mac address", "network interfaces") { return .device }
        if contains("account is disabled", "account has been disabled", "account has been locked", "账号已被锁定", "帐户已被停用") { return .disabled }
        if contains("invalid credentials", "incorrect password", "password is incorrect", "password is invalid",
                    "密码不正确", "密码错误", "密码有误") { return .credentials }
        if contains("2fa code", "auth code is required", "verification code", "验证码无效") { return .verification }
        if contains("incorrect", "badlogin") {
            return verifyingCode ? .verification : .credentials
        }
        if contains("rate limited", "http 429") { return .http(429) }
        if contains("redirect") { return .redirect }
        if let match = text.firstMatch(of: /(?:http |status code: )([3-5][0-9]{2})\b/),
           let status = Int(match.1) { return .http(status) }
        if contains("network is unreachable", "no route to host", "connection refused", "connection reset",
                    "transport error", "store http transport", "unexpected eof", "dial tcp") { return .connection }
        if contains("no usable authentication response", "no directory services identifier", "storefront header") { return .invalidResponse }
        if contains("get store authentication bag", "failed to get bag", "authentication endpoint") { return .invalidConfiguration }
        return .unknown
    }
}

extension IPAToolService {
    public static func loginFailure(output: String, status: Int32, verifyingCode: Bool, waitingForPassword: Bool) -> String {
        let text = output.lowercased()
        let cause = StoreLoginError.classify(text, verifyingCode: verifyingCode)
        let step: String
        if cause == .passphrase {
            step = "解锁本机凭据存储"
        } else if cause == .storage {
            step = "初始化本地目录"
        } else if cause == .keychain {
            step = text.contains("save") ? "保存钥匙串会话" : "访问钥匙串"
        } else if cause == .device {
            step = "读取设备标识"
        } else if text.contains("get store authentication bag") || text.contains("failed to get bag") {
            step = "ipatool 获取登录配置"
        } else if text.contains("discover storefronts") || text.contains("storefront header") {
            step = "获取商店地区"
        } else if text.contains("unicorn") || text.contains("files.pythonhosted.org") {
            step = "准备 Unicorn 运行库"
        } else if text.contains("updates.cdn-apple.com") || text.contains("remote image") {
            step = "分段读取 Apple 固件"
        } else if text.contains("wkms-public.apple.com") || text.contains("load anisette assets") {
            step = "获取 Apple 设备认证资源"
        } else if text.contains("gsa.apple.com") || text.contains("send anisette provisioning request") {
            step = "连接 Apple 设备认证服务"
        } else if text.contains("prepare apple authentication") || text.contains("provisioning") ||
                    text.contains("sap action signer") || text.contains("amd proof") {
            step = "准备设备认证"
        } else if text.contains("at store pod") || cause == .redirect {
            step = "跳转至账号所在商店"
        } else if cause == .credentials {
            step = "Apple 账号认证"
        } else if verifyingCode || cause == .verification || text.contains("2fa verification") {
            step = "双重认证"
        } else if waitingForPassword {
            step = "等待 ipatool 读取密码"
        } else {
            step = "Apple 账号认证"
        }
        let location: String
        if let endpoint = StoreLoginEndpoint.reported(in: text) {
            location = "\n\(endpoint.title) · \(endpoint.address)"
        } else if cause == .timeout {
            location = "\nipatool 未返回具体接口，可点「检查环境与网络」逐项排查。"
        } else {
            location = ""
        }
        return "\(step)失败（ipatool 退出码 \(status)）\n\(cause.localizedDescription)\(location)"
    }

    /// 诊断文本只允许固定文案和数值，系统错误有时含用户名及可执行文件路径。
    public static func safeLoginError(_ error: Error) -> String {
        if let known = error as? StoreLoginError { return known.localizedDescription }
        if let known = error as? StoreLoginNetwork.Failure { return known.localizedDescription }
        if error is ToolLocatorError { return StoreLoginError.tool.localizedDescription }
        return "请检查应用安装和执行权限（系统错误码 \((error as NSError).code)）。"
    }
}

/// 解析累积的 PTY 输出，兼容一个提示分多次到达的情况。
public enum LoginInputRequest: Equatable {
    case password, verificationCode, retryCode, unlockStorage, credentialsRejected

    public static func detect(in buffer: String) -> Self? {
        let text = buffer.lowercased()
        if text.contains("enter passphrase to unlock") { return .unlockStorage }
        let retry = text.contains("invalid 2fa code, please try again:")
        if retry || text.contains("enter 2fa code:") || text.contains("enter auth code:") {
            if StoreLoginError.classify(text, verifyingCode: retry) == .credentials { return .credentialsRejected }
            return retry ? .retryCode : .verificationCode
        }
        if text.contains("enter password:") { return .password }
        return nil
    }

    public static var unlockMessage: String { StoreLoginError.passphrase.localizedDescription }
    public static var credentialsMessage: String { StoreLoginError.credentials.localizedDescription }
}
