# 项目页面与代码说明（BlankTabView）

- 对应源码：`feat/media-library` 分支（2026-12-31）
- 平台：iOS 27.0+，Swift 5，SwiftUI，XcodeGen；第三方音乐界面依赖 FrontAM 0.4.4（`project.yml` 精确锁定）
- 配套规范：[界面设计规范（新增功能）](DesignSpec.md)

本文说明**当前代码实际实现了什么、每个页面及子页面在哪里、数据从哪里来**。它是现状说明，不是改造要求。设计规范里的新规则从后续新增功能开始执行；本说明不要求按新规范回头改造现有页面。

项目当前只实现了 WebDAV 和系统文件夹两类媒体源，没有 123 云盘直连支持。

---

## 1. 项目一览

这是一个四标签的 SwiftUI 应用，显示名为「点点」。代码共 108 个 Swift 文件、约 1.94 万行（其中首页业务与媒体库占主要部分），另有 8 个单元测试文件、67 个测试。

| 标签 | 入口 | 主要功能 |
| --- | --- | --- |
| 首页 | `Sources/BlankTabView/Pages/ProfilePage.swift` | 原生成员卡（艺人勋章 + 最多四个家族 + 家族成员头像）、票夹 / 卡册横向收藏架、近 7 天荣誉、乐迷值、荣誉记录；勋章图片进乐迷皮肤，家族格进家族详情 |
| 影视 | `Sources/BlankTabView/Features/Media/VideoLibraryView.swift` | 继续观看、全部视频、按来源筛选、搜索；影视详情与 AVPlayer 播放；媒体源管理 |
| 音乐 | `Sources/BlankTabView/Features/Music/MusicLibraryView.swift` | FrontAM 原版主页 / 资料库 / 歌单 / 播放器界面；本地与在线免费音乐；搜索、歌词 |
| 图片 | `Sources/BlankTabView/Features/Media/PhotoLibraryView.swift` | 按月分组的图片网格、全屏图片查看、媒体源管理 |

目录分工：

| 目录 | 职责 |
| --- | --- |
| `Sources/BlankTabView/App/` | 应用入口、`AppTab`、根标签壳 `RootTabView` |
| `Sources/BlankTabView/Pages/` | 首页 `ProfilePage` |
| `Sources/BlankTabView/Features/Profile/` | 首页状态机、原生成员卡、图表 / 记录、设置、路由 |
| `Sources/BlankTabView/Features/Detail/` | 首页业务的所有详情页、详情弹窗、家族 / 成员 / 榜单 / 勋章 / 皮肤模型 |
| `Sources/BlankTabView/Features/Media/` | 影视、图片、媒体源管理，以及共用媒体视图 |
| `Sources/BlankTabView/Features/Music/` | 音乐页、播放器、资料库、歌词、FrontAM 适配层；`NeoMusicOnline/` 是在线客户端 |
| `Sources/BlankTabView/Data/` | 首页业务的数据模型、持久化、QQ 接口、勋章 / 荣誉 / 成员仓库；媒体库的全部数据层 |
| `Sources/BlankTabView/Components/` | 页面骨架、票据卡、图表、详情页和弹窗的共享组件、远程图片加载 |
| `Sources/BlankTabView/Resources/DemoMedia.xcassets/` | CI 演示图片资源 |
| `Tests/BlankTabViewTests/` | 单元测试 |

---

## 2. 根壳：应用入口与全局播放器

### 2.1 入口

| 文件 | 职责 |
| --- | --- |
| `App/BlankTabViewApp.swift` | `@main` 应用入口，只挂载 `RootTabView()` |
| `App/AppTab.swift` | 四个标签的枚举、标题、SF Symbol、raw value；`-startTab` 启动参数 |
| `App/RootTabView.swift` | 四标签 `TabView`、音乐播放器弹窗、音乐导航状态、演示截图入口、App 启动任务 |

### 2.2 根层状态

`RootTabView` 持有：

- `selection`：当前标签，默认 `.profile`（首页），可通过 `-startTab profile|video|music|photos` 指定。
- `playerModel`：`FrontAMMusicPlayerHostModel`，包含 FrontAM 的 `PlayerState`、`PlayerServices` 和本应用播放适配器。
- `showNowPlaying`、`nowPlayingPage`、`nowPlayingPageRequest`：控制原版全屏播放器的打开与初始页。
- `musicNavigation`：`MusicLibraryNavigationState`，包含音乐页的 `segment`、`path`、`showSearch`。

音乐页 NavigationStack 的状态放在根层，是因为音乐标签内容会被根层的播放器弹窗条件挂载重建；这样首次出现播放条时不会丢掉当前音乐页导航位置。

### 2.3 四个标签

`RootTabView.tabsContent` 用 `TabView(selection:)` 挂载四个 `Tab`：

1. 首页 → `ProfilePage()`
2. 影视 → `VideoLibraryView()`
3. 音乐 → `MusicLibraryView()`
4. 图片 → `PhotoLibraryView()`

### 2.4 FrontAM 播放器与全屏播放

- 原版 `FrontAMPlayerPopup` 挂在 `RootTabView`，不在音乐页内部。它只通过 `FrontAMMusicPlayerPopupModifier` 打包。
- 仅当 `playerModel.playerState.presentedTrack != nil` 时才挂载弹窗；没有当前歌曲时不显示「未在播放」占位条，暂停时仍显示。
- 弹窗向上展开进入 `FrontAMMusicNowPlayingHostView`，内部是原版 `FullScreenPlayerView`，显示封面页、歌词页和播放队列页。
- `RootTabView` 向四个标签注入 `PlayerState`、`PlayerActions`、`musicNavigation`、`songPlaybackIndicatorsActive` 等环境。
- `FrontAMMusicAddToPlaylistPresenter` 在根层提供「加入歌单」原生 sheet；`MusicPlaybackErrorAlert` 在根层监听播放错误。

### 2.5 启动任务

`RootTabView.task` 做两件事：

1. 准备音乐演示状态（演示标签指定歌曲、打开播放器、指定歌词页）。
2. `await MediaHub.shared.start()`：加载媒体连接与扫描索引，并在后台触发 30 分钟过期检查。

媒体页自身也会调用 `hub.start()`；`MediaHub` 用 `started` 标记保证只初始化一次。

---

## 3. 首页及首页子页面

### 3.1 首页 `ProfilePage`

`Pages/ProfilePage.swift` 的 NavigationStack 负责首页与其详情页的跳转。页面结构：

- 使用 `PageScaffold`（`Components/PageScaffold.swift`）：
  - 左上角系统工具栏大标题「首页」；
  - 背景 `systemGroupedBackground`；
  - 可滚动内容；
  - 右上角齿轮按钮打开设置 sheet。
- 内容由以下部分构成：
  1. `ProfileHomeMemberCard` 原生成员卡（`GroupBox`）：左侧艺人勋章，右侧家族列表和家族成员头像；
  2. `ProfileCollectibleSections`：成员卡下方的票夹、卡册两个横向图片收藏架；
  3. 加载成功且无错误时，`ProfileDetailSection`（近 7 天荣誉柱状图、乐迷值进度、最近 5 组荣誉记录）；
  4. 加载失败时，错误卡和「重新加载」按钮。
- 没有成员 / 还在加载时，成员卡使用空数据样式：显示勋章占位图、「--」和「还没有家族」提示；选中成员自己的头像、名字和四项指标不在首页卡片上显示。

数据流（`Features/Profile/ProfileViewModel.swift`）：

1. 读取 `AppServices.shared`。
2. 读取已保存的家族；缺失总荣誉时补拉一次家族详情。
3. 从 `AppStore.selectedMemberId` 读当前成员；没有明确选中且只有一个缓存成员时自动选中。
4. 选中成员变化时先清空指标与荣誉。
5. `MemberMetricsService.ensureMember` 补成员资料 → `load` 拉成员指标 → `HonorRepository.groupsOf` 取荣誉分组。
6. 用 `FamilyRepository.familyOfMember` 找到选中成员当前家族，再异步 `loadMembers(family)`；结果写入 `familyMembers`，首页成员卡只取前 3 个。
7. 接口失败时仍展示成员缓存信息，并单独显示错误。
8. 设置页关闭后强制重新加载。
9. 启动参数 `-demoProfile` 时使用内置演示数据（含家族成员头像），不走网络。

`ProfileHomeMemberCard`（`Features/Profile/ProfileHomeMemberCard.swift`）：

- 数据由 `ProfileHomeMemberCardContent` 从 `MemberMetrics`、家族数组与家族成员数组映射：
  - 左侧：勋章图片 `fan.pic`、艺人名（`member.artistName`，空时回退 `fan.name`）、等级（`fan.levelText`，空时回退 `member.medal`）、铭牌编号 `member.fanBadge`；
  - 右侧：两列 `LazyVGrid`，最多取前 4 个家族，每格显示家族名和 `weekHonor` 对应的「荣誉值」；家族列表下方是选中成员所属家族的最多 3 个成员头像。
- 卡片容器使用系统原生 `GroupBox`、`Button`、`Divider`、`LazyVGrid`、`Text` 和 SF Symbols；由于 iOS 27 的 `GroupBox` 默认表面色与页面分组底色相同，自定义 `GroupBoxStyle` 只把它换成首页其它卡片同款的系统 `secondarySystemGroupedBackground` 圆角表面、16pt 内边距和 20pt 连续圆角。不包含选中成员自己的头像、名字和四项指标。
- 左侧勋章图片是乐迷皮肤入口：`ProfilePage` 把 `MemberEntries.skins(metrics)` 交给 `onTapMedal`；没有皮肤目的地时图片不包成按钮。
- 右侧家族格调用 `onTapFamily`，仍进入 `FamilyDetailView`。
- 家族成员头像由 `ProfileHomeMemberAvatar` 异步加载 `member.pic`，最多显示 3 个；图片未加载 / 加载失败时显示成员昵称首字。`ProfileHomeMemberCardContent` 在构造时将成员数组截取为前 3 个。
- 旧的 `ProfileTicketCard`（头像咬口、姓名、四项指标、票据轮廓）仍保留给成员详情页使用；用户要求本次只改首页，成员详情页不改。

`ProfileCollectibleSections`（`Features/Profile/ProfileCollectibleShelf.swift`）：

- 位于成员卡与 `ProfileDetailSection` 之间，内部按「票夹」「卡册」顺序显示两个收藏架。
- 数据来源是媒体库图片（`MediaHub.shared`）；根目录按导航栏标签、页面内数据分层的约定，读取 `<媒体根目录>/首页/票夹` 与 `<媒体根目录>/首页/卡册` 下的图片。分类只匹配按顺序出现的完整目录组件，允许前面有媒体源根路径、后面有更多子目录；按文件名自然排序。
- 横向列表与影视「继续观看」使用同一组 SwiftUI API：`ScrollView(.horizontal)`、`LazyHStack`、`.scrollTargetLayout()`、`.contentMargins(.horizontal, 20, for: .scrollContent)`、`.scrollTargetBehavior(.viewAligned)`、`.scrollIndicators(.hidden)`、`.scrollClipDisabled()`。
- 卡片比例按真实对象：票根 2:1（200×100 pt），小卡 55×85（11×17，110×170 pt）；图片使用 `MediaImageStore` 加载并居中裁切。
- 卡片是原生 `Button`，点开复用 `PhotoViewer` 全屏查看当前收藏架的图片；两个收藏架的图片互不混排。
- 没有图片时显示一组系统表面说明卡，提示应把图片放到 `首页/票夹` 或 `首页/卡册`；没有手动建立的空目录也会显示该提示。
- 媒体库根目录约定由 README 的「媒体数据目录」和本节的数据流说明；影视 / 音乐 / 图片页当前仍沿用按类型扫描，本轮未强制按标签目录过滤。

`ProfileDetailSection`（`Features/Profile/ProfileDetailSection.swift`）：

- 近 7 天荣誉柱状图使用 `HonorBarChart`（`Components/SwiftUICharts.swift`，当前是自绘实现）。
- 乐迷值使用原生 `ProgressView`。
- 荣誉记录只展示前 5 组。

相关文件：

| 文件 | 职责 |
| --- | --- |
| `Pages/ProfilePage.swift` | 首页视图、NavigationStack、设置 sheet、路由分发 |
| `Features/Profile/ProfileViewModel.swift` | 首页状态机与演示数据 |
| `Features/Profile/ProfileHomeMemberCard.swift` | 首页原生成员卡与数据映射 |
| `Features/Profile/ProfileCollectibleShelf.swift` | 首页票夹 / 卡册目录筛选、横向收藏架与全屏查看入口 |
| `Features/Profile/ProfileTicketCard.swift` | 成员详情页仍在使用的旧票据卡 |
| `Features/Profile/ProfileDetailSection.swift` | 图表 / 乐迷值 / 荣誉记录 |
| `Features/Profile/MemberEntries.swift` | 成员详情入口与首页乐迷皮肤 / 家族入口的可点条件与路由构造 |
| `Features/Profile/ProfileDestination.swift` | 全部首页详情路由与系列路由结构 |
| `Features/Profile/SettingsView.swift`、`SettingsViewModel.swift` | 家族 / 成员设置 |

### 3.2 设置页（sheet）

- 入口：首页右上角齿轮。
- 界面：原生 `Form`，包在 `NavigationStack` 中；标题「设置」。
- 功能：
  - 粘贴家族链接并调用 `FamilyRepository.add`；
  - 列出已添加家族，支持删除、拖动排序；
  - 拉取并缓存全部家族成员，Picker 选择「当前归属成员」；
  - 「保存并刷新」写入 `AppStore.selectedMemberId`，使成员指标缓存失效；关闭后首页强制重载。
- 成员 ID 都经过 `MemberId.canonical` 归一化。

### 3.3 首页详情页与弹窗

路由定义集中在 `ProfileDestination.swift`。`ProfilePage.destination(for:)` 负责全部 `navigationDestination`。进入方式和能力如下：

| 路由 / 页面 | 从哪里进入 | 文件 | 功能与数据 |
| --- | --- | --- | --- |
| 设置 | 首页齿轮 | `Features/Profile/SettingsView.swift` | 见 3.2；原生 Form |
| 周榜 / 月榜 | 成员详情页旧票据卡的周榜 / 月榜项；乐迷勋章详情页 | `Features/Detail/RankDetailView.swift`、`RankDetailModel.swift` | 读取榜单页与各个 tab；`RankTabBar` 桥接系统 `UISegmentedControl`；原生 `List` 展示成员行；行尾可点赞 / 显示完整数量；点击成员进入其「已获得奖章」 |
| 已获得奖章 | 成员详情页旧票据卡或乐迷勋章详情页 | `Features/Detail/MedalsHallView.swift` | 先读本地 `MedalHallSnapshot` 上屏，再按当前 tab 拉首屏；点击其他 tab 时补拉；模块卡显示前三枚；点「全部」进模块页；非乐迷 tab 点勋章开 `MedalDetailSheet`；乐迷 tab 点勋章进入 `FanMedalDetailView` |
| 模块全部 | 勋章馆的模块卡「全部」 | `Features/Detail/MedalModuleView.swift` | 按 `LastPos` / `HasNext` 分页（每页 21），滑到底自动续拉；三列格展示全部勋章；点击按 tab 类型弹窗或进入乐迷勋章页 |
| 乐迷皮肤 | **首页成员卡的勋章图片**、成员详情页旧票据卡的皮肤项、乐迷勋章详情页 | `Features/Detail/SkinsView.swift` | `SkinsFeed` 按「勋章 + 成员」注册共享实例；先读本地缓存，再扫皮肤序号逐步覆盖；按 `CategID` 分组；长按系列卡片可重命名 / 隐藏；点系列进 `SkinSeriesView`；点皮肤开 `SkinDetailSheet` |
| 皮肤系列 | 乐迷皮肤页的系列入口 | `Features/Detail/SkinsView.swift`（`SkinSeriesView` / `SkinSeriesPage`） | 只显示指定系列的全部皮肤，三列平铺；点开同一个皮肤 sheet |
| 乐迷勋章详情 | 勋章馆乐迷 tab 的勋章 | `Features/Detail/FanMedalDetailView.swift`、`FanMedalModel`、`FanMedalHero.swift` | 顶部歌手头像 + 镜像渐隐头图；成员行；周榜、月榜、乐迷皮肤、已获得奖章入口；乐迷值进度；自定义下拉放大 |
| 家族详情 | 首页成员卡家族格、成员详情页旧票据卡家族格 | `Features/Detail/FamilyDetailView.swift`、`FamilyHonorModel.swift` | 成员拉取带 30 秒超时，失败回退本地缓存；区间荣誉与付费荣誉圆点图；日期范围与目标荣誉编辑；按当前范围生成分享图；成员列表优先展示不达标（荣誉 < 500）者、总计最多 5 人；顶部「+」文件导入入口目前没有解析实现 |
| 成员详情 | 家族 / 成员列表 / 榜单等成员行 | `Features/Detail/MemberDetailView.swift` | 强制拉取该成员的指标；复用票据卡；下方复用 `ProfileDetailSection`；数据失败时显示成员缓存和错误提示 |
| 成员列表 | `ProfileDestination.memberList` | `Features/Detail/MemberListView.swift` | 页面实现存在，**当前没有任何代码调用该路由**，实际界面不可达；见第 13 节 |
| 勋章详情 | 勋章馆 / 模块页中的勋章格 | `Features/Detail/MedalDetailSheet.swift` | 与皮肤详情共用 `DetailSheetShell`；同一勋章多个等级可左右翻页；显示编号与获得时间；通过 `openURL` 打开原勋章页 |
| 皮肤详情 | 皮肤网格 / 系列页中的皮肤格 | `Features/Detail/SkinDetailSheet.swift` | 共用 `DetailSheetShell`；显示名称、编号、获得时间、解锁人数；可分享、在 QQ 音乐中打开 |

详情页共用组件和数据：

- `Components/DetailPageKit.swift`：`DetailPageScaffold`（分组灰底 + 成员信息 + 内容流）、`SeriesSection`、`DetailPageNotice`。
- `Components/DetailTileGrid.swift`：三列皮肤 / 勋章格。
- `Components/DetailSheetShell.swift`、`DetailSheetLayout.swift`、`DetailChrome.swift`：皮肤 / 勋章弹窗外壳、固定尺寸、关闭 / 分享 / 打开按钮。
- `Components/MemberSectionHeader.swift`：成员头像 + 名字 + 副标题 + 右侧统计。
- `Components/RankTabBar.swift`：系统分段控件桥接；`RankPraise.swift`：点赞数的 W 换算。
- `Data/SkinsFeed.swift`：皮肤加载与分组；`Data/MedalSkins.swift`：皮肤序号扫描；`Data/MedalRepository.swift` 及扩展：勋章馆 / 榜单 / 详情缓存；`Data/MemberMetricsService.swift`：成员四项数据与乐迷值；`Data/HonorRepository.swift`：荣誉记录、分组、每日汇总、HAR 导入；`Data/FamilyRepository.swift`：家族解析与成员归属。
- 图片：`Data/ImageFileStore.swift` 把皮肤 / 奖章原图下载一次后存到 `Application Support/MedalImages`，页面和弹窗共用本地文件；`Components/RemoteImage.swift` 是头像 / QQ 图床的带请求头加载入口。

> 首页成员卡已按新增功能设计规范改用原生 `GroupBox`。首页的其余部分以及首页详情页仍带有存量视觉实现：固定点数字号、`ProfileTicketShape`、自绘图表、镜像头图等。这些既有页面本次不按设计规范改造，新增功能也不应复制这些写法。

---

## 4. 影视页

### 4.1 影视列表 `VideoLibraryView`

入口文件：`Features/Media/VideoLibraryView.swift`。

- 根视图是 `NavigationStack`；页面背景 `systemGroupedBackground`。
- 顶部是系统工具栏大标题「影视」（`inlineLarge` + leading 对齐），右侧依次为搜索按钮、数据源菜单，两者之间是系统 `ToolbarSpacer`。
- 数据源来自 `MediaHub.videos`。
- 工具栏数据源菜单支持：
  - 全部媒体源；
  - 按每个已连接媒体源筛选；
  - 触发「扫描全部媒体源」（演示模式不显示）；
  - 打开「媒体源管理」。
- 搜索按钮打开一个原生 sheet，内部是私有 `VideoSearchView`：
  - 用 `.searchable` 搜索片名、文件名、年份、剧名、类型；
  - 结果是原生 `List`；
  - 无结果时用 `ContentUnavailableView.search`；
  - 搜索结果也进入影视详情。
- 页面内容：
  - 「继续观看」置顶：`MediaWatchProgressStore` 提供最近观看进度，过滤已看完；使用横向 `ScrollView` + `LazyHStack` + `.scrollTargetLayout()` + `.scrollTargetBehavior(.viewAligned)` + `.contentMargins` + `.scrollIndicators(.hidden)`，每张卡是原生 `Button`；无进度时显示系统卡片样式的提示；
  - 「全部视频」：按媒体源筛选后的全部视频行；每行是原生 `Button` + 卡片内容；
  - 元数据匹配中时显示 `ProgressView` 与 `hub.metadataStatus`；
  - 没有视频时用 `MediaEmptyState`。
- 演示参数 `-demoVideoDetail` 会在演示模式下自动选中第一条视频进入详情。

相关文件：

| 文件 | 职责 |
| --- | --- |
| `Features/Media/VideoLibraryView.swift` | 列表、继续观看、来源菜单、搜索 sheet、详情、全屏播放器都在此文件 |
| `Features/Media/MediaComponents.swift` | `MediaThumbnail`、`MediaSectionTitle`、`MediaRatingBadge`、`MediaEmptyState`、`MediaFormat` |
| `Data/MediaHub.swift` | 扫描、筛选数据、元数据补齐、观看进度查询、数据持久化 |
| `Data/MediaWatchProgress.swift` | 观看进度模型与存储 |

### 4.2 影视详情 `VideoDetailView`

同样定义在 `VideoLibraryView.swift`：

- 顶部方形封面 + 镜像渐隐头图，标题、评分、年份、时长压在封面上；
- 下方显示剧集 / 类型、播放按钮、媒体源按钮、简介、文件信息；
- 播放按钮：
  - 用 `MediaPlayback.asset(for:)` 生成 `AVURLAsset`；
  - 从 `MediaWatchProgressStore` 读取上次位置，超过 5 秒则 seek；
  - 打开 `VideoPlayerScreen` 并立即播放；
  - 没有可播放资源时显示演示提示。
- `VideoPlayerScreen` 使用系统 `VideoPlayer`（AVKit），黑底，右上角原生关闭按钮；每 5 秒和关闭时写回观看进度；关闭时暂停。
- 媒体源按钮打开同一个 `MediaSourcesView` sheet。

### 4.3 影视相关的数据层

| 文件 | 职责 |
| --- | --- |
| `Data/MediaModels.swift` | `MediaKind`、`MediaConnectionKind`、`MediaConnection`、`MediaItem`、预设；当前媒体源只有 WebDAV 与系统文件夹 |
| `Data/MediaScanner.swift` | 递归扫描 WebDAV（`WebDAVClient.list`）和系统文件夹；`MediaFolderAccess` 也在本文件；上限 2 万项 / 4000 目录 / 深度 12；跳过隐藏目录和回收站目录 |
| `Data/WebDAVClient.swift` | WebDAV PROPFIND / GET、Basic Auth、XML 解析、连接测试；`MediaSourceError` 也定义在此 |
| `Data/MediaCredentialStore.swift` | WebDAV 用户名 / 密码存 Keychain；`authorizationHeaders` 生成 Basic Authorization |
| `Data/MediaMetadataService.swift` | 从文件名解析片名 / 年份 / 季集，查询 Cinemeta，返回海报、简介、评分、类型等 |
| `Data/MediaLibraryStore.swift` | 媒体库索引、观看进度写成 JSON；媒体图片磁盘 / 内存缓存；本地音频封面保存 |
| `Data/MediaPlayback.swift` | 生成本地 / WebDAV 的播放资源；另有一个当前未被调用的 `MediaPlaybackController` |
| `Data/MediaAudioMetadata.swift` | 读取**本地文件**音频标签与内嵌封面 |
| `Data/MediaDemo.swift` | CI 截图用的连接、视频 / 音频 / 图片、观看进度演示数据 |

实际行为说明：

- `MediaHub.scanAll` 只扫描 `autoScan` 的连接；`force = false` 时跳过最后扫描时间在 30 分钟内的连接。
- 每次扫描后自动补齐影视元数据：待匹配视频取前 80 条进入 Cinemeta 查询，匹配结果写回 `library.json`。
- 扫到的本地文件夹音频会调用 `MediaAudioMetadata.load` 读标签；**WebDAV 音频目前不读取远程内嵌标签**，只使用文件名等扫描字段（见第 13 节）。
- `MediaPlayback.asset` 只为 WebDAV 远程资源加 Basic Auth 头；本地文件直接播。
- 图片页和影视页均可打开媒体源管理；音乐页没有媒体源按钮，但音乐资料库会读取 `MediaHub.audios`。

---

## 5. 音乐页

音乐页的界面由 FrontAM 原版组件构成，项目中的 Swift 文件主要做数据、导航和播放状态适配。

### 5.1 页面结构

`Features/Music/MusicLibraryView.swift`：

- `MusicLibraryNavigationState` 保存：
  - `segment`：主页 / 资料库；
  - `path`：`[MusicDestination]`；
  - `showSearch`：是否打开搜索 sheet。
- 页面顶部是原生分段 `Picker`（主页 / 资料库）。
- 主页：FrontAM `HomeFeedView(model: home.model)`。
- 资料库：FrontAM `LibraryHomeView`，传入本应用的置顶项、最近添加、歌单桥接和操作闭包。
- 工具栏右侧通过 `frontAMPageToolbarAccessory` 注入搜索按钮，打开 `MusicSearchView`。
- 页面背景是 `systemBackground`（存量实现，本次不改）。

### 5.2 数据与页面适配

| 文件 | 作用 |
| --- | --- |
| `FrontAMMusicHomeController.swift` | 把在线推荐（公开歌单、新歌）构造成 FrontAM `HomeContentModel`；处理快速动作、内容架、刷新、播放路由；`MusicDiscoveryModel` 也在此文件 |
| `FrontAMMusicLibraryHomeController.swift` | 把 `MusicLibraryStore` 的喜爱 / 用户歌单和 `MusicLocalCatalog` 的本地专辑适配成 FrontAM 资料库；会话内置顶排序；分类行数据 |
| `FrontAMMusicPlaylistHost.swift` | `FrontAMMusicPlaylistBridge` 实现 FrontAMPlaylistSource；`FrontAMMusicPlaylistHostView` 承载原版 `PlaylistDetailView`；支持歌单加载、播放、收藏、编辑、删除、置顶等原版动作 |
| `FrontAMMusicRouteHost.swift` | 资料库分类路由：歌单列表、专辑、歌曲、歌手列表、已下载 |
| `FrontAMMusicHost.swift` | 播放适配层和根层播放器：`FrontAMMusicPlayback`、收藏桥、加入歌单中心、`FrontAMMusicPlayerHostModel`、全屏播放器宿主、原版弹窗 modifier |
| `MusicLocalCatalog.swift` | 把 `MediaHub.audios` 转成 `MusicTrack.local`；按专辑标题分组成本地专辑 |
| `MusicPlayerStore.swift` | 真实播放引擎：`AVPlayer`、队列、下一首 / 上一首、随机 / 循环、进度、音量、在线取流；演示模式用计时模拟 |
| `MusicModels.swift` | `MusicTrack`、`MusicPlaylist`、`MusicPlaybackError` 等模型 |
| `MusicLibraryStore.swift` | 喜爱歌曲与用户歌单的持久化；保存在 `Application Support/Music/` |
| `MusicLyrics.swift` | LRC 解析、翻译合并；`MusicLyricsService` 按演示 / 在线 / 本地同名 `.lrc` 取歌词 |
| `MusicComponents.swift` | 本应用自用的歌曲行、封面、错误提示；其中部分旧组件已无引用（见第 13 节） |
| `MusicSearchView.swift` | 独立搜索 sheet：歌曲 / 歌单范围、350ms 防抖、演示搜索、在线搜索、打开歌单 |
| `MusicDemoData.swift` | 演示歌曲、歌单、歌词 |

### 5.3 页面与路由

| 页面 / 视图 | 承载方式 | 说明 |
| --- | --- | --- |
| 音乐主页 | FrontAM `HomeFeedView` | 由 `FrontAMMusicHomeController` 提供数据；快速动作：每日推荐 / 心动模式 / 热歌 / 漫游；推荐歌单、新歌速递；下拉刷新和错误重试由 FrontAM 提供 |
| 资料库 | FrontAM `LibraryHomeView` | 由 `FrontAMMusicLibraryHomeController` 提供数据；喜爱、自建歌单、本地专辑；置顶、最近添加、分类行 |
| 歌单详情 | `FrontAMMusicPlaylistHostView` → 原版 `PlaylistDetailView` | 支持喜爱 / 自建 / 本地专辑 / 在线歌单；在线歌单进入时通过 `NeteaseMusicAPI.playlistDetail` 补全曲目；用户歌单可切换收藏、编辑、删除等原版菜单 |
| 歌单分类 | FrontAM `PlaylistsListView` | 在 `FrontAMMusicRouteHostView` 中由新建的 `FrontAMMusicPlaylistBridge` 提供数据 |
| 专辑分类 | FrontAM `AlbumsGridView` | 只展示本地专辑 |
| 歌曲分类 | FrontAM `SongsListView` | 展示喜爱 + 用户歌单 + 本地专辑中汇总的歌曲 |
| 歌手分类 | FrontAM `ArtistsListView` | 传入空数组，当前没有歌手数据 |
| 已下载 | 空状态 | 显示「暂无已下载」 |
| 搜索 | 本应用 `MusicSearchView` | 网络搜索在线歌曲 / 歌单；演示模式下搜索 `MusicDemoData` |
| 迷你播放器 / 全屏播放器 | 根层 FrontAM 原版 | 只有存在当前歌曲时显示弹窗；全屏播放器含封面、歌词、队列页面 |
| 加入歌单弹窗 | 根层 `FrontAMAddToPlaylistSheet` | 从歌曲菜单加入已有用户歌单，或新建歌单后加入 |

### 5.4 播放路径

`MusicPlayerStore` / `MediaPlayback` 的实际路径：

- 本地 / WebDAV 曲目：`MusicTrack.local` 包装 `MediaItem` → `MediaPlayback.asset(for:)` → 同步创建 `AVURLAsset` → `AVPlayer`。WebDAV 资源由 `MediaCredentialStore` 加 Basic Auth。
- 在线曲目：`NeteaseMusicAPI.streamURL(songID:)` → 得到的 URL 创建 `AVURLAsset`；VIP / 受限曲目可能没有可用地址并回落到错误提示。
- 演示曲目：`MusicDemoData.isEnabled` 时使用计时器模拟播放进度。
- `FrontAMMusicPlayerHostModel` 用 `MusicPlayerStore` 的队列和状态适配 `PlayerState` / `PlayerPlaybackSource`；播放控制、进度和队列等状态在根层共享。
- 完整播放器、歌词逐行高亮与滚动、队列页由 FrontAM 原版视图渲染；本应用只提供歌词数据、封面加载、收藏 / 歌单动作和播放源。

### 5.5 歌词

- 解析：`MusicLyricsParser` 支持一行多时间戳、`[offset:ms]`、网易云翻译合并。
- 来源：演示模式直接取 `MusicDemoData`；在线曲目取 `NeteaseMusicAPI.lyrics(songID:)`；本地曲目优先找音频同目录同名 `.lrc`；WebDAV 曲目既没有 `localPath` 也不是在线曲目，因此歌词为空。
- 展示：FrontAM 原版全屏播放器的歌词页。`-demoLyrics` 会直接打开歌词页。

### 5.6 在线音乐范围与限制

- 在线数据通过公开只读接口获取，不包含网易云账号登录、账号歌单写入、收藏写入、云歌单与下载。
- `Features/Music/NeoMusicOnline/` 中适配 NeoMusic 的传输和客户端：
  - `NeoMusicOnlineService.swift` 是公开接口门面；
  - `NeteaseAccountClient.swift`、`NeteaseMusicClient.swift`、`NeteaseSearchClient.swift` 是传输 / 客户端；
  - `NeteaseMusicModels.swift`、`NeteaseProfile.swift`、`NeteaseSongPayload.swift`、`NeteaseArtistSupport.swift`、`NeoMusicOnlineSupport.swift` 是模型 / 解码 / 支撑代码；
  - `NeteaseAccountClient` 保留通用请求能力，但调用路径传 `nil` 凭证，不接账号登录。
- `NeteaseMusicAPI.swift` 是本应用对外门面，负责公开推荐、新歌、搜索、歌单详情、歌词与播放地址。
- 账号、歌单写入、下载、OpenArtist / OpenAlbum 等动作目前没有实现；播放器内的 `openAlbum` / `openArtist` 为空闭包。
- 当前「歌手」分类为空，因为 `ArtistsListView` 传入空数组；「已下载」显示空状态。

---

## 6. 图片页

入口文件：`Features/Media/PhotoLibraryView.swift`。

### 6.1 图片网格

- 数据源：`MediaHub.images`。
- 没有图片时显示 `MediaEmptyState`，按钮打开媒体源管理。
- 有图片时按 `Calendar` 的年 / 月分组，组内按修改时间倒序，组按最新时间倒序。
- 网格是 3 列 `LazyVGrid`，间距 2；每个格子是原生 `Button`，内部 `MediaThumbnail`。
- 右上角按钮打开 `MediaSourcesView` sheet。
- 点击图片打开全屏 `PhotoViewer`。

### 6.2 全屏图片查看 `PhotoViewer`

- `fullScreenCover` 承载，选择初始 `MediaItem`。
- 黑色底；原生 `TabView(.page)` 承载图片列表；顶部自定义 chrome（关闭按钮、计数），显示/隐藏由点击切换。
- 每张图片 `ZoomablePhoto` 通过 `MediaImageStore.image` 加载；支持双指缩放（`MagnifyGesture`）和双击 2x；使用 `scaleEffect`。
- 查看器关闭由 `@Environment(\.dismiss)` 完成。
- 页面背景和 chrome 是存量实现；本次不改。

### 6.3 图片相关数据

| 文件 | 职责 |
| --- | --- |
| `Data/MediaImageSource.swift` | 图片来源：演示资源、本地路径、带连接 ID 的远程 URL；`MediaItem.primaryImageSource` / `backdropImageSource` |
| `Data/MediaLibraryStore.swift` | 远程图片缓存：内存 NSCache + Caches 磁盘；WebDAV 图片请求带 Basic Auth |
| `Features/Media/MediaComponents.swift` | `MediaThumbnail`：异步加载 + 占位 SF Symbol |

---

## 7. 媒体源管理

`Features/Media/MediaSourcesView.swift` 包含两个页面：

### 7.1 媒体源列表 `MediaSourcesView`

- 显示已连接媒体源；
- 每个连接显示类型图标、名称、位置、各类型数量（视频 / 音乐 / 图片）、最后扫描时间与错误；
- 左滑删除连接，同时清空该连接的扫描条目、凭据、文件夹访问权限；
- 「扫描全部媒体源」调用 `MediaHub.scanAll(force: true)`；演示模式禁用；
- 「添加网盘 / NAS」进入 `MediaConnectionEditor`；
- 「支持范围」说明当前只支持：
  - WebDAV 直连：群晖、威联通、TrueNAS、Nextcloud、坚果云；
  - 百度 / 阿里 / 夸克 / 115：通过 AList 以 WebDAV 添加；
  - 系统文件夹：iCloud Drive、OneDrive、Google Drive、文件 App 中连接的 SMB；
  - 只读扫描，不上传或修改文件。

### 7.2 添加媒体源 `MediaConnectionEditor`

- 原生 `Form` + 分段 `Picker` 选择类型：WebDAV / 系统文件夹。
- WebDAV：
  - 7 个预设（自定义、群晖、威联通、TrueNAS、Nextcloud / ownCloud、坚果云、AList）；
  - 名称、地址、用户名、密码；
  - 「测试并添加」先通过 `WebDAVClient.testConnection` 验证列目录，成功保存并 `hub.add`，失败删除刚保存的凭据并显示错误；
  - 保存时先写 `MediaCredentialStore`（Keychain），再测试；成功后开始扫描。
- 系统文件夹：
  - 通过 `.fileImporter` 选择文件夹；
  - 生成本地安全作用域书签，保存到连接，`MediaFolderAccess` 负责激活权限；
  - 添加后立即扫描。
- 当前没有 123 云盘类型。

### 7.3 媒体源与扫描的数据流

1. 编辑页保存连接 → `MediaHub.add`。
2. `MediaHub.add` 写入索引、激活文件夹，并 `Task { await scanAll(force: true) }`。
3. `MediaScanner.scan`：
   - WebDAV：从根地址 BFS 递归 `PROPFIND`，记录路径、大小、修改时间与远程 URL；
   - 系统文件夹：`FileManager.enumerator` 递归读取常规文件；
   - 只保留扩展名匹配的媒体；目录名黑名单 / 隐藏项跳过；上限 2 万项。
4. `MediaHub` 用新扫描结果替换该连接条目，并更新连接最后扫描时间 / 错误。
5. 扫描完成后调用影视元数据匹配和本地音频标签读取，写入 `library.json`。
6. 媒体图片走 `MediaImageStore` 异步加载和磁盘缓存。

媒体根目录分类约定：

- 媒体源连接的网盘 / NAS / 系统文件夹作为媒体数据根目录，一级目录按导航栏标签分类（`首页`、`影视`、`音乐`、`图片`），二级目录按页面内数据分类。当前首页已使用 `<根目录>/首页/票夹` 与 `<根目录>/首页/卡册` 两个图片目录；目录内可继续建子文件夹。
- 首页收藏架只把这两条目录路径下的图片取到对应收藏架，并按文件名自然排序；影视、音乐、图片页仍按现有媒体类型扫描全部已连接源，本轮没有强制它们只读取同名标签目录。

入口关系：

- 影视列表数据源菜单 / 空状态、影视详情、图片空状态 / 工具栏可打开媒体源管理器；
- 音乐页没有媒体源入口，但其 `MediaLocalCatalog` / `MusicPlayerStore` 会读取 `MediaHub.audios`。

---

## 8. 共享组件

| 文件 | 主要类型 | 在哪些页面使用 / 用途 |
| --- | --- | --- |
| `Components/PageScaffold.swift` | `PageScaffold` | 首页页面骨架：系统大标题、背景、可选滚动、右侧工具栏 |
| `Components/PageTitle.swift` | `PageTitle` | 旧版页面标题组件；当前生产代码未使用，仅保留 Preview |
| `Components/ProfileCard.swift` | `ProfileCardMetrics`、`ProfileTicketShape`、`AvatarCircle` | 成员详情页旧票据卡几何与头像；首页成员卡不再使用 |
| `Components/ProfileKit.swift` | `InfoCard`、`PillTabsView`、`MemberHeaderBar`、`MedalTileCell`、`MedalTileGrid` | 首页详情页卡面、首页 / 勋章馆的胶囊 tab、成员信息条；`MemberHeaderBar` 用于成员详情加载态；`MedalTile*` 为旧版勋章格，当前主流程未使用 |
| `Components/ProfileKitCharts.swift` | `DailyBars`、`LabeledRow`、`StateNotice`、`MeBadge`、`DetailScroll` | `StateNotice` 用于详情错误 / 空 / 加载；`LabeledRow` 用于影视文件信息；`DetailScroll` 用于首页详情页；`DailyBars`、`MeBadge` 当前没有调用点 |
| `Components/SwiftUICharts.swift` | `HonorBarChart`、`HonorDotLineChart`、`SwiftUIMiniBars` | 首页近 7 天柱状图、家族详情圆点图；`SwiftUIMiniBars` 只被 `DailyBars` 使用 |
| `Components/DetailPageKit.swift` | `DetailPageScaffold`、`SeriesSection`、`DetailPageNotice` | 首页详情页骨架、系列标题卡、详情页状态提示 |
| `Components/DetailTileGrid.swift` | `DetailTile`、`DetailTileGrid` | 皮肤 / 勋章三列网格与点击 / zoom 过渡 |
| `Components/DetailSheetShell.swift`、`DetailSheetLayout.swift`、`DetailChrome.swift` | 皮肤 / 勋章详情弹窗外壳与布局 | 详情弹窗 |
| `Components/MemberSectionHeader.swift` | `MemberSectionHeader` | 榜单、勋章馆、皮肤页、成员详情的成员信息头部 |
| `Components/RankTabBar.swift` | `RankTabBar` | 榜单详情工具栏里的系统分段控件（保存原生 `UISegmentedControl` 外观） |
| `Components/RankPraise.swift` | `RankPraise` | 万级以上点赞数换算 |
| `Components/RemoteImage.swift` | `RemoteImageLoader` | QQ 图床带 Referer / UA 的图片加载与内存缓存 |
| `Components/ZoomSupport.swift` | zoom 过渡辅助 | 详情弹窗 / 格子共享元素过渡 |

共享组件中多处使用固定点数字号或自绘图形（如 `HonorBarChart`、`ProfileTicketShape`、`FanMedalHero` 等）。这些是设计规范生效前的存量实现；本说明只记录其位置，不表示它们符合新规范。

---

## 9. 数据层索引

### 9.1 首页业务数据

| 文件 | 职责 |
| --- | --- |
| `Data/AppServices.swift` | 唯一装配入口：`AppStore` + `QqHttp` + `QqApi` + 家族 / 荣誉 / 勋章仓库 + 指标和统计服务 |
| `Data/AppStore.swift` | `UserDefaults` 持久化：家族、成员、选中成员、荣誉记录、勋章 / 皮肤缓存、成员资料；处理旧版键迁移 |
| `Data/Models.swift` | `Family`、`Member`、`MedalTab`、`MedalItem`、`MedalModule`、`SkinItem`、`RankMember`、`RankDetail`、`FanMedal`、`MemberMetrics`、`HonorRecord` 等模型 |
| `Data/Fmt.swift` | 千分位、日期键、时间、数字解析、榜单标签清洗等格式化 |
| `Data/MemberId.swift` | 成员 ID 归一化的唯一入口（百分号编码 / `enc_uin` 统一） |
| `Data/ServiceLookup.swift` | `AppServices.member` 查找、主页链接、`DayLabels`（近 7 天标签） |
| `Data/QqSign.swift` | QQ 音乐 `musics.fcg` 签名 |
| `Data/QqHttp.swift` | HTTP 出口、浏览器请求头、超时、`ApiError`、`AsyncTimeout` |
| `Data/QqApi.swift` | QQ 音乐接口门面与 SSR 解析；签名请求；成员、勋章馆、模块分页 |
| `Data/QqApi+Rank.swift` | 排行榜解析、切榜、增量回调 |
| `Data/QqApi+MedalSkin.swift` | 勋章详情、皮肤列表 / 序号 / 单皮肤、皮肤 HTML |
| `Data/QqApi+FanMedal.swift` | 乐迷勋章 SSR 中的艺人信息 |
| `Data/HallModels.swift` | `SkinItem: Codable`、`HallModulePage` 等页面模型 |
| `Data/FamilyRepository.swift` | 家族链接归一化、页面解析、添加 / 删除 / 排序、成员拉取与归属 |
| `Data/FamilyStats.swift` | 家族本周荣誉与近 N 天荣誉 / 付费荣誉的统一计算 |
| `Data/HonorRepository.swift` | 荣誉记录存储、按日分组、每日汇总、HAR 导入 |
| `Data/HonorRepository+Buckets.swift` | 日期区间荣誉桶 |
| `Data/MedalRepository.swift` | 勋章馆、榜单、勋章详情缓存（5 分钟 TTL + in-flight 去重）、落盘快照、模块分页 |
| `Data/MedalRepository+Fan.swift` | 乐迷信息读取 |
| `Data/MedalSkins.swift` | 皮肤序号扫描、缓存 |
| `Data/MedalTier.swift` | 分级勋章是否已获得的判断 |
| `Data/MedalDetailNumbers.swift` | 勋章限量编号解析 |
| `Data/MedalLocalStore.swift` | 手写 Codable 实现 / 勋章本地缓存 / 隐藏系列与改名 |
| `Data/MemberMetricsService.swift` | 成员四项数据、乐迷值、近 7 天荣誉汇总，带内存缓存 |
| `Data/SkinsFeed.swift` | 「勋章 + 成员」的皮肤数据源、本地缓存、逐批扫描、分组 |
| `Data/ImageFileStore.swift` | 皮肤 / 勋章原图落盘到 `Application Support/MedalImages` |

### 9.2 媒体数据

见第 4.3 节：`MediaModels`、`MediaHub`、`MediaScanner`、`WebDAVClient`、`MediaCredentialStore`、`MediaMetadataService`、`MediaLibraryStore`、`MediaPlayback`、`MediaWatchProgress`、`MediaImageSource`、`MediaAudioMetadata`、`MediaDemo`。

其中 `MediaHub` 是 `@MainActor ObservableObject`，页面通过 `@StateObject` 共享单例；媒体索引存 `library.json`，观看进度存 `watch-progress.json`，媒体图片存 `Caches/MediaImages`。

### 9.3 音乐数据与在线客户端

音乐模型、播放器、资料库、歌词和演示数据位于 `Features/Music/`，见第 5 节。在线客户端位于 `Features/Music/NeoMusicOnline/`：

| 文件 | 职责 |
| --- | --- |
| `NeoMusicOnlineService.swift` | 无账号公开接口门面 |
| `NeoMusicOnlineSupport.swift` | 宿主 shim（替代 NeoMusic 的 App 级基础类型） |
| `NeteaseAccountClient.swift` | EAPI / WEAPI 传输与公开请求能力；调用方不传账号凭证 |
| `NeteaseMusicClient.swift` | 推荐、新歌、歌单详情、歌词、播放地址等客户端 |
| `NeteaseSearchClient.swift` | 搜索歌曲 / 歌单 |
| `NeteaseMusicModels.swift`、`NeteaseProfile.swift`、`NeteaseSongPayload.swift` | 在线模型 / 解码 / URL 载荷 |
| `NeteaseArtistSupport.swift` | 艺人引用模型 |

---

## 10. 关键调用链

### 10.1 App 启动

`BlankTabViewApp` → `RootTabView`

→ `.task` 准备演示播放器（如启用）

→ `MediaHub.shared.start()` 读取媒体索引并后台扫描

→ 四个标签各自页面按需加载（首页 `ProfileViewModel.load`；影视 / 图片访问 `MediaHub`；音乐同时启动首页推荐和媒体库）。

### 10.2 首页数据加载

`ProfilePage.task` → `ProfileViewModel.load`

→ `AppServices.families`（必要时刷新家族总荣誉）

→ 解析 `AppStore.selectedMemberId`

→ `MemberMetricsService.ensureMember` / `load`

→ `HonorRepository.groupsOf`

→ `FamilyRepository.familyOfMember` / `loadMembers`（选中成员所属家族）

→ `ProfileHomeMemberCard`（含家族成员头像）+ `ProfileDetailSection`

→ 同一页面内的 `ProfileCollectibleSections.task` → `MediaHub.shared.start()` → 按 `首页/票夹`、`首页/卡册` 过滤图片并显示收藏架

- 指标失败时回退到 `AppServices.member` 并显示错误；设置页关闭后强制重载。
- 家族成员异步加载，成员变化时先清空；旧请求完成时用 `memberId` 和取消状态校验，避免把上一个家族的头像写进当前成员卡。
- 成员指标包含周榜 / 月榜排名、皮肤数量、奖章数量、乐迷值、近 7 天荣誉等；排名、皮肤访问等由 `MemberMetricsService` 组合多个仓库数据。

### 10.3 媒体源添加 → 扫描 → 展示

`MediaConnectionEditor` → `MediaHub.add`

→ `MediaLibraryStore.save` + `MediaScanner.scan`

→ WebDAV（`WebDAVClient` + PROPFIND）或系统文件夹（书签 + `FileManager`）

→ `MediaItem` 列表 → `library.json`

→ 影视 / 音乐 / 图片视图从 `MediaHub.videos / audios / images` 读取

→ 影视元数据匹配（Cinemeta，每轮前 80 条待匹配项）；本地音频标签（`AVURLAsset`）。

### 10.4 影视播放与观看进度

`VideoLibraryView` 点击影视条目 → `VideoDetailView`

→ `MediaPlayback.asset`（WebDAV 加 Basic Auth）

→ `AVPlayer` → `VideoPlayerScreen`（系统 `VideoPlayer`）

→ 每 5 秒 / 关闭时写 `MediaWatchProgressStore`

→ `MediaLibraryStore.saveWatchProgress`；再次进入时按保存位置续播。

### 10.5 音乐播放

`HomeFeedView` / `LibraryHomeView` / `PlaylistDetailView` / `MusicSearchView`

→ `MusicPlayerStore.play`

→ `MusicTrack.local` 走 `MediaPlayback.asset`；在线走 `NeteaseMusicAPI.streamURL`；

→ `AVPlayer` 或演示计时器

→ `FrontAMMusicPlayback` 同步给 `PlayerState`

→ 根层 `FrontAMPlayerPopup` / `FullScreenPlayerView`；歌词由 `FrontAMMusicPlayerHostModel.loadLyrics` 经 `MusicLyricsService` 提供。

### 10.6 图片加载

`MediaThumbnail` / `PhotoViewer`

→ `MediaItem.primaryImageSource`

→ `MediaImageStore.image(for:)`

- 资源 / 本地文件：内存缓存；
- 远程：Caches 磁盘缓存 → 带 UA（WebDAV 还带 Basic Auth）的 URLSession 下载 → 缩放入内存（最长边 1000）。

---

## 11. 存储、演示与测试

### 11.1 本地存储

| 数据 | 位置 / 方式 |
| --- | --- |
| 首页家族、成员、选中成员、荣誉记录、勋章 / 皮肤缓存 | `UserDefaults`（经 `AppStore`，保留旧版键迁移逻辑） |
| 媒体连接与扫描条目 | `Application Support/MediaLibrary/library.json` |
| 影视观看进度 | `Application Support/MediaLibrary/watch-progress.json` |
| 媒体远程图片缓存 | `Caches/MediaImages`，内存 `NSCache` |
| 首页皮肤 / 奖章原图 | `Application Support/MedalImages` |
| 音乐喜爱歌曲 / 用户歌单 | `Application Support/Music/music-favorites.json`、`music-playlists.json` |
| 首页头像 / 图标临时图片缓存 | `RemoteImageLoader` 内存缓存（`NSCache`） |
| WebDAV 用户名 / 密码 | 系统 Keychain（`MediaCredentialStore`） |

### 11.2 演示启动参数

演示参数只用于界面截图 / 离线核对，不访问真实网络。它们主要在两个位置处理：

- `RootTabView.swift`：直接弹出某个首页详情页 / 编辑页 / 播放器；
- `MediaDemo.swift` 的 `isEnabled`：启用内置媒体库演示数据（任何媒体演示参数都会启用）。

页面内部的演示参数（如视频详情、音乐资料库、图片查看器）需要先进入对应标签才会生效；根层直接弹出的首页详情和媒体源页面不受当前标签影响。

`-demoProfile` 现在也启用媒体演示库（`MediaDemo.isEnabled` 包含该参数），首页收藏架会显示 `首页/票夹` 和 `首页/卡册` 的演示图片。

| 参数 | 效果 |
| --- | --- |
| `-startTab profile` / `video` / `music` / `photos` | 指定首个标签；不带则首页 |
| `-demoProfile` | 首页填充演示成员、四个家族、家族成员头像、票夹 / 卡册演示图片、艺人勋章图片、图表和荣誉记录 |
| `-demoVideo` | 启用媒体演示库；配合 `-startTab video` 显示演示视频 |
| `-demoVideoDetail` | 演示模式下自动进入第一条视频的详情 |
| `-demoMusic` | 启用媒体演示库并显示音乐主页 |
| `-demoMusicLibrary` | 音乐页切到「资料库」 |
| `-demoNowPlaying` | 播放演示曲目并自动打开原版全屏播放器（封面页） |
| `-demoLyrics` | 打开全屏播放器歌词页 |
| `-demoMusicPlayer` | 当前与 `-demoNowPlaying` 同样打开全屏播放器 |
| `-demoMusicPlaylist` | 自动进入第一个演示歌单 |
| `-demoMusicSearch` | 自动打开音乐搜索 sheet |
| `-demoPhotos` | 启用媒体演示库；配合 `-startTab photos` 显示演示图片 |
| `-demoPhotoViewer` | 演示模式下自动打开第一张图片的全屏查看器 |
| `-demoSources` | 直接全屏展示媒体源管理 |
| `-demoAddSource` | 直接全屏展示添加媒体源表单 |
| `-demoSkins` | 直接展示「乐迷皮肤」页 |
| `-demoSeries` | 直接展示皮肤系列页 |
| `-demoSkin` / `-demoSkinLocked` | 直接弹出已解锁 / 未解锁皮肤详情 |
| `-demoMedals` | 直接展示「已获得奖章」页 |
| `-demoFanMedal` | 直接展示乐迷勋章详情页 |
| `-demoFamily` | 直接展示家族详情页 |
| `-demoShare` | 配合 `-demoFamily` 直接展示家族分享卡片 |
| `-demoRank` | 直接展示周榜详情页 |
| `-demoMedalSheet` | 直接弹出三级勋章详情 sheet |
| `-demoMedia` | 只启用媒体演示库的通用参数，不指定具体页面 |

### 11.3 测试覆盖

当前 67 个单测，分布如下：

| 测试文件 | 覆盖内容 |
| --- | --- |
| `Tests/BlankTabViewTests/AppTabTests.swift` | 四个标签顺序、标题、图标唯一性、raw value |
| `Tests/BlankTabViewTests/DataLayerTests.swift` | QqSign 参考签名、家族链接归一化、数字 / 日期格式化、SSR 解析、模型展示回退、乐迷值钳制、荣誉分组 / 家族合计、成员去重 |
| `Tests/BlankTabViewTests/DetailLogicTests.swift` | 皮肤 Codable、皮肤缓存只留有效图片、成员隔离、模块解析、`DayLabels` |
| `Tests/BlankTabViewTests/MediaTests.swift` | 媒体类型识别、电影 / 剧集文件名解析、图片源缓存键隔离、WebDAV XML 解析、观看进度计算与相对时间 |
| `Tests/BlankTabViewTests/MusicTests.swift` | LRC 多时间戳 / 偏移 / 翻译合并、无时间戳回退、网易云响应解码、歌单存储与喜爱切换 |
| `Tests/BlankTabViewTests/ProfileHomeMemberCardTests.swift` | 首页成员卡的勋章图片 / 等级 / NO 铭牌映射、回退字段、家族最多四项、成员头像最多三个、空数据占位 |
| `Tests/BlankTabViewTests/ProfileCollectiblesTests.swift` | 首页票夹 / 卡册目录筛选、层级顺序、URL 编码、文件名排序、票根 2:1 与小卡 11:17 比例 |
| `Tests/BlankTabViewTests/ProfileCardMetricsTests.swift` | 成员详情页旧票据卡的几何参数、头像定位、侧边缺口形状 |

### 11.4 构建与 CI

- `project.yml`：iOS 27.0、Swift 5、应用与测试 target；FrontAM 0.4.4 Swift Package。
- `.ios-ci.yml` 指向 Xcode 27.2 / iPhone 18 Pro (iOS 27.2) 模拟器；测试命令由 CI 执行。
- 本地没有 Xcode；按仓库规则，代码改动通过 GitHub Actions 的 Build & Test 和 UI Screenshot 工作流验证。
- UI 截图由 `.github/workflows/ui-screenshot.yml` 使用上述演示参数驱动。
- 设计规范适用于后续新增功能；首页成员卡已按规范改用原生 `GroupBox`，首页其它部分和成员详情页保持存量实现。

---

## 12. 快速定位表

| 想找什么 | 文件 |
| --- | --- |
| 四标签顺序 / 标题 / 图标 | `App/AppTab.swift`，根挂载在 `App/RootTabView.swift` |
| 音乐播放条 / 全屏播放器挂载位置 | `App/RootTabView.swift`，实现接口在 `Features/Music/FrontAMMusicHost.swift` |
| 首页页面入口 | `Pages/ProfilePage.swift` |
| 首页成员卡 | `Features/Profile/ProfileHomeMemberCard.swift` |
| 首页票夹 / 卡册收藏架 | `Features/Profile/ProfileCollectibleShelf.swift` |
| 成员详情页旧票据卡 | `Features/Profile/ProfileTicketCard.swift`，几何在 `Components/ProfileCard.swift` |
| 首页近 7 天图表 | `Features/Profile/ProfileDetailSection.swift` + `Components/SwiftUICharts.swift` |
| 首页详情路由表 | `Features/Profile/ProfileDestination.swift` |
| 设置页 | `Features/Profile/SettingsView.swift` + `SettingsViewModel.swift` |
| 家族详情模型 / 图表 | `Features/Detail/FamilyDetailView.swift` + `FamilyHonorModel.swift` |
| 成员列表 / 成员详情 | `Features/Detail/MemberListView.swift`、`MemberDetailView.swift` |
| 勋章馆 / 模块 / 详情弹窗 | `Features/Detail/MedalsHallView.swift`、`MedalModuleView.swift`、`MedalDetailSheet.swift` |
| 乐迷皮肤 / 系列 / 皮肤详情 | `Features/Detail/SkinsView.swift`、`SkinDetailSheet.swift`、`Data/SkinsFeed.swift` |
| 乐迷勋章详情 | `Features/Detail/FanMedalDetailView.swift`、`FanMedalHero.swift` |
| 影视列表 / 详情 / 播放器 | `Features/Media/VideoLibraryView.swift` |
| 图片网格 / 查看器 | `Features/Media/PhotoLibraryView.swift` |
| 媒体源管理 / 添加 | `Features/Media/MediaSourcesView.swift` |
| 影视 / 图片共用组件 | `Features/Media/MediaComponents.swift` |
| 媒体扫描与连接模型 | `Data/MediaScanner.swift`、`Data/MediaModels.swift`、`Data/MediaHub.swift` |
| 音乐页宿主 | `Features/Music/MusicLibraryView.swift` |
| 音乐播放引擎 | `Features/Music/MusicPlayerStore.swift` |
| FrontAM 播放适配 / 全屏播放器 | `Features/Music/FrontAMMusicHost.swift` |
| 在线音乐公开接口 | `Features/Music/NeteaseMusicAPI.swift` + `Features/Music/NeoMusicOnline/` |
| 音乐资料库持久化 | `Features/Music/MusicLibraryStore.swift` |
| 歌词解析 / 来源 | `Features/Music/MusicLyrics.swift` |
| 首页业务 JSON / 接口 / 仓库 | `Data/AppServices.swift`、`Data/QqApi*.swift`、`Data/*Repository*.swift` |
| 媒体图片加载 / 缓存 | `Data/MediaLibraryStore.swift`、`Data/MediaImageSource.swift` |
| 演示入口 | `Data/MediaDemo.swift`、`App/RootTabView.swift`、各页面的 `-demo*` 分支 |

---

## 13. 已知遗留、未接线与边界

以下都是根据当前源码核对出的事实，不是改造要求：

1. **123 云盘支持已取消**：当前不存在 `MediaConnectionKind.pan123`、123 登录表单、123 凭据或 123 播放代码；媒体源只有 WebDAV 和系统文件夹。
2. **成员列表页面未接线**：`MemberListView` 和 `ProfileDestination.memberList` 已实现，但当前没有代码产生该路由或推入该页面。
3. **家族详情导入入口是占位**：`FamilyDetailView` 的 `fileImporter` 回调忽略结果，未接入解析；数据层已有 `HonorRepository.importHar`，但未被该界面调用。
4. **WebDAV 音频不读内嵌标签**：`MediaHub.enrichAudioMetadata` 只处理 `localPath != nil` 的音频，所以 WebDAV 音频只有扫描字段，标题显示文件名、艺人与专辑通常为空。
5. **WebDAV 音频没有本地 `.lrc`**：歌词服务只为本机 `localPath` 查同目录 `.lrc`；WebDAV 音频只能使用在线歌词或空歌词。
6. **音乐资料库当前不提供媒体源管理入口**：媒体源管理可从影视 / 图片进入；音乐页没有对应按钮。
7. **无在线账号功能**：没有网易云登录、账号歌单写入、收藏写入、下载；歌手分类为空、已下载为空；播放器里的打开专辑 / 艺人动作为空实现。
8. **无艺人与已下载内容**：`ArtistsListView(artists: [])` 与 `FrontAMMusicEmptyRouteView` 是当前占位状态。
9. **当前代码中无调用的旧组件**（保留但未删除）：
   - `Components/PageTitle.swift` 的 `PageTitle`；
   - `Components/ProfileKitCharts.swift` 的 `DailyBars`、`MeBadge`；
   - `Components/SwiftUICharts.swift` 的 `SwiftUIMiniBars`（只被 `DailyBars` 引用）；
   - `Components/ProfileKit.swift` 的 `MedalTileGrid` / `MedalTileCell`；
   - `Features/Music/MusicComponents.swift` 的 `MusicFeatureCard` / `MusicPlaylistCard`；
   - `Features/Media/MediaComponents.swift` 的 `MediaSourcesToolbarModifier` / `.mediaSourcesToolbar()`；
   - `Data/MediaPlayback.swift` 的 `MediaPlaybackController`。
10. **历史视觉实现**：首页与详情页使用固定点数字号和自绘图表 / 形状；影视有自绘封面镜像、渐变进度条；图片查看器有自定义缩放 / chrome；音乐页大量使用 FrontAM 原版界面。这些页面本次不按新规范改造，见 `Docs/DesignSpec.md`。
11. **README 中个别旧路径已在本说明对应的文档更新中修正**：实际源码路径以本说明和仓库文件为准（例如 `SkinSeriesView` 在 `SkinsView.swift`，`MediaFolderAccess` 在 `MediaScanner.swift`）。
