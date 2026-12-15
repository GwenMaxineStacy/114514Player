# 114514Player

[中文](README.md) · English · [Releases](https://github.com/GwenMaxineStacy/114514Player/releases) · [Builds](https://github.com/GwenMaxineStacy/114514Player/actions/workflows/pilitv.yml)

114514Player is a third-party Bilibili client for **Android TV, Google TV and Android set-top boxes**. Browse videos, posts and comments with the directional pad. Press OK to play or Menu for actions on the selected item.

[![Get the latest 114514Player release on GitHub](docs/tv/get-it-on-github.svg)](https://github.com/GwenMaxineStacy/114514Player/releases/latest)

![Five-column home screen](docs/tv/home.jpg)

TV package `io.github.gwenmaxinestacy.player114514.tv`. Reserved mobile ID `io.github.gwenmaxinestacy.player114514.mobile`. Sign in again when switching from PiliTV.

On Android 9 or later, use Settings → Other settings → Version history to roll back. GitHub releases share build number `114514` and compare version names. Back up settings first. Older versions may be unable to read newer data. An approved rollback turns off automatic updates. Re-enable them manually when ready.

## Getting started

1. The current build requires Android 7.0 (API 24) or later. Choose `arm32` for 32-bit Android or `arm64` for 64-bit Android. Some TVs with 64-bit chips run 32-bit Android. Download `io.github.gwenmaxinestacy.player114514.tv-114514-<version>-arm32.apk` or `io.github.gwenmaxinestacy.player114514.tv-114514-<version>-arm64.apk` from [Releases](https://github.com/GwenMaxineStacy/114514Player/releases). For a [manual preview build](https://github.com/GwenMaxineStacy/114514Player/actions/workflows/pilitv.yml), extract `pilitv-arm32.apk` or `pilitv-arm64.apk` from `pilitv-preview-<commit>`.
2. Open 114514Player from the TV home screen. Browse public videos or go to My Profile (我的) → Scan to sign in (扫码登录). Scan the code on the next screen with the Bilibili app. Premium quality options depend on your account and the video.
3. Fresh installations show four cards per row. The home screen above shows five. Under Settings → Recommendation feed → Video feed columns, choose two to six columns or let the app fit cards to the available width.

| Sign in | Feed density |
| --- | --- |
| ![Scan to sign in on My Profile](docs/tv/login.jpg) | ![Four columns selected, with options from two to six or automatic sizing](docs/tv/columns.jpg) |

## Updates and open source licenses

Use **Settings → Other settings → Check for updates** to control automatic checks and downloads at startup. This defaults to off for recognized app store installs and on for sideloaded apps or unknown sources. Android's install record can be missing or change after an update. Your saved choice takes priority. Once the download finishes, select the update in the lower left of the home screen and press OK to open the system installer.

Open **Settings → About → Open source licenses** to read font and dependency licenses. Press OK to open an entry, Up or Down to scroll, and Back to return to the list.

## Remote controls

Use Left and Right to move between columns and Up and Down to move within a column. A tab column remembers your selection. Entering the content area selects its first visible item. Press Menu on a card to see available actions. This shortcut requires a remote that sends the Menu key to the app. Press OK on the search field to open the system keyboard. On touch-only web pages, select the pointer in the web toolbar and press OK.

| Search | Video details |
| --- | --- |
| ![Search](docs/tv/search.jpg) | ![Related videos beside the player, with tabs for comments and the description](docs/tv/detail.jpg) |

Landscape videos open full screen. Portrait videos open alongside the details panel. Press Left from the details tab column to enter full screen. The controls below apply to on-demand video. During live playback, Up and Down focus the player controls.

| Key | Full-screen on-demand playback |
| --- | --- |
| OK | Play or pause. Hold during playback to speed up temporarily and release to restore the previous speed. |
| Left and Right | Seek back or forward. Hold to keep seeking. Adjust the seek interval and long-press speed in player settings. |
| Down | Preview a position with Left and Right. Press OK to seek, or cancel with Up, Back or four seconds of inactivity. |
| Up | Open the segment timeline. Move with Left and Right, press OK to jump or Back to cancel. |
| Menu | Toggle full screen, restart, select quality, change audio or subtitles, adjust on-screen comments and inspect playback statistics. Available tracks depend on the video. |
| Back | Press once to leave full screen and show details, then again to exit the video. Two quick presses also exit the video. Hold and confirm to return to the top level. On Home, Activity or My Profile, press twice within two seconds to exit the app. |

Back cancels an active seek preview or undoes a recent skip. During the five-second resume prompt, Back restarts the video. To keep your place, wait for the resume prompt to disappear before pressing Back.

| Playback position (00:35 of 04:55) | Three-column playback menu |
| --- | --- |
| ![Progress bar and elapsed time](docs/tv/seek.jpg) | ![Video, playback and interaction controls](docs/tv/menu.jpg) |

If the video has multiple subtitle tracks, choose the first under **字幕** (Subtitles), then add another under **双语字幕** (Bilingual subtitles). Each line follows its own timing. When alternate audio is available, use **AI 配音** (AI dubbing) to choose a language or switch back to the original audio.

## Chapters and SponsorBlock

![Opening animation and sponsor segments with options to watch or skip](docs/tv/segments.jpg)

Official chapters, highlights and community segments appear in chronological order. Chapters jump to their start, and highlights have a single timestamp. A range lets you watch from its start or skip to its end.

Press OK on a manual skip prompt. After an automatic or manual skip, press Back within five seconds to undo it and OK to skip again. Each action restarts the timer. The client refreshes its [community server list](https://github.com/BilibiliSponsorBlock/server_list) and retries lookups on other servers. Votes and submissions go only to the configured server.

## Playback preferences

Open Menu → After playback (播完后) to set separate rules for parts of a video, playlists (including collections and series), and recommendations or standalone videos. You can play a course in order, loop a collection or pause a standalone video. Pausing can keep the current view or leave full screen. At the end of a multi-part item in sequential mode, the enclosing playlist takes over.

On the end screen, press OK to play the highlighted card. To watch the same video again, move Left to the replay icon and press OK. If there are no cards, replay is already selected.

| End-of-video actions | Playback diagnostics |
| --- | --- |
| ![Separate rules for parts, playlists and recommendations](docs/tv/after.jpg) | ![Dolby Vision and PCM output](docs/tv/info.jpg) |

## Video, audio and on-screen comments

- **Video** — In Player settings, turn off HDR and Dolby Vision to use SDR. With the switch on, available formats depend on the video, display and decoder. Under Resolution and codec, set codec preferences by resolution, frame rate and dynamic range. You can select 1080p and 4K Dolby Vision tracks separately when available. Automatic selection breaks ties in the order AVC, HEVC, AV1.
- **Audio** — Player settings favor Dolby Atmos by default. Turn off surround preference to favor Hi-Res lossless audio on the next playback. Use the playback menu to select an available track manually. Global volume and loudness leveling are in Player settings. Multichannel gain applies only to multichannel PCM with automatic leveling enabled.
- **Passthrough** — Off by default. Enable it in Player settings for the next playback. Media3 negotiates with the audio device and falls back to PCM if needed. Check Audio output (音频输出) in Menu → Playback information (播放信息). The screenshot shows a 3840 × 2160 Dolby Vision source at 60 fps and an E-AC-3 JOC track decoded to PCM. During passthrough, use the TV or receiver volume controls. App leveling applies only to PCM.
- **On-screen comments** — Rendering follows the display refresh rate up to 60 fps. Sustained slowdowns reduce density and raise the on-demand filtering threshold. Both recover gradually.
- **Delivery** — The default DASH setting favors standard CDN routes, with PCDN as a fallback. Playback information shows buffered time, decoder, frames output and frames dropped.

## Development and upstream

The TV edition lives on `main`. Use **Run workflow** on `main` to [build both APKs and SHA-256 checksums](https://github.com/GwenMaxineStacy/114514Player/actions/workflows/pilitv.yml) or [fetch upstream changes](https://github.com/GwenMaxineStacy/114514Player/actions/workflows/sync-upstream.yml) into `sync/upstream` for review. See the [Flutter and Media3 build configuration](.github/workflows/pilitv.yml) and [remote navigation checklist](test/tv_route_audit.md).

114514Player builds on [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus). Thanks to [PiliPalaX](https://github.com/orz12/PiliPalaX), [PiliPala](https://github.com/guozhigq/pilipala) and [BilibiliSponsorBlock](https://github.com/BilibiliSponsorBlock). For study and testing under [GPL-3.0](LICENSE).
