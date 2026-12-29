import Darwin
import Foundation
import LocalAuthentication
import Security

/// 只报告兼容性结果。不要在这里保存接口地址、钥匙串内容、文件路径或命令原文。
public struct LoginCompatibility: Sendable {
    public let version: String
    public let dependencies: String
    let directoryWritable: Bool
    let interfaceAvailable: Bool
    let keychainStatus: OSStatus

    public var warning: String? {
        var issues = [String]()
        if !directoryWritable { issues.append("请检查 ipatool 状态目录的读写权限。") }
        if !interfaceAvailable { issues.append("未检测到可用的硬件网络接口，请检查网卡状态。") }
        if keychainStatus != errSecSuccess && keychainStatus != errSecItemNotFound {
            issues.append("钥匙串查询受限（\(keychainStatus)），请检查是否已解锁。")
        }
        return issues.isEmpty ? nil : issues.joined(separator: "\n")
    }

    public var summary: String {
        let keychain = switch keychainStatus {
        case errSecSuccess: "已找到会话条目"
        case errSecItemNotFound: "未找到会话条目"
        default: "查询受限（\(keychainStatus)）"
        }
        return """
        ipatool \(version)
        \(dependencies)
        状态目录\(directoryWritable ? "可读写" : "权限异常") · 硬件网络接口\(interfaceAvailable ? "可用" : "未检测到")
        钥匙串（只读检查）\(keychain)
        """
    }

    public static var systemSummary: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var bytes = [CChar](repeating: 0, count: 128)
        var size = bytes.count
        var chip = "Apple Silicon (arm64)"
        if sysctlbyname("machdep.cpu.brand_string", &bytes, &size, nil, 0) == 0 {
            let name = String(decoding: bytes.prefix(while: { $0 != 0 }).map(UInt8.init(bitPattern:)), as: UTF8.self)
            if name.wholeMatch(of: /Apple [AM][0-9]{1,2}(?: Pro| Max| Ultra)?/) != nil { chip = name }
        }
        return "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) · \(chip)"
    }

    static func parseVersion(_ result: CommandResult) throws -> String {
        guard result.succeeded,
              let match = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                .wholeMatch(of: /ipatool version ([0-9]+\.[0-9]+\.[0-9]+)/) else {
            throw StoreLoginError.tool
        }
        return String(match.1)
    }

    static func inspect(version: String, dependencies: String) -> Self {
        // 仅查条目是否存在，不获取密码，不触发交互，也不创建测试条目。
        let context = LAContext()
        context.interactionNotAllowed = true
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: IPAToolService.keychainService,
            kSecAttrAccount: "account", kSecUseAuthenticationContext: context
        ]
        return Self(version: version, dependencies: dependencies,
                    directoryWritable: canUseStateDirectory(ProcessInfo.processInfo.environment),
                    interfaceAvailable: hasHardwareInterface(), keychainStatus: SecItemCopyMatching(query as CFDictionary, nil))
    }

    // 遵循 ipatool 的目录选择顺序。首次使用时仅检查可创建性，不创建或迁移用户文件。
    static func canUseStateDirectory(_ environment: [String: String]) -> Bool {
        let manager = FileManager.default
        let home = environment["HOME"] ?? manager.homeDirectoryForCurrentUser.path
        var url = URL(fileURLWithPath: home).appendingPathComponent(".ipatool")
        if !manager.fileExists(atPath: url.path),
           let base = [environment["XDG_STATE_HOME"], environment["XDG_DATA_HOME"]].compactMap({ $0 }).first(where: { $0.hasPrefix("/") }) {
            url = URL(fileURLWithPath: base).appendingPathComponent("ipatool")
        }
        var directory: ObjCBool = false
        while !manager.fileExists(atPath: url.path, isDirectory: &directory) {
            guard url.path != "/" else { return false }
            url.deleteLastPathComponent()
        }
        return directory.boolValue && access(url.path, R_OK | W_OK | X_OK) == 0
    }

    // ipatool 还会通过 IOKit 查询硬件地址，因此此项仅作提示，不能据此阻止登录。
    private static func hasHardwareInterface() -> Bool {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return false }
        defer { freeifaddrs(first) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard entry.pointee.ifa_flags & UInt32(IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
                  let address = entry.pointee.ifa_addr, address.pointee.sa_family == AF_LINK else { continue }
            if address.withMemoryRebound(to: sockaddr_dl.self, capacity: 1, { $0.pointee.sdl_alen == 6 }) {
                return true
            }
        }
        return false
    }
}
