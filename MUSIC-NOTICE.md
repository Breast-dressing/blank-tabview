# 音乐功能与第三方来源说明

音乐页现在**直接接入 NeoMusic 所使用的 FrontAM 原始 SwiftUI 音乐模块**，同时复用 [NeoMusic](https://github.com/Fab1e2000/NeoMusic) 的在线数据设计经验。

## 直接使用的原始模块

- **FrontAM 0.4.4** 通过 SwiftPM 引入（`project.yml` 的 `packages`）；工程链接 `FrontAM` 伞形产品。
- **播放器、封面页、歌词页、播放队列**：直接使用 `FrontAMPlayer` 的 `FullScreenPlayerView`。原版播放控制、拖动手势、收藏 / 菜单、队列操作、歌词排版与滚动均来自该包。
- **歌单详情**：直接使用 `FrontAMPages` 的 `PlaylistDetailView`。歌曲列表、排序、菜单、删除确认、添加音乐与编辑歌单界面来自该包。

本应用只新增适配层：

- `Features/Music/FrontAMMusicHost.swift`：把现有 AVPlayer 队列适配为 `PlayerPlaybackSource`，并提供歌词 / 封面 / 收藏 / 加入歌单等 `PlayerServices`；
- `Features/Music/FrontAMMusicPlaylistHost.swift`：把本应用的资料库、喜爱歌曲、用户歌单、本地专辑、在线歌单和播放引擎适配为 `FrontAMPlaylistSource`，并为原版歌单页提供封面加载与菜单动作。

保留在应用自己代码里的部分包括：四标签框架、音乐发现 / 资料库外框、悬浮迷你播放器、搜索页、本地 / 在线播放队列引擎、LRC 解析和免登录在线数据层。未嵌入 NeoMusic 的完整 AppShell、账号登录界面、FFmpegAudio / AudioTags 本地音频引擎和 Nuke 图片管线。

## 在线数据边界

`Features/Music/NeteaseMusicAPI.swift` 和各种在线解析仍是本应用自己的**免登录公开接口实现**，没有直接搬入 NeoMusic 的在线、播放和收藏写入模块。原因是 NeoMusic 的原始在线播放、歌词和账号写入流程依赖网易云登录凭据与账号层，而本次明确选择不嵌入 NeoMusic 的整套主界面和账号登录。在线接口的字段读取和接口选择参考了 NeoMusic 的公开实现；如后续需要完全复刻其在线层，必须先接受账号登录与相应依赖。

## 许可说明

- [NeoMusic](https://github.com/Fab1e2000/NeoMusic) 使用 GPL-3.0。
- FrontAM 的 `FrontAMCore` / `FrontAMNavigation` / `FrontAMPages` 使用 MIT；`FrontAMPlayer` 包含来自上游的 GPL-3.0 部分。由于本工程链接了 `FrontAM` 伞形产品（含 `FrontAMPlayer`），应用将包含 GPL-3.0 代码。对外分发应用时需遵守 GPL-3.0 的相应义务，并在分发物中保留 FrontAM 的许可与来源说明。FrontAM 包内含完整许可和第三方声明：
  - `LICENSE`（MIT）
  - `THIRD_PARTY_NOTICES.md`
  - `Sources/FrontAMPlayer/Resources/GPL-3.0.txt`
  - `Sources/FrontAMPlayer/Resources/PlayerSourceNotices.txt`

本仓库没有复制 NeoMusic 的 Swift 源码；本说明只描述所用第三方组件与许可证。
