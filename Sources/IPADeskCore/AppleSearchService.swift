import Foundation

public enum AppleSearchError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "Apple App Store returned an invalid response."
        case .httpStatus(let status):
            "Apple App Store request failed (HTTP \(status))."
        }
    }
}

public struct AppleSearchService: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func countryCode(forStorefrontIdentifier identifier: String) async throws -> String {
        let url = URL(string: "https://itunes.apple.com/WebObjects/MZStore.woa/wa/availableStoreFronts")!
        var request = URLRequest(url: url, timeoutInterval: 15)
        // This legacy Store endpoint returns 404 for the default CFNetwork user agent.
        request.setValue("iTunes/12.13.1", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw AppleSearchError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else { throw AppleSearchError.httpStatus(response.statusCode) }
        return try Self.decodeCountryCode(from: data, storefrontIdentifier: identifier)
    }

    static func decodeCountryCode(from data: Data, storefrontIdentifier identifier: String) throws -> String {
        struct StorefrontList: Decodable {
            struct Storefront: Decodable {
                let id: Int
                let countryCode: String

                enum CodingKeys: String, CodingKey {
                    case id
                    case countryCode = "country-code"
                }
            }
            let storefronts: [Storefront]
        }
        // Apple's legacy list omits mainland China; its App Store ID remains 143465.
        if identifier == "143465" { return "cn" }
        let list = try PropertyListDecoder().decode(StorefrontList.self, from: data)
        guard let storefront = list.storefronts.first(where: { String($0.id) == identifier }) else {
            throw AccountRegionError.unknownCountry
        }
        let country = storefront.countryCode.lowercased()
        guard country.utf8.count == 2, country.utf8.allSatisfy({ (97...122).contains($0) }) else {
            throw AccountRegionError.unknownCountry
        }
        return country
    }

    public func search(_ term: String, country: String, limit: Int = 25) async throws -> [AppListing] {
        try await request(path: "search", query: [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "limit", value: String(limit))
        ])
    }

    public func lookup(appID: Int, country: String) async throws -> AppListing? {
        try await request(path: "lookup", query: [
            URLQueryItem(name: "id", value: String(appID)),
            URLQueryItem(name: "country", value: country)
        ]).first
    }

    private func request(path: String, query: [URLQueryItem]) async throws -> [AppListing] {
        var components = URLComponents(string: "https://itunes.apple.com/\(path)")!
        components.queryItems = query
        guard let url = components.url else { throw AppleSearchError.invalidResponse }

        let (data, response) = try await session.data(from: url)
        guard let response = response as? HTTPURLResponse else { throw AppleSearchError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else { throw AppleSearchError.httpStatus(response.statusCode) }
        return try JSONDecoder().decode(AppleSearchResponse.self, from: data).results
    }
}
