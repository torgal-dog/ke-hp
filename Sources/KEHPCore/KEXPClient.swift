import Foundation

public protocol KEXPFetching: Sendable {
    func fetchPlays(limit: Int, airdateBefore: String?) async throws -> KEXPPlaysResponse
    func fetchPlays(nextURL: URL) async throws -> KEXPPlaysResponse
    func fetchShow(id: Int) async throws -> KEXPShow
}

public enum KEXPClientError: Error, LocalizedError {
    case invalidURL
    case badStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid KEXP API URL."
        case .badStatus(let code):
            return "KEXP API returned HTTP \(code)."
        }
    }
}

public actor KEXPClient: KEXPFetching {
    private let session: URLSession
    private let baseURL = URL(string: "https://api.kexp.org/v2")!
    private var showCache: [Int: KEXPShow] = [:]

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchPlays(limit: Int = 25, airdateBefore: String? = nil) async throws -> KEXPPlaysResponse {
        var components = URLComponents(url: baseURL.appendingPathComponent("plays/"), resolvingAgainstBaseURL: false)
        var items = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "limit", value: String(max(1, min(limit, 100))))
        ]
        if let airdateBefore, !airdateBefore.isEmpty {
            items.append(URLQueryItem(name: "airdate_before", value: airdateBefore))
        }
        components?.queryItems = items
        guard let url = components?.url else {
            throw KEXPClientError.invalidURL
        }
        return try await getJSON(url: url, as: KEXPPlaysResponse.self)
    }

    public func fetchPlays(nextURL: URL) async throws -> KEXPPlaysResponse {
        try await getJSON(url: nextURL, as: KEXPPlaysResponse.self)
    }

    public func fetchShow(id: Int) async throws -> KEXPShow {
        if let cached = showCache[id] {
            return cached
        }
        var components = URLComponents(url: baseURL.appendingPathComponent("shows/\(id)/"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "format", value: "json")]
        guard let url = components?.url else {
            throw KEXPClientError.invalidURL
        }
        let show = try await getJSON(url: url, as: KEXPShow.self)
        showCache[id] = show
        return show
    }

    private func getJSON<T: Decodable>(url: URL, as type: T.Type) async throws -> T {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("KE-HP/1.0 (macOS; unofficial)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw KEXPClientError.badStatus(http.statusCode)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
