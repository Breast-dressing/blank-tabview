import SwiftUI

/// 歌单 / 专辑详情页：大封面、原生播放与随机播放按钮、歌曲列表。
/// 支持在线歌单加载、喜爱歌曲、用户歌单与本地专辑。
struct MusicPlaylistDetailView: View {
    let playlist: MusicPlaylist

    @StateObject private var library = MusicLibraryStore.shared
    @State private var loadedPlaylist: MusicPlaylist?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showDeleteConfirmation = false
    @Environment(\.dismiss) private var dismiss

    private var currentPlaylist: MusicPlaylist {
        if playlist.isFavorites {
            return library.favoritePlaylist
        }
        if playlist.isUserCreated,
           let updated = library.playlist(withID: playlist.id) {
            return updated
        }
        return loadedPlaylist ?? playlist
    }

    private var tracks: [MusicTrack] {
        currentPlaylist.tracks
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                header
                content
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if currentPlaylist.isUserCreated {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            Label("删除歌单", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("歌单操作")
                }
            }
        }
        .confirmationDialog(
            "删除「\(currentPlaylist.title)」？",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                library.deletePlaylist(id: currentPlaylist.id)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只会删除歌单本身，不会删除歌曲。")
        }
        .task(id: playlist.id) {
            await loadDetailsIfNeeded()
        }
    }

    // MARK: - 头部

    private var header: some View {
        VStack(spacing: 12) {
            MusicArtwork(
                source: currentPlaylist.artworkSource,
                title: currentPlaylist.title,
                symbol: "music.note"
            )
            .frame(width: 226, height: 226)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.16), radius: 22, y: 10)
            .padding(.top, 8)

            VStack(spacing: 6) {
                Text(currentPlaylist.title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                if !currentPlaylist.creator.isEmpty {
                    Text(currentPlaylist.creator)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary.opacity(0.76))
                        .multilineTextAlignment(.center)
                }
                if let detail = currentPlaylist.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                }
                Text("\(tracks.isEmpty ? currentPlaylist.trackCount : tracks.count) 首歌曲")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
            }

            HStack(spacing: 12) {
                Button {
                    MusicPlayerStore.shared.play(tracks: tracks, shuffled: true)
                } label: {
                    Label("随机播放", systemImage: "shuffle")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(tracks.isEmpty)

                Button {
                    MusicPlayerStore.shared.play(tracks: tracks)
                } label: {
                    Label("播放", systemImage: "play.fill")
                        .frame(minWidth: 74)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(tracks.isEmpty)
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 曲目

    @ViewBuilder
    private var content: some View {
        if isLoading && tracks.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("正在加载歌单…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 16)
        } else if let errorMessage, tracks.isEmpty {
            ContentUnavailableView {
                Label("歌单加载失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("重试") {
                    Task { await loadDetails(force: true) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if tracks.isEmpty {
            ContentUnavailableView {
                Label("这个歌单还没有歌曲", systemImage: "music.note.list")
            } description: {
                Text(currentPlaylist.isFavorites
                     ? "在播放器或歌曲菜单里点红心，喜欢的歌就会出现在这里。"
                     : "在歌曲菜单里选择「添加到歌单」即可加入歌曲。")
            }
        } else {
            VStack(spacing: 0) {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                    MusicTrackRow(
                        track: track,
                        queue: tracks,
                        onRemove: currentPlaylist.isUserCreated
                            ? { library.remove(track, fromPlaylist: currentPlaylist.id) }
                            : nil
                    )
                    if index < tracks.count - 1 {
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
        }
    }

    // MARK: - 加载

    private func loadDetailsIfNeeded() async {
        guard playlist.isOnline, playlist.tracks.isEmpty else { return }
        await loadDetails(force: false)
    }

    private func loadDetails(force: Bool) async {
        guard playlist.isOnline, !isLoading else { return }
        if !force, loadedPlaylist?.id == playlist.id, !(loadedPlaylist?.tracks.isEmpty ?? true) {
            return
        }
        guard let id = playlist.onlineID else { return }
        isLoading = true
        errorMessage = nil
        do {
            let detail = try await NeteaseMusicAPI.playlistDetail(id: id)
            try Task.checkCancellation()
            loadedPlaylist = detail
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
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
