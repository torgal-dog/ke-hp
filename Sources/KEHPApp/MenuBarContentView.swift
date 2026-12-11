import AppKit
import KEHPCore
import SwiftUI

struct MenuBarContentView: View {
    @ObservedObject var radio: RadioController
    @State private var selectedTab: Tab = .upNext
    @State private var isCommentExpanded: Bool = false
    @State private var collapsedCommentHeight: CGFloat = 0
    @State private var fullCommentHeight: CGFloat = 0

    private enum Tab: String, CaseIterable, Identifiable {
        case upNext = "Up Next"
        case history = "History"
        case settings = "Settings"
        var id: String { rawValue }
    }

    private static let kexpDonateURL = URL(string: "https://www.kexp.org/donate/")!
    private static let kexpHomeURL = URL(string: "https://www.kexp.org/")!
    private static let popoverWidth: CGFloat = 392
    private static let minPopoverHeight: CGFloat = 360
    private static let idealPopoverHeight: CGFloat = 600

    private let accentAmber = Color(red: 0.98, green: 0.62, blue: 0.14)

    var body: some View {
        VStack(spacing: 0) {
            headerSection
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    nowPlayingCard
                    liveBroadcastStrip
                    Divider()
                    tabPicker
                    tabContent
                }
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footerBar
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: Self.popoverWidth)
        .frame(
            minHeight: Self.minPopoverHeight,
            idealHeight: Self.idealPopoverHeight,
            maxHeight: Self.idealPopoverHeight
        )
        .background(.regularMaterial)
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(white: 0.14))
                    .frame(width: 32, height: 32)
                Image(systemName: radio.isRadioActive ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accentAmber)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("KE-HP")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                    Text("LOSSLESS")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.10)))
                        .foregroundStyle(.secondary)
                }
                Text(radio.currentShow?.formattedSummary ?? radio.statusMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button {
                Task { await radio.toggleRadio() }
            } label: {
                HStack(spacing: 5) {
                    if radio.isLoadingInitial {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: radio.isRadioActive ? "stop.fill" : "play.fill")
                            .font(.system(size: 10, weight: .bold))
                    }
                    Text(radio.isRadioActive ? "Stop" : "Tune In")
                        .font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(radio.isRadioActive ? Color.red.opacity(0.85) : accentAmber)
                )
                .foregroundStyle(radio.isRadioActive ? .white : .black)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Now Playing Hero Card

    private var nowPlayingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let current = radio.nowPlaying {
                HStack(alignment: .top, spacing: 12) {
                    artworkView(url: current.appleTrack.artworkURL ?? current.kexpPlay.bestArtworkURL, size: 70)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            sourceBadge(for: current.source)
                            if current.kexpPlay.isLocal {
                                Text("PNW LOCAL")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }

                        Text(current.appleTrack.trackName)
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(2)

                        Text(current.appleTrack.artistName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.85))
                            .lineLimit(1)

                        if let album = current.appleTrack.collectionName ?? current.kexpPlay.album {
                            Text(album)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                // DJ Commentary (expand/collapse button when truncated)
                if let comment = current.kexpPlay.comment {
                    let canExpand = isCommentExpanded || (fullCommentHeight > collapsedCommentHeight + 1)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .center) {
                            Text("DJ NOTE")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(.primary)

                            Spacer()

                            if canExpand {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        isCommentExpanded.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 3) {
                                        Text(isCommentExpanded ? "Collapse" : "Expand")
                                            .font(.system(size: 9.5, weight: .semibold))
                                        Image(systemName: isCommentExpanded ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 8.5, weight: .bold))
                                    }
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        Capsule()
                                            .fill(Color.primary.opacity(0.08))
                                    )
                                    .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .help(isCommentExpanded ? "Collapse DJ note" : "Expand DJ note")
                            }
                        }

                        Text(comment)
                            .font(.system(size: 11))
                            .foregroundStyle(.primary.opacity(0.85))
                            .lineLimit(isCommentExpanded ? nil : 2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                ZStack {
                                    Text(comment)
                                        .font(.system(size: 11))
                                        .lineLimit(2)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(
                                            GeometryReader { geo in
                                                Color.clear
                                                    .onAppear { collapsedCommentHeight = geo.size.height }
                                                    .onChange(of: geo.size.height) { _, h in collapsedCommentHeight = h }
                                            }
                                        )

                                    Text(comment)
                                        .font(.system(size: 11))
                                        .lineLimit(nil)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(
                                            GeometryReader { geo in
                                                Color.clear
                                                    .onAppear { fullCommentHeight = geo.size.height }
                                                    .onChange(of: geo.size.height) { _, h in fullCommentHeight = h }
                                            }
                                        )
                                }
                                .hidden()
                                .accessibilityHidden(true)
                            )
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.primary.opacity(isCommentExpanded ? 0.09 : 0.06))
                    )
                    .onChange(of: current.id) { _, _ in
                        isCommentExpanded = false
                    }
                }

                // Manual "Add to KE-HP playlist" button when automatic playlist saving is disabled
                if !radio.syncToMusicPlaylist {
                    Button {
                        Task { await radio.addNowPlayingToPlaylist() }
                    } label: {
                        HStack(spacing: 6) {
                            if radio.isAddingToPlaylist {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("Adding to \(radio.effectivePlaylistName) playlist...")
                            } else if radio.isCurrentTrackSavedToPlaylist {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Text("Added to \(radio.effectivePlaylistName) playlist")
                            } else {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(.primary)
                                Text("Add to \(radio.effectivePlaylistName) playlist")
                            }
                        }
                        .foregroundStyle(.primary)
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(radio.isAddingToPlaylist || radio.isCurrentTrackSavedToPlaylist)
                }

                // Progress & Transport Controls
                VStack(spacing: 6) {
                    GeometryReader { geo in
                        let progress = playbackProgress(for: current)
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.primary.opacity(0.12))
                                .frame(height: 4)
                            Capsule()
                                .fill(accentAmber)
                                .frame(width: max(4, geo.size.width * progress), height: 4)
                        }
                    }
                    .frame(height: 4)

                    HStack {
                        Text(formatSeconds(radio.playbackSnapshot.position))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)

                        Spacer()

                        HStack(spacing: 16) {
                            Button {
                                Task { await radio.togglePlayPause() }
                            } label: {
                                Image(systemName: (radio.isPausedByUser || radio.playbackSnapshot.state == .paused) ? "play.fill" : "pause.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .frame(width: 28, height: 24)
                            }
                            .buttonStyle(.plain)
                            .help("Play / Pause")

                            Button {
                                Task { await radio.skipToNextTrack() }
                            } label: {
                                Image(systemName: "forward.end.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(width: 28, height: 24)
                            }
                            .buttonStyle(.plain)
                            .help("Skip to next queued song")

                            Button {
                                NSWorkspace.shared.open(current.appleTrack.musicAppDeepLink)
                            } label: {
                                Image(systemName: "music.note")
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help("Reveal in Apple Music")
                        }

                        Spacer()

                        let total = radio.playbackSnapshot.duration > 0 ? radio.playbackSnapshot.duration : current.appleTrack.durationSeconds
                        Text("-\(formatSeconds(max(0, total - radio.playbackSnapshot.position)))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                HStack(spacing: 12) {
                    artworkView(url: radio.liveOnKEXP?.bestArtworkURL, size: 54)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(radio.isLoadingInitial ? "Matching live playlist on Apple Music..." : "Lossless playback powered by Apple Music")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Follows KEXP's live playlist, skips talk breaks, and fills gaps from earlier plays.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }

            if let error = radio.lastError {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
        .padding(14)
    }

    // MARK: - Live Broadcast Strip

    private var liveBroadcastStrip: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(radio.liveOnKEXP?.isTrackPlay == true ? Color.green : Color.orange)
                .frame(width: 7, height: 7)

            if let live = radio.liveOnKEXP {
                if live.isTrackPlay, let artist = live.artist, let song = live.song {
                    Text("ON KEXP:")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text("\(artist) — \(song)")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                } else {
                    Text("ON KEXP:")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text("DJ Airbreak / Talk Segment (skipped)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Text("Checking live KEXP playlist feed...")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.04))
    }

    // MARK: - Tabs

    private var tabPicker: some View {
        Picker("", selection: $selectedTab) {
            Text("Up Next (\(radio.combinedUpNext.count))").tag(Tab.upNext)
            Text("History (\(radio.history.count))").tag(Tab.history)
            Text("Settings").tag(Tab.settings)
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .upNext:
            upNextListView
        case .history:
            historyListView
        case .settings:
            settingsView
        }
    }

    private var upNextListView: some View {
        LazyVStack(spacing: 2) {
            if radio.combinedUpNext.isEmpty {
                VStack(spacing: 6) {
                    Text(radio.isRadioActive ? "Building continuous playlist..." : "Press Tune In to populate the queue")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
            } else {
                ForEach(radio.combinedUpNext) { item in
                    queueRow(item: item, allowActions: true)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private var historyListView: some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            if radio.history.isEmpty && radio.unmatchedPlays.isEmpty {
                Text("Tracks played in this session will appear here.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
            } else {
                ForEach(radio.history) { item in
                    queueRow(item: item, allowActions: false)
                }

                if !radio.unmatchedPlays.isEmpty {
                    Text("NOT ON APPLE MUSIC (SKIPPED)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.top, 10)

                    ForEach(radio.unmatchedPlays) { play in
                        HStack(spacing: 8) {
                            Image(systemName: "slash.circle")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Text("\(play.artist ?? "Unknown") — \(play.song ?? "Unknown")")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private var settingsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Automatically save played songs to playlist", isOn: $radio.syncToMusicPlaylist)
                    .font(.system(size: 12, weight: .medium))

                HStack {
                    Text("Playlist name:")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField("KE-HP", text: $radio.playlistName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                }
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Music Storefront")
                        .font(.system(size: 12, weight: .medium))
                    Text("2-letter country code (e.g. US, GB, DE, UA)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField("US", text: $radio.countryCode)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 54)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
            }

            Divider()

            // Non-affiliation disclaimer & KEXP support callout
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Button {
                        NSWorkspace.shared.open(Self.kexpDonateURL)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 10))
                            Text("Support & Donate to KEXP")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(accentAmber))
                        .foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)

                    Button {
                        NSWorkspace.shared.open(Self.kexpHomeURL)
                    } label: {
                        Text("kexp.org ↗")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Text("KE-HP is an independent, unofficial project and is not affiliated with, endorsed by, or sponsored by KEXP or Friends of KEXP. Music discovery comes from KEXP's human DJs — please support listener-powered radio.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 10) {
            Text(radio.statusMessage)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()

            Button {
                NSWorkspace.shared.open(Self.kexpDonateURL)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(accentAmber)
                    Text("Donate to KEXP")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .help("Unofficial app — support listener-powered KEXP at kexp.org/donate")

            Text("•")
                .font(.system(size: 10))
                .foregroundStyle(.quaternary)

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: - Subviews & Formatting

    private func queueRow(item: QueuedTrack, allowActions: Bool) -> some View {
        HStack(spacing: 9) {
            artworkView(url: item.appleTrack.artworkURL ?? item.kexpPlay.bestArtworkURL, size: 34)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if item.source == .liveKEXP {
                        Text("LIVE")
                            .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(accentAmber))
                            .foregroundStyle(.black)
                    }
                    Text(item.appleTrack.trackName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                Text(item.appleTrack.artistName)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if allowActions {
                Button {
                    Task { await radio.playQueuedItemImmediately(item) }
                } label: {
                    Image(systemName: "play.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Play immediately")

                Button {
                    radio.removeQueuedItem(item)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Remove from queue")
            } else {
                Text(formatSeconds(item.appleTrack.durationSeconds))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.001))
        )
    }

    private func sourceBadge(for source: QueueSource) -> some View {
        let isLive = source == .liveKEXP
        return Text(isLive ? "LIVE PICK" : "BACKFILL PLAYLIST")
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(isLive ? accentAmber : Color.primary.opacity(0.10))
            )
            .foregroundStyle(isLive ? Color.black : Color.primary)
    }

    private func artworkView(url: URL?, size: CGFloat) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            default:
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                    Image(systemName: "opticaldisc")
                        .font(.system(size: size * 0.42))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func playbackProgress(for item: QueuedTrack) -> CGFloat {
        let total = radio.playbackSnapshot.duration > 0 ? radio.playbackSnapshot.duration : item.appleTrack.durationSeconds
        guard total > 0 else { return 0 }
        return CGFloat(min(1, max(0, radio.playbackSnapshot.position / total)))
    }

    private func formatSeconds(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
