# KE-HP

A **native macOS menu bar app** that reads the public playlist feed from **KEXP (kexp.org)** and plays matched tracks in **Apple Music Lossless** via `Music.app` — skipping talk breaks and filling gaps from previously played songs.

> **Disclaimer & Support:**
> **KE-HP** is an independent, unofficial open-source project and is **not affiliated with, endorsed by, or sponsored by KEXP or Friends of KEXP**.
>
> All human curation and music discovery behind the playlist comes from KEXP's DJs. If you use KE-HP, please support listener-powered radio by donating directly to KEXP:
> **[Support & Donate to KEXP](https://www.kexp.org/donate/)**

## How It Works

1. **Live Playlist Feed (`https://api.kexp.org/v2/plays/`):**
   - Polls KEXP's public JSON API every 15 seconds.
   - Automatically skips `"airbreak"` / talk / underwriting segments while still surfacing the active show name, host, and written **DJ notes** in the menu bar popover.
2. **Apple Music Catalog Matching (`itunes.apple.com/search`):**
   - Matches tracks against Apple Music's storefront with zero API keys or paid Apple Developer Program entitlements.
   - Ranks studio masters over live/instrumental variants and filters out karaoke/tribute spam.
3. **Continuous "Live + Backfill" Radio Queue:**
   - **Live Priority Queue:** Whenever a new song airs live, it is matched and placed at the top of **Up Next** without cutting off your currently playing song.
   - **Historical Backfill Queue:** Pulls previously played songs from earlier in the broadcast and keeps a buffer of ~10–25 unplayed tracks ready. Whenever a song finishes during a DJ airbreak, while the same long song is still airing, or when an unstreamable in-studio exclusive airs, the next song from the backfill playlist plays automatically.
4. **Lossless Playback & Playlist Sync (`Music.app`):**
   - Plays tracks already in your library instantaneously via AppleScript, or deep-links unadded Apple Music catalog tracks (`itmss://...&app=music`) directly in `Music.app` so audio streams in **Lossless / Hi-Res ALAC** according to your `Music.app` quality settings.
   - Includes an **"Add to KE-HP playlist"** button on the Now Playing card so you can manually save liked songs to a deduplicated `KE-HP` playlist inside `Music.app` (or toggle automatic saving in Settings).

## Build & Run (Local Ad-Hoc Signing)

Requirements: macOS 14+ with Xcode / Swift toolchain and an active Apple Music subscription signed into `Music.app`.
**NO** paid Apple Developer account required.

```bash
# Build Universal (arm64 + x86_64) release bundle -> dist/KE-HP.app (ad-hoc signed locally)
make app

# Package release disk image -> dist/KE-HP-<version>-universal.dmg
make dmg

# Launch the menu bar app
make run
```

On first playback, macOS will prompt once to allow **KE-HP** to control **Music.app** (if you accidentally declined the request, go to `System Settings → Privacy & Security → Automation`).

## Run Tests

```bash
make test
```
