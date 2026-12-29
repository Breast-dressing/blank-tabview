import FrontAM
import SwiftUI

struct RootTabView: View {
    @State private var selection: AppTab = AppTab.launchTab
    @State private var playerModel = FrontAMMusicPlayerHostModel()
    @State private var showNowPlaying = false
    @State private var nowPlayingPage: MusicNowPlayingPage = .artwork
    @State private var nowPlayingPageRequest: NowPlayingPageRequest?
    @State private var musicNavigation = MusicLibraryNavigationState()

    /// The four-tab shell. The original FrontAM player popup is attached here,
    /// at the same level as NeoMusic's FrontAMTabs, so the bar sits above the
    /// tab bar and the expanded player covers the shell instead of living in
    /// the music tab's content. FrontAMPlayerPopup itself always presents its
    /// bar (with an empty "not playing" state), so the modifier is only mounted
    /// while FrontAM has a synced presented song; the bar still stays visible
    /// when paused. Using the presented track (instead of the backing store's
    /// track) also avoids mounting the popup before its PlayerState is ready,
    /// which would close the full player when a demo launch opens it immediately.
    private var tabs: some View {
        Group {
            if playerModel.playerState.presentedTrack != nil {
                tabsContent
                    .modifier(FrontAMMusicPlayerPopupModifier(
                        isPresented: $showNowPlaying,
                        model: playerModel,
                        initialPage: nowPlayingPage,
                        pageRequest: nowPlayingPageRequest
                    ))
            } else {
                tabsContent
            }
        }
        .environment(playerModel.playerState)
        .environment(playerModel.services.actions)
        .environment(\.songPlaybackIndicatorsActive, !showNowPlaying)
        .environment(musicNavigation)
        .background(FrontAMMusicAddToPlaylistPresenter(center: playerModel.addCenter))
        .overlay {
            MusicPlaybackErrorAlert(enabled: !showNowPlaying)
        }
        .onChange(of: playerModel.playerState.presentedTrack == nil) { _, isEmpty in
            if isEmpty {
                showNowPlaying = false
            }
        }
    }

    private var tabsContent: some View {
        TabView(selection: $selection) {
            Tab(AppTab.profile.title, systemImage: AppTab.profile.systemImage, value: .profile) {
                ProfilePage()
            }
            Tab(AppTab.video.title, systemImage: AppTab.video.systemImage, value: .video) {
                VideoLibraryView()
            }
            Tab(AppTab.music.title, systemImage: AppTab.music.systemImage, value: .music) {
                MusicLibraryView()
            }
            Tab(AppTab.photos.title, systemImage: AppTab.photos.systemImage, value: .photos) {
                PhotoLibraryView()
            }
        }
    }

    var body: some View {
        tabs
        // 仅用于 CI 截图核对：-demoSources 时直接展示媒体源管理页。
        .fullScreenCover(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoSources"))) {
            MediaSourcesView()
        }
        // 仅用于 CI 截图核对：-demoAddSource 时直接展示添加媒体源表单。
        .fullScreenCover(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoAddSource"))) {
            NavigationStack {
                MediaConnectionEditor()
            }
        }
        // 仅用于 CI 截图核对：-demoSkins 时直接展示乐迷皮肤页。
        .fullScreenCover(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoSkins"))) {
            NavigationStack {
                SkinsView(memberId: "", medalId: "", medalName: "乐迷皮肤", scheme: "")
            }
        }
        // 仅用于 CI 截图核对：-demoSkin 时直接弹出皮肤弹窗。
        .sheet(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoSkin"))) {
            SkinDetailSheet(
                skin: Self.demoSkin,
                seriesName: "系列 1",
                uin: "",
                localImage: Self.demoImage
            )
        }
        // 仅用于 CI 截图核对：-demoSkinLocked 时弹出未解锁皮肤的弹窗。
        .sheet(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoSkinLocked"))) {
            SkinDetailSheet(
                skin: Self.demoSkinLocked,
                seriesName: "系列 1",
                uin: "demo",
                localImage: Self.demoImage
            )
        }
        // 仅用于 CI 截图核对：-demoSeries 时直接展示系列详情页。
        .fullScreenCover(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoSeries"))) {
            NavigationStack {
                SkinSeriesView(
                    route: SkinSeriesRoute(
                        member: Member(),
                        artistName: "虞书欣",
                        uin: "",
                        medalId: "",
                        medalName: "",
                        seriesKey: "1",
                        seriesName: "系列 1"
                    )
                )
            }
        }
        // 仅用于 CI 截图核对：-demoMedals 时直接展示「已获得奖章」页。
        .fullScreenCover(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoMedals"))) {
            NavigationStack {
                MedalsHallView(memberId: "demo")
            }
        }
        // 仅用于 CI 截图核对：-demoFanMedal 时直接展示乐迷勋章详情页。
        .fullScreenCover(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoFanMedal"))) {
            NavigationStack {
                FanMedalDetailView(
                    memberId: "demo",
                    medalId: "demo-medal",
                    medalName: "虞书欣的乐迷",
                    scheme: ""
                )
            }
        }
        // 仅用于 CI 截图核对：-demoFamily 时直接展示家族详情页；再加 -demoShare 则展示分享图片内容。
        .fullScreenCover(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoFamily"))) {
            if ProcessInfo.processInfo.arguments.contains("-demoShare") {
                FamilyShareCardDemo()
            } else {
                NavigationStack {
                    FamilyDetailView(family: FamilyDetailModel.demoFamily)
                }
            }
        }
        // 仅用于 CI 截图核对：-demoRank 时直接展示周榜详情页。
        .fullScreenCover(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoRank"))) {
            NavigationStack {
                RankDetailView(memberId: "demo", scheme: "", title: "周榜", tabName: "周榜")
            }
        }
        // 仅用于 CI 截图核对：-demoMedalSheet 时直接弹出分级勋章弹窗（可左右滑动）。
        .sheet(isPresented: .constant(ProcessInfo.processInfo.arguments.contains("-demoMedalSheet"))) {
            MedalDetailSheet(
                memberId: "",
                target: Self.demoMedalTarget,
                seriesName: "系列 1",
                demoLevels: Self.demoMedalLevels
            )
        }
        .task {
            prepareDemoPlayerIfNeeded()
            await MediaHub.shared.start()
        }
    }

    private func prepareDemoPlayerIfNeeded() {
        guard MediaDemo.isEnabled else { return }
        let arguments = ProcessInfo.processInfo.arguments
        let musicFlags = [
            "-demoMusic", "-demoMusicLibrary", "-demoMusicPlaylist", "-demoMusicSearch",
            "-demoNowPlaying", "-demoLyrics", "-demoMusicPlayer"
        ]
        guard musicFlags.contains(where: { arguments.contains($0) }) else { return }

        let demoPlayer = MusicPlayerStore.shared
        guard let firstTrack = MusicDemoData.tracks.first else { return }
        if demoPlayer.currentTrack == nil {
            demoPlayer.select(firstTrack, in: MusicDemoData.tracks)
        }

        if arguments.contains("-demoNowPlaying") || arguments.contains("-demoLyrics") || arguments.contains("-demoMusicPlayer") {
            let queue = MusicDemoData.recommendedPlaylists.first?.tracks ?? MusicDemoData.tracks
            let track = queue.first ?? firstTrack
            demoPlayer.select(track, in: queue)
            demoPlayer.play(track, in: queue)
            if arguments.contains("-demoLyrics") {
                let preview = min(64, max(0, demoPlayer.duration * 0.25))
                demoPlayer.seek(to: preview / max(demoPlayer.duration, 1))
                nowPlayingPage = .lyrics
                nowPlayingPageRequest = NowPlayingPageRequest(id: 1, page: .lyrics)
            } else {
                nowPlayingPage = .artwork
                nowPlayingPageRequest = nil
            }
            showNowPlaying = true
        }
    }

    private static var demoMedalTarget: MedalSheetTarget {
        MedalSheetTarget(
            medalId: "demo-medal",
            medalName: "10日见习天使",
            scheme: "",
            imageUrl: "",
            date: "2025-12-09",
            number: "NO.3"
        )
    }

    private static let demoMedalLevels: [MedalLevel] = (1...3).map { level in
        var item = MedalLevel()
        item.level = level
        item.state = level <= 2 ? 2 : 0
        item.name = "\(level * 10)日见习天使"
        item.medalId = "demo-medal"
        item.createTime = "2025-12-0\(level)"
        return item
    }

    private static var demoSkin: SkinItem {
        var skin = SkinItem()
        skin.id = "demo"
        skin.name = "10日见习天使"
        skin.seqNo = "NO.0128"
        skin.unlockedDate = "2025-12-09"
        skin.userCount = 18033
        skin.isUnlocked = true
        return skin
    }

    /// 未解锁皮肤：用于核对弹窗里的「打开」按钮。
    private static var demoSkinLocked: SkinItem {
        var skin = SkinItem()
        skin.id = "demo-locked"
        skin.name = "100日晨星天使"
        skin.seqNo = "NO.3"
        skin.unlockedDate = ""
        skin.userCount = 0
        skin.isUnlocked = false
        return skin
    }

    /// 1:1 的占位图，用来核对弹窗高度。
    private static let demoImage: UIImage = {
        let size = CGSize(width: 800, height: 800)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 80, y: 300, width: 640, height: 200))
        }
    }()
}
