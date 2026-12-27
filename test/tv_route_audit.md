# Android TV route audit

## 验证范围

在仓库根目录运行 `python -B test/tv_route_coverage.py` 核对清单，加 `--sites` 可列出命名跳转、直接导航、交互位置及显式关闭焦点请求的代码。路径相对 `lib/`，代码移动后按标识符查找。下方列出逐页验收步骤，实际运行结果需按设备和版本记录。

脚本校验路由注册和工厂、调用目标、直接导航、内嵌类、重点面板调用、设置分支和交互位置。匹配基于 Dart 词法特征，无法证明调用可达、参数有效、控件能获焦或系统实际如何分发按键。条件编译、动态字符串、间接回调、第三方控件、原生视图及 WebView 内部均需另验。`test/tv_input_test.dart` 中使用 Tab 的场景还需用方向键复验。

每个用例从真实入口进入，保留路由参数和控制器。用方向键、确定、短按返回测试，分别记录焦点可见性、单次确定是否触发一次、返回层级和原焦点。指针、触摸、Tab 和额外菜单键单独记结果。记录版本、设备/系统、输入法、账号状态、数据条件、入口、首个失败按键和实际行为。无数据或缺少入口记为阻塞。使用隔离测试数据，发送、恢复、清空、退出账号等操作只检查能否聚焦和取消。

## 重点回归路径

1. **评论插入**。普通视频 → 评论 → 回复编辑器 → 更多 → 插入内容 → 确定。应进入 `ReplySearchPage`，返回时保留草稿。
2. **菜单焦点**。播放中按菜单键，初始焦点在「侧边栏」。检查三列向下滚动可达定时关闭、字幕设置、弹幕列表。打开侧边栏，在右侧选中评论，按右进入列表，确定打开详情，上下翻阅，按一次返回应回到原评论。侧边栏按返回收起。全屏无其他提示时按返回应保持全屏并提示，等两秒提示消失，再连按两次返回应退出到上一页。重新进入全屏时按下显示进度预览，左右调整，确定跳转，上键、返回或等待四秒取消预览。
3. **弹幕样式**。视频 → 发送弹幕 → 输入 → 返回收键盘 → 弹幕样式 → 依次选模式、字号、颜色、自定义色 → 返回。检查选中值和草稿，避免触发输入法发送键。
4. **AI 总结**。启用 AI 且有大纲的普通视频 → 简介 → AI 总结 → 方向键滚至第二屏时间戳 → 确定 → 返回。核对跳转时间与简介焦点。
5. **话题推荐**。动态页 → 推荐话题 → 选一个话题 → 话题详情。连续两次返回，检查列表位置和入口焦点。
6. **长记录**。本人空间 → 更多 → 登录、硬币、经验记录。分别准备超过两屏的数据，连续按下再按上，核对首尾行和返回位置，另验空态和失败重试。

## 路由入口与设置

`main.dart` 从 `/` 启动。以下四页用构造器进入。其余命名目标用 `--sites` 查调用方，包含 `utils/page_utils.dart` 的 `toDupNamed`、`pages/mine/controller.dart` 的插值和 `pages/whisper/view.dart` 的消息路由表。按目标去重只表示有调用点。

```alternate
/home models/common/nav_bar_config.dart
/dynamics models/common/nav_bar_config.dart
/hot models/common/home_tab_type.dart
/createVote pages/dynamics_create/view.dart
```

从 TV 主侧栏的齿轮和「我的」设置图标分别进入 `/setting`。横屏打开后焦点应在「播放器设置」。右移进入「整体音量」，在「HDR 与杜比视界」按左应回到「播放器设置」。改选「弹幕设置」，右移进入「弹幕开关」，确定一次切换一次。检查「左右键快进快退」保存、取消和上次自定义值。竖屏逐项打开新页并返回原项。`pages/setting/view.dart` 同时包含以下特殊入口。

- 未自动识别为电视的 Android 设备检查「电视遥控模式」和重启提示。长按返回分别验证取消和确认回到一级页面，输入法可见或窗口无焦点时检查原生限制，见 `utils/tv.dart` 和仓库根目录 `android/app/src/main/kotlin/com/example/piliplus/TvRemotePointer.kt:104`。
- 首次启动检查 `LanguageGate` 默认选中简体中文，按下、确定选择 English 后进入 `MainApp`。从设置末尾的 Language 切回中文，检查焦点恢复和重启后语言保留。
- 检查「切换账号」、有账号时的「退出登录」弹窗及取消回焦。「关于」→ 日志，长列表和菜单分别返回。WebDAV 的地址、用户、密码、显隐按钮、路径、备份、恢复和保存浮钮逐项导航，见 `pages/webdav/view.dart:54`。
- 「搜索」→ 输入「音量」→ 收键盘 → 下移至结果列表 → 确定 → 返回 → 清空 → 再次关闭。检查无匹配及快速清空后旧结果是否回流。电视搜索包含语言、设备诊断及可见设置项。在新配置及已开启手机功能的旧配置下，横竖屏设置和搜索均隐藏 WebDAV、自动播放、提前初始化播放器、遥控器指针、显示手机专用设置（显示隐藏功能）。检查原有偏好值保留。
- 从分类和搜索分别选择「设备诊断」。横屏检查左栏选中该项、右栏显示诊断。右移进入右栏，上下滚动，右键或确定刷新，左移回到该分类。竖屏检查与其他分类相同的返回层级。
- 从推荐设置进入「智能筛选与云同步」，用方向键选中开关并按一次确定。打开阈值编辑器，分别检查返回取消和保存后重进。用测试数据检查多行提示词、密钥遮挡与清空，退出后核对焦点回到原项。
- 任选一项使用 `PopupListTile` 的设置，确定应只弹一次菜单，上下能移动选中项，返回后原值保留。`pages/setting/widgets/popup_item.dart:70,115` 用 `onTapUp` 打开并按 TV 模式请求焦点，`common/widgets/flutter/list_tile.dart:1002` 为 TV 合成中心点回调并关闭重复的 `onTapUp` 分发。
- 播放器设置和设置搜索两条路径都打开「整体音量」和「响度均衡」。检查左右调节、确定保存、返回取消、重开值和选中项。`pages/setting/models/play_settings.dart:35,515`、`pages/setting/widgets/tv_volume_dialog.dart:29,64`。另验倍速添加输入、已有倍速底板、全屏 `FullScreenSc` 的 TV 宽度按钮和滑块。
- 外观 → 首页标签页、Navbar 编辑分别检查勾选、上下移动、边界和取消。两处均指向 `/barSetting`，参数不同，见 `pages/setting/models/style_settings.dart:397,410`。逐个检查字体、主题色及 Android 帧率。空间设置、视频/直播弹幕屏蔽和私信设置从各自宿主页进入。`/bubble` 由 `utils/app_scheme.dart:848` 处理带 ID 的 bubble/tribee 链接，检查分页与排序。

`sections` 每行对应 `models/common/setting_type.dart` 的枚举值和模型列表或独立页面。`entries` 指定需独立保留的命名调用方及参数标识符。

```sections
privacySetting privacySettings
recommendSetting recommendSettings
videoSetting videoSettings
playSetting playSettings
dmSetting dmSettings
replySetting replySettings
dynSetting dynSettings
styleSetting styleSettings
extraSetting extraSettings
updateSetting updateSettings
webdavSetting WebDavSettingPage
about AboutPage
```

```entries
/dynTopicRcmd pages/dynamics/view.dart
/setting pages/main/view.dart
/setting pages/mine/view.dart
/settingsSearch pages/setting/view.dart
/blackListPage pages/setting/models/privacy_settings.dart
/blackListPage pages/follow/view.dart
/blackListPage pages/whisper_settings/view.dart
/playSpeedSet pages/setting/models/play_settings.dart
/fontSetting pages/setting/models/style_settings.dart
/colorSetting pages/setting/models/style_settings.dart
/barSetting pages/setting/models/style_settings.dart tabBarSort HomeTabType
/barSetting pages/setting/models/style_settings.dart navBarSort NavigationBarType
/displayModeSetting pages/setting/models/style_settings.dart
/sponsorBlock pages/setting/models/extra_settings.dart
/logs pages/about/view.dart
/spaceSetting pages/member/view.dart
/danmakuBlock pages/video/widgets/header_mixin.dart
/liveDmBlockPage pages/live_room/widgets/bottom_control.dart
/bubble utils/app_scheme.dart
/msgLikeDetail pages/msg_feed_top/like_me/view.dart
/replyMe pages/whisper/view.dart
/atMe pages/whisper/view.dart
/likeMe pages/whisper/view.dart
/sysMsg pages/whisper/view.dart
/memberDynamics pages/mine/controller.dart
/follow pages/mine/controller.dart
/fan pages/mine/controller.dart
```

## Browse a feed or list

Move across rows or tabs, scroll beyond the first viewport, open an item with OK and return to the originating list.

```routes
/ LanguageGate
/home HomePage
/hot HotPage
/fav FavPage
/favDetail FavDetailPage
/later LaterPage
/history HistoryPage
/dynamics DynamicsPage
/follow FollowPage
/fan FansPage
/member MemberPage
/memberDynamics MemberDynamicsPage
/subscription SubPage
/subDetail SubDetailPage
/searchTrending SearchTrendingPage
/dynTopic DynTopicPage
/articleList ArticleListPage
/upowerRank UpowerRankPage
/dynTopicRcmd DynTopicRcmdPage
/popularSeries PopularSeriesPage
/popularPrecious PopularPreciousPage
/followed FollowedPage
/sameFollowing FollowSamePage
/download DownloadPage
/myReply MyReply
/videoWeb MemberVideoWeb
/ssWeb MemberSSWeb
/memberGuard MemberGuard
/fansMedal FansMedalPage
/bubble BubblePage
```

## Search or edit

Reach the input, open the on-screen keyboard with OK, enter text, dismiss the keyboard and reach results or the form action. Cancel edits on exit.

```routes
/search SearchPage
/searchResult SearchResultPage
/memberSearch MemberSearchPage
/favSearch FavSearchPage
/historySearch HistorySearchPage
/laterSearch LaterSearchPage
/followSearch FollowSearchPage
/whisperDetail WhisperDetailPage
/createFav CreateFavPage
/editProfile EditProfilePage
/settingsSearch SettingsSearchPage
/createVote CreateVotePage
```

## Playback and devices

Use an available media item or receiver. Reach transport or device controls, activate one, dismiss any overlay and return to the previous route.

```routes
/videoV VideoDetailPageV
/liveRoom LiveRoomPage
/musicDetail MusicDetailPage
/audio AudioPage
/dlna DLNAPage
```

## Settings and sign-in

Reach each section and its trailing controls. Open a chooser or subpage where available, cancel with Back and confirm focus returns. For login, exercise the available sign-in methods.

```routes
/setting SettingPage
/blackListPage BlackListPage
/colorSetting ColorSelectPage
/fontSetting FontSettingPage
/displayModeSetting SetDisplayMode
/playSpeedSet PlaySpeedPage
/loginPage LoginPage
/logs LogsPage
/danmakuBlock DanmakuBlockPage
/sponsorBlock SponsorBlockPage
/barSetting BarSetPage
/spaceSetting SpaceSettingPage
/liveDmBlockPage LiveDmBlockPage
```

## Reading, messages and details

Scroll content, traverse available links, replies or tabs, open a detail where available and back out. Check Back on an empty list as well.

```routes
/webview WebviewPage
/dynamicDetail DynamicDetailPage
/articlePage ArticlePage
/whisper WhisperPage
/replyMe ReplyMePage
/atMe AtMePage
/likeMe LikeMePage
/sysMsg SysMsgPage
/matchInfo MatchInfoPage
/msgLikeDetail LikeDetailPage
/mainReply MainReplyPage
```

## Direct navigation

Open each destination from the source file listed below. For pickers, select and cancel an item in separate runs. For overlays, test Back before and after focusing an inner control. For the settings switch, exercise each branch. Each row names a source under `lib/` and the identifiers in one navigation call. Repeated rows represent separate entries. The generic video bottom sheet receives its content from its caller.

```direct
utils/app_scheme.dart LivePage
utils/app_scheme.dart RankPage
utils/extension/three_dot_ext.dart WhisperSettingsPage
utils/extension/three_dot_ext.dart ContactPage
utils/page_utils.dart RawDialogRoute HeroDialogRoute viewer
utils/page_utils.dart ContactPage
utils/page_utils.dart PublishRoute VideoSheetLayout
common/widgets/image/image_save.dart NetworkImgLayer
pages/about/view.dart OpenSourceLicensesPage
pages/about/view.dart _LicenseReader
pages/audio/volume_button.dart _volumeSlider
pages/common/dyn/common_dyn_page.dart replyReplyPage
pages/common/reply/reply_controller.dart ReplyPage
pages/contact/view.dart FollowSearchPage
pages/download/detail/widgets/item.dart DownloadingPage
pages/download/download/view.dart DownloadSearchPage
pages/download/download/widgets/page.dart DownloadDetailPage
pages/download/download/widgets/season.dart DownloadPagePage
pages/dynamics/widgets/up_panel.dart LiveFollowPage
pages/dynamics_create/view.dart CreateVotePage
pages/dynamics_create/view.dart CreateReservePage
pages/fav/view.dart FavFolderSortPage
pages/fav_detail/controller.dart FavSortPage
pages/follow/view.dart FollowTagSortPage
pages/hot/view.dart RankPage
pages/live/view.dart LiveAreaPage
pages/live/view.dart LiveFollowPage
pages/live/view.dart LiveFollowPage
pages/live_area/view.dart LiveAreaDetailPage
pages/live_area/view.dart LiveAreaDetailPage
pages/live_area_detail/view.dart LiveSearchPage
pages/live_room/controller.dart LiveSendDmPanel
pages/live_room/medal/medal_mixin.dart FansMedalPage
pages/live_room/view.dart WebviewPage
pages/main/controller.dart MinePage
pages/main_reply/view.dart VideoReplyReplyPanel
pages/match_info/view.dart VideoReplyReplyPanel
pages/member/view.dart LoginDevicesPage
pages/member/view.dart LogPage LoginLogController
pages/member/view.dart LogPage CoinLogController
pages/member/view.dart LogPage ExpLogController
pages/member_home/view.dart MemberCoinArcPage
pages/member_home/view.dart MemberLikeArcPage
pages/member_season_series/view.dart MemberVideo
pages/msg_feed_top/at_me/view.dart WhisperSettingsPage
pages/msg_feed_top/like_me/view.dart WhisperSettingsPage
pages/msg_feed_top/reply_me/view.dart WhisperSettingsPage
pages/music/view.dart MusicRecommendPage
pages/pgc/view.dart PgcIndexPage
pages/pgc/view.dart DefaultTabController PgcIndexPage
pages/save_panel/view.dart SavePanel
pages/setting/models/play_settings.dart FullScreenSc
pages/setting/models/recommend_settings.dart ScreeningPage
pages/setting/pages/tv_setting_editor.dart PageRouteBuilder content
pages/setting/view.dart WebDavSettingPage AboutPage CommonSetting TvDiagnostics
pages/share/view.dart ContactPage
pages/video/controller.dart SendDanmakuPanel
pages/video/download_panel/view.dart DownloadPage
pages/video/pay_coins/view.dart PayCoinsPage
pages/video/reply/widgets/reply_item_grpc.dart RawDialogRoute panel
pages/video/reply/widgets/reply_item_grpc.dart route
pages/video/reply_new/view.dart ReplySearchPage
pages/video/reply_reply/controller.dart ReplyPage
pages/video/reply_reply/view.dart VideoReplyReplyPanel
pages/whisper/widgets/item.dart WhisperSecPage
pages/whisper_detail/view.dart WhisperLinkSettingPage
pages/whisper_settings/view.dart WhisperSettingsPage
pages/whisper_settings/view.dart WhisperBlockPage
```

## 内嵌页、对话框和遮罩

`embedded` 收录 `pages/` 下 `view.dart`、`child_view.dart` 的公开具体类，以及其他文件名下以 Page、Panel、Screen、Dialog、Sheet、Drawer、Overlay 结尾的公开具体类。脚本按文件和类名配对，排除 State 与命名、直接跳转清单已有的标识符。相同类名在不同文件中单列。包含弹幕渲染层等非交互组件，检查它们是否挡住下层按键。每个组件沿所属功能完整走一次下列流程。

- 首页与收藏页逐个换标签，检查横向末项、下移进入第二行、向下翻过两个视口、加载更多、返回后滚动位置。关注分组、稍后再看、直播分区、排行、番剧与影视、收藏夹内子标签各自复验。空间按账号实际有数据的各分区验收，展开系列、勋章墙与投稿。空态、错误重试、少于一屏各测一轮。
- `/search` 先验「完成输入」回建议列表，再验「搜索」和输入法搜索进入结果；从结果标题重编。`pages/search_result/view.dart:171` 有综合、视频、番剧、影视、直播、用户、专栏，番剧和影视共用 `SearchPgcPanel`，分别验切换、筛选弹层、网格翻页和详情返回。收藏、稍后再看、历史、关注、下载共用 `pages/common/search/common_search_page.dart:68`，分别验清空、重新输入、失焦和首条结果。另验空间、直播及评论插入搜索。
- 动态 → 发布 → 文本、图片、表情、提及、话题、投票、更多 → 直播预约。分别从编辑态和收起输入法后打开，在提及/话题的 `DraggableScrollableSheet` 内滚动、选取、取消；日期和时间选择器逐层返回。另测详情转发、点赞和转发列表、番剧长短评编辑。`pages/common/publish/common_publish_page.dart:67,106` 有延迟申请焦点和恢复前台重新申请焦点，检查是否抢回刚移到工具栏的焦点。
- 消息 → 收到的赞 → 聚合通知 → `/msgLikeDetail` → 返回。再验回复、提及、系统消息、私信详情输入和表情、陌生人、屏蔽与链接设置。登录页分别验二维码刷新、Cookie、账号/密码、短信输入和验证对话框，检查输入法先关闭、返回仅退一层，使用测试数据，停在提交前。
- 点播与直播分别在播放面、上下控制栏、菜单、编辑框和遮罩上按方向键及返回。只在目标层产生动作，焦点回到打开者。点播另验左右快进退，直播检查左右键不会触发点播跳转。菜单键单测 `common/widgets/tv_focus.dart` 的 `TvContextMenu`。图片预览检查缩放、平移、边缘退出和回焦。
- 普通视频、番剧、本地视频分别检查简介、评论、相关和分集。`pages/video/view.dart:1890,1968` 对选集和看点有常驻与模态路径，分别用普通布局及全屏打开，滚动选项后取消。AI、番剧详情、横屏作者页、笔记、媒体列表、下载、投币、收藏、分享和分组逐个开关。直播另验贡献榜、醒目留言、聊天、表情和弹幕。每层都检查焦点不能穿透、背景滚动位置和播放状态。对 WebView 内链、验证码和系统选择器单独记录宿主与原生内容的交接。

```embedded
pages/common/dyn/like_list/view.dart DynLikePage
pages/common/dyn/repost_list/view.dart DynRepostPage
pages/danmaku/tv_danmaku_screen.dart TvDanmakuScreen
pages/danmaku/view.dart PlDanmaku
pages/dynamics/widgets/action_panel.dart ActionPanel
pages/dynamics/widgets/author_panel.dart AuthorPanel
pages/dynamics/widgets/dynamic_panel.dart DynamicPanel
pages/dynamics/widgets/up_panel.dart UpPanel
pages/dynamics_create/view.dart CreateDynPanel
pages/dynamics_mention/view.dart DynMentionPanel
pages/dynamics_repost/view.dart RepostPanel
pages/dynamics_select_topic/view.dart SelectTopicPanel
pages/dynamics_tab/view.dart DynamicsTabPage
pages/search_panel/view.dart TvSearchActions
pages/emote/view.dart EmotePanel
pages/episode_panel/view.dart EpisodePanel
pages/fav/article/view.dart FavArticlePage
pages/fav/cheese/view.dart FavCheesePage
pages/fav/note/child_view.dart FavNoteChildPage
pages/fav/note/view.dart FavNotePage
pages/fav/pgc/child_view.dart FavPgcChildPage
pages/fav/pgc/view.dart FavPgcPage
pages/fav/topic/view.dart FavTopicPage
pages/fav/video/view.dart FavVideoPage
pages/fav_panel/view.dart FavPanel
pages/follow/child/child_view.dart FollowChildPage
pages/group_panel/view.dart GroupPanel
pages/later/child_view.dart LaterViewChildPage
pages/live_area_detail/child/view.dart LiveAreaChildPage
pages/live_emote/view.dart LiveEmotePanel
pages/live_room/contribution_rank/view.dart ContributionRankPanel
pages/live_room/superchat/superchat_panel.dart SuperChatPanel
pages/live_room/view.dart LiveDanmaku
pages/live_room/widgets/chat_panel.dart LiveRoomChatPanel
pages/live_search/child/view.dart LiveSearchChildPage
pages/login/geetest/geetest_webview_dialog.dart GeetestWebviewDialog
pages/main/view.dart MainApp
pages/member_article/view.dart MemberArticle
pages/member_audio/view.dart MemberAudio
pages/member_cheese/view.dart MemberCheese
pages/member_comic/view.dart MemberComic
pages/member_contribute/view.dart MemberContribute
pages/member_favorite/view.dart MemberFavorite
pages/member_home/view.dart MemberHome
pages/member_opus/view.dart MemberOpus
pages/member_pgc/view.dart MemberBangumi
pages/member_search/child/view.dart MemberSearchChildPage
pages/member_season_series/view.dart SeasonSeriesPage
pages/member_shop/view.dart MemberShop
pages/pgc/view.dart PgcPage
pages/pgc_review/child/view.dart PgcReviewChildPage
pages/pgc_review/post/view.dart PgcReviewPostPanel
pages/pgc_review/view.dart PgcReviewPage
pages/rank/view.dart RankLayout
pages/rank/zone/view.dart ZonePage
pages/rcmd/view.dart RcmdPage
pages/search_panel/all/view.dart SearchAllPanel
pages/search_panel/article/view.dart SearchArticlePanel
pages/search_panel/live/view.dart SearchLivePanel
pages/search_panel/pgc/view.dart SearchPgcPanel
pages/search_panel/user/view.dart SearchUserPanel
pages/search_panel/video/view.dart SearchVideoPanel
pages/setting/language_dialog.dart LanguageDialog
pages/settings_search/view.dart TvSettingsSearch
pages/setting/widgets/dual_slider_dialog.dart DualSliderDialog
pages/setting/widgets/multi_select_dialog.dart MultiSelectDialog
pages/setting/widgets/ordered_multi_select_dialog.dart OrderedMultiSelectDialog
pages/setting/widgets/select_dialog.dart SelectDialog
pages/setting/widgets/select_dialog.dart CdnSelectDialog
pages/setting/widgets/slider_dialog.dart SliderDialog
pages/setting/widgets/tv_codec_dialog.dart TvCodecDialog
pages/setting/widgets/tv_volume_dialog.dart TvVolumeDialog
pages/setting/widgets/tv_volume_dialog.dart TvNormalizationDialog
pages/share/view.dart SharePanel
pages/video/ai_conclusion/view.dart AiConclusionPanel
pages/video/download_panel/view.dart DownloadPanel
pages/video/introduction/local/view.dart LocalIntroPanel
pages/video/introduction/pgc/view.dart PgcIntroPage
pages/video/introduction/pgc/widgets/episode.dart EpisodePanel
pages/video/introduction/pgc/widgets/intro_detail.dart PgcIntroPanel
pages/video/introduction/pgc/widgets/season.dart SeasonPanel
pages/video/introduction/pgc/widgets/section.dart SectionPanel
pages/video/introduction/ugc/view.dart UgcIntroPanel
pages/video/introduction/ugc/widgets/page.dart PagePanel
pages/video/introduction/ugc/widgets/season.dart SeasonPanel
pages/video/medialist/view.dart MediaListPanel
pages/video/member/view.dart HorizontalMemberPage
pages/video/note/view.dart NoteListPage
pages/video/post_panel/view.dart PostPanel
pages/video/related/view.dart RelatedVideoPanel
pages/video/reply/view.dart VideoReplyPanel
pages/video/reply_reply/view.dart TvReplyReader
pages/video/reply_search_item/child/view.dart ReplySearchChildPage
pages/video/view_point/view.dart ViewPointsPage
pages/video/widgets/tv_end_screen.dart TvEndScreen
```

`panels` 校验重点宿主中的调用名和最低次数。一个类的定义仍在时，打开它的入口也可能已经丢失。

```panels
models/common/nav_bar_config.dart MinePage
models/common/home_tab_type.dart RcmdPage LivePage RankPage PgcPage PgcPage
pages/dynamics/view.dart onCreateDyn DynamicsTabPage UpPanel
pages/dynamics_create/view.dart onSelectTopic CreateVotePage CreateReservePage EmotePanel
pages/common/publish/common_rich_text_pub_page.dart onDynMention
pages/dynamics/widgets/vote.dart _VotePanel
pages/login/controller.dart geetest
pages/search_result/view.dart SearchAllPanel SearchVideoPanel SearchPgcPanel SearchLivePanel SearchUserPanel SearchArticlePanel
pages/setting/models/play_settings.dart TvVolumeDialog TvNormalizationDialog TvCodecDialog FullScreenSc
pages/setting/pages/bar_set.dart remoteReorderButtons
pages/live_room/view.dart TvContextMenu TvPlayerFocus LiveRoomChatPanel
pages/video/view.dart TvContextMenu TvPlayerFocus showSettingSheet LocalIntroPanel UgcIntroPanel PgcIntroPage RelatedVideoPanel VideoReplyPanel
pages/video/view.dart AiConclusionPanel PgcIntroPanel EpisodePanel ViewPointsPage ViewPointsPage HorizontalMemberPage showVideoBottomSheet showVideoBottomSheet
pages/video/controller.dart NoteListPage NoteListPage DownloadPanel SendDanmakuPanel
pages/video/introduction/ugc/view.dart showAiBottomSheet
pages/video/introduction/pgc/widgets/intro_detail.dart PgcReviewPage
pages/video/reply_new/view.dart ReplySearchPage EmotePanel
utils/page_utils.dart SharePanel FavPanel
utils/request_utils.dart GroupPanel
```

## 输入与交互位置

`sites` 按源文件核对全部被识别的输入控件构造点 `input`，重复项逐一计数。共享构建函数可能生成多个实际输入框。`noFocus` 是当前已审查的 `requestFocus: false` 次数上限，减少允许通过，增加需复核。其余为重点路径最低次数，`sheet` 底板，`dialog` 对话框，`menu` 菜单，`picker` 日期/时间，`scroll` 列表、分页或滚动容器。`--sites` 还会列出清单外匹配，覆盖范围由脚本 `SITES` 定义，排除生成的 gRPC 和自带输入控件实现。逐个输入框检查进入、键盘遮挡、光标移动、清空、收键盘、转到按钮及返回。逐层弹窗在首次打开和滚动至末尾后各取消一次。

```sites
common/widgets/dialog/export_import.dart input dialog scroll
common/widgets/dialog/report.dart input dialog scroll
common/widgets/image_viewer/gallery_viewer.dart dialog menu scroll
common/widgets/image_viewer/tv_viewport_controls.dart dialog
pages/about/view.dart input dialog scroll
pages/blacklist/view.dart input scroll
pages/bubble/view.dart dialog scroll
pages/common/search/common_search_page.dart input scroll
pages/danmaku_block/view.dart input dialog scroll
pages/dynamics_create/view.dart input input sheet menu menu picker picker scroll
pages/dynamics_create_reserve/view.dart input menu picker picker scroll
pages/dynamics_create_vote/view.dart input menu picker picker scroll
pages/dynamics_mention/view.dart input sheet scroll scroll
pages/dynamics_repost/view.dart input scroll
pages/dynamics_select_topic/view.dart input sheet scroll scroll
pages/emote/view.dart scroll
pages/fav_create/view.dart input input dialog scroll
pages/fav_search/view.dart menu
pages/follow/view.dart input dialog menu
pages/live_dm_block/view.dart input scroll
pages/live_emote/view.dart scroll
pages/live_room/send_danmaku/view.dart input
pages/live_room/view.dart menu sheet scroll
pages/live_search/view.dart input
pages/log_table/view.dart scroll
pages/login/controller.dart input input dialog scroll
pages/login/view.dart input input input input input dialog menu scroll
pages/member_profile/view.dart input dialog picker scroll
pages/member_search/view.dart input
pages/member_video_web/base/view.dart input menu scroll
pages/msg_feed_top/like_detail/view.dart scroll
pages/pgc_review/child/view.dart dialog sheet scroll
pages/pgc_review/post/view.dart input
pages/pgc_review/view.dart dialog sheet scroll
pages/search/view.dart input scroll
pages/search/widgets/tv_search_controls.dart input
pages/search_panel/article/controller.dart sheet scroll
pages/search_panel/user/controller.dart sheet scroll
pages/search_panel/video/controller.dart sheet picker scroll
pages/setting/common_setting.dart scroll
pages/setting/models/dm_settings.dart input dialog
pages/setting/models/dyn_settings.dart input dialog
pages/setting/models/extra_settings.dart input input input input input input input input dialog scroll
pages/setting/models/model.dart input input input dialog
pages/setting/models/play_settings.dart input dialog
pages/setting/models/privacy_settings.dart input dialog scroll
pages/setting/models/recommend_settings.dart dialog
pages/setting/models/reply_settings.dart input input input dialog
pages/setting/models/style_settings.dart input input dialog
pages/setting/models/video_settings.dart input input input input dialog
pages/setting/pages/bar_set.dart scroll
pages/setting/pages/color_select.dart dialog scroll
pages/setting/pages/display_mode.dart scroll
pages/setting/pages/font_setting.dart scroll
pages/setting/pages/logs.dart menu scroll
pages/setting/pages/play_speed_set.dart input sheet dialog scroll
pages/setting/pages/screening_page.dart input scroll
pages/setting/slide_color_picker.dart input scroll
pages/setting/view.dart dialog scroll
pages/setting/widgets/multi_select_dialog.dart scroll
pages/setting/widgets/ordered_multi_select_dialog.dart scroll
pages/setting/widgets/popup_item.dart menu
pages/setting/widgets/select_dialog.dart scroll
pages/setting/pages/tv_setting_editor.dart input scroll
pages/settings_search/view.dart input input scroll
pages/share/view.dart input
pages/sponsor_block/view.dart input input input dialog menu scroll
pages/video/ai_conclusion/view.dart scroll
pages/video/controller.dart input dialog sheet scroll
pages/video/post_panel/view.dart input dialog sheet scroll
pages/video/reply_new/view.dart input scroll scroll
pages/video/reply_search_item/view.dart input
pages/video/send_danmaku/view.dart input dialog scroll scroll
pages/video/view.dart sheet sheet sheet sheet sheet sheet sheet menu scroll
pages/video/view_point/view.dart scroll
pages/video/widgets/header_control.dart sheet dialog menu scroll
pages/webdav/view.dart input input input input scroll
pages/webview/view.dart dialog menu
pages/whisper_block/view.dart input input sheet dialog scroll
pages/whisper_detail/view.dart input dialog menu
plugin/pl_player/view/view.dart menu menu menu menu menu menu
utils/request_utils.dart input sheet dialog scroll
```
