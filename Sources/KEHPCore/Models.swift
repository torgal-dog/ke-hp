import Foundation

// MARK: - KEXP Public Feed Models

public struct KEXPPlaysResponse: Codable, Sendable, Equatable {
    public let next: String?
    public let previous: String?
    public let results: [KEXPPlay]

    public init(next: String? = nil, previous: String? = nil, results: [KEXPPlay]) {
        self.next = next
        self.previous = previous
        self.results = results
    }
}

public struct KEXPPlay: Codable, Sendable, Equatable, Identifiable {
    public let id: Int
    public let airdate: Date?
    public let airdateRaw: String?
    public let playType: String
    public let song: String?
    public let artist: String?
    public let album: String?
    public let labels: [String]
    public let releaseDate: String?
    public let imageURI: URL?
    public let thumbnailURI: URL?
    public let comment: String?
    public let showID: Int?
    public let recordingID: String?
    public let releaseID: String?
    public let isLocal: Bool

    public init(
        id: Int,
        airdate: Date? = nil,
        airdateRaw: String? = nil,
        playType: String,
        song: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        labels: [String] = [],
        releaseDate: String? = nil,
        imageURI: URL? = nil,
        thumbnailURI: URL? = nil,
        comment: String? = nil,
        showID: Int? = nil,
        recordingID: String? = nil,
        releaseID: String? = nil,
        isLocal: Bool = false
    ) {
        self.id = id
        self.airdate = airdate
        self.airdateRaw = airdateRaw
        self.playType = playType
        self.song = song
        self.artist = artist
        self.album = album
        self.labels = labels
        self.releaseDate = releaseDate
        self.imageURI = imageURI
        self.thumbnailURI = thumbnailURI
        self.comment = comment
        self.showID = showID
        self.recordingID = recordingID
        self.releaseID = releaseID
        self.isLocal = isLocal
    }

    enum CodingKeys: String, CodingKey {
        case id
        case playid
        case airdate
        case playType = "play_type"
        case song
        case track
        case artist
        case album
        case labels
        case label
        case releaseDate = "release_date"
        case imageURI = "image_uri"
        case thumbnailURI = "thumbnail_uri"
        case comment
        case show
        case showID = "show_id"
        case recordingID = "recording_id"
        case releaseID = "release_id"
        case isLocal = "is_local"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        if let idVal = try c.decodeIfPresent(Int.self, forKey: .id) {
            self.id = idVal
        } else if let playIDVal = try c.decodeIfPresent(Int.self, forKey: .playid) {
            self.id = playIDVal
        } else {
            self.id = Int.random(in: 1_000_000...9_999_999)
        }

        let rawDate = try c.decodeIfPresent(String.self, forKey: .airdate)
        self.airdateRaw = rawDate
        self.airdate = rawDate.flatMap(Self.parseISO8601)

        self.playType = (try c.decodeIfPresent(String.self, forKey: .playType)) ?? "unknown"

        let songVal = try c.decodeIfPresent(String.self, forKey: .song)
        let trackVal = try c.decodeIfPresent(String.self, forKey: .track)
        self.song = Self.nonEmpty(songVal) ?? Self.nonEmpty(trackVal)

        self.artist = Self.nonEmpty(try c.decodeIfPresent(String.self, forKey: .artist))
        self.album = Self.nonEmpty(try c.decodeIfPresent(String.self, forKey: .album))

        if let labelArr = try? c.decodeIfPresent([String].self, forKey: .labels) {
            self.labels = labelArr.compactMap(Self.nonEmpty)
        } else if let singleLabel = Self.nonEmpty(try? c.decodeIfPresent(String.self, forKey: .label)) {
            self.labels = [singleLabel]
        } else {
            self.labels = []
        }

        self.releaseDate = Self.nonEmpty(try c.decodeIfPresent(String.self, forKey: .releaseDate))
        self.imageURI = Self.validURL(try c.decodeIfPresent(String.self, forKey: .imageURI))
        self.thumbnailURI = Self.validURL(try c.decodeIfPresent(String.self, forKey: .thumbnailURI))
        self.comment = Self.nonEmpty(try c.decodeIfPresent(String.self, forKey: .comment))

        if let s = try? c.decodeIfPresent(Int.self, forKey: .show) {
            self.showID = s
        } else {
            self.showID = try? c.decodeIfPresent(Int.self, forKey: .showID)
        }

        self.recordingID = Self.nonEmpty(try c.decodeIfPresent(String.self, forKey: .recordingID))
        self.releaseID = Self.nonEmpty(try c.decodeIfPresent(String.self, forKey: .releaseID))
        self.isLocal = (try? c.decodeIfPresent(Bool.self, forKey: .isLocal)) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(airdateRaw, forKey: .airdate)
        try c.encode(playType, forKey: .playType)
        try c.encodeIfPresent(song, forKey: .song)
        try c.encodeIfPresent(artist, forKey: .artist)
        try c.encodeIfPresent(album, forKey: .album)
        try c.encode(labels, forKey: .labels)
        try c.encodeIfPresent(releaseDate, forKey: .releaseDate)
        try c.encodeIfPresent(imageURI?.absoluteString, forKey: .imageURI)
        try c.encodeIfPresent(thumbnailURI?.absoluteString, forKey: .thumbnailURI)
        try c.encodeIfPresent(comment, forKey: .comment)
        try c.encodeIfPresent(showID, forKey: .show)
        try c.encodeIfPresent(recordingID, forKey: .recordingID)
        try c.encodeIfPresent(releaseID, forKey: .releaseID)
        try c.encode(isLocal, forKey: .isLocal)
    }

    public var isTrackPlay: Bool {
        playType.lowercased() == "trackplay" && artist != nil && song != nil
    }

    public var isAirbreak: Bool {
        playType.lowercased() != "trackplay"
    }

    public var dedupeKey: String {
        let a = TextNormalizer.normalizeKey(artist ?? "")
        let s = TextNormalizer.normalizeKey(song ?? "")
        return "\(a)::\(s)"
    }

    public var bestArtworkURL: URL? {
        imageURI ?? thumbnailURI
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private static func validURL(_ raw: String?) -> URL? {
        guard let str = nonEmpty(raw), let url = URL(string: str), url.scheme != nil else {
            return nil
        }
        return url
    }

    public static func parseISO8601(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = fractional.date(from: raw) {
            return d
        }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }
}

public struct KEXPShow: Decodable, Sendable, Equatable, Identifiable {
    public let id: Int
    public let programName: String?
    public let hostNames: [String]
    public let tagline: String?
    public let imageURI: URL?

    public init(
        id: Int,
        programName: String? = nil,
        hostNames: [String] = [],
        tagline: String? = nil,
        imageURI: URL? = nil
    ) {
        self.id = id
        self.programName = programName
        self.hostNames = hostNames
        self.tagline = tagline
        self.imageURI = imageURI
    }

    enum CodingKeys: String, CodingKey {
        case id
        case programName = "program_name"
        case hostNames = "host_names"
        case tagline
        case imageURI = "image_uri"
        case programImageURI = "program_image_uri"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decode(Int.self, forKey: .id)) ?? 0
        self.programName = try c.decodeIfPresent(String.self, forKey: .programName)
        if let arr = try? c.decodeIfPresent([String].self, forKey: .hostNames) {
            self.hostNames = arr.filter { !$0.isEmpty }
        } else if let str = try? c.decodeIfPresent(String.self, forKey: .hostNames), !str.isEmpty {
            self.hostNames = [str]
        } else {
            self.hostNames = []
        }
        self.tagline = try c.decodeIfPresent(String.self, forKey: .tagline)
        let img = (try? c.decodeIfPresent(String.self, forKey: .imageURI))
            ?? (try? c.decodeIfPresent(String.self, forKey: .programImageURI))
        if let img, !img.isEmpty, let url = URL(string: img) {
            self.imageURI = url
        } else {
            self.imageURI = nil
        }
    }

    public var formattedSummary: String {
        let show = programName ?? "Live Broadcast"
        if hostNames.isEmpty {
            return show
        }
        return "\(show) • \(hostNames.joined(separator: ", "))"
    }
}

// MARK: - Apple Music / iTunes Models

public struct AppleMusicTrack: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { trackID }
    public let trackID: Int
    public let collectionID: Int?
    public let trackName: String
    public let artistName: String
    public let collectionName: String?
    public let trackViewURL: URL
    public let artworkURL: URL?
    public let durationSeconds: Double
    public let matchScore: Double

    public init(
        trackID: Int,
        collectionID: Int? = nil,
        trackName: String,
        artistName: String,
        collectionName: String? = nil,
        trackViewURL: URL,
        artworkURL: URL? = nil,
        durationSeconds: Double,
        matchScore: Double = 100.0
    ) {
        self.trackID = trackID
        self.collectionID = collectionID
        self.trackName = trackName
        self.artistName = artistName
        self.collectionName = collectionName
        self.trackViewURL = trackViewURL
        self.artworkURL = artworkURL
        self.durationSeconds = durationSeconds
        self.matchScore = matchScore
    }

    /// Deep link targeting macOS Music.app directly (`itmss://...&app=music`) without opening a browser.
    public var musicAppDeepLink: URL {
        guard var components = URLComponents(url: trackViewURL, resolvingAgainstBaseURL: false) else {
            return trackViewURL
        }
        components.scheme = "itmss"
        var items = components.queryItems ?? []
        if !items.contains(where: { $0.name == "i" }) {
            items.append(URLQueryItem(name: "i", value: String(trackID)))
        }
        if !items.contains(where: { $0.name == "app" }) {
            items.append(URLQueryItem(name: "app", value: "music"))
        }
        if !items.contains(where: { $0.name == "ls" }) {
            items.append(URLQueryItem(name: "ls", value: "1"))
        }
        components.queryItems = items
        return components.url ?? trackViewURL
    }
}

// MARK: - Radio Queue & Playback Models

public enum QueueSource: String, Codable, Sendable, Equatable {
    case liveKEXP = "Live Pick"
    case backfillKEXP = "Backfill"
}

public struct QueuedTrack: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let source: QueueSource
    public let kexpPlay: KEXPPlay
    public let appleTrack: AppleMusicTrack
    public let queuedAt: Date

    public init(
        id: UUID = UUID(),
        source: QueueSource,
        kexpPlay: KEXPPlay,
        appleTrack: AppleMusicTrack,
        queuedAt: Date = Date()
    ) {
        self.id = id
        self.source = source
        self.kexpPlay = kexpPlay
        self.appleTrack = appleTrack
        self.queuedAt = queuedAt
    }
}

public enum MusicPlayerState: String, Sendable, Equatable {
    case playing
    case paused
    case stopped
    case notRunning
}

public struct PlaybackSnapshot: Sendable, Equatable {
    public let state: MusicPlayerState
    public let trackName: String?
    public let artistName: String?
    public let albumName: String?
    public let position: Double
    public let duration: Double

    public init(
        state: MusicPlayerState,
        trackName: String? = nil,
        artistName: String? = nil,
        albumName: String? = nil,
        position: Double = 0,
        duration: Double = 0
    ) {
        self.state = state
        self.trackName = trackName
        self.artistName = artistName
        self.albumName = albumName
        self.position = position
        self.duration = duration
    }

    public var remaining: Double? {
        guard duration > 0 else { return nil }
        return max(0, duration - position)
    }
}

// MARK: - Text Normalization Helpers

public enum TextNormalizer {
    /// Strips diacritics, punctuation, and extra spaces for robust artist/title comparison.
    public static func normalizeKey(_ input: String) -> String {
        let folded = input
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: .current)
            .replacingOccurrences(of: "&", with: " and ")
        let scalars = folded.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) {
                return Character(scalar)
            }
            return " "
        }
        return String(scalars)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()
    }

    /// Removes parenthetical/bracketed suffixes like "(Remastered 2021)", "[feat. X]", "- Single".
    public static func stripEditionNoise(_ input: String) -> String {
        var s = input
        let patterns = [
            #"\s*\([^)]*\)"#,
            #"\s*\[[^\]]*\]"#,
            #"\s*-\s*(remaster(ed)?|single|ep|radio edit|mono|stereo|deluxe).*$"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(s.startIndex..<s.endIndex, in: s)
                s = regex.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: "")
            }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
