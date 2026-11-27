import Foundation
import XCTest
@testable import KEHPCore

final class KEHPCoreTests: XCTestCase {

    // MARK: - Play Decoding & Airbreak Filtering

    func testDecodesTrackPlayAndAirbreak() throws {
        let json = """
        {
          "next": "https://api.kexp.org/v2/plays/?limit=2&offset=2",
          "previous": null,
          "results": [
            {
              "id": 9001,
              "airdate": "2026-11-27T09:00:00Z",
              "play_type": "airbreak",
              "song": null,
              "artist": null,
              "show": 551
            },
            {
              "id": 9000,
              "airdate": "2026-11-27T08:56:12.123Z",
              "play_type": "trackplay",
              "song": "Myth",
              "artist": "Beach House",
              "album": "Bloom",
              "labels": ["Sub Pop"],
              "comment": "Classic dream pop out of Baltimore.",
              "show": 551,
              "is_local": false
            }
          ]
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(KEXPPlaysResponse.self, from: json)
        XCTAssertEqual(decoded.results.count, 2)

        let airbreak = decoded.results[0]
        XCTAssertTrue(airbreak.isAirbreak)
        XCTAssertFalse(airbreak.isTrackPlay)

        let track = decoded.results[1]
        XCTAssertTrue(track.isTrackPlay)
        XCTAssertFalse(track.isAirbreak)
        XCTAssertEqual(track.artist, "Beach House")
        XCTAssertEqual(track.song, "Myth")
        XCTAssertEqual(track.album, "Bloom")
        XCTAssertEqual(track.labels, ["Sub Pop"])
        XCTAssertEqual(track.showID, 551)
        XCTAssertNotNil(track.airdate)
    }

    // MARK: - iTunes Catalog Smart Matcher

    func testSelectBestMatchPrefersStudioMasterAndRejectsKaraoke() {
        let play = KEXPPlay(
            id: 101,
            playType: "trackplay",
            song: "Obstacle 1",
            artist: "Interpol",
            album: "Turn On the Bright Lights"
        )

        let candidates: [ITunesSongItem] = [
            ITunesSongItem(
                trackId: 111,
                trackName: "Obstacle 1 (Karaoke Version)",
                artistName: "Karaoke Heroes",
                collectionName: "Tribute to Interpol",
                trackViewUrl: "https://music.apple.com/us/album/tribute/10?i=111"
            ),
            ITunesSongItem(
                trackId: 222,
                trackName: "Obstacle 1 (Live in NYC)",
                artistName: "Interpol",
                collectionName: "Live EP",
                trackViewUrl: "https://music.apple.com/us/album/live/20?i=222"
            ),
            ITunesSongItem(
                trackId: 333,
                collectionId: 30,
                trackName: "Obstacle 1",
                artistName: "Interpol",
                collectionName: "Turn On the Bright Lights (Remastered)",
                trackViewUrl: "https://music.apple.com/us/album/turn-on-the-bright-lights/30?i=333",
                artworkUrl100: "https://is1-ssl.mzstatic.com/image/thumb/Music/100x100bb.jpg",
                trackTimeMillis: 251_000
            )
        ]

        let best = ITunesMatcher.selectBestMatch(for: play, from: candidates)
        XCTAssertNotNil(best)
        XCTAssertEqual(best?.trackID, 333)
        XCTAssertEqual(best?.artworkURL?.absoluteString, "https://is1-ssl.mzstatic.com/image/thumb/Music/600x600bb.jpg")
        XCTAssertEqual(best?.musicAppDeepLink.scheme, "itmss")
        XCTAssertTrue(best?.musicAppDeepLink.absoluteString.contains("app=music") == true)
    }

    // MARK: - RadioController Live + Backfill State Machine

    @MainActor
    func testAirbreakAtStartupPlaysFromBackfillAndQueuesNewLiveSongNext() async {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let airbreakNow = KEXPPlay(
            id: 503,
            airdate: t0,
            airdateRaw: "2026-11-27T10:05:00Z",
            playType: "airbreak",
            showID: 1
        )
        let backfillSong1 = KEXPPlay(
            id: 502,
            airdate: t0.addingTimeInterval(-240),
            airdateRaw: "2026-11-27T10:01:00Z",
            playType: "trackplay",
            song: "Svefn-g-englar",
            artist: "Sigur Rós",
            album: "Ágætis byrjun"
        )
        let backfillSong2 = KEXPPlay(
            id: 501,
            airdate: t0.addingTimeInterval(-480),
            airdateRaw: "2026-11-27T09:57:00Z",
            playType: "trackplay",
            song: "Only Shallow",
            artist: "My Bloody Valentine",
            album: "Loveless"
        )

        let mockKEXP = MockKEXPClient(
            initialPlays: [airbreakNow, backfillSong1, backfillSong2]
        )
        let mockMatcher = MockCatalogMatcher()
        let mockMusic = MockMusicBridge()

        let controller = RadioController(
            kexpClient: mockKEXP,
            matcher: mockMatcher,
            musicBridge: mockMusic,
            minimumBackfillCount: 1,
            maxBackfillCount: 10,
            autoStartBackgroundKEXPPreview: false
        )

        // 1. Bootstrap while station is in a DJ airbreak: should immediately launch backfillSong1.
        await controller.bootstrapInitialQueueAndPlay()
        try? await Task.sleep(nanoseconds: 150_000_000)

        XCTAssertEqual(controller.nowPlaying?.kexpPlay.song, "Svefn-g-englar")
        XCTAssertEqual(controller.nowPlaying?.source, .backfillKEXP)
        XCTAssertEqual(controller.backfillQueue.map(\.kexpPlay.song), ["Only Shallow"])

        // 2. Station finishes the airbreak and starts a brand-new live song.
        let freshLiveSong = KEXPPlay(
            id: 504,
            airdate: t0.addingTimeInterval(60),
            airdateRaw: "2026-11-27T10:06:00Z",
            playType: "trackplay",
            song: "Idioteque",
            artist: "Radiohead",
            album: "Kid A"
        )
        await mockKEXP.setLatestPlays([freshLiveSong, airbreakNow, backfillSong1, backfillSong2])
        await controller.pollLiveKEXPOnce()

        // Current song is NOT interrupted; fresh live song goes ahead of backfill in Up Next.
        XCTAssertEqual(controller.nowPlaying?.kexpPlay.song, "Svefn-g-englar")
        XCTAssertEqual(controller.upNextLive.map(\.kexpPlay.song), ["Idioteque"])
        XCTAssertEqual(controller.combinedUpNext.map(\.kexpPlay.song), ["Idioteque", "Only Shallow"])

        // 3. When Svefn-g-englar ends, Idioteque (live) plays first; then while still on Idioteque,
        //    advancing again falls back seamlessly to Only Shallow (backfill).
        await controller.advanceToNextTrack()
        XCTAssertEqual(controller.nowPlaying?.kexpPlay.song, "Idioteque")
        XCTAssertEqual(controller.nowPlaying?.source, .liveKEXP)

        await controller.pollLiveKEXPOnce()
        XCTAssertTrue(controller.upNextLive.isEmpty)

        await controller.advanceToNextTrack()
        XCTAssertEqual(controller.nowPlaying?.kexpPlay.song, "Only Shallow")
        XCTAssertEqual(controller.nowPlaying?.source, .backfillKEXP)
        XCTAssertEqual(controller.history.map(\.kexpPlay.song), ["Idioteque", "Svefn-g-englar"])
    }

    @MainActor
    func testAutoSaveDisabledByDefaultAndManualAddSavesTrack() async throws {
        let suiteName = "KEHPTests-\(UUID().uuidString)"
        let isolatedDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        let song = KEXPPlay(
            id: 700,
            airdate: Date(),
            airdateRaw: "2026-11-27T11:00:00Z",
            playType: "trackplay",
            song: "Alison",
            artist: "Slowdive",
            album: "Souvlaki"
        )
        let mockKEXP = MockKEXPClient(initialPlays: [song])
        let mockMatcher = MockCatalogMatcher()
        let mockMusic = MockMusicBridge()

        let controller = RadioController(
            kexpClient: mockKEXP,
            matcher: mockMatcher,
            musicBridge: mockMusic,
            userDefaults: isolatedDefaults,
            minimumBackfillCount: 1,
            maxBackfillCount: 5,
            autoStartBackgroundKEXPPreview: false
        )

        // Automatic playlist saving must be disabled by default
        XCTAssertFalse(controller.syncToMusicPlaylist)
        XCTAssertEqual(controller.effectivePlaylistName, "KE-HP")

        await controller.bootstrapInitialQueueAndPlay()
        let autoSaveArgs = await mockMusic.autoSavePlaylistsPassed
        XCTAssertEqual(autoSaveArgs, [nil])
        XCTAssertFalse(controller.isCurrentTrackSavedToPlaylist)

        // Manual "Add to KE-HP playlist" button saves the active song
        await controller.addNowPlayingToPlaylist()
        let manuallySaved = await mockMusic.manuallySavedToPlaylists
        XCTAssertEqual(manuallySaved, ["KE-HP"])
        XCTAssertTrue(controller.isCurrentTrackSavedToPlaylist)
    }
}

// MARK: - Test Doubles

actor MockKEXPClient: KEXPFetching {
    private var plays: [KEXPPlay]

    init(initialPlays: [KEXPPlay]) {
        self.plays = initialPlays
    }

    func setLatestPlays(_ newPlays: [KEXPPlay]) {
        self.plays = newPlays
    }

    func fetchPlays(limit: Int, airdateBefore: String?) async throws -> KEXPPlaysResponse {
        if airdateBefore != nil {
            return KEXPPlaysResponse(next: nil, previous: nil, results: [])
        }
        return KEXPPlaysResponse(next: nil, previous: nil, results: Array(plays.prefix(limit)))
    }

    func fetchPlays(nextURL: URL) async throws -> KEXPPlaysResponse {
        KEXPPlaysResponse(next: nil, previous: nil, results: [])
    }

    func fetchShow(id: Int) async throws -> KEXPShow {
        KEXPShow(id: id, programName: "The Morning Show", hostNames: ["John Richards"])
    }
}

actor MockCatalogMatcher: CatalogMatching {
    func match(play: KEXPPlay, countryCode: String) async throws -> AppleMusicTrack? {
        guard let artist = play.artist, let song = play.song else { return nil }
        return AppleMusicTrack(
            trackID: play.id * 10,
            trackName: song,
            artistName: artist,
            collectionName: play.album,
            trackViewURL: URL(string: "https://music.apple.com/us/album/mock/\(play.id)?i=\(play.id * 10)")!,
            durationSeconds: 200
        )
    }
}

actor MockMusicBridge: MusicControlling {
    private(set) var playedTracks: [AppleMusicTrack] = []
    private(set) var autoSavePlaylistsPassed: [String?] = []
    private(set) var manuallySavedToPlaylists: [String] = []
    private var snapshot = PlaybackSnapshot(state: .stopped)

    func currentSnapshot() async -> PlaybackSnapshot {
        snapshot
    }

    func play(track: AppleMusicTrack, saveToPlaylistNamed playlistName: String?) async throws {
        playedTracks.append(track)
        autoSavePlaylistsPassed.append(playlistName)
        snapshot = PlaybackSnapshot(
            state: .playing,
            trackName: track.trackName,
            artistName: track.artistName,
            albumName: track.collectionName,
            position: 0,
            duration: track.durationSeconds
        )
    }

    func addCurrentTrackToPlaylist(named playlistName: String) async throws {
        manuallySavedToPlaylists.append(playlistName)
    }

    func togglePlayPause() async {}
    func pause() async {
        snapshot = PlaybackSnapshot(state: .paused)
    }
    func resume() async {
        snapshot = PlaybackSnapshot(state: .playing)
    }
}
