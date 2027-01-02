# 点点 · TabView + 媒体库（含「首页」成员页业务逻辑与详情页）

SwiftUI 工程：`TabView` 四页（首页、影视、音乐、图片），每页顶部左侧显示标题；「首页」（原「我的」）标题下方是**原生成员卡**：左侧为艺人勋章图片、艺人名字、等级和 NO 铭牌，右侧为最多两行、每行两个的家族（显示家族名与本周荣誉值），家族列表下方是选中成员所属家族的最多三个成员头像。成员卡下方是票夹、卡册两个原生横向图片收藏架；成员自己的头像、名字和四项指标不在首页成员卡上显示。不包含 App 图标资源。用 **Xcode 27.2 / iOS 27.2 SDK** 构建。四个标签全部直接显示在原生底栏，没有「更多」或额外空白标签；App 默认启动页为有内容的「首页」。

| Tab | 页面文件 | 内容 |
| --- | --- | --- |
| 首页 | `Pages/ProfilePage.swift` | 左上角标题“首页” + 原生成员卡（家族成员头像）+ 票夹 / 卡册横向收藏架 + 近 7 天荣誉图表 + 荣誉记录；成员卡左侧勋章图片进乐迷皮肤，右侧家族格进家族详情（原「我的」页） |
| 影视 | `Features/Media/VideoLibraryView.swift` | 系统分组背景、原生工具栏左侧大标题「影视」+ 右侧搜索与数据源两组按钮（数据源显示名称）、顶部「继续观看」原生横滑列表、全部影片、同款封面镜像头图的详情与 AVKit 播放，自动匹配海报 / 简介 / 评分（原「视频」页） |
| 音乐 | `Features/Music/MusicLibraryView.swift` | 直接使用 FrontAMPages 原版 `HomeFeedView`（主页）、`LibraryHomeView`（资料库）与 `PlaylistDetailView`（歌单）；迷你播放条 / 播放弹窗、全屏播放器 / 歌词 / 队列直接使用 FrontAM 原版组件，在线数据使用 NeoMusic 原版客户端 |
| 图片 | `Features/Media/PhotoLibraryView.swift` | 按月份分组的相册网格与全屏缩放查看器 |

- 页面标题由系统工具栏标题渲染；页面骨架 `Components/PageScaffold.swift` 负责左上对齐、背景与可选滚动（`scroll: true`）。`Components/PageTitle.swift` 仍在仓库里，但当前生产路径没有使用它。
- 首页成员卡在 `Features/Profile/ProfileHomeMemberCard.swift`，使用 SwiftUI 原生 `GroupBox`；旧的异形圆角票据卡仍在 `Components/ProfileCard.swift`，继续供成员详情页复用（`RoundedRectangle(cornerRadius: 28)`、左上角头像缺口、`ProfileCardMetrics` 几何参数）。
- 首页票夹 / 卡册在 `Features/Profile/ProfileCollectibleShelf.swift`：从媒体库图片中按 `<根目录>/首页/票夹` 与 `<根目录>/首页/卡册` 筛选，横向滚动复用影视「继续观看」的同一组 SwiftUI 原生 API；票根 2:1，小卡 55:85（11:17），卡片可点开全屏查看。
- Tab 定义集中在 `AppTab.swift`（标题、SF Symbol、raw value 顺序），`RootTabView.swift` 用 `Tab(title:systemImage:value:)` 只挂四个页面，顺序为「首页、影视、音乐、图片」；旧首页/搜索空白页和「更多」入口已删除。

## 文档

- [界面设计规范（新增功能）](Docs/DesignSpec.md)：后续新增功能必须遵守的原生控件、语义字号字重、系统灰底与黑白墨阶规则。
- [项目页面与代码说明](Docs/CodeGuide.md)：四个标签、全部详情页与弹窗的功能、入口、数据来源和相关源码路径。

## 「首页」页逻辑（原「我的」，从 Flutter 版全量搬迁）

UI 完全用原生 SwiftUI 重做（不使用 Flutter 的布局与组件），但数据处理链路的每一步都搬过来了：

| 能力 | 文件 |
| --- | --- |
| 数据模型（Family / Member / 勋章 / 荣誉 / 指标） | `Data/Models.swift` |
| 数字 / 日期 / 文本格式化（千分位、日期 key、tab 名清洗） | `Data/Fmt.swift` |
| 本地持久化（键名与旧版一致，含旧数据迁移、皮肤缓存） | `Data/AppStore.swift` |
| QQ 音乐签名（SHA1 + 异或 + base64 三段拼接） | `Data/QqSign.swift` |
| 统一 HTTP 出口（UA / Referer / 超时 / 错误文案） | `Data/QqHttp.swift` |
| 接口层（家族成员、勋章馆 SSR、排行榜、勋章详情、皮肤） | `Data/QqApi.swift` |
| 勋章详情、模块分页与皮肤序列扫描（`GetMedalDetail`、`GetModuleDetail`、`skin_detail.html`、`scanSkins`） | `Data/QqApi+MedalSkin.swift`、`Data/MedalRepository.swift`、`Data/MedalSkins.swift`、`Data/SkinsFeed.swift` |
| 家族仓库（链接归一化、页面解析、成员拉取与归属） | `Data/FamilyRepository.swift` |
| 荣誉仓库（按日分组、近 7 天合计、HAR 导入） | `Data/HonorRepository.swift` |
| 勋章仓库（5 分钟缓存 + in-flight 去重 + Tab 并行补齐 + 皮肤渐进扫描） | `Data/MedalRepository.swift` |
| 成员指标服务（周榜 / 月榜 / 皮肤 / 奖章 / 乐迷值） | `Data/MemberMetricsService.swift` |
| 装配入口、成员快照与页面链接 | `Data/AppServices.swift`、`Data/ServiceLookup.swift` |
| 页面状态机 / 原生成员卡 / 图表与记录 / 设置页 | `Features/Profile/` |

行为对齐 Flutter 版：选中成员变化时清空并重拉；无成员直接结束；已读缓存优先，`force` 绕过；`_openSettings` 保存后 `invalidate()` 再强制重拉；家族本周荣誉优先用成员荣誉汇总，否则回退家族页 `weekHonor`；勋章馆 / 排行榜 / 皮肤均带 TTL 缓存与去重。

## 媒体数据目录

媒体库连接的网盘 / NAS / 系统文件夹作为媒体数据的根目录，先按导航栏标签建一级目录，再按页面数据建二级目录：

```
<媒体根目录>/
  首页/
    票夹/
    卡册/
  影视/
  音乐/
  图片/
```

- 首页两个收藏架读取 `<媒体根目录>/首页/票夹` 和 `<媒体根目录>/首页/卡册` 下的图片；二级目录内可继续建子文件夹，图片按文件名自然排序，缺失目录时保留空态提示。
- 卡片比例固定：票根横版 2:1（200×100 pt），小卡竖版 55:85（11:17，110×170 pt）；图片居中裁切填入。
- 两个收藏架的横向列表使用与影视「继续观看」相同的原生 SwiftUI API（`ScrollView` + `LazyHStack` + `scrollTargetLayout` + `contentMargins` + `scrollTargetBehavior`）。
- 影视 / 音乐 / 图片页仍按原有的媒体类型扫描方式工作，本轮未限制它们只读取同名标签目录。

## 详情页（从成员卡 / 成员详情等进入）

首页成员卡提供勋章图片（进入乐迷皮肤）和家族格入口；成员详情页复用的旧票据卡仍保留周榜 / 月榜 / 乐迷皮肤 / 已获得奖章四项数据入口与家族格。可点条件与 Flutter 版一致（周/月需 `rankScheme` 非空且排名非 nil、皮肤需拿得到乐迷勋章、奖章恒可点、家族格恒可点）。路由集中在 `ProfileDestination.swift`，由 `ProfilePage` 的 `NavigationStack(path:)` + `navigationDestination` 分发：

| 入口 | 页面 | 业务逻辑 |
| --- | --- | --- |
| 周榜 / 月榜 | `Features/Detail/RankDetailView.swift` | 成员详情页旧票据卡的周榜 / 月榜项与乐迷勋章详情页可进；`rankPage(scheme)` → 按 tabName 精确/包含定位 Tab，未命中则 `rankTab` 懒加载；单 Tab 隐藏胶囊；行显示名次/头像/铭牌/描述/点赞，`isMe` 显示“我” |
| 已获得奖章 | `Features/Detail/MedalsHallView.swift` | 成员详情页旧票据卡与乐迷勋章详情页可进；先出 SSR 首屏，再并行补齐其余 Tab（完成一个刷一次）；模块卡前 3 枚勋章，模块可进全部列表，勋章点开 sheet；乐迷 Tab 的勋章改走皮肤页 |
| 模块全部 | `Features/Detail/MedalModuleView.swift` | `modulePage` 首屏 50，`lastPos` 非空且 `HasNext` 时按 21 追加 |
| 乐迷皮肤 | `Features/Detail/SkinsView.swift` | **首页成员卡的艺人勋章图片**、成员详情页旧票据卡皮肤项或乐迷勋章详情页可进；先读本地皮肤缓存，再 `scanSkins` 逐批（20 并发、100 一档、连续 100 空位或超过 2000 停、先拿总数凑齐即停）；按 `categId` 分组、`other` 置末、组内按 `seq` |
| 皮肤系列 | `Features/Detail/SkinsView.swift`（`SkinSeriesView` / `SkinSeriesPage`） | 系列内全部皮肤网格，点开单皮肤 sheet |
| 皮肤详情 | `Features/Detail/SkinDetailSheet.swift` | 大图用 `BGColor` 作底；序号/分类/解锁状态/限定编号/获取日期/全服解锁人数/解锁条件；复制皮肤链接 |
| 勋章详情 | `Features/Detail/MedalDetailSheet.swift` | `detail(medalId)` → 只留 `picUrl` 非空的等级，优先精确匹配 `medalId`，按 level 升序，多张可左右翻页，日期取 `createTime` |
| 家族格 | `Features/Detail/FamilyDetailView.swift` | 首页成员卡家族格与成员详情页旧票据卡家族格可进；成员 30s 超时拉取，失败回退本地缓存；家族资料卡 + 可选日期范围（最多 92 天）的荣誉 / 付费荣誉圆点图 + 不达标（荣誉 < 500）优先、总计最多 5 人的成员列表；可按当前范围生成分享图 |
| 成员列表 | `Features/Detail/MemberListView.swift` | 家族名 + “成员列表 · 共 N 人” + 全部成员行（铭牌/乐迷牌/荣誉/ID）；页面实现存在，但当前没有路由入口，实际不可达 |
| 成员行 | `Features/Detail/MemberDetailView.swift` | `metrics.load(force: true)` 45s + 荣誉分组；失败时用缓存成员资料卡 + 错误卡，成功时复用图表与记录 |

详情页同样零阴影，卡片用 `Components/ProfileKit.swift` 的 `InfoCard`（统一圆角 + 底色）。

## 媒体库（网盘 / NAS）

媒体库在三个媒体标签（影视、音乐、图片）中扫描并展示连接的网盘、NAS 或系统文件夹中的视频、音频、图片；连同「首页」共四个一级标签。

视频页使用与成员详情页一致的系统分组背景（`systemGroupedBackground`，自动适配浅色 / 深色），不用硬编码黑色。主推头图、镜像背景和分页器已去掉，页面从系统工具栏大标题「影视」下直接开始，顶部是「继续观看」。继续观看的横向列表使用与音乐首页每日推荐同款的 SwiftUI 原生列表 API：`ScrollView(.horizontal)`、`LazyHStack`、`.scrollTargetLayout()`、`.scrollTargetBehavior(.viewAligned)`、`.contentMargins(.horizontal, 20, for: .scrollContent)` 与 `.scrollIndicators(.hidden)`，不再自绘横向滚动或分页指示器。顶部工具栏左侧使用与首页相同的系统工具栏大标题「影视」（`.toolbarTitleDisplayMode(.inlineLarge)` + `.toolbarTitleLeading()`），右侧两个按钮：先是搜索 `Button`，再是显示当前数据源名称的 `Menu`，两者用原生 `ToolbarSpacer` 分成两组；菜单可筛选数据源、管理媒体源和触发扫描，搜索打开原生 `.searchable` 搜索页。继续观看卡片和影片行使用原生 `Button`，观看进度使用原生 `ProgressView`。影视详情页顶部复用同样的方形封面与镜像头图，标题、评分、年份和时长压在封面上；下方排列剧集 / 类型、播放与媒体源、完整简介和文件信息，导航栏透明并使用原生返回按钮。播放时记录进度（Application Support 的 `watch-progress.json`），再次播放会从上次位置继续。

| 能力 | 文件 |
| --- | --- |
| 媒体源 / 媒体条目 / 预设 | `Data/MediaModels.swift` |
| 凭据（Keychain） | `Data/MediaCredentialStore.swift` |
| WebDAV 客户端（PROPFIND） | `Data/WebDAVClient.swift` |
| 递归扫描（WebDAV / 系统文件夹） | `Data/MediaScanner.swift`（`MediaFolderAccess` 也在该文件） |
| 自动扫描、自动匹配与持久化 | `Data/MediaHub.swift`、`Data/MediaLibraryStore.swift` |
| 影视元数据（Cinemeta） | `Data/MediaMetadataService.swift` |
| 本地音频标签（AVFoundation） | `Data/MediaAudioMetadata.swift` |
| 图片缓存与播放 | `Data/MediaLibraryStore.swift`、`Data/MediaPlayback.swift` |
| 页面 | `Features/Media/` |

- **连接方式**：WebDAV 预设包含群晖、威联通、TrueNAS、Nextcloud / ownCloud、坚果云与 AList（可在 AList 中挂载百度网盘、阿里云盘、夸克网盘、115）；系统「文件」选择器支持 iCloud Drive、OneDrive、Google Drive，以及在「文件」App 中连接过的 SMB 共享（NAS / Windows / Mac）。
- **自动扫描**：添加连接后自动扫描一次；App 启动时在后台刷新 30 分钟内未更新的媒体源；也可在「媒体源」页手动扫描全部。
- **自动匹配**：视频文件名会清洗出片名 / 年份 / 季集并查询 Cinemeta 获取海报、简介、评分、类型；本地音频读取标题、艺人、专辑、时长与内嵌封面；WebDAV 音频目前只使用扫描得到的基础字段，不读取远程内嵌标签。
- **登录信息**：WebDAV 密码只存 Keychain；索引文件存 Application Support，图片缓存存 Caches。
- **媒体源管理**：影视页和图片页的入口打开「媒体源」页（影视详情也可打开），可添加、删除连接并查看扫描进度；音乐页没有媒体源按钮，但音乐资料库会读取同一媒体库的本地音频。

> 说明：百度 / 阿里 / 夸克等网盘的官方直连接口需要开发者应用与 OAuth，本项目通过 AList / WebDAV 聚合网关或系统文件提供方访问；SMB 也由系统「文件」App 连接后选择文件夹。媒体库模块没有引入第三方开源库；音乐页使用的 FrontAM 依赖见下文。

## 音乐页（NeoMusic 原始音乐模块接入）

音乐页现在**直接接入了 NeoMusic 使用的原始 SwiftUI 音乐模块**，不是在工程内重新仿写首页、资料库、迷你播放器、播放器和歌单：

- 工程通过 Swift Package 引入 [FrontAM](https://github.com/Fab1e2000/FrontAM)，并在 `project.yml` 中精确锁定为 `0.4.4`（`exactVersion`）；0.4.x 后续小版本有音频质量 / 歌单项 API 变更，不能直接跟随。
- 全屏播放器、封面页、歌词页和播放队列直接使用 `FrontAMPlayer` 的 `FullScreenPlayerView`；原版收藏、菜单、进度拖动、随机 / 循环与队列页都随包保留。
- **迷你播放器 / 播放弹窗**：直接使用 `FrontAMPopup` 的 `FrontAMPlayerPopup`。与 NeoMusic 的 `FrontAMTabs` 一样，它挂在四标签根容器上（不是音乐页内容或底部工具栏内部）；播放条只在存在当前歌曲时挂载，无歌曲时不再显示原版“未在播放”占位条，暂停时仍保留。原版悬浮播放条、封面、标题跑马灯、播放 / 下一首、展开与下滑收起由该包及其 LNPopup 依赖提供。`FrontAMMusicHost.swift` 只提供共享 `PlayerState` / `PlayerServices`，自写 `MusicMiniPlayer` 已删除。
- 歌单详情页直接使用 `FrontAMPages` 的 `PlaylistDetailView`；歌曲列表、排序、菜单、删除确认以及添加 / 编辑入口来自原版。
- **首页 / 资料库**：`HomeFeedView` 与 `LibraryHomeView` 直接来自 `FrontAMPages`；原版快速动作卡片、推荐歌单 / 新歌内容架、置顶区、最近添加网格、分类行和工具栏保留。`FrontAMMusicHomeController.swift`、`FrontAMMusicLibraryHomeController.swift` 只负责把本应用的在线推荐、本地专辑、喜爱歌曲和用户歌单适配给这两个原版页面。
- **资料库分类页**：分类行打开 FrontAMPages 原版 `PlaylistsListView`、`AlbumsGridView`、`SongsListView`、`ArtistsListView`；`FrontAMMusicRouteHost.swift` 只做路由分发。
- **在线数据**：在 `Features/Music/NeoMusicOnline/` 中适配使用 NeoMusic 原版的 `NeteaseAccountClient`、`NeteaseMusicClient` 与 `NeteaseSearchClient`（EAPI / WEAPI 加密传输、公开推荐、新歌、搜索、歌单详情、歌词与音源），只移除账号写入 / 下载等未使用函数，并以 `nil` credential 调用公开路径；不包含账号登录界面和登录状态。
- 本应用仍保留自己的四标签框架、音乐页顶部的「主页 / 资料库」分段切换、搜索和本地 / 在线队列引擎；新增的 `FrontAMMusicHomeController.swift`、`FrontAMMusicLibraryHomeController.swift`、`FrontAMMusicHost.swift`、`FrontAMMusicPlaylistHost.swift` 与 `FrontAMMusicRouteHost.swift` 只做数据源、播放状态和路由适配。
- 未嵌入 NeoMusic 的整套 AppShell、账号登录、FFmpegAudio / AudioTags 本地音频引擎和 Nuke 图片管线。

| 能力 | 实现 |
| --- | --- |
| 在线数据 | NeoMusic 原版 Netease 客户端（`Features/Music/NeoMusicOnline/`）以无账号凭证调用公开接口：推荐歌单、新歌、搜索歌曲 / 歌单、歌单详情、歌词、免费歌曲播放地址；`NeteaseMusicAPI.swift` 保留为门面和离线解码测试入口 |
| 主页 | 直接使用 FrontAMPages 原版 `HomeFeedView`；原版快速动作卡片（每日推荐 / 心动模式 / 热歌 / 漫游）、推荐歌单与新歌速递内容架、下拉刷新和错误重试来自 FrontAM；`FrontAMMusicHomeController.swift` 提供公开在线数据与播放路由 |
| 资料库 | 直接使用 FrontAMPages 原版 `LibraryHomeView`；原版置顶区、分类行、最近添加网格、工具栏与新建歌单来自 FrontAM；`FrontAMMusicLibraryHomeController.swift` 把喜爱歌曲、用户歌单和本地专辑适配为原版 `LibraryShelfItem`，并保留会话内置顶排序 |
| 迷你播放器 | 直接使用 FrontAMPopup 原版 `FrontAMPlayerPopup`；播放条只在有当前歌曲时挂载（暂停保留），无歌曲时不显示；原版悬浮播放条与展开全屏播放器共用同一 `PlayerState` / `PlayerServices`；未使用自绘播放条 |
| 播放器 | 直接使用 FrontAM 原版 `FullScreenPlayerView`（含原版歌词页、队列页、收藏与菜单）；`FrontAMMusicHost.swift` 把原有 AVPlayer 队列适配成 `PlayerPlaybackSource`，并注入歌词、封面、收藏和「加入歌单」服务 |
| 歌词 | LRC 多时间戳、`[offset:ms]`、翻译合并仍由本应用解析；原版 FrontAM 歌词页负责渲染、逐行高亮与滚动（`FrontAMMusicHost.swift`、`MusicLyrics.swift`） |
| 歌单 | 直接使用 FrontAMPages 原版 `PlaylistDetailView`；`FrontAMMusicPlaylistHost.swift` 把喜爱歌曲、本地专辑、用户歌单、在线歌单和播放队列适配为 `FrontAMPlaylistSource`；原版列表、菜单和编辑入口可用；喜爱与歌单持久化到 Application Support 的 `Music/` |
| 搜索 | 原生 `.searchable` + 歌曲 / 歌单 search scope，350ms 防抖；演示模式在本地演示目录搜索（`MusicSearchView.swift`） |
| 原生控件 | Toolbar / Picker / List / Button / Menu / Slider / ProgressView / ContentUnavailableView 等；只保留封面、模糊背景与占位渐变这类视觉合成 |
| 演示启动参数 | `-demoMusic`（原版主页与迷你播放器）、`-demoMusicLibrary`、`-demoNowPlaying`、`-demoLyrics`、`-demoMusicPlaylist`；演示数据不访问网络 |

**在线范围与限制**：当前只接入公开只读数据与免登录可播放的免费曲目；不包含网易云账号登录、账号歌单写入、收藏写入、云歌单与下载。VIP 或版权受限曲目会在播放时提示无可用完整音源。**在线数据层已改用 NeoMusic 原版客户端**；按本次确认的范围，`NeteaseAccountClient` 仍保留 EAPI / WEAPI 与公开请求能力，但不接入账号登录流程，`NeteaseCredential` 一律传 `nil`。示范播放器与歌词在演示模式下使用内置定时模拟，用于截图与界面核对；真实本地 / 在线音源使用 AVPlayer。已开启 `UIBackgroundModes: audio`。

**许可提示**：FrontAM 的 `FrontAMCore` / `FrontAMNavigation` / `FrontAMPages` / `FrontAMPopup`（含 LNPopup 依赖）为 MIT；`FrontAMPlayer` 包含来自上游的 GPL-3.0 部分，链接 `FrontAM` 伞形产品时也会包含这些 GPL-3.0 部分。对外分发本应用时需按 GPL-3.0 处理相应义务，详见 `MUSIC-NOTICE.md` 与 FrontAM 包内的许可文件。

## 图表

原 Swift Charts 的使用已完全移除，改用纯 SwiftUI 绘制：

| 原位置 | 原实现 | 现实现 |
| --- | --- | --- |
| 「首页」页（原「我的」）→ 近 7 天荣誉 | `ProfileDetailSection` 的 `BarMark` 柱状图 | `Components/SwiftUICharts.swift` 的 `HonorBarChart` |
| 家族详情 → 荣誉值贡献 | `FamilyHonorChart` 的 `LineMark` + `PointMark` 圆点折线图 | `HonorDotLineChart` |
| `Components/ProfileKitCharts.swift` | `DailyBars` 的 `BarMark` | `SwiftUIMiniBars` |

三者的数据来源和展示条件保持不变，只替换了绘制方式。

## 构建

CI 由 [ios-ci-workflows](https://github.com/wenjinliuu/ios-ci-workflows) 的约定驱动：`.ios-ci.yml` 是唯一配置源，`.github/workflows/build-test.yml` 是薄入口，具体命令在 `ci/build.sh`。

- runner：`xcode-27`（macOS 27 + Xcode 27.2，Apple Silicon）
- 工具链：`/Applications/Xcode_27.2.app`，iOS 27.2 SDK，模拟器 iPhone 18 Pro (iOS 27.2)
- 工程：XcodeGen 2.46.0 生成 `BlankTabView.xcodeproj`（`.xcodeproj` 不提交）
- 产物：Release、**无签名** `BlankTabView-unsigned.ipa`，上传到 Actions artifact `unsigned-ipa` 与 Release `unsigned-ipa`（构建日志在 Release `ci-logs`）
- 测试：67 个单测覆盖签名单测参考值、家族链接归一化、格式化、SSR 解析、模型展示值、荣誉分组与每日合计、皮肤缓存与模块解析、首页成员卡的勋章 / 家族数据映射与成员头像上限、首页收藏目录筛选 / 排序 / 比例、媒体类型识别、文件名解析、图片缓存键、WebDAV XML 解析、观看进度，以及 LRC 多时间戳 / 偏移 / 翻译合并、网易云响应解码、歌单存储与喜爱切换

本地不需要 Mac；改代码 push 后读 Actions 的 Build & Test 报告。

> 与中央可复用工作流的差异：中央 test job 固定在 `macos-26`，而 Xcode 27.2 只装在 `xcode-27` 镜像（macOS 27）里，所以本仓库在 `ci/build.sh` 就地实现 Build & Test，仍以 `.ios-ci.yml` 为唯一配置源。

## 结构

```
.ios-ci.yml                      # ios-ci-workflows 配置（xcode 27.2 / ios 27.2）
project.yml                      # XcodeGen 工程描述
ci/build.sh                      # 选 Xcode、生成、测试、无签名归档、打包 IPA
Docs/
  DesignSpec.md                  # 新增功能设计规范
  CodeGuide.md                   # 页面与代码说明
Sources/BlankTabView/
  App/                           # 入口、AppTab、RootTabView
  Components/                    # PageTitle、PageScaffold、ProfileCard、ProfileKit
  Data/                          # 模型、存储、签名、HTTP、接口、仓库、指标服务
    Media*.swift, WebDAVClient.swift # 网盘 / NAS 连接、扫描、元数据与播放
  Features/Profile/              # 状态机、票据卡、图表与记录、设置页、路由
  Features/Detail/               # 排行榜、勋章馆、模块、皮肤（含系列与 sheet）、家族、成员
  Features/Media/                # 影视、图片页与媒体源管理
  Features/Music/                # FrontAM 原版主页 / 资料库 / 播放器 / 歌词 / 歌单 + 适配层
    NeoMusicOnline/              # NeoMusic 原版 Netease 在线传输、模型与搜索客户端
  Resources/DemoMedia.xcassets/  # CI 截图与演示模式用的海报 / 封面 / 照片
  Pages/                         # 首页（ProfilePage，原「我的」）
Tests/BlankTabViewTests/         # 卡片几何、签名、链接、格式化、SSR、荣誉、模型、详情层
```

## 说明

- 不添加 App 图标：工程里没有 `Assets.xcassets`/`.icon`，跑出来的 IPA 使用系统默认图标。
- 「首页」页（原「我的」）与详情页的真实数据需要 QQ 音乐登录态（家族链接 + 成员 enc_uin）；CI 只保证编译与单测，不联网联调。
- 家族详情顶部的文件导入按钮仍是占位（数据层的 HAR 导入尚未接到界面）；成员详情里的巅峰制作人/乐迷灯牌/星光发电站、荣誉记录页不在当前实现范围内。
- 无签名 IPA 只能用于越狱设备、模拟器侧安装或重签名后使用，不能直接装到未越狱真机。

## CI 截图

`ui-screenshot.yml` 通过启动参数驱动模拟器截图，媒体库新增以下演示入口：

- `-demoVideo`、`-demoMusic`、`-demoPhotos`：三个媒体标签页（配内置演示素材）。
- `-demoVideoDetail`、`-demoNowPlaying`、`-demoPhotoViewer`：影视详情、正在播放、全屏图片查看器。
- `-demoMusicLibrary`、`-demoLyrics`、`-demoMusicPlaylist`：原版资料库、逐行歌词、歌单详情；原版主页使用 `-demoMusic`。
- `-demoSources`、`-demoAddSource`：媒体源管理与添加 WebDAV / 系统文件夹表单。
- `-demoProfile`：带数据的「首页」页（原「我的」），用于核对家族成员头像、票夹 / 卡册收藏架和近 7 天荣誉柱状图。
