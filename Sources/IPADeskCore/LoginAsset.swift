import CryptoKit
import Foundation

/// 打包和首次登录共用 ipatool 2.8.3 的静态资源清单。不要遍历或复制整个用户缓存。
struct LoginAsset {
    let name: String
    let size: Int
    let digest: String

    static let toolVersion = "2.8.3"
    static let unicorn = LoginAsset(name: "libunicorn.2.dylib", size: 16_232_448,
                                  digest: "7207c8e3d7a63118fb0bca73e01816797fd51b1d8a39a4cbc7abfd562ee59c85")
    static let unicornDirectory = "unicorn/2.1.4/\(unicorn.digest)"

    // internal/sap/assets/assets.go 中的 requiredFiles。完整版构建和运行时共用。
    static let bundleDirectory = "LoginAssets"
    static let cacheDirectory = "sap/apple-assets-macos-27-26A434-arm64-v5"
    static let apple: [LoginAsset] = [
        .init(name: "AppleMediaServices", size: 14_813_888,
              digest: "95f4558aa2c0ccd9f96ed479e336b630b46bf4b4e0baabc1c1ac8c7d55e21ab4"),
        .init(name: "commerce", size: 2_735_088,
              digest: "c4b2088dd39aeb353f59cb57597902e8317aec66ae7da0414b03c5f932771343"),
        .init(name: "adid", size: 3_047_808,
              digest: "43419a206c28bc93ecb8884256088d18306a0a462350f83adbced8e60a94e390"),
        .init(name: "CoreFP", size: 30_764_976,
              digest: "afbc123e688a822d980d5816cc2b52f69fde669d1dca92cf85627e1cbee587f6"),
        .init(name: "CoreFP.icxs", size: 7_365_344,
              digest: "cb8f55330ec567da3e692dab5f5388bed0312dd9093340477c5759078cc2aa7b"),
        .init(name: "fairplayd", size: 17_389_744,
              digest: "1e58d37e9602dd0ca5e24b14762063b6c310248b4d3a94272771d815e4ea1784"),
        .init(name: "FairPlayIOKit", size: 2_132_320,
              digest: "47452960ec010d3a80b02cceec73a65f8a9758850fd0fb7b2fdac7a5d1b81025"),
    ]

    enum InstallError: Error { case invalidSource, writeFailed }

    private func verifiedData(at file: URL) -> Data? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              attributes[.size] as? Int == size,
              let data = try? Data(contentsOf: file) else { return nil }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return actual == digest ? data : nil
    }

    /// 返回是否写入了文件。仅写入校验过的内容，不传递来源文件的扩展属性或用户信息。
    func install(from source: URL, into directory: URL) throws -> Bool {
        try Task.checkCancellation()
        let destination = directory.appendingPathComponent(name)
        if verifiedData(at: destination) != nil { return false }
        guard let data = verifiedData(at: source.appendingPathComponent(name)) else {
            throw InstallError.invalidSource
        }
        try Task.checkCancellation()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try data.write(to: destination, options: .atomic)
        } catch {
            throw InstallError.writeFailed
        }
        guard verifiedData(at: destination) != nil else { throw InstallError.writeFailed }
        return true
    }
}
