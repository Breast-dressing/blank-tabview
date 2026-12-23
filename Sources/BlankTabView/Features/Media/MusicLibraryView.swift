import SwiftUI

/// 音乐页：最近添加的专辑、全部歌曲、底部迷你播放器与正在播放页。
struct MusicLibraryView: View {
    @StateObject private var hub = MediaHub.shared
    @StateObject private var playback = MediaPlaybackController.shared
    @State private var showSources = false
    @State private var showNowPlaying = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if hub.audios.isEmpty {
                    MediaEmptyState(
                        icon: "music.note.list",
                        title: "还没有音乐",
                        message: "连接 WebDAV 网盘、NAS 或通过系统文件夹添加音乐目录，App 会自动扫描音频并读取标题、艺人、专辑与封面。",
                        actionTitle: "连接网盘 / NAS",
                        action: { showSources = true }
                    )
                } else {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        if !albums.isEmpty { albumRow }
                        allSongs
                    }
                    .padding(.vertical, 8)
                }
            }
            .scrollIndicators(.hidden)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let item = playback.currentItem {
                    MusicMiniPlayer(item: item) {
                        showNowPlaying = true
                    }
                }
            }
            .navigationTitle("音乐")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSources = true
                    } label: {
                        Image(systemName: "externaldrive")
                    }
                    .accessibilityLabel("媒体源")
                }
            }
            .sheet(isPresented: $showSources) {
                MediaSourcesView()
            }
            .sheet(isPresented: $showNowPlaying) {
                NowPlayingView()
            }
            .task {
                await hub.start()
                guard hub.isDemoMode, playback.currentItem == nil, let first = hub.audios.first else { return }
                playback.select(first)
                if ProcessInfo.processInfo.arguments.contains("-demoNowPlaying") {
                    showNowPlaying = true
                }
            }
        }
    }

    // MARK: - 专辑

    private var albums: [AlbumGroup] {
        var order: [String] = []
        var buckets: [String: [MediaItem]] = [:]
        for item in hub.audios {
            let key = (item.album?.isEmpty == false ? item.album : "未分类") ?? "未分类"
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(item)
        }
        return order.map { key in
            let items = buckets[key] ?? []
            return AlbumGroup(
                id: key,
                title: key,
                artist: items.first?.displayArtist ?? "未知艺术家",
                artwork: items.first?.primaryImageSource,
                items: items
            )
        }
    }

    private var albumRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            MediaSectionTitle(title: "最近添加", subtitle: "来自你的音乐库")
                .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(albums) { album in
                        Button {
                            if let first = album.items.first {
                                playback.play(first)
                            }
                        } label: {
                            AlbumCard(album: album)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - 全部歌曲

    private var allSongs: some View {
        VStack(alignment: .leading, spacing: 10) {
            MediaSectionTitle(title: "全部歌曲", trailing: "\(hub.audios.count) 首")
                .padding(.horizontal, 20)
            VStack(spacing: 2) {
                ForEach(hub.audios) { item in
                    Button {
                        playback.play(item)
                    } label: {
                        MusicTrackRow(
                            item: item,
                            isCurrent: playback.currentItem?.id == item.id,
                            isPlaying: playback.isPlaying
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
            .padding(.horizontal, 16)
        }
    }
}

private struct AlbumGroup: Identifiable {
    let id: String
    let title: String
    let artist: String
    let artwork: MediaImageSource?
    let items: [MediaItem]
}

private struct AlbumCard: View {
    let album: AlbumGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            MediaThumbnail(source: album.artwork, symbol: "music.note", contentMode: .fill)
                .frame(width: 150, height: 150)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(album.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(album.artist)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 150, alignment: .leading)
    }
}

private struct MusicTrackRow: View {
    let item: MediaItem
    let isCurrent: Bool
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                MediaThumbnail(source: item.primaryImageSource, symbol: "music.note", contentMode: .fill)
                    .frame(width: 46, height: 46)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                if isCurrent {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(.black.opacity(0.55), in: Circle())
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayTitle)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                Text([item.artist, item.album].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(MediaFormat.duration(item.duration))
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

/// 底部迷你播放器。
private struct MusicMiniPlayer: View {
    let item: MediaItem
    let onOpen: () -> Void
    @StateObject private var playback = MediaPlaybackController.shared

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onOpen) {
                HStack(spacing: 10) {
                    MediaThumbnail(source: item.primaryImageSource, symbol: "music.note", contentMode: .fill)
                        .frame(width: 42, height: 42)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.displayTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(item.displayArtist)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                playback.toggle()
            } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.isPlaying ? "暂停" : "播放")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.regularMaterial)
        .overlay(alignment: .top) {
            GeometryReader { proxy in
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(0, proxy.size.width * playback.progress), height: 2)
            }
            .frame(height: 2)
        }
    }
}

// MARK: - 正在播放

struct NowPlayingView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var playback = MediaPlaybackController.shared

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let item = playback.currentItem {
                    Spacer(minLength: 20)
                    MediaThumbnail(source: item.primaryImageSource, symbol: "music.note", contentMode: .fill)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 320)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .padding(.horizontal, 24)

                    VStack(spacing: 6) {
                        Text(item.displayTitle)
                            .font(.title2.weight(.bold))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                        Text(item.displayArtist + (item.album?.isEmpty == false ? " · \(item.album ?? "")" : ""))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.top, 22)
                    .padding(.horizontal, 24)

                    Spacer(minLength: 16)

                    VStack(spacing: 4) {
                        Slider(
                            value: Binding(
                                get: { playback.progress },
                                set: { playback.seek(to: $0) }
                            ),
                            in: 0...1
                        )
                        .tint(.primary)
                        HStack {
                            Text(MediaFormat.duration(playback.currentTime))
                            Spacer()
                            Text(MediaFormat.duration(playback.duration))
                        }
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 30)

                    HStack(spacing: 42) {
                        Button {
                            playback.skip(by: -15)
                        } label: {
                            Image(systemName: "gobackward.15")
                                .font(.system(size: 24, weight: .medium))
                        }
                        .buttonStyle(.plain)

                        Button {
                            playback.toggle()
                        } label: {
                            Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(.primary)
                                .frame(width: 68, height: 68)
                                .background(Color(uiColor: .secondarySystemGroupedBackground), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(playback.isPlaying ? "暂停" : "播放")

                        Button {
                            playback.skip(by: 15)
                        } label: {
                            Image(systemName: "goforward.15")
                                .font(.system(size: 24, weight: .medium))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 22)
                    .padding(.bottom, 34)
                } else {
                    Spacer()
                    Text("还没有正在播放的歌曲")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("正在播放")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}
