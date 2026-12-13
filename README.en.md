# PiliTV

[中文](README.md) · English · [Releases](https://github.com/GwenMaxineStacy/pilitv/releases) · [Builds](https://github.com/GwenMaxineStacy/pilitv/actions/workflows/pilitv.yml)

PiliTV is a third-party Bilibili client for **Android TV, Google TV and Android set-top boxes**. Browse videos, posts and comments with the directional pad. Press OK to play or Menu for actions on the selected item.

![Five-column home screen](docs/tv/home.jpg)

## Getting started

1. Check [Releases](https://github.com/GwenMaxineStacy/pilitv/releases) for available builds. For a preview, download the `pilitv-preview` artifact from a successful [manual build](https://github.com/GwenMaxineStacy/pilitv/actions/workflows/pilitv.yml). Extract `pilitv-arm32.apk` or `pilitv-arm64.apk` according to your Android system architecture. Some TVs with 64-bit chips run 32-bit Android.
2. Launch PiliTV from the TV home screen. Browse public videos or open My Profile to sign in with a QR code.
3. Choose two to six columns or automatic sizing under Settings → Recommendation feed. Fresh installs start with four columns.

| Sign in | Feed density |
| --- | --- |
| ![Profile](docs/tv/login.jpg) | ![Columns](docs/tv/columns.jpg) |

## Remote controls

Use Left and Right to move between columns. A tab column remembers your selection. Entering the content area selects its first visible item. Press OK on the search field to open the system keyboard.

| Search | Video details |
| --- | --- |
| ![Search](docs/tv/search.jpg) | ![Related videos and comments](docs/tv/detail.jpg) |

Landscape videos open full screen. Portrait videos open alongside the details panel. Press Left from the details tab column to return to full screen.

| Key | Full-screen playback |
| --- | --- |
| OK | Play, pause or replay after completion. Hold during playback to speed up temporarily. |
| Left and Right | Seek immediately. Hold to keep seeking. |
| Down | Preview a position with Left and Right. Press OK to seek, or cancel with Up, Back or four seconds of inactivity. |
| Up | Open the segment timeline. Move with Left and Right, press OK to jump or Back to cancel. |
| Menu | Toggle full screen, restart, select quality, change audio or subtitles, adjust comments and inspect playback statistics. |
| Back | Leave full screen, then leave the video. On a top-level page, press twice within two seconds to exit the app. |

| Seek preview | Playback menu |
| --- | --- |
| ![Seek preview](docs/tv/seek.jpg) | ![Menu](docs/tv/menu.jpg) |

## Chapters and SponsorBlock

![Segment cards over the video](docs/tv/segments.jpg)

Official chapters and community segments appear in chronological order. Chapters jump to their start, and highlights have a single timestamp. A range lets you watch from its start or skip to its end.

Press OK on a manual skip prompt. After an automatic or manual skip, press Back within five seconds to undo it and OK to skip again. Each action restarts the timer. The client refreshes its [community server list](https://github.com/BilibiliSponsorBlock/server_list) and retries lookups on other servers. Votes and submissions go only to the configured server.

## Playback preferences

Open Menu → After playback to save separate choices for multi-part videos, playlists and recommendations. You can play a course in order, loop a collection and pause standalone videos. Pausing can keep the current view or leave full screen. At the end of a multi-part item in sequential mode, the enclosing playlist takes over.

| End-of-video actions | Playback diagnostics |
| --- | --- |
| ![Playback rules](docs/tv/after.jpg) | ![Dolby Vision and PCM output](docs/tv/info.jpg) |

- **Video** — Configure codec preferences by resolution, frame rate and dynamic range. Dolby Vision tracks at 1080p and 4K are selectable independently when available. The automatic tie-break order is AVC, HEVC, then AV1.
- **Audio** — Dolby Atmos tracks take priority by default. Disable surround preference to favor Hi-Res lossless audio. Adjust global volume and loudness leveling in player settings.
- **Passthrough** — Enable this separately to let Media3 negotiate with your audio device. Check the actual output in playback diagnostics. The example shows an E-AC-3 JOC track with PCM output. App leveling applies to PCM. Use the receiver or TV volume for passthrough.
- **On-screen comments** — Rendering follows the display refresh rate up to 60 fps. Sustained slowdowns reduce density and raise the on-demand filtering threshold. Both recover gradually.
- **Delivery** — Standard CDN routes take priority, with PCDN as a fallback. Playback diagnostics show buffering, decoder and dropped frames.

## Development and upstream

The TV edition lives on `main`. Use **Run workflow** on `main` to [build both APKs and SHA-256 checksums](https://github.com/GwenMaxineStacy/pilitv/actions/workflows/pilitv.yml) or [fetch upstream changes](https://github.com/GwenMaxineStacy/pilitv/actions/workflows/sync-upstream.yml) into `sync/upstream` for review. See the [Flutter and Media3 build configuration](.github/workflows/pilitv.yml) and [remote navigation checklist](test/tv_route_audit.md).

PiliTV builds on [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus). Thanks to [PiliPalaX](https://github.com/orz12/PiliPalaX), [PiliPala](https://github.com/guozhigq/pilipala) and [BilibiliSponsorBlock](https://github.com/BilibiliSponsorBlock). For study and testing under [GPL-3.0](LICENSE).
