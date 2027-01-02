# 音乐功能与第三方来源说明

音乐页的界面由内嵌的本地包 `Vendor/MusicUI` 提供。该包的浏览、导航与播放器界面源自 FrontAM 0.4.4，公开在线数据来自 NeoMusic 的 Netease 客户端移植。为统一代码命名，模块、类型与文件前缀已改为 MusicUI；原始项目名称与许可归属在本文件中保留。

## 直接使用的原始模块

- **FrontAM 0.4.4** 的源码已复制到 `Vendor/MusicUI` 本地 Swift Package（`project.yml` 通过 `path: Vendor/MusicUI` 引用，不再使用远程 Swift Package）；工程链接本地 `MusicUI` 伞形产品。
- **播放器、封面页、歌词页、播放队列**：使用 `MusicUIPlayer`（源自 FrontAM 的 FrontAMPlayer）的 `FullScreenPlayerView`。原版播放控制、拖动手势、收藏 / 菜单、队列操作、歌词排版与滚动均来自该包。
- **迷你播放器 / 播放弹窗**：使用 `MusicUIPopup`（源自 FrontAM 的 FrontAMPopup）的 `MusicUIPlayerPopup`，并像原始音乐界面的标签壳一样挂在四标签根容器上（不是在音乐页内容或底部工具栏内部）；应用层只在存在当前歌曲时挂载该弹窗，因此无歌曲时不再显示原版“未在播放”占位条，暂停时仍保留。其悬浮播放条、封面、标题跑马灯、播放 / 下一首、展开与下滑收起交互由该包及其 LNPopup 依赖实现。原 `MusicMiniPlayer` 自绘播放条已删除。
- **歌单详情**：使用 `MusicUIPages`（源自 FrontAM 的 FrontAMPages）的 `PlaylistDetailView`。歌曲列表、排序、菜单、删除确认、添加音乐与编辑歌单界面来自该包。
- **主页 / 资料库**：使用 `MusicUIPages`（源自 FrontAM 的 FrontAMPages）的 `HomeFeedView` 与 `LibraryHomeView`。原版快速动作卡片、内容架、置顶集合、分类行、最近添加网格、导航标题和原生工具栏来自该包；`PlaylistsListView`、`AlbumsGridView`、`SongsListView`、`ArtistsListView` 用于资料库的分类入口。
- **在线数据**：在 `Features/Music/OnlineMusic/` 中适配使用 [NeoMusic](https://github.com/Fab1e2000/NeoMusic) 原版的 `NeteaseAccountClient`（EAPI / WEAPI 加解密、Cookie 与设备 ID 请求处理）、`NeteaseMusicClient`（公开推荐、歌单详情、歌曲详情、新歌、音源与歌词）和 `NeteaseSearchClient`（搜索与元数据补全），以及对应的凭证 / 错误与歌曲 / 歌单模型。为放进本工程的 Swift 5 语言模式，移除了 `@concurrent` / `nonisolated` 修饰；移除了账号写入、下载、账号商店等未使用的函数；`stream` / `lyrics` 改为接受可选 credential，以便以公开路径调用。

本应用只新增适配层：

- `Features/Music/MusicHost.swift`：把现有 AVPlayer 队列适配为 `PlayerPlaybackSource`，提供歌词 / 封面 / 收藏 / 加入歌单等 `PlayerServices`，并作为迷你播放器与全屏播放器共用的 `PlayerState` 宿主；
- `Features/Music/MusicPlaylistHost.swift`：把本应用的资料库、喜爱歌曲、用户歌单、本地专辑、在线歌单和播放引擎适配为 `MusicUIPlaylistSource`，并为歌单页提供封面加载与菜单动作。
- `Features/Music/MusicHomeController.swift`：把公开推荐歌单 / 新歌与播放队列适配为 `HomeContentModel`；
- `Features/Music/MusicLibraryHomeController.swift`：把喜爱歌曲、用户歌单、本地专辑与置顶顺序适配为 `LibraryHomeView` 的 shelf 数据和动作；
- `Features/Music/MusicRouteHost.swift`：把资料库分类行分发到分类列表页，并继续使用歌单页；
- `Features/Music/MusicLocalCatalog.swift`：共享本地专辑分组，供原版主页 / 资料库与路由使用。

保留在应用自己代码里的部分包括：四标签框架、音乐页顶部的「主页 / 资料库」分段切换、搜索 UI、本地 / 在线播放队列引擎与 LRC 解析。迷你播放条及可展开播放器已不使用自绘实现。未嵌入 NeoMusic 的完整 AppShell、账号登录界面 / 登录状态、FFmpegAudio / AudioTags 本地音频引擎和 Nuke 图片管线。

## 在线数据边界

在线数据现在走 NeoMusic 原版传输与客户端，不传登录凭证。账号登录 UI、登录状态保存、账号歌单 / 收藏写入、个性化账号数据和下载没有移植；这也是本次确认的「不嵌入整套主界面和账号登录」范围。公开接口（推荐歌单、新歌、搜索、歌单详情、歌词、免费音源）的无登录可用性已在移植前用与 EAPI 同构的请求验证。

## 许可说明

- [NeoMusic](https://github.com/Fab1e2000/NeoMusic) 使用 GPL-3.0。
- `Features/Music/OnlineMusic/` 中的 Netease 传输、客户端与模型来自 NeoMusic 及其来源声明中列出的上游（见随工程附带的 `NeteaseSourceNotices.txt` 与 `GPL-3.0.txt`）。这些文件按 GPL-3.0 适配；账号写入 / 下载等未使用部分已移除。
- 原始 FrontAM 的 `FrontAMCore` / `FrontAMNavigation` / `FrontAMPages` / `FrontAMPopup`（含 LNPopup 依赖）使用 MIT；`FrontAMPlayer` 包含来自上游的 GPL-3.0 部分。本地化后的模块对应为 `MusicUICore` / `MusicUINavigation` / `MusicUIPages` / `MusicUIPopup`，`MusicUIPlayer` 仍包含这些 GPL-3.0 部分。由于本工程链接了 `MusicUI` 伞形产品（含 `MusicUIPlayer`），应用将包含 GPL-3.0 代码。对外分发应用时需遵守 GPL-3.0 的相应义务，并在分发物中保留原始许可与来源说明。`Vendor/MusicUI` 内含完整许可和第三方声明：
  - `Vendor/MusicUI/LICENSE`（MIT）
  - `Vendor/MusicUI/THIRD_PARTY_NOTICES.md`
  - `Vendor/MusicUI/Sources/MusicUIPlayer/Resources/GPL-3.0.txt`
  - `Vendor/MusicUI/Sources/MusicUIPlayer/Resources/PlayerSourceNotices.txt`

本仓库包含从 NeoMusic 及其上游适配的 Swift 源码（在线层与本地 MusicUI 包，后者源自 FrontAM）。对外分发时需按 GPL-3.0 处理整体义务，并保留相关来源与许可说明。
