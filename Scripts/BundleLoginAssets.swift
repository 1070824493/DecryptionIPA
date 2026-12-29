import Foundation

/// 仅接受当前 ipatool 版本固定的通用文件，不打包任何账号或设备数据。
@main
struct BundleLoginAssets {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard arguments.count == 4, arguments[1] == "ipatool version \(LoginAsset.toolVersion)" else {
            print("Full builds require ipatool \(LoginAsset.toolVersion).")
            exit(1)
        }
        let source: URL
        if let assets = ProcessInfo.processInfo.environment["IPADESK_LOGIN_ASSETS"], !assets.isEmpty {
            source = URL(fileURLWithPath: assets)
        } else {
            source = URL(fileURLWithPath: arguments[2]).appendingPathComponent(LoginAsset.cacheDirectory)
        }
        let destination = URL(fileURLWithPath: arguments[3]).appendingPathComponent(LoginAsset.bundleDirectory)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        for asset in LoginAsset.apple {
            do {
                _ = try asset.install(from: source, into: destination)
            } catch {
                print("Failed to package verified login asset \(asset.name) (\(error)).")
                exit(1)
            }
        }
        print("Verified and bundled \(LoginAsset.apple.count) static login assets.")
    }
}
