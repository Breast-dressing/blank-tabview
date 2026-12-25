import SwiftUI

enum MusicLibrarySegment: String, CaseIterable, Identifiable {
    case discover
    case library

    var id: String { rawValue }

    var title: String {
        switch self {
        case .discover: "发现"
        case .library: "资料库"
        }
    }
}

@MainActor
final class MusicDiscoveryModel: ObservableObject {
    @Published var playlists: [MusicPlaylist] = []
    @Published var newSongs: [MusicTrack] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    private var hasLoaded = false

    func load(force: Bool = false) async {
        guard !isLoading else { return }
        if hasLoaded && !force { return }
        isLoading = true
        errorMessage = nil

        if MusicDemoData.isEnabled {
            playlists = MusicDemoData.recommendedPlaylists
            newSongs = MusicDemoData.newSongs
            hasLoaded = true
            isLoading = false
            return
        }

        async let playlistRequest = NeteaseMusicAPI.recommendedPlaylists(limit: 12)
        async let songRequest = NeteaseMusicAPI.newSongs(limit: 8)
        var errors: [String] = []
        do {
            playlists = try await playlistRequest
        } catch is CancellationError {
            isLoading = false
            return
        } catch let error as URLError where error.code == .cancelled {
            isLoading = false
            return
        } catch {
            if Task.isCancelled {
                isLoading = false
                return
            }
            errors.append(error.localizedDescription)
        }
        do {
            newSongs = try await songRequest
        } catch is CancellationError {
            isLoading = false
            return
        } catch let error as URLError where error.code == .cancelled {
            isLoading = false
            return
        } catch {
            if Task.isCancelled {
                isLoading = false
                return
            }
            errors.append(error.localizedDescription)
        }
        if Task.isCancelled {
            isLoading = false
            return
        }
        if playlists.isEmpty && newSongs.isEmpty {
            errorMessage = errors.first ?? "在线内容暂时不可用。"
        }
        hasLoaded = true
        isLoading = false
    }
}

/// 音乐页：发现（在线推荐 / 新歌）与资料库（歌单 / 本地专辑 / 全部歌曲），
/// 底部悬浮迷你播放器，点击进入全屏播放器；搜索与歌单页使用原生导航。
struct MusicLibraryView: View {
    @StateObject private var hub = MediaHub.shared
    @StateObject private var library = MusicLibraryStore.shared
    @StateObject private var discovery = MusicDiscoveryModel()
    @State private var segment: MusicLibrarySegment = .discover
    @State private var showSearch = false
    @State private var showSources = false
    @State private var showNowPlaying = false
    @State private var nowPlayingPage: MusicNowPlayingPage = .artwork
    @State private var selectedPlaylist: MusicPlaylist?
    @State private var showNewPlaylist = false

    private var localTracks: [MusicTrack] {
        hub.audios.map(MusicTrack.local)
    }

    private var localAlbums: [MusicPlaylist] {
        var order: [String] = []
        var buckets: [String: [MusicTrack]] = [:]
        var latest: [String: Date] = [:]
        for item in hub.audios {
            let key = item.album?.isEmpty == false ? item.album! : "未分类专辑"
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(MusicTrack.local(item))
            latest[key] = max(latest[key] ?? .distantPast, item.modifiedAt ?? item.addedAt)
        }
        return order
            .sorted { (latest[$0] ?? .distantPast) > (latest[$1] ?? .distantPast) }
            .map { key in
                let tracks = buckets[key] ?? []
                return MusicPlaylist.localAlbum(
                    title: key,
                    artist: tracks.first?.artist ?? "未知艺术家",
                    tracks: tracks
                )
            }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("音乐内容", selection: $segment) {
                    ForEach(MusicLibrarySegment.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 8)

                ScrollView {
                    Group {
                        switch segment {
                        case .discover:
                            discoveryContent
                        case .library:
                            libraryContent
                        }
                    }
                    .padding(.bottom, 22)
                }
                .scrollIndicators(.hidden)
                .refreshable {
                    if segment == .discover {
                        await discovery.load(force: true)
                    }
                }
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("音乐")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbarTitleLeading()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSearch = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("搜索在线音乐")
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showNewPlaylist = true
                        } label: {
                            Label("新建歌单", systemImage: "plus")
                        }
                        Button {
                            Task { await discovery.load(force: true) }
                        } label: {
                            Label("刷新在线内容", systemImage: "arrow.clockwise")
                        }
                        Divider()
                        Button {
                            showSources = true
                        } label: {
                            Label("媒体源管理", systemImage: "externaldrive")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("更多音乐操作")
                }
            }
            .navigationDestination(item: $selectedPlaylist) { playlist in
                MusicPlaylistDetailView(playlist: playlist)
            }
            .sheet(isPresented: $showSearch) {
                MusicSearchView()
            }
            .sheet(isPresented: $showSources) {
                MediaSourcesView()
            }
            .sheet(isPresented: $showNewPlaylist) {
                NewMusicPlaylistSheet { name in
                    if let created = library.createPlaylist(named: name) {
                        segment = .library
                        _ = created
                    }
                }
            }
            .sheet(isPresented: $showNowPlaying) {
                MusicNowPlayingView(initialPage: nowPlayingPage)
                    .preferredColorScheme(.dark)
            }
            .task {
                await hub.start()
                await discovery.load()
                prepareDemoLaunchIfNeeded()
            }
        }
        .overlay {
            MusicPlaybackErrorAlert(enabled: !showNowPlaying && !showSearch)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MusicMiniPlayer {
                nowPlayingPage = .artwork
                showNowPlaying = true
            }
        }
    }

    // MARK: - 发现

    @ViewBuilder
    private var discoveryContent: some View {
        if discovery.playlists.isEmpty && discovery.newSongs.isEmpty {
            if discovery.isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在加载在线音乐…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 80)
            } else if let error = discovery.errorMessage {
                ContentUnavailableView {
                    Label("在线内容暂时不可用", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("重试") {
                        Task { await discovery.load(force: true) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 24)
            } else {
                ContentUnavailableView("暂时没有推荐内容", systemImage: "music.note.list")
                    .padding(.top, 40)
            }
        } else {
            VStack(alignment: .leading, spacing: 22) {
                if !discovery.playlists.isEmpty {
                    featuredPlaylists
                }
                if discovery.playlists.count > 2 {
                    playlistRow
                }
                if !discovery.newSongs.isEmpty {
                    newSongSection
                }
                Text(
                    MusicDemoData.isEnabled
                        ? "演示内容 · NeoMusic 风格音乐体验"
                        : "在线内容来自网易云音乐 · 无需登录即可浏览与试听免费曲目"
                )
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 20)
            }
            .padding(.top, 8)
        }
    }

    private var featuredPlaylists: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 14) {
                ForEach(discovery.playlists.prefix(5)) { playlist in
                    Button {
                        selectedPlaylist = playlist
                    } label: {
                        MusicFeatureCard(playlist: playlist)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("打开歌单 \(playlist.title)")
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private var playlistRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            MediaSectionTitle(title: "推荐歌单", subtitle: "来自在线音乐")
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(Array(discovery.playlists.dropFirst(2))) { playlist in
                        Button {
                            selectedPlaylist = playlist
                        } label: {
                            MusicPlaylistCard(playlist: playlist)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("打开歌单 \(playlist.title)")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private var newSongSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            MediaSectionTitle(title: "新歌速递", trailing: "\(discovery.newSongs.count) 首")
                .padding(.horizontal, 20)
            VStack(spacing: 0) {
                ForEach(Array(discovery.newSongs.prefix(6).enumerated()), id: \.element.id) { index, track in
                    MusicTrackRow(track: track, queue: discovery.newSongs)
                    if index < min(discovery.newSongs.count, 6) - 1 {
                        Divider()
                            .padding(.leading, 62)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
            .padding(.horizontal, 16)
        }
    }

    // MARK: - 资料库

    @ViewBuilder
    private var libraryContent: some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            playlistSection

            if !localAlbums.isEmpty {
                localAlbumSection
            }

            if localTracks.isEmpty {
                ContentUnavailableView {
                    Label("还没有本地音乐", systemImage: "music.note.list")
                } description: {
                    Text("连接 WebDAV 网盘、NAS 或通过系统文件夹添加音乐目录，App 会自动扫描音频并读取标题、艺人、专辑与封面。")
                } actions: {
                    Button("连接网盘 / NAS") {
                        showSources = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 12)
            } else {
                localTrackSection
            }
        }
        .padding(.top, 8)
    }

    private var playlistSection: some View {
        let playlists = library.libraryPlaylists
        return VStack(alignment: .leading, spacing: 12) {
            MediaSectionTitle(title: "歌单", subtitle: "喜爱歌曲与我创建的歌单", trailing: "\(playlists.count) 张")
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(playlists) { playlist in
                        Button {
                            selectedPlaylist = playlist.isFavorites
                                ? library.favoritePlaylist
                                : (library.playlist(withID: playlist.id) ?? playlist)
                        } label: {
                            MusicPlaylistCard(playlist: playlist)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("打开歌单 \(playlist.title)")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private var localAlbumSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            MediaSectionTitle(title: "本地专辑", subtitle: "来自你的音乐库")
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(localAlbums) { album in
                        Button {
                            selectedPlaylist = album
                        } label: {
                            MusicPlaylistCard(playlist: album)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("打开专辑 \(album.title)")
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private var localTrackSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            MediaSectionTitle(title: "全部歌曲", trailing: "\(localTracks.count) 首")
                .padding(.horizontal, 20)
            VStack(spacing: 0) {
                ForEach(Array(localTracks.enumerated()), id: \.element.id) { index, track in
                    MusicTrackRow(track: track, queue: localTracks)
                    if index < localTracks.count - 1 {
                        Divider()
                            .padding(.leading, 62)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
            .padding(.horizontal, 16)
        }
    }

    // MARK: - 启动与演示

    private func prepareDemoLaunchIfNeeded() {
        guard MediaDemo.isEnabled else { return }
        let arguments = ProcessInfo.processInfo.arguments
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
            } else {
                nowPlayingPage = .artwork
            }
            showNowPlaying = true
        }

        if arguments.contains("-demoMusicLibrary") {
            segment = .library
        }
        if arguments.contains("-demoMusicPlaylist") {
            selectedPlaylist = MusicDemoData.recommendedPlaylists.first
        }
        if arguments.contains("-demoMusicSearch") {
            showSearch = true
        }
    }
}

private struct NewMusicPlaylistSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    let onCreate: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("歌单名称", text: $name)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.done)
                        .onSubmit(create)
                } footer: {
                    Text("歌单创建后会出现在「资料库 · 歌单」中，可从歌曲菜单添加曲目。")
                }
            }
            .navigationTitle("新建歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("创建", action: create)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onCreate(trimmed)
        dismiss()
    }
}
