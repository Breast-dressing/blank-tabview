import SwiftUI

enum MusicNowPlayingPage: Hashable {
    case artwork
    case lyrics
}

/// 全屏播放器（暗色、封面模糊背景）与逐行歌词页，两者共用同一播放状态。
struct MusicNowPlayingView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var player = MusicPlayerStore.shared
    @StateObject private var library = MusicLibraryStore.shared

    @State private var page: MusicNowPlayingPage
    @State private var showQueue = false
    @State private var lyrics: MusicLyrics = .empty
    @State private var lyricsLoading = false
    @State private var lyricsError: String?
    @State private var loadedLyricsTrackID: String?
    @State private var lyricsGeneration = 0

    init(initialPage: MusicNowPlayingPage = .artwork) {
        _page = State(initialValue: initialPage)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                backdrop(width: proxy.size.width, height: proxy.size.height)

                VStack(spacing: 0) {
                    topBar
                    if let track = player.currentTrack {
                        if page == .artwork {
                            artworkPage(track: track, proxy: proxy)
                        } else {
                            lyricsPage(track: track)
                        }
                    } else {
                        ContentUnavailableView(
                            "还没有正在播放的歌曲",
                            systemImage: "music.note",
                            description: Text("在音乐页选择一首歌开始播放。")
                        )
                        .foregroundStyle(.white)
                        Spacer()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .preferredColorScheme(.dark)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.black)
        .task(id: lyricsTaskKey) {
            await loadLyricsIfNeeded()
        }
        .alert("播放失败", isPresented: playbackErrorBinding) {
            Button("好", role: .cancel) {
                player.clearError()
            }
        } message: {
            Text(player.errorMessage ?? "")
        }
        .sheet(isPresented: $showQueue) {
            MusicQueueView()
                .preferredColorScheme(.dark)
        }
    }

    private var playbackErrorBinding: Binding<Bool> {
        Binding(
            get: { player.errorMessage != nil },
            set: { newValue in
                if !newValue { player.clearError() }
            }
        )
    }

    private var lyricsTaskKey: String {
        "\(player.currentTrack?.id ?? "none")|\(page == .lyrics)"
    }

    // MARK: - 背景与顶栏

    private func backdrop(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Color.black
            if let track = player.currentTrack {
                MusicArtwork(
                    source: track.artworkSource,
                    title: track.title,
                    symbol: "music.note",
                    contentMode: .fill
                )
                .frame(width: width * 1.24, height: height * 1.24)
                .clipped()
                .blur(radius: 58)
                .opacity(0.88)
            }
            LinearGradient(
                colors: [.black.opacity(0.32), .black.opacity(0.58), .black.opacity(0.72)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(width: width, height: height)
        .clipped()
        .ignoresSafeArea()
    }

    private var topBar: some View {
        HStack {
            Button {
                if page == .lyrics {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        page = .artwork
                    }
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: page == .lyrics ? "chevron.left" : "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(page == .lyrics ? "返回封面" : "关闭播放器")

            Spacer()

            if page == .lyrics {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭播放器")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    // MARK: - 封面页

    private func artworkPage(track: MusicTrack, proxy: GeometryProxy) -> some View {
        let artSize = min(proxy.size.width - 52, 338)
        return VStack(spacing: 0) {
            Spacer(minLength: 4)

            MusicArtwork(
                source: track.artworkSource,
                title: track.title,
                symbol: "music.note"
            )
            .frame(width: artSize, height: artSize)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .shadow(color: .black.opacity(0.40), radius: 28, y: 16)
            .overlay {
                if player.isLoading {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                        .padding(22)
                        .background(.black.opacity(0.35), in: Circle())
                }
            }

            Spacer(minLength: 20)

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(track.title)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(track.artist)
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)

                Button {
                    library.toggleFavorite(track)
                } label: {
                    Image(systemName: library.isFavorite(track) ? "star.fill" : "star")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(library.isFavorite(track) ? Color.yellow : Color.white.opacity(0.9))
                        .frame(width: 36, height: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(library.isFavorite(track) ? "取消喜爱" : "添加到喜爱歌曲")

                Menu {
                    Button {
                        player.playNext(track)
                    } label: {
                        Label("下一首播放", systemImage: "text.insert")
                    }
                    Button {
                        library.toggleFavorite(track)
                    } label: {
                        Label(library.isFavorite(track) ? "取消喜爱" : "添加到喜爱歌曲", systemImage: "heart")
                    }
                    if !library.playlists.isEmpty {
                        Menu {
                            ForEach(library.playlists) { playlist in
                                Button {
                                    library.add(track, toPlaylist: playlist.id)
                                } label: {
                                    Label(playlist.title, systemImage: "music.note.list")
                                }
                            }
                        } label: {
                            Label("添加到歌单", systemImage: "text.badge.plus")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 34, height: 42)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("更多歌曲操作")
            }

            progressSection
                .padding(.top, 18)

            transportSection
                .padding(.top, 8)

            volumeSection
                .padding(.top, 14)

            bottomBar
                .padding(.top, 14)
                .padding(.bottom, 16)
        }
        .padding(.horizontal, 24)
    }

    private var progressSection: some View {
        VStack(spacing: 5) {
            Slider(
                value: Binding(
                    get: { player.progress },
                    set: { player.seek(to: $0) }
                ),
                in: 0...1
            )
            .tint(.white)
            .accessibilityLabel("播放进度")

            HStack(spacing: 8) {
                Text(MediaFormat.duration(player.currentTime))
                Spacer(minLength: 6)
                if let quality = player.qualityLabel, !quality.isEmpty {
                    Label(quality, systemImage: "waveform")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.82))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.12), in: Capsule())
                }
                Spacer(minLength: 6)
                Text("-" + MediaFormat.duration(player.remainingTime))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.66))
        }
    }

    private var transportSection: some View {
        HStack(spacing: 46) {
            Button {
                player.previous()
            } label: {
                Image(systemName: "backward.fill")
                    .font(.system(size: 29, weight: .semibold))
                    .frame(width: 52, height: 60)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("上一首")

            Button {
                player.togglePlayback()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 38, weight: .bold))
                    .frame(width: 68, height: 68)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

            Button {
                player.next()
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 29, weight: .semibold))
                    .frame(width: 52, height: 60)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("下一首")
        }
        .foregroundStyle(.white)
    }

    private var volumeSection: some View {
        HStack(spacing: 10) {
            Image(systemName: player.volume <= 0.01 ? "speaker.slash.fill" : "speaker.fill")
                .font(.system(size: 12))
            Slider(value: $player.volume, in: 0...1)
                .tint(.white)
                .accessibilityLabel("音量")
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 12))
        }
        .foregroundStyle(.white.opacity(0.66))
    }

    private var bottomBar: some View {
        HStack {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    page = .lyrics
                }
            } label: {
                Image(systemName: "quote.bubble")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("显示歌词")

            Spacer()

            Button {
                player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(player.isShuffled ? Color.white : Color.white.opacity(0.45))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isShuffled ? "关闭随机播放" : "开启随机播放")

            Spacer()

            Button {
                player.cycleRepeatMode()
            } label: {
                Image(systemName: player.repeatMode.symbol)
                    .foregroundStyle(player.repeatMode.isActive ? Color.white : Color.white.opacity(0.45))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切换循环模式")

            Spacer()

            Button {
                showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放队列")
        }
        .font(.system(size: 19, weight: .medium))
        .foregroundStyle(.white.opacity(0.78))
    }

    // MARK: - 歌词页

    private func lyricsPage(track: MusicTrack) -> some View {
        VStack(spacing: 0) {
            lyricsHeader(track: track)
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 10)

            if lyricsLoading {
                Spacer()
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(.white)
                    Text("正在加载歌词…")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
            } else if let lyricsError {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 32))
                        .foregroundStyle(.white.opacity(0.5))
                    Text("歌词加载失败")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(lyricsError)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await loadLyrics(force: true) }
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
                .padding(.horizontal, 30)
                Spacer()
            } else if lyrics.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 32))
                        .foregroundStyle(.white.opacity(0.5))
                    Text("暂无歌词")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(track.isLocal ? "可以在音频同目录放入同名 .lrc 文件。" : "这首歌暂时没有可显示的歌词。")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 30)
                Spacer()
            } else {
                lyricsBody
            }
        }
    }

    private func lyricsHeader(track: MusicTrack) -> some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    page = .artwork
                }
            } label: {
                MusicArtwork(source: track.artworkSource, title: track.title, symbol: "music.note")
                    .frame(width: 50, height: 50)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回封面")

            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.62))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)

            Button {
                library.toggleFavorite(track)
            } label: {
                Image(systemName: library.isFavorite(track) ? "star.fill" : "star")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(library.isFavorite(track) ? Color.yellow : Color.white.opacity(0.9))
                    .frame(width: 38, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(library.isFavorite(track) ? "取消喜爱" : "添加到喜爱歌曲")

            Menu {
                Button {
                    player.playNext(track)
                } label: {
                    Label("下一首播放", systemImage: "text.insert")
                }
                if !library.playlists.isEmpty {
                    Menu {
                        ForEach(library.playlists) { playlist in
                            Button {
                                library.add(track, toPlaylist: playlist.id)
                            } label: {
                                Label(playlist.title, systemImage: "music.note.list")
                            }
                        }
                    } label: {
                        Label("添加到歌单", systemImage: "text.badge.plus")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 34, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多歌曲操作")
        }
    }

    private var lyricsBody: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { index, line in
                        let active = lyrics.isTimed && currentLineIndex == index
                        VStack(alignment: .leading, spacing: 6) {
                            Text(line.text.isEmpty ? " " : line.text)
                                .font(.system(
                                    size: active ? 34 : 27,
                                    weight: active ? .bold : .semibold
                                ))
                                .foregroundStyle(.white.opacity(active ? 1.0 : (lyrics.isTimed ? 0.32 : 0.82)))
                                .blur(radius: lyrics.isTimed && !active ? 1.3 : 0)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                            if active, let translation = line.translation, !translation.isEmpty {
                                Text(translation)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.68))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(index)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 22)
                .padding(.bottom, 80)
            }
            .scrollIndicators(.hidden)
            .onAppear {
                scrollToCurrentLine(reader, animated: false)
            }
            .onChange(of: currentLineIndex) { _, index in
                guard let index else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    reader.scrollTo(index, anchor: .center)
                }
            }
        }
    }

    private var currentLineIndex: Int? {
        lyrics.lineIndex(at: player.currentTime)
    }

    private func scrollToCurrentLine(_ reader: ScrollViewProxy, animated: Bool) {
        guard let index = currentLineIndex else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.35)) {
                reader.scrollTo(index, anchor: .center)
            }
        } else {
            reader.scrollTo(index, anchor: .center)
        }
    }

    // MARK: - 歌词加载

    private func loadLyricsIfNeeded() async {
        guard page == .lyrics, player.currentTrack != nil else { return }
        await loadLyrics(force: false)
    }

    private func loadLyrics(force: Bool) async {
        guard let track = player.currentTrack else {
            lyrics = .empty
            return
        }
        if loadedLyricsTrackID != track.id {
            loadedLyricsTrackID = track.id
            lyrics = .empty
            lyricsError = nil
        }
        if !force, !lyrics.isEmpty { return }
        lyricsGeneration += 1
        let generation = lyricsGeneration
        lyricsLoading = true
        lyricsError = nil
        lyrics = .empty
        do {
            let loaded = try await MusicLyricsService.load(for: track)
            guard generation == lyricsGeneration,
                  !Task.isCancelled,
                  player.currentTrack?.id == track.id else {
                return
            }
            lyrics = loaded
        } catch is CancellationError {
            if generation == lyricsGeneration {
                lyricsLoading = false
            }
            return
        } catch let error as URLError where error.code == .cancelled {
            if generation == lyricsGeneration {
                lyricsLoading = false
            }
            return
        } catch {
            if Task.isCancelled {
                if generation == lyricsGeneration {
                    lyricsLoading = false
                }
                return
            }
            guard generation == lyricsGeneration,
                  player.currentTrack?.id == track.id else {
                return
            }
            lyricsError = error.localizedDescription
        }
        if generation == lyricsGeneration {
            lyricsLoading = false
        }
    }
}

/// 播放队列页（原生列表），可点选任意曲目切换。
struct MusicQueueView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var player = MusicPlayerStore.shared

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(player.queue.enumerated()), id: \.offset) { index, track in
                    Button {
                        player.play(track, in: player.queue)
                    } label: {
                        HStack(spacing: 12) {
                            MusicArtwork(source: track.artworkSource, title: track.title, symbol: "music.note")
                                .frame(width: 46, height: 46)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.title)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(track.artist)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            if player.currentTrack?.id == track.id {
                                Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                                    .foregroundStyle(.white)
                                    .padding(7)
                                    .background(.black.opacity(0.45), in: Circle())
                            }
                            Text(MediaFormat.duration(track.duration))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color(uiColor: .secondarySystemGroupedBackground))
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("播放队列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
