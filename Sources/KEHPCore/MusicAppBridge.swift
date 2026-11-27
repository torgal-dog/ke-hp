import Foundation

public protocol MusicControlling: Sendable {
    func currentSnapshot() async -> PlaybackSnapshot
    func play(track: AppleMusicTrack, saveToPlaylistNamed playlistName: String?) async throws
    func addCurrentTrackToPlaylist(named playlistName: String) async throws
    func togglePlayPause() async
    func pause() async
    func resume() async
}

public enum MusicBridgeError: Error, LocalizedError {
    case scriptFailed(String)

    public var errorDescription: String? {
        switch self {
        case .scriptFailed(let message):
            return "Music.app automation error: \(message)"
        }
    }
}

public actor MusicAppBridge: MusicControlling {
    public init() {}

    public func currentSnapshot() async -> PlaybackSnapshot {
        let separator = "|||"
        let script = """
        if application "Music" is not running then
            return "NOT_RUNNING"
        end if
        tell application "Music"
            set pState to (player state as string)
            if pState is "stopped" then
                return "stopped\(separator)\(separator)\(separator)0\(separator)0"
            end if
            set posVal to 0
            try
                set posVal to player position
            end try
            set tName to ""
            set tArtist to ""
            set tAlbum to ""
            set tDur to 0
            try
                set tName to name of current track
                set tArtist to artist of current track
                set tAlbum to album of current track
                set tDur to duration of current track
            end try
            return pState & "\(separator)" & tName & "\(separator)" & tArtist & "\(separator)" & tAlbum & "\(separator)" & (posVal as string) & "\(separator)" & (tDur as string)
        end tell
        """

        guard let output = try? await runOSAScript(script, timeout: 4.0) else {
            return PlaybackSnapshot(state: .notRunning)
        }
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "NOT_RUNNING" || trimmed.isEmpty {
            return PlaybackSnapshot(state: .notRunning)
        }

        let parts = trimmed.components(separatedBy: separator)
        let rawState = parts.first?.lowercased() ?? "stopped"
        let state: MusicPlayerState
        if rawState.contains("playing") {
            state = .playing
        } else if rawState.contains("paused") {
            state = .paused
        } else {
            state = .stopped
        }

        let trackName = parts.count > 1 && !parts[1].isEmpty ? parts[1] : nil
        let artistName = parts.count > 2 && !parts[2].isEmpty ? parts[2] : nil
        let albumName = parts.count > 3 && !parts[3].isEmpty ? parts[3] : nil
        let pos = parts.count > 4 ? Self.parseAppleScriptDouble(parts[4]) : 0
        let dur = parts.count > 5 ? Self.parseAppleScriptDouble(parts[5]) : 0

        return PlaybackSnapshot(
            state: state,
            trackName: trackName,
            artistName: artistName,
            albumName: albumName,
            position: pos,
            duration: dur
        )
    }

    public func play(track: AppleMusicTrack, saveToPlaylistNamed playlistName: String?) async throws {
        let escapedName = Self.escapeAppleScriptString(track.trackName)
        let escapedArtist = Self.escapeAppleScriptString(track.artistName)

        // 1. Fast path: if the song is already in the user's Apple Music Library, play it directly (0ms, no UI navigation).
        let localPlayScript = """
        tell application "Music"
            if not running then launch
            try
                set shuffle enabled to false
                set song repeat to off
            end try
            try
                set matchedTracks to (every track of library playlist 1 whose name is "\(escapedName)" and artist is "\(escapedArtist)")
                if (count of matchedTracks) > 0 then
                    play (item 1 of matchedTracks)
                    return "PLAYED_LOCAL"
                end if
            end try
            return "NOT_IN_LIBRARY"
        end tell
        """

        if let fastResult = try? await runOSAScript(localPlayScript, timeout: 5.0),
           fastResult.trimmingCharacters(in: .whitespacesAndNewlines) == "PLAYED_LOCAL" {
            if let playlistName, !playlistName.isEmpty {
                Task {
                    try? await self.addCurrentTrackToPlaylist(named: playlistName)
                }
            }
            return
        }

        // 2. Cloud catalog path: open the direct Music.app deep link (`itmss://...&i=trackID&app=music&ls=1`)
        //    Clear prior stopped/paused context first so `play` targets the newly opened catalog item.
        let deepLink = Self.escapeAppleScriptString(track.musicAppDeepLink.absoluteString)
        let catalogPlayScript = """
        tell application "Music"
            if not running then
                launch
                delay 1.0
            end if
            try
                stop
                set shuffle enabled to false
                set song repeat to off
            end try
            open location "\(deepLink)"
            delay 1.5
            play
        end tell
        """

        _ = try await runOSAScript(catalogPlayScript, timeout: 10.0)

        // Verify playback started; if Music.app took an extra moment to resolve the catalog stream, nudge `play` once more.
        let targetSongKey = TextNormalizer.normalizeKey(TextNormalizer.stripEditionNoise(track.trackName))
        for _ in 0..<3 {
            try? await Task.sleep(nanoseconds: 700_000_000)
            let snap = await currentSnapshot()
            let currentKey = snap.trackName.map { TextNormalizer.normalizeKey(TextNormalizer.stripEditionNoise($0)) } ?? ""
            if snap.state == .playing && (!targetSongKey.isEmpty && (currentKey.contains(targetSongKey) || targetSongKey.contains(currentKey))) {
                break
            }
            _ = try? await runOSAScript(#"tell application "Music" to play"#, timeout: 3.0)
        }

        if let playlistName, !playlistName.isEmpty {
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                try? await self.addCurrentTrackToPlaylist(named: playlistName)
            }
        }
    }

    public func togglePlayPause() async {
        _ = try? await runOSAScript(#"tell application "Music" to playpause"#, timeout: 3.0)
    }

    public func pause() async {
        _ = try? await runOSAScript(#"if application "Music" is running then tell application "Music" to pause"#, timeout: 3.0)
    }

    public func resume() async {
        _ = try? await runOSAScript(#"tell application "Music" to play"#, timeout: 3.0)
    }

    /// Saves the currently active subscription/library track to Library and into the target user playlist (deduplicated).
    public func addCurrentTrackToPlaylist(named playlistName: String) async throws {
        let escapedPlaylist = Self.escapeAppleScriptString(playlistName)
        let script = """
        tell application "Music"
            if not running then error "Apple Music is not running."
            if player state is stopped then error "No active track in Apple Music."
            set curTrack to current track
            set tName to name of curTrack
            set tArtist to artist of curTrack

            if not (exists user playlist "\(escapedPlaylist)") then
                make new user playlist with properties {name:"\(escapedPlaylist)", description:"Lossless radio tracks saved from KE-HP"}
            end if
            set targetPL to user playlist "\(escapedPlaylist)"

            set existingInPL to (every track of targetPL whose name is tName and artist is tArtist)
            if (count of existingInPL) > 0 then
                return "ALREADY_EXISTS"
            end if

            set libMatches to (every track of library playlist 1 whose name is tName and artist is tArtist)
            if (count of libMatches) is 0 then
                duplicate curTrack to source "Library"
                repeat 6 times
                    delay 0.5
                    set libMatches to (every track of library playlist 1 whose name is tName and artist is tArtist)
                    if (count of libMatches) > 0 then exit repeat
                end repeat
            end if

            if (count of libMatches) > 0 then
                duplicate (item 1 of libMatches) to targetPL
                return "ADDED"
            else
                error "Could not add track to Library first (check that Sync Library is enabled in Apple Music)."
            end if
        end tell
        """
        _ = try await runOSAScript(script, timeout: 10.0)
    }

    // MARK: - Subprocess Runner

    private func runOSAScript(_ source: String, timeout: TimeInterval) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", source]

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            final class ResumeGate: @unchecked Sendable {
                private let lock = NSLock()
                private var resumed = false
                func claim() -> Bool {
                    lock.lock()
                    defer { lock.unlock() }
                    if resumed { return false }
                    resumed = true
                    return true
                }
            }
            let gate = ResumeGate()

            let timeoutWork = DispatchWorkItem {
                if process.isRunning {
                    process.terminate()
                }
                if gate.claim() {
                    continuation.resume(throwing: MusicBridgeError.scriptFailed("Timed out after \(Int(timeout))s"))
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timeoutWork)

            process.terminationHandler = { proc in
                timeoutWork.cancel()
                let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let outStr = String(data: outData, encoding: .utf8) ?? ""
                let errStr = String(data: errData, encoding: .utf8) ?? ""

                guard gate.claim() else { return }
                if proc.terminationStatus == 0 {
                    continuation.resume(returning: outStr)
                } else {
                    continuation.resume(throwing: MusicBridgeError.scriptFailed(errStr.isEmpty ? "Exit \(proc.terminationStatus)" : errStr))
                }
            }

            do {
                try process.run()
            } catch {
                timeoutWork.cancel()
                if gate.claim() {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func escapeAppleScriptString(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func parseAppleScriptDouble(_ raw: String) -> Double {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized) ?? 0
    }
}
