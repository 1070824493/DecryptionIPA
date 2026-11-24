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

    public func search(_ term: String, country: String = "us", limit: Int = 25) async throws -> [AppListing] {
        try await request(path: "search", query: [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "limit", value: String(limit))
        ])
    }

    public func lookup(appID: Int, country: String = "us") async throws -> AppListing? {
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
