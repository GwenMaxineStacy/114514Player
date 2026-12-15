<p align="center">
  <img src="assets/114514-portrait.svg" width="112" height="112" alt="114514Player portrait on black">
</p>
<h1 align="center">114514Player</h1>
<p align="center"><strong>Watch Bilibili from the couch with your TV remote.</strong><br>A third-party client for Android TV, Google TV and Android TV boxes</p>
<p align="center">
  <a href="https://github.com/GwenMaxineStacy/114514Player/releases/latest"><img src="docs/tv/get-it-on-github.svg" width="212" alt="Download the latest stable APK"></a>
</p>
<p align="center"><a href="README.md">中文</a> · English · <a href="#download-and-install">Download and install</a> · <a href="#remote-controls">Remote controls</a> · <a href="https://github.com/GwenMaxineStacy/114514Player/releases">All releases</a></p>

![Five columns of recommendations beside the home navigation rail](docs/tv/home.jpg)

Pick up last night's video with **Resume** (续播) on the home screen. Press Up to jump straight to the next step in a tutorial. Curious about a joke in the scrolling comments? Open the discussion on the right while the video keeps playing on the left.

## Download and install

Check your TV's Android version and whether the operating system is 32-bit or 64-bit. You'll need **Android 7.0 (API 24) or later**. Open the [latest GitHub release](https://github.com/GwenMaxineStacy/114514Player/releases/latest), expand **Assets** and match the end of the filename to your system.

| Operating system on your TV or box | APK filename ending |
| --- | --- |
| 32-bit Android, including TVs with a 64-bit processor running a 32-bit OS | `-arm32.apk` |
| 64-bit Android | `-arm64.apk` |

Transfer the APK to your TV, open it in a file manager and follow the installation prompts. The release includes `SHA256SUMS` for file verification. If you're switching from PiliTV, sign in again.

**First visit** — Start with a public video or open My Profile → Scan to sign in (我的 → 扫码登录). Scan the code with the Bilibili app on your phone to access your subscriptions and watch history. Available quality options depend on your account and the video.

**Want larger thumbnails across the room?** Choose fewer columns under Settings → Recommendation feed → Video feed columns (设置 → 推荐流设置 → 视频信息流列数). A fresh install shows four columns. The screenshot above shows five. Choose two to six columns or let the app fit cards to the available width.

Under Recommendation feed, filter videos by views, like ratio and duration. The current TV source defaults to 1,000 views, 4% likes and 2 minutes. Each setting lists the feeds it covers. Set any threshold to zero to disable that filter.

| Sign in from My Profile | Choose how many cards fit in a row |
| --- | --- |
| ![Scan to sign in on the profile screen](docs/tv/login.jpg) | ![Feed settings with four columns selected](docs/tv/columns.jpg) |

## Browse while you watch

Move left and right between navigation, tabs and content. Move up and down within a column. Return to the tabs to pick up at the selected tab, or move into the content area to focus the first visible card. Press OK in the search field to open the system keyboard. Press Menu on a video card for available actions.

Landscape videos start full screen. Portrait videos open with details on the right. During full-screen playback, press **Menu**, then **OK** on Sidebar (侧边栏) to read comments, check the description or pick a related video. Press **Back** to close the sidebar and return to full screen.

| Search from your TV | Choose what to watch next |
| --- | --- |
| ![TV search screen](docs/tv/search.jpg) | ![Video on the left with related videos, comments and description tabs on the right](docs/tv/detail.jpg) |

## Remote controls

These controls apply to full-screen on-demand playback in the current source tree. **In v1.0.3, the first press of Back still opens the details panel.**

| Key | Action |
| --- | --- |
| OK | Play or pause. Hold during playback to speed up temporarily. Release to restore the previous speed. |
| Left / Right | Seek backward or forward. Hold to keep seeking. Adjust the seek interval and hold speed in Player settings. |
| Down | Preview a position. Move left or right and press OK to jump. Press Up or Back, or wait four seconds, to cancel. |
| Up | Open the segment timeline. Move left or right, press OK to jump or Back to cancel. |
| Menu | Open the playback menu. Sidebar (侧边栏) has focus, so press OK to open it. You can also choose quality, audio, subtitles, scrolling comments or what happens after playback. |
| Back | With the sidebar open, press once to close it. In full screen, press once for an exit prompt, then **press again within two seconds to return to the previous page**. |

Back handles the active action first. It cancels a seek preview or restarts the video during the five-second resume prompt. To keep your place, wait for that prompt to clear. Hold Back and confirm to return to the top level. On Home, Activity or My Profile, press Back twice within two seconds to exit the app.

| Find the moment you missed | Change quality or subtitles |
| --- | --- |
| ![Seek bar showing elapsed time and duration](docs/tv/seek.jpg) | ![Three columns of video, playback and interaction options](docs/tv/menu.jpg) |

During live streams, Up and Down move focus to the player controls. Menu shortcuts require a remote that sends the Menu key to the app. For touch-only web pages, select the pointer in the web toolbar and press OK.

## Jump to the step you need

Press **Up** to see official chapters, highlights and community-marked SponsorBlock segments in chronological order. A chapter takes you to its beginning. A highlight jumps to a single moment. For an intro or sponsor segment, choose Watch from here (从这里看) or Skip this segment (跳过这段).

![Timeline over the video with intro and sponsor segments](docs/tv/segments.jpg)

Press OK on a manual skip prompt. After a manual or automatic skip, **press Back within five seconds to undo it**. Press OK to skip again. Each action restarts the timer. The app refreshes its [community server list](https://github.com/BilibiliSponsorBlock/server_list) and retries queries on other servers. Votes and submissions go only to your selected server.

For a lesson in another language, pick a track under Subtitles (字幕), then add a second under Bilingual subtitles (双语字幕). Each line follows its own timing. If the video offers alternate dubbing, use AI dubbing (AI 配音) to choose a language or restore the original audio.

## Play lessons in order, loop a concert or stop on the last frame

Open **Menu → After playback** (播完后) to save a separate preference for each type of video.

| When you're watching… | Choose this category | Try this setting |
| --- | --- | --- |
| A course split into parts | Parts (分 P) | Play in order. After the last part, the enclosing playlist or collection takes over. |
| A collection of concert tracks | Playlists, collections and series (播放列表、合集与剧集) | Loop the list. |
| A recipe with ingredients on the final frame | Recommendations and standalone videos (推荐视频与单条视频) | Pause and keep the current view. |

When end cards appear, press OK to play the highlighted video. To watch the same video again, move left to the replay icon and press OK. Replay is selected automatically when there are no cards.

| Set three independent playback preferences | Check what the player is sending to your TV |
| --- | --- |
| ![Separate end actions for parts, lists and recommendations](docs/tv/after.jpg) | ![Dolby Vision video with an E-AC-3 JOC track and PCM output](docs/tv/info.jpg) |

## Tune the picture and sound for your living room

Open **Menu → Playback information** (播放信息) and compare Audio (音频) with Player output (播放器输出). In the screenshot above, the selected track is E-AC-3 JOC and the player outputs PCM. If playback stutters, the same screen shows buffered time, the decoder, frames output and frames dropped.

Under Settings → Player settings (设置 → 播放器设置), you can adjust these options.

- **Picture** — With HDR and Dolby Vision enabled, format selection depends on the source, display and decoder. Turn the switch off for SDR. Set codec preferences by resolution, frame rate and dynamic range under Resolution and codec (分辨率与编码).
- **Audio tracks** — Dolby Atmos takes priority by default. Turn off Prefer surround (多声道优先) to favor Hi-Res lossless audio on the next video. You can also select a track during playback.
- **Loudness leveling** — When you switch from an interview to a concert, the player adjusts gain per track. Peak protection acts only on samples that would overflow, so a drum hit won’t turn down the music that follows. Multichannel PCM compensation preserves the balance between channels.
- **Receiver** — Audio passthrough (音频直通) is off by default. Enable it for the next video. During passthrough, use the TV or receiver volume controls. The app suspends loudness leveling and falls back to PCM if the device is incompatible.
- **Scrolling comments** — Smart masking (智能防挡弹幕) keeps comments clear of the subject on videos with an official mask. Changes take effect the next time you open a video. Comments follow the display refresh rate up to 60 fps, with fewer on screen during sustained slowdowns.

## Updates and rollback

Settings → Other settings → Check for updates (设置 → 其它设置 → 检查更新) controls automatic checks and downloads at startup. This defaults to off for recognized app store installs and on for sideloaded apps or unknown sources. Your saved choice takes priority. Once the download finishes, select the update at the lower left of the home screen and press OK to open the system installer.

On Android 9 or later, enable update checks and open Version history (历史版本) on the same page. GitHub releases share build number `114514` and use version names to determine release order. Rollback requires a matching package ID, build number and architecture. **Back up your settings first** because older versions may have trouble reading newer data. After the rollback package passes verification, automatic updates turn off. Re-enable them manually when ready.

Enable download fallback to try another source if a download fails or its checksum differs. The update proxy applies only to GitHub. The app checks the SHA-256 digest and signing certificate before installation and blocks packages that fail verification.

## Development and upstream

The TV edition uses Flutter and AndroidX Media3 on `main`. The release package ID is `io.github.gwenmaxinestacy.player114514.tv`. The reserved mobile ID is `io.github.gwenmaxinestacy.player114514.mobile`.

- To [build preview APKs](https://github.com/GwenMaxineStacy/114514Player/actions/workflows/pilitv.yml), choose `main`, select **Run workflow** and leave the version blank. Extract `pilitv-arm32.apk`, `pilitv-arm64.apk` and `SHA256SUMS` from `pilitv-preview-<commit>`. See the [build configuration](.github/workflows/pilitv.yml) and [remote navigation checklist](test/tv_route_audit.md).
- Run [upstream sync](https://github.com/GwenMaxineStacy/114514Player/actions/workflows/sync-upstream.yml) manually from `main` to bring upstream commits into `sync/upstream` for review.

114514Player builds on [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus). Thanks to [PiliPalaX](https://github.com/orz12/PiliPalaX), [PiliPala](https://github.com/guozhigq/pilipala) and [BilibiliSponsorBlock](https://github.com/BilibiliSponsorBlock). For study and testing under [GPL-3.0](LICENSE). Find font and dependency licenses under Settings → About → Open source licenses (设置 → 关于 → 开源许可).
