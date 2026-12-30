<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/114514-portrait-dark.svg">
    <img src="assets/114514-portrait.svg" width="112" height="112" alt="114514Player">
  </picture>
</p>

<h1 align="center">114514Player</h1>

<p align="center">Android phones · PiliPlus touch interface · Simplified Chinese and English</p>

> [!IMPORTANT]
> **Please do not promote this project or share its installers or download links in public online communities in mainland China**. Thank you for understanding.

## Android phones

The `mobile` branch keeps the upstream navigation, gestures and mpv player. It shares multi-CDN downloads, smart danmaku masks, bilingual subtitles, AI screening and cloud sync with the TV app. Phone navigation settings stay on the device. Look for the package `io.github.gwenmaxinestacy.player114514.mobile` to install it alongside the TV app.

Merge upstream releases into `main` and verify the TV build first. Then merge `main` into `mobile` to bring in both phone UI updates and shared fixes. Build the phone app with `--dart-define=pili.tv=false`.

## Android TV

The downloads, screenshots and remote control instructions below cover the TV app on `main`.

<p align="center">
  <a href="https://github.com/GwenMaxineStacy/114514Player/releases/latest"><img src="docs/tv/get-it-on-github.svg" width="212" alt="Download the latest stable APK"></a>
</p>

<p align="center"><a href="README.md">中文</a> · English · <a href="https://gwenmaxinestacy.github.io/114514Player/tv/">Website</a> · <a href="#download-and-install">Download and install</a> · <a href="#remote-controls">Remote controls</a> · <a href="https://github.com/GwenMaxineStacy/114514Player/releases">All releases</a></p>

## Highlights

- **Bilibili on the big screen.** Get nearly all the features of official and third-party clients. Follow shows, watch live streams, browse your feed, read comments and messages, and manage favorites.
- **Full remote control.** Control every feature with the directional pad, OK, Back and Menu. Hold OK to speed up playback and release to resume normal speed.
- **A layout built for TV.** Switch sections on the left, follow the white focus outline and open comments or recommendations on the right while the video plays. Resize cards on the home screen to suit your viewing distance.
- **Resume or jump to a scene.** Continue from Home, press Up for chapters and highlights, or press Down to preview frames. Undo a SponsorBlock skip with one button.
- **Broad video and audio format support.** The player automatically selects video quality, frame rate and audio track. Support includes AVC, HEVC, AV1, 4K, HDR, Dolby Vision, Dolby Atmos, Hi-Res lossless audio and audio passthrough, depending on the source and hardware.
- **Adaptive danmaku.** Danmaku follows the display refresh rate, targeting up to 60 fps. Filtering and density adapt to device performance. Smart masking helps keep people visible.
- **Bilingual subtitles and AI dubbing.** Display two subtitle tracks at once or switch between Bilibili AI dubbing and the original audio. Loudness normalization reduces volume changes between videos.
- **In-app updates and rollback.** The app matches the APK to your device and verifies its signature. On Android 9 or later, you can restore a compatible older version. Rolling back turns off automatic updates.

![Browse recommendations with the remote](docs/tv/home.jpg)

## Download and install

1. Open **Assets** on the [release page](https://github.com/GwenMaxineStacy/114514Player/releases/latest). Choose a filename containing `.tv-` for TVs and set-top boxes or `.mobile-` for Android phones. Both require Android 7.0 or later. For TVs and set-top boxes, match `arm32.apk` or `arm64.apk` to your operating system. Future phone releases provide only `arm64.apk` and require a 64-bit ARM operating system.
2. Transfer the file to your TV, open it in a file manager and follow the installation prompts.
3. Open **My → QR login** (我的 → 扫码登录) and scan the code with the Bilibili app on your phone to sync your feed and watch history.

**Interface language** — Simplified Chinese is selected on first launch. Use the arrow keys to select **English** and press **OK** to save. You can switch anytime under **Settings → Language** (设置 → 语言).

![QR login on the My screen](docs/tv/login.jpg)

## Remote controls

### Home screen

- Move **Left / Right** to switch between the sidebar and videos, and **Up / Down** to browse.
- Press **OK** to play a selected video, or **Menu** for more options.
- Pick **Resume** (续播) at the bottom left of the home screen to finish an unfinished video. To start over, press **Back** before the resume notice disappears.

### Full-screen playback

| Button | Action |
| --- | --- |
| OK | Play or pause. Hold during playback to speed up, then release to return to normal speed. |
| Left / Right | Skip backward or forward. |
| Down | Open the seek bar. Move left or right to preview, press OK to jump, or press Back to cancel. |
| Up | Open the timeline. Move left or right to a chapter or highlight, then press OK to jump. |
| Menu | Open the sidebar, or adjust quality, speed, subtitles and scrolling comments. |
| Back | Press once to show the exit prompt. Press again within two seconds to return to the previous page. |

| Preview a position on the seek bar | Adjust quality and subtitles anytime |
| --- | --- |
| ![Preview a position on the seek bar](docs/tv/seek.jpg) | ![Playback menu](docs/tv/menu.jpg) |

## Playback features

- **Sidebar browsing**. Press **Menu → Sidebar (侧边栏) → OK** to read comments, view the description or pick a related video on the right without pausing playback. Press **Back** to close it.
- **Timeline and segment skipping**. Press **Up** to view chapters, highlights and SponsorBlock segments on one timeline. Pick **Skip segment** (跳过这段) to bypass an intro. If you skip too far, press **Back within five seconds** to undo, or press **OK** to skip again.
- **Subtitles and AI dubbing**. Pick a track under **Subtitles** (字幕) and add a second under **Bilingual subtitles** (双语字幕). When available, **AI dubbing** (AI 配音) lets you switch languages or return to the original audio.
- **After playback and replay**. Open **Menu → After playback (播完后)** to set separate rules for multipart videos, playlists and recommendations, such as playing in order, looping a playlist or stopping after a standalone video. To replay, move left on the end card to the replay icon and press **OK**.

| Pick a chapter or segment | Browse comments and related videos |
| --- | --- |
| ![Pick a chapter or segment over the playing video](docs/tv/segments.jpg) | ![Related videos, comments and description beside the video](docs/tv/detail.jpg) |

| Set playback rules per video type | Check current quality and audio |
| --- | --- |
| ![Playback choices for parts, lists and recommendations](docs/tv/after.jpg) | ![Playback information](docs/tv/info.jpg) |

## Settings and updates

### Common settings

- **Loudness normalization**. Turn on **Loudness normalization** (响度均衡) under **Settings → Player** (设置 → 播放器设置) to even out volume swings between videos such as interviews and concerts.
- **Keep danmaku clear of subjects**. Enable **Keep danmaku clear of subjects** (智能防挡弹幕) under **Settings → Player** (设置 → 播放器设置) to keep scrolling comments clear of faces. It takes effect the next time you play a supported video.
- **Thumbnail size and feed filters**. Choose fewer columns under **Settings → Recommendations → Video feed columns** (设置 → 推荐流设置 → 视频信息流列数) for larger thumbnails. You can also filter recommendations there by views, like ratio and duration.

### Updates and rollback

- Turn on **Check for updates** under **Settings → Other settings** (设置 → 其它设置 → 检查更新). Once downloaded, select the update icon at the bottom left of the home screen and press **OK** to install.
- On Android 9 or later, enable **Check for updates** to access **Previous versions** (历史版本) if a newer release causes issues.
- Older versions may not read newer data. Back up your settings before rolling back, and re-enable automatic updates afterward if desired.

<details>
<summary>More screenshots</summary>

Video columns setting

![Choose the number of columns](docs/tv/columns.jpg)

Search screen

![Search screen](docs/tv/search.jpg)

</details>

## Upstream and credits

114514Player builds on [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus). Thanks to [PiliPalaX](https://github.com/orz12/PiliPalaX), [PiliPala](https://github.com/guozhigq/pilipala) and [BilibiliSponsorBlock](https://github.com/BilibiliSponsorBlock). Licensed under [GPL-3.0](LICENSE).
