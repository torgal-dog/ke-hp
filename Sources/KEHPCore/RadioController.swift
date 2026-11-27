import Combine
import Foundation

@MainActor
public final class RadioController: ObservableObject {
    // MARK: - Published UI State

    @Published public private(set) var isRadioActive: Bool = false
    @Published public private(set) var isPausedByUser: Bool = false
    @Published public private(set) var isLoadingInitial: Bool = false
    @Published public private(set) var statusMessage: String = "Ready — Lossless Radio"
    @Published public private(set) var lastError: String?

    @Published public private(set) var liveOnKEXP: KEXPPlay?
    @Published public private(set) var currentShow: KEXPShow?
    @Published public private(set) var nowPlaying: QueuedTrack?
    @Published public private(set) var playbackSnapshot: PlaybackSnapshot = PlaybackSnapshot(state: .notRunning)
    @Published public private(set) var isAddingToPlaylist: Bool = false
    @Published public private(set) var savedToPlaylistKeys: Set<String> = []

    /// Tracks newly played live on KEXP waiting for the current song to finish.
    @Published public private(set) var upNextLive: [QueuedTrack] = []
    /// Previously played KEXP songs queued for continuous playback during DJ airbreaks or same-song stretches.
    @Published public private(set) var backfillQueue: [QueuedTrack] = []
    /// Recently played tracks in this session.
    @Published public private(set) var history: [QueuedTrack] = []
    /// KEXP tracks that had no match on Apple Music (e.g. exclusive Live-in-Studio sessions).
    @Published public private(set) var unmatchedPlays: [KEXPPlay] = []

    // MARK: - Settings

    private let userDefaults: UserDefaults

    @Published public var countryCode: String {
        didSet { userDefaults.set(countryCode, forKey: Keys.countryCode) }
    }
    @Published public var syncToMusicPlaylist: Bool {
        didSet { userDefaults.set(syncToMusicPlaylist, forKey: Keys.autoSaveToPlaylist) }
    }
    @Published public var playlistName: String {
        didSet { userDefaults.set(playlistName, forKey: Keys.playlistName) }
    }

    private enum Keys {
        static let countryCode = "kehp.countryCode"
        static let autoSaveToPlaylist = "kehp.autoSaveToPlaylist"
        static let playlistName = "kehp.playlistName"
    }

    // MARK: - Dependencies & Internal State

    private let kexpClient: KEXPFetching
    private let matcher: CatalogMatching
    private let musicBridge: MusicControlling

    private let minimumBackfillCount: Int
    private let maxBackfillCount: Int

    private var pollLoopTask: Task<Void, Never>?
    private var playbackLoopTask: Task<Void, Never>?
    private var backfillTask: Task<Void, Never>?

    private var seenDedupeKeys: Set<String> = []
    private var unmatchedDedupeKeys: Set<String> = []
    private var seenPlayIDs: Set<Int> = []
    private var newestLiveAirdate: Date?
    private var oldestBackfillAirdateRaw: String?
    private var backfillNextURL: URL?

    private var isTransitioningTrack: Bool = false
    private var lastTrackLaunchDate: Date = .distantPast
    private var lastObservedRemaining: Double?

    public init(
        kexpClient: KEXPFetching = KEXPClient(),
        matcher: CatalogMatching = ITunesMatcher(),
        musicBridge: MusicControlling = MusicAppBridge(),
        userDefaults: UserDefaults = .standard,
        minimumBackfillCount: Int = 10,
        maxBackfillCount: Int = 25,
        autoStartBackgroundKEXPPreview: Bool = true
    ) {
        self.kexpClient = kexpClient
        self.matcher = matcher
        self.musicBridge = musicBridge
        self.userDefaults = userDefaults
        self.minimumBackfillCount = minimumBackfillCount
        self.maxBackfillCount = maxBackfillCount

        let defaultRegion = Locale.current.region?.identifier ?? "US"
        self.countryCode = userDefaults.string(forKey: Keys.countryCode) ?? defaultRegion
        if userDefaults.object(forKey: Keys.autoSaveToPlaylist) == nil {
            self.syncToMusicPlaylist = false
        } else {
            self.syncToMusicPlaylist = userDefaults.bool(forKey: Keys.autoSaveToPlaylist)
        }
        self.playlistName = userDefaults.string(forKey: Keys.playlistName) ?? "KE-HP"

        if autoStartBackgroundKEXPPreview {
            Task {
                await refreshLiveKEXPPreviewOnly()
            }
        }
    }

    deinit {
        pollLoopTask?.cancel()
        playbackLoopTask?.cancel()
        backfillTask?.cancel()
    }

    // MARK: - Public Controls

    public var combinedUpNext: [QueuedTrack] {
        upNextLive + backfillQueue
    }

    public var effectivePlaylistName: String {
        let trimmed = playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "KE-HP" : trimmed
    }

    public var isCurrentTrackSavedToPlaylist: Bool {
        guard let current = nowPlaying else { return false }
        return savedToPlaylistKeys.contains(current.kexpPlay.dedupeKey)
    }

    public func addNowPlayingToPlaylist() async {
        guard let current = nowPlaying, !isAddingToPlaylist else { return }
        isAddingToPlaylist = true
        lastError = nil
        let targetName = effectivePlaylistName
        defer { isAddingToPlaylist = false }

        do {
            try await musicBridge.addCurrentTrackToPlaylist(named: targetName)
            savedToPlaylistKeys.insert(current.kexpPlay.dedupeKey)
            statusMessage = "Added to \(targetName) playlist"
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func toggleRadio() async {
        if isRadioActive {
            await stopRadio()
        } else {
            await startRadio()
        }
    }

    public func startRadio() async {
        guard !isRadioActive else { return }
        isRadioActive = true
        isPausedByUser = false
        isLoadingInitial = true
        lastError = nil
        statusMessage = "Fetching live playlist..."

        await bootstrapInitialQueueAndPlay()
        isLoadingInitial = false

        startBackgroundLoops()
    }

    public func stopRadio() async {
        isRadioActive = false
        isPausedByUser = false
        pollLoopTask?.cancel()
        playbackLoopTask?.cancel()
        backfillTask?.cancel()
        pollLoopTask = nil
        playbackLoopTask = nil
        backfillTask = nil
        await musicBridge.pause()
        playbackSnapshot = await musicBridge.currentSnapshot()
        statusMessage = "Stopped"
    }

    public func togglePlayPause() async {
        guard isRadioActive else {
            await startRadio()
            return
        }
        if isPausedByUser || playbackSnapshot.state == .paused {
            isPausedByUser = false
            await musicBridge.resume()
            playbackSnapshot = await musicBridge.currentSnapshot()
            updateActiveStatusBanner()
        } else if playbackSnapshot.state == .playing {
            isPausedByUser = true
            await musicBridge.pause()
            playbackSnapshot = await musicBridge.currentSnapshot()
            statusMessage = "Paused"
        } else {
            isPausedByUser = false
            await advanceToNextTrack()
        }
    }

    public func skipToNextTrack() async {
        guard isRadioActive else { return }
        isPausedByUser = false
        await advanceToNextTrack()
    }

    public func playQueuedItemImmediately(_ item: QueuedTrack) async {
        upNextLive.removeAll { $0.id == item.id }
        backfillQueue.removeAll { $0.id == item.id }
        isPausedByUser = false
        if !isRadioActive {
            isRadioActive = true
            startBackgroundLoops()
        }
        await launchTrack(item)
        scheduleBackfillRefillIfNeeded()
    }

    public func removeQueuedItem(_ item: QueuedTrack) {
        upNextLive.removeAll { $0.id == item.id }
        backfillQueue.removeAll { $0.id == item.id }
        scheduleBackfillRefillIfNeeded()
    }

    // MARK: - Core Radio Logic (Testable Entry Points)

    /// Fetches the initial play history, starts the first available track immediately, and populates backfill.
    public func bootstrapInitialQueueAndPlay() async {
        do {
            let response = try await kexpClient.fetchPlays(limit: 40, airdateBefore: nil)
            lastError = nil
            backfillNextURL = response.next.flatMap(URL.init(string:))
            if let lastRaw = response.results.last?.airdateRaw {
                oldestBackfillAirdateRaw = lastRaw
            }

            if let head = response.results.first {
                liveOnKEXP = head
                seenPlayIDs.insert(head.id)
                if let d = head.airdate {
                    newestLiveAirdate = d
                }
                if let showID = head.showID {
                    Task { await self.loadShow(id: showID) }
                }
            }

            var remainingPlays = response.results

            // 1. Try the very latest entry first if a song is actively playing right now.
            if let first = remainingPlays.first {
                remainingPlays.removeFirst()
                if first.isTrackPlay {
                    if let matched = await resolvePlay(first) {
                        let firstItem = QueuedTrack(source: .liveKEXP, kexpPlay: first, appleTrack: matched)
                        seenDedupeKeys.insert(first.dedupeKey)
                        await launchTrack(firstItem)
                    }
                }
            }

            // 2. If the station is currently in an airbreak (or the live song isn't on Apple Music),
            //    immediately start the most recent matchable track from backfill so audio begins right away.
            var remainingSlice = ArraySlice(remainingPlays)
            if nowPlaying == nil {
                while let candidate = remainingSlice.popFirst() {
                    seenPlayIDs.insert(candidate.id)
                    guard candidate.isTrackPlay else { continue }
                    guard !seenDedupeKeys.contains(candidate.dedupeKey) else { continue }
                    if let matched = await resolvePlay(candidate) {
                        let starter = QueuedTrack(source: .backfillKEXP, kexpPlay: candidate, appleTrack: matched)
                        seenDedupeKeys.insert(candidate.dedupeKey)
                        await launchTrack(starter)
                        break
                    }
                }
            }

            // 3. Populate the backfill playlist asynchronously from the remaining history.
            let leftover = Array(remainingSlice)
            backfillTask?.cancel()
            backfillTask = Task { [weak self] in
                guard let self else { return }
                await self.ingestBackfillCandidates(leftover)
                await self.refillBackfillFromOlderPagesIfNeeded()
            }
        } catch {
            lastError = error.localizedDescription
            statusMessage = "Couldn't reach playlist API — retrying..."
        }
    }

    /// Polls for newly broadcast tracks and queues them ahead of backfill without cutting off the current song.
    public func pollLiveKEXPOnce() async {
        do {
            let response = try await kexpClient.fetchPlays(limit: 12, airdateBefore: nil)
            lastError = nil
            guard let latest = response.results.first else { return }

            liveOnKEXP = latest
            if let showID = latest.showID, currentShow?.id != showID {
                Task { await self.loadShow(id: showID) }
            }

            let cutoff = newestLiveAirdate
            let freshPlays = response.results.filter { play in
                if seenPlayIDs.contains(play.id) { return false }
                if let cutoff, let playDate = play.airdate {
                    return playDate > cutoff
                }
                return false
            }

            for play in response.results {
                seenPlayIDs.insert(play.id)
                if let d = play.airdate, d > (newestLiveAirdate ?? .distantPast) {
                    newestLiveAirdate = d
                }
            }

            // Chronological order so multiple short live tracks stay in broadcast sequence.
            for play in freshPlays.reversed() where play.isTrackPlay {
                guard !seenDedupeKeys.contains(play.dedupeKey),
                      !unmatchedDedupeKeys.contains(play.dedupeKey) else {
                    continue
                }
                if let matched = await resolvePlay(play) {
                    seenDedupeKeys.insert(play.dedupeKey)
                    let item = QueuedTrack(source: .liveKEXP, kexpPlay: play, appleTrack: matched)
                    upNextLive.append(item)
                }
            }

            if isRadioActive && !isPausedByUser && nowPlaying == nil && !isTransitioningTrack {
                await advanceToNextTrack()
            } else if isRadioActive && !isPausedByUser {
                updateActiveStatusBanner()
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Evaluates `Music.app` playback state and advances seamlessly when a track ends.
    public func evaluatePlaybackTick() async {
        guard isRadioActive, !isTransitioningTrack else { return }

        let snapshot = await musicBridge.currentSnapshot()
        playbackSnapshot = snapshot

        if isPausedByUser {
            return
        }

        let elapsedSinceLaunch = Date().timeIntervalSince(lastTrackLaunchDate)
        guard elapsedSinceLaunch > 4.5 else {
            lastObservedRemaining = snapshot.remaining
            return
        }

        // Detect manual pause inside Music.app mid-song so we don't override a user's pause.
        if snapshot.state == .paused, let rem = snapshot.remaining, rem > 3.0 {
            isPausedByUser = true
            statusMessage = "Paused in Music.app"
            return
        }

        // Track-end detection:
        // 1. Music.app stopped at end of song.
        if snapshot.state == .stopped || snapshot.state == .notRunning {
            await advanceToNextTrack()
            return
        }

        // 2. Track has <= 1.2s remaining — switch right at fade-out before album rollover.
        if snapshot.state == .playing, snapshot.duration > 10, let rem = snapshot.remaining, rem <= 1.2 {
            await advanceToNextTrack()
            return
        }

        // 3. Album auto-rollover guard: if the previous tick had < 8s left and Music.app rolled onto the next album song.
        if let active = nowPlaying,
           snapshot.state == .playing,
           let prevRem = lastObservedRemaining,
           prevRem <= 8.0,
           let snapTrack = snapshot.trackName,
           !Self.matchesSnapshotTrack(snapTrack, target: active.appleTrack.trackName) {
            await advanceToNextTrack()
            return
        }

        lastObservedRemaining = snapshot.remaining
    }

    public func advanceToNextTrack() async {
        guard !isTransitioningTrack else { return }

        if let next = popNextTrack() {
            await launchTrack(next)
            scheduleBackfillRefillIfNeeded()
        } else {
            statusMessage = "Fetching earlier playlist archive..."
            await refillBackfillFromOlderPagesIfNeeded()
            if let next = popNextTrack() {
                await launchTrack(next)
            } else {
                statusMessage = "Waiting for next matchable track..."
            }
        }
    }

    // MARK: - Internal Helpers

    private func popNextTrack() -> QueuedTrack? {
        if !upNextLive.isEmpty {
            return upNextLive.removeFirst()
        }
        if !backfillQueue.isEmpty {
            return backfillQueue.removeFirst()
        }
        return nil
    }

    private func launchTrack(_ item: QueuedTrack) async {
        isTransitioningTrack = true
        defer { isTransitioningTrack = false }

        if let previous = nowPlaying, previous.id != item.id {
            recordHistory(previous)
        }

        nowPlaying = item
        lastTrackLaunchDate = Date()
        lastObservedRemaining = item.appleTrack.durationSeconds
        updateActiveStatusBanner()

        let targetPlaylist = syncToMusicPlaylist ? effectivePlaylistName : nil
        do {
            try await musicBridge.play(track: item.appleTrack, saveToPlaylistNamed: targetPlaylist)
            if syncToMusicPlaylist {
                savedToPlaylistKeys.insert(item.kexpPlay.dedupeKey)
            }
            playbackSnapshot = await musicBridge.currentSnapshot()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func recordHistory(_ item: QueuedTrack) {
        history.insert(item, at: 0)
        if history.count > 30 {
            history.removeLast(history.count - 30)
        }
    }

    private func ingestBackfillCandidates(_ plays: [KEXPPlay]) async {
        for play in plays {
            if Task.isCancelled { return }
            seenPlayIDs.insert(play.id)
            guard backfillQueue.count < maxBackfillCount else { break }
            guard play.isTrackPlay else { continue }
            guard !seenDedupeKeys.contains(play.dedupeKey),
                  !unmatchedDedupeKeys.contains(play.dedupeKey) else {
                continue
            }

            if let matched = await resolvePlay(play) {
                seenDedupeKeys.insert(play.dedupeKey)
                let queued = QueuedTrack(source: .backfillKEXP, kexpPlay: play, appleTrack: matched)
                backfillQueue.append(queued)
            }
        }
    }

    private func scheduleBackfillRefillIfNeeded() {
        guard backfillQueue.count < minimumBackfillCount else { return }
        if backfillTask != nil { return }
        backfillTask = Task { [weak self] in
            guard let self else { return }
            defer { self.backfillTask = nil }
            await self.refillBackfillFromOlderPagesIfNeeded()
        }
    }

    public func refillBackfillFromOlderPagesIfNeeded() async {
        var pagesFetched = 0
        while backfillQueue.count < minimumBackfillCount && pagesFetched < 4 && !Task.isCancelled {
            pagesFetched += 1
            do {
                let response: KEXPPlaysResponse
                if let nextURL = backfillNextURL {
                    response = try await kexpClient.fetchPlays(nextURL: nextURL)
                } else {
                    response = try await kexpClient.fetchPlays(limit: 40, airdateBefore: oldestBackfillAirdateRaw)
                }
                backfillNextURL = response.next.flatMap(URL.init(string:))
                if let lastRaw = response.results.last?.airdateRaw {
                    oldestBackfillAirdateRaw = lastRaw
                }
                if response.results.isEmpty { break }
                await ingestBackfillCandidates(response.results)
            } catch {
                break
            }
        }
    }

    private func resolvePlay(_ play: KEXPPlay) async -> AppleMusicTrack? {
        do {
            if let track = try await matcher.match(play: play, countryCode: countryCode) {
                return track
            }
            unmatchedDedupeKeys.insert(play.dedupeKey)
            if !unmatchedPlays.contains(where: { $0.dedupeKey == play.dedupeKey }) {
                unmatchedPlays.insert(play, at: 0)
                if unmatchedPlays.count > 15 {
                    unmatchedPlays.removeLast()
                }
            }
            return nil
        } catch {
            return nil
        }
    }

    private func refreshLiveKEXPPreviewOnly() async {
        do {
            let response = try await kexpClient.fetchPlays(limit: 5, airdateBefore: nil)
            if let head = response.results.first {
                liveOnKEXP = head
                if let showID = head.showID {
                    await loadShow(id: showID)
                }
            }
        } catch {
            // Silent on idle preview
        }
    }

    private func loadShow(id: Int) async {
        if let show = try? await kexpClient.fetchShow(id: id) {
            currentShow = show
        }
    }

    private func updateActiveStatusBanner() {
        guard let active = nowPlaying else { return }
        switch active.source {
        case .liveKEXP:
            statusMessage = "Playing Live Pick • Lossless"
        case .backfillKEXP:
            if liveOnKEXP?.isAirbreak == true {
                statusMessage = "DJ Airbreak • Playing Backfill"
            } else {
                statusMessage = "Playing Backfill • Lossless"
            }
        }
    }

    private func startBackgroundLoops() {
        pollLoopTask?.cancel()
        playbackLoopTask?.cancel()

        pollLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled, let self else { break }
                await self.pollLiveKEXPOnce()
            }
        }

        playbackLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self else { break }
                await self.evaluatePlaybackTick()
            }
        }
    }

    private static func matchesSnapshotTrack(_ snapshotName: String?, target: String) -> Bool {
        guard let snapshotName else { return false }
        let a = TextNormalizer.normalizeKey(TextNormalizer.stripEditionNoise(snapshotName))
        let b = TextNormalizer.normalizeKey(TextNormalizer.stripEditionNoise(target))
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a == b || a.contains(b) || b.contains(a)
    }
}
