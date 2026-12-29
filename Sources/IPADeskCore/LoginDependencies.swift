import Foundation

enum LoginDependencies {
    static let relativePath = LoginAsset.unicornDirectory + "/" + LoginAsset.unicorn.name

    // Go 在 macOS 上按 HOME 定位缓存，包括通过环境变量启动的子进程。
    private static var cacheRoot: URL {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Caches/ipatool")
    }

    static func prepare(version: String, tools: URL, cache: URL = cacheRoot) throws -> String {
        guard version == LoginAsset.toolVersion else { return "运行库由当前版本的 ipatool 管理" }
        let installed: Bool
        do {
            installed = try LoginAsset.unicorn.install(from: tools.appendingPathComponent("Unicorn"),
                                                       into: cache.appendingPathComponent(LoginAsset.unicornDirectory))
        } catch LoginAsset.InstallError.invalidSource {
            throw StoreLoginError.runtimeIntegrity
        } catch LoginAsset.InstallError.writeFailed {
            throw StoreLoginError.runtimeCache
        }
        let runtime = installed ? "已从 App 安装 Unicorn 运行库" : "Unicorn 本地缓存已校验"
        let source = tools.appendingPathComponent(LoginAsset.bundleDirectory)
        guard FileManager.default.fileExists(atPath: source.path) else {
            return runtime + "\n" + appleCacheSummary(cache)
        }

        let directory = cache.appendingPathComponent(LoginAsset.cacheDirectory)
        var count = 0
        for asset in LoginAsset.apple {
            do {
                if try asset.install(from: source, into: directory) { count += 1 }
            } catch LoginAsset.InstallError.invalidSource {
                throw StoreLoginError.assetIntegrity(asset.name)
            } catch LoginAsset.InstallError.writeFailed {
                throw StoreLoginError.assetCache(asset.name)
            }
        }
        let total = LoginAsset.apple.count
        return runtime + "\nApple 认证资源已校验（\(total)/\(total)，本次安装 \(count) 项）"
    }

    // 标准版不内置 Apple 文件，仅提示缓存存在性，内容由 ipatool 校验。
    private static func appleCacheSummary(_ cache: URL) -> String {
        for path in [LoginAsset.cacheDirectory, "sap/apple-assets-macos-27-26A434-arm64-v4"] {
            let directory = cache.appendingPathComponent(path)
            if LoginAsset.apple.allSatisfy({ FileManager.default.isReadableFile(atPath: directory.appendingPathComponent($0.name).path) }) {
                return "已找到 Apple 认证资源，登录时校验"
            }
        }
        return "Apple 认证资源未齐，登录时仍需下载"
    }
}
