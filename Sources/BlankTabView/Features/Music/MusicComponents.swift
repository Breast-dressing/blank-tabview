import SwiftUI

/// 专辑 / 歌单封面：有来源时使用统一 MediaThumbnail 加载（支持本地资源、本地文件与远程 URL），
/// 没有封面时给出稳定的渐变占位。
struct MusicArtwork: View {
    let source: MediaImageSource?
    let title: String
    var symbol: String = "music.note"
    var contentMode: ContentMode = .fill

    var body: some View {
        if source != nil {
            MediaThumbnail(source: source, symbol: symbol, contentMode: contentMode)
        } else {
            MusicArtworkPlaceholder(title: title, symbol: symbol)
        }
    }
}

struct MusicArtworkPlaceholder: View {
    let title: String
    var symbol: String = "music.note"

    private var palette: [Color] {
        let palettes: [[Color]] = [
            [Color(red: 0.36, green: 0.22, blue: 0.58), Color(red: 0.95, green: 0.38, blue: 0.59)],
            [Color(red: 0.12, green: 0.38, blue: 0.58), Color(red: 0.18, green: 0.75, blue: 0.71)],
            [Color(red: 0.47, green: 0.26, blue: 0.16), Color(red: 0.94, green: 0.63, blue: 0.31)],
            [Color(red: 0.14, green: 0.37, blue: 0.29), Color(red: 0.36, green: 0.75, blue: 0.52)],
            [Color(red: 0.23, green: 0.28, blue: 0.50), Color(red: 0.66, green: 0.42, blue: 0.76)]
        ]
        let value = title.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        return palettes[abs(value) % palettes.count]
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle()
                .fill(.white.opacity(0.10))
                .frame(width: 170, height: 170)
                .blur(radius: 2)
                .offset(x: 70, y: -60)
            Image(systemName: symbol)
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
        }
    }
}

struct MusicFeatureCard: View {
    let playlist: MusicPlaylist
    var width: CGFloat = 252
    var height: CGFloat = 300

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            MusicArtwork(
                source: playlist.artworkSource,
                title: playlist.title,
                symbol: "music.note",
                contentMode: .fill
            )
            .frame(width: width, height: height)
            .clipped()

            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.18), location: 0.0),
                    .init(color: .clear, location: 0.22),
                    .init(color: .black.opacity(0.22), location: 0.46),
                    .init(color: .black.opacity(0.66), location: 0.68),
                    .init(color: .black.opacity(0.94), location: 0.88),
                    .init(color: .black.opacity(0.96), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 8) {
                Text(playlist.title)
                    .font(.system(size: 25, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(playlist.creator)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                if let detail = playlist.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(2)
                }
            }
            .padding(18)
            .frame(width: width, alignment: .leading)
            .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Text("在线精选")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.86))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.black.opacity(0.24), in: Capsule())
                .padding(14)
        }
        .accessibilityElement(children: .combine)
    }
}

struct MusicPlaylistCard: View {
    let playlist: MusicPlaylist
    var width: CGFloat = 150

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            MusicArtwork(source: playlist.artworkSource, title: playlist.title, symbol: "music.note")
                .frame(width: width, height: width)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    if playlist.isFavorites {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(8)
                            .background(.black.opacity(0.32), in: Circle())
                            .padding(8)
                    }
                }
            Text(playlist.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(playlist.creator.isEmpty ? "\(playlist.trackCount) 首" : playlist.creator)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 歌曲行：点击区域与右侧原生菜单分开，避免嵌套按钮。
struct MusicTrackRow: View {
    let track: MusicTrack
    var queue: [MusicTrack]
    var onRemove: (() -> Void)? = nil

    @ObservedObject private var library = MusicLibraryStore.shared

    var body: some View {
        HStack(spacing: 6) {
            Button {
                MusicPlayerStore.shared.play(track, in: queue.isEmpty ? [track] : queue)
            } label: {
                HStack(spacing: 12) {
                    MusicArtwork(source: track.artworkSource, title: track.title, symbol: "music.note")
                        .frame(width: 50, height: 50)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Text(track.artist)
                            if !track.isLocal {
                                Text("·")
                                Text(track.accessLabel)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(MediaFormat.duration(track.duration))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放 \(track.title)，\(track.artist)")

            Menu {
                Button {
                    MusicPlayerStore.shared.play(track, in: queue.isEmpty ? [track] : queue)
                } label: {
                    Label("立即播放", systemImage: "play.fill")
                }
                Button {
                    MusicPlayerStore.shared.playNext(track)
                } label: {
                    Label("下一首播放", systemImage: "text.insert")
                }
                Button {
                    library.toggleFavorite(track)
                } label: {
                    Label(library.isFavorite(track) ? "取消喜爱" : "添加到喜爱歌曲", systemImage: library.isFavorite(track) ? "heart.slash" : "heart")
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
                if let onRemove {
                    Divider()
                    Button(role: .destructive, action: onRemove) {
                        Label("从歌单移除", systemImage: "minus.circle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 38, height: 46)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("歌曲操作")
        }
        .padding(.vertical, 5)
    }
}

/// 独立监听播放器错误的轻量展示器，避免根页面和搜索页为了弹出 alert 而每秒重绘整页。
struct MusicPlaybackErrorAlert: View {
    var enabled = true
    @ObservedObject private var player = MusicPlayerStore.shared

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .alert("播放失败", isPresented: binding) {
                Button("好", role: .cancel) {
                    player.clearError()
                }
            } message: {
                Text(player.errorMessage ?? "")
            }
    }

    private var binding: Binding<Bool> {
        Binding(
            get: { enabled && player.errorMessage != nil },
            set: { newValue in
                if !newValue { player.clearError() }
            }
        )
    }
}
