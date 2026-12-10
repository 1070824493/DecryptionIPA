import Foundation

public enum AccountRegionError: LocalizedError, Equatable {
    case unavailable
    case accountMismatch
    case invalidStorefront
    case unknownCountry

    public var errorDescription: String? {
        switch self {
        case .unavailable:
            "无法读取当前账号的商店地区，请重新登录 Apple Account 后重试。"
        case .accountMismatch:
            "登录账号已变化，请重新登录 Apple Account 后重试。"
        case .invalidStorefront:
            "当前账号的商店标识无效，请重新登录 Apple Account 后重试。"
        case .unknownCountry:
            "无法识别当前账号的商店地区，请刷新后重试。"
        }
    }
}
