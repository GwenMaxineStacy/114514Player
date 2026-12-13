# PiliTV

中文 · [English](README.en.md) · [下载版本](https://github.com/GwenMaxineStacy/pilitv/releases) · [构建记录](https://github.com/GwenMaxineStacy/pilitv/actions/workflows/pilitv.yml)

PiliTV 是为 **Android TV、Google TV 和安卓盒子** 开发的哔哩哔哩第三方客户端。用方向键浏览视频、动态和评论，按确定播放，按菜单键调整画质、字幕和连播方式。

![PiliTV 五列首页与左侧导航](docs/tv/home.jpg)

## 第一次打开

1. 在[发布页](https://github.com/GwenMaxineStacy/pilitv/releases)查看可用安装包。也可以从成功的[手动构建](https://github.com/GwenMaxineStacy/pilitv/actions/workflows/pilitv.yml)中下载 `pilitv-preview` 压缩包，解压后按系统架构选择 `pilitv-arm32.apk` 或 `pilitv-arm64.apk`。采用 64 位芯片的电视也可能运行 32 位安卓系统。
2. 从电视桌面打开 PiliTV，直接浏览公开视频，或进入「我的 → 扫码登录」。会员画质取决于账号权益和片源。
3. 新安装默认每行 4 张卡片。打开「设置 → 推荐流设置 → 视频信息流列数」，可选 2 至 6 列或自动排列。

| 扫码登录入口 | 视频信息流列数 |
| --- | --- |
| ![我的](docs/tv/login.jpg) | ![列数选择](docs/tv/columns.jpg) |

## 用遥控器看视频

左右切换导航列时，标签列会回到已选项，进入内容区则选中当前可见的第一项。上下在同一列移动。聚焦卡片后按菜单键，可查看这张卡片的操作。在搜索框按确定即可使用系统键盘。

| 搜索 | 边看边浏览相关视频、评论和简介 |
| --- | --- |
| ![搜索](docs/tv/search.jpg) | ![右侧详情](docs/tv/detail.jpg) |

横版视频默认全屏，竖版视频默认在右侧显示详情。焦点在详情标签列时按左可进入全屏。播放画面只在需要时显示进度和播放状态。

| 按键 | 全屏点播时的操作 |
| --- | --- |
| 确定 | 播放或暂停，播完后重播。播放中按住可临时加速，松开恢复。 |
| 左右 | 快退或快进，按住连续跳转。步长和长按倍速在播放器设置中调整。 |
| 下 | 打开进度预览。左右调整，确定跳转。按上、返回或等待 4 秒取消。 |
| 上 | 打开分段时间线。左右选择，确定跳转，返回取消。 |
| 菜单 | 切换全屏、从头播放、选择画质和音轨、调整弹幕、查看播放信息。 |
| 返回 | 先退出全屏，再按离开视频。在首页、动态或我的，2 秒内连按两次退出应用。 |

| 进度预览 | 播放菜单 |
| --- | --- |
| ![预览进度](docs/tv/seek.jpg) | ![三列播放菜单](docs/tv/menu.jpg) |

## 在时间线上选一段看

![空降助手开场与赞助区间直接叠在视频上](docs/tv/segments.jpg)

官方章节、空降助手区间和精彩时刻按开始时间排列。章节跳到开头，精彩时刻直接定位到单个时间点。区间显示起止时间，按左右选择「从这里看」或「跳过这段」。

手动跳过的片段会在左下角提示，按确定执行。自动或手动跳过后，提示出现的 5 秒内按返回可以撤销，再按确定重新跳过。每次操作都会重新计时。

空降助手从[社区服务器列表](https://github.com/BilibiliSponsorBlock/server_list)更新节点，查询失败时尝试其他节点。投票和提交只发往设置中指定的服务器。

## 播完后做什么

打开「菜单 → 播完后」，分别设置分 P、播放列表和推荐视频。例如教程按分 P 顺播，音乐合集循环播放，单条视频播完退出全屏。选择「暂停，保持当前画面」可以停在全屏。分 P 顺播到最后一段时，若外层还有播放列表或合集，则接着使用列表设置。

| 三类偏好分别保存 | 查看实际音视频输出 |
| --- | --- |
| ![播完后](docs/tv/after.jpg) | ![杜比视界、音轨和 PCM 输出](docs/tv/info.jpg) |

## 画质、声音和弹幕

- **画质** 在「播放器设置 → 分辨率与编码」分别设置分辨率、帧率与 SDR、HDR、杜比视界。1080p 和 4K 可分别选择杜比视界，实际选项取决于片源、显示设备与解码器。同等条件下先选 AVC，其次 HEVC，最后 AV1。
- **声音** 默认优先杜比全景声音轨，关闭「多声道优先」可优先 Hi-Res 无损。整体音量与响度均衡在播放器设置中统一调整。
- **直通** 默认关闭。开启后由 Media3 根据音频设备协商。请在「播放信息」核对实际输出，图中选中 E-AC-3 JOC 音轨，实际输出为 PCM。直通时用电视或功放调音量，应用内响度均衡仅处理 PCM。
- **弹幕** 跟随屏幕刷新率，最高 60 帧。25 帧视频在 50 Hz 屏幕上以 50 帧绘制弹幕，在 59.94 Hz 屏幕上以 59.94 帧绘制。持续掉帧时降低同屏数量，点播同时提高屏蔽等级，性能恢复后逐步放宽。
- **播放线路** 优先普通 CDN，仅有 PCDN 时允许回退。卡顿时可在「播放信息」查看缓冲时长、解码器、输出帧数和丢帧。

## 开发与上游

`main` 为电视版主分支。[构建 APK](https://github.com/GwenMaxineStacy/pilitv/actions/workflows/pilitv.yml) 和[同步上游](https://github.com/GwenMaxineStacy/pilitv/actions/workflows/sync-upstream.yml)均手动触发。选择 `main` 后点击 **Run workflow**。构建产物包含两个架构和 SHA-256 校验值。同步工作流把上游提交放入 `sync/upstream`，经审查后合入主分支。

电视版使用 Flutter 和 AndroidX Media3。构建参数见[工作流](.github/workflows/pilitv.yml)，逐页验证入口见[遥控器检查清单](test/tv_route_audit.md)。遇到只能触控的网页时，长按返回可打开指针选择器。

PiliTV 基于 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 开发，感谢 [PiliPalaX](https://github.com/orz12/PiliPalaX)、[PiliPala](https://github.com/guozhigq/pilipala) 和 [BilibiliSponsorBlock](https://github.com/BilibiliSponsorBlock) 的贡献。项目仅供学习和测试，遵循 [GPL-3.0](LICENSE)。
