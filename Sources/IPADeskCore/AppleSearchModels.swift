import Foundation

public struct AppleSearchResponse: Decodable, Sendable {
    public let resultCount: Int
    public let results: [AppListing]
}

public struct AppListing: Decodable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let developer: String
    public let bundleIdentifier: String?
    public let version: String?
    public let price: Double?
    public let formattedPrice: String?
    public let artworkURL: URL?
    public let storeURL: URL?
    public let summary: String?
    public let minimumOSVersion: String?
    public let fileSizeBytes: String?

    enum CodingKeys: String, CodingKey {
        case id = "trackId"
        case name = "trackName"
        case developer = "artistName"
        case bundleIdentifier = "bundleId"
        case version
        case price
        case formattedPrice
        case artworkURL = "artworkUrl512"
        case storeURL = "trackViewUrl"
        case summary = "description"
        case minimumOSVersion = "minimumOsVersion"
        case fileSizeBytes
    }
}
