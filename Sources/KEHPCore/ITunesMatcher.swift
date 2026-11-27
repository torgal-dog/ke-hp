import Foundation

public protocol CatalogMatching: Sendable {
    func match(play: KEXPPlay, countryCode: String) async throws -> AppleMusicTrack?
}

struct ITunesSearchResponse: Decodable {
    let resultCount: Int
    let results: [ITunesSongItem]
}

public struct ITunesSongItem: Decodable, Sendable {
    public let trackId: Int?
    public let collectionId: Int?
    public let trackName: String?
    public let artistName: String?
    public let collectionName: String?
    public let trackViewUrl: String?
    public let artworkUrl100: String?
    public let trackTimeMillis: Int?
    public let isStreamable: Bool?

    public init(
        trackId: Int?,
        collectionId: Int? = nil,
        trackName: String?,
        artistName: String?,
        collectionName: String? = nil,
        trackViewUrl: String?,
        artworkUrl100: String? = nil,
        trackTimeMillis: Int? = 210_000,
        isStreamable: Bool? = true
    ) {
        self.trackId = trackId
        self.collectionId = collectionId
        self.trackName = trackName
        self.artistName = artistName
        self.collectionName = collectionName
        self.trackViewUrl = trackViewUrl
        self.artworkUrl100 = artworkUrl100
        self.trackTimeMillis = trackTimeMillis
        self.isStreamable = isStreamable
    }
}

public actor ITunesMatcher: CatalogMatching {
    private let session: URLSession
    private var cache: [String: CacheEntry] = [:]

    private enum CacheEntry {
        case matched(AppleMusicTrack)
        case notFound
    }

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func match(play: KEXPPlay, countryCode: String = "US") async throws -> AppleMusicTrack? {
        guard let artist = play.artist, let song = play.song else {
            return nil
        }

        let cacheKey = "\(countryCode.uppercased())::\(play.dedupeKey)"
        if let cached = cache[cacheKey] {
            switch cached {
            case .matched(let track): return track
            case .notFound: return nil
            }
        }

        // 1. Primary search: exact artist + song
        var candidates = try await queryITunes(term: "\(artist) \(song)", countryCode: countryCode)

        // 2. Fallback search if stripped title/artist differs (e.g. "feat. X" or "(Radio Edit)")
        let cleanArtist = TextNormalizer.stripEditionNoise(artist)
        let cleanSong = TextNormalizer.stripEditionNoise(song)
        if candidates.isEmpty, (cleanArtist != artist || cleanSong != song), !cleanSong.isEmpty {
            candidates = try await queryITunes(term: "\(cleanArtist) \(cleanSong)", countryCode: countryCode)
        }

        if let best = Self.selectBestMatch(for: play, from: candidates) {
            cache[cacheKey] = .matched(best)
            return best
        } else {
            cache[cacheKey] = .notFound
            return nil
        }
    }

    private func queryITunes(term: String, countryCode: String) async throws -> [ITunesSongItem] {
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "25"),
            URLQueryItem(name: "country", value: countryCode.uppercased()),
            URLQueryItem(name: "term", value: term)
        ]
        guard let url = components?.url else { return [] }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("KE-HP/1.0 (macOS; unofficial)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            return []
        }
        let decoded = try JSONDecoder().decode(ITunesSearchResponse.self, from: data)
        return decoded.results
    }

    /// Exposed publicly for deterministic unit testing of track ranking.
    public static func selectBestMatch(for play: KEXPPlay, from items: [ITunesSongItem]) -> AppleMusicTrack? {
        guard let targetArtistRaw = play.artist, let targetSongRaw = play.song else {
            return nil
        }

        let targetArtist = TextNormalizer.normalizeKey(targetArtistRaw)
        let targetArtistClean = TextNormalizer.normalizeKey(TextNormalizer.stripEditionNoise(targetArtistRaw))
        let targetSong = TextNormalizer.normalizeKey(targetSongRaw)
        let targetSongClean = TextNormalizer.normalizeKey(TextNormalizer.stripEditionNoise(targetSongRaw))
        let targetAlbumClean = play.album.map { TextNormalizer.normalizeKey(TextNormalizer.stripEditionNoise($0)) }

        let targetWantsLive = targetSong.contains("live") || (targetAlbumClean?.contains("live") ?? false)
        let targetWantsInstrumental = targetSong.contains("instrumental")

        var bestTrack: AppleMusicTrack?
        var bestScore = -Double.infinity

        for item in items {
            if item.isStreamable == false { continue }
            guard
                let trackID = item.trackId,
                let trackName = item.trackName,
                let artistName = item.artistName,
                let rawURL = item.trackViewUrl,
                let viewURL = URL(string: rawURL)
            else {
                continue
            }

            let candArtist = TextNormalizer.normalizeKey(artistName)
            let candArtistClean = TextNormalizer.normalizeKey(TextNormalizer.stripEditionNoise(artistName))
            let candSong = TextNormalizer.normalizeKey(trackName)
            let candSongClean = TextNormalizer.normalizeKey(TextNormalizer.stripEditionNoise(trackName))
            let candAlbum = item.collectionName.map(TextNormalizer.normalizeKey) ?? ""
            let candAlbumClean = item.collectionName.map { TextNormalizer.normalizeKey(TextNormalizer.stripEditionNoise($0)) } ?? ""

            // Reject obvious karaoke / tribute / cover spam when KEXP played the real artist
            let junkMarkers = ["karaoke", "tribute to", "originally performed by", "made famous by", "8 bit", "lullaby rendition"]
            let combinedText = "\(candArtist) \(candSong) \(candAlbum)"
            if junkMarkers.contains(where: { combinedText.contains($0) && !targetArtist.contains($0) && !targetSong.contains($0) }) {
                continue
            }

            var score = 0.0

            // Artist scoring
            if candArtist == targetArtist || (!targetArtistClean.isEmpty && candArtistClean == targetArtistClean) {
                score += 55
            } else if candArtist.contains(targetArtistClean) || targetArtistClean.contains(candArtistClean) {
                score += 35
            } else {
                let targetTokens = Set(targetArtistClean.split(separator: " ").filter { $0.count > 2 })
                let candTokens = Set(candArtistClean.split(separator: " ").filter { $0.count > 2 })
                let overlap = targetTokens.intersection(candTokens)
                if !targetTokens.isEmpty && Double(overlap.count) / Double(targetTokens.count) >= 0.5 {
                    score += 25
                } else {
                    continue
                }
            }

            // Song title scoring
            if candSong == targetSong {
                score += 55
            } else if !targetSongClean.isEmpty && candSongClean == targetSongClean {
                score += 48
            } else if !targetSongClean.isEmpty && (candSongClean.hasPrefix(targetSongClean) || targetSongClean.hasPrefix(candSongClean)) {
                score += 30
            } else {
                continue
            }

            // Album scoring
            if let targetAlbumClean, !targetAlbumClean.isEmpty, !candAlbumClean.isEmpty {
                if candAlbumClean == targetAlbumClean {
                    score += 22
                } else if candAlbumClean.contains(targetAlbumClean) || targetAlbumClean.contains(candAlbumClean) {
                    score += 12
                }
            }

            // Prefer studio masters unless KEXP played a live/instrumental cut
            if !targetWantsLive && (candSong.contains(" live") || candAlbum.contains(" live")) {
                score -= 18
            }
            if !targetWantsInstrumental && candSong.contains("instrumental") {
                score -= 30
            }
            if candSong.contains("commentary") && !targetSong.contains("commentary") {
                continue
            }

            if score >= 65 && score > bestScore {
                bestScore = score
                let hiResArt = item.artworkUrl100
                    .map { $0.replacingOccurrences(of: "100x100bb", with: "600x600bb") }
                    .flatMap(URL.init(string:))
                let duration = Double(item.trackTimeMillis ?? 210_000) / 1000.0
                bestTrack = AppleMusicTrack(
                    trackID: trackID,
                    collectionID: item.collectionId,
                    trackName: trackName,
                    artistName: artistName,
                    collectionName: item.collectionName,
                    trackViewURL: viewURL,
                    artworkURL: hiResArt,
                    durationSeconds: max(15, duration),
                    matchScore: score
                )
            }
        }

        return bestTrack
    }
}
