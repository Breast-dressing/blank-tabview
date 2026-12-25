import SwiftUI

enum MusicSearchScope: String, CaseIterable, Identifiable {
    case songs
    case playlists

    var id: String { rawValue }

    var title: String {
        switch self {
        case .songs: "歌曲"
        case .playlists: "歌单"
        }
    }
}

/// 在线搜索：搜索网易云歌曲与歌单；演示模式在本地演示目录中搜索，避免网络依赖。
struct MusicSearchView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var scope: MusicSearchScope = .songs
    @State private var songs: [MusicTrack] = []
    @State private var playlists: [MusicPlaylist] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var hasSearched = false
    @State private var selectedPlaylist: MusicPlaylist?

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var requestKey: String {
        "\(scope.rawValue)|\(query)"
    }

    var body: some View {
        NavigationStack {
            Group {
                if trimmedQuery.isEmpty {
                    ContentUnavailableView(
                        "搜索在线音乐",
                        systemImage: "magnifyingglass",
                        description: Text("输入歌曲、歌手或歌单名称。在线内容来自网易云音乐。")
                    )
                } else if isLoading {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在搜索…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else if let errorMessage {
                    ContentUnavailableView {
                        Label("搜索失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("重试") {
                            Task { await runSearch() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else if hasSearched && currentResultsAreEmpty {
                    ContentUnavailableView(
                        "没有找到结果",
                        systemImage: "music.note.list",
                        description: Text("换个关键词试试。")
                    )
                } else if scope == .songs {
                    songResults
                } else {
                    playlistResults
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("搜索音乐")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "歌曲、歌手或歌单"
            )
            .searchScopes($scope) {
                ForEach(MusicSearchScope.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .navigationDestination(item: $selectedPlaylist) { playlist in
                MusicPlaylistDetailView(playlist: playlist)
            }
            .task(id: requestKey) {
                await searchAfterDebounce()
            }
            .alert("播放失败", isPresented: playbackErrorBinding) {
                Button("好", role: .cancel) {
                    MusicPlayerStore.shared.clearError()
                }
            } message: {
                Text(MusicPlayerStore.shared.errorMessage ?? "")
            }
        }
    }

    private var currentResultsAreEmpty: Bool {
        scope == .songs ? songs.isEmpty : playlists.isEmpty
    }

    private var playbackErrorBinding: Binding<Bool> {
        Binding(
            get: { MusicPlayerStore.shared.errorMessage != nil },
            set: { newValue in
                if !newValue { MusicPlayerStore.shared.clearError() }
            }
        )
    }

    // MARK: - 结果

    private var songResults: some View {
        List {
            Section {
                ForEach(songs) { track in
                    MusicTrackRow(track: track, queue: songs)
                        .listRowInsets(EdgeInsets(top: 2, leading: 14, bottom: 2, trailing: 8))
                }
            } header: {
                Text("歌曲 · \(songs.count) 首")
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
    }

    private var playlistResults: some View {
        List {
            Section {
                ForEach(playlists) { playlist in
                    Button {
                        selectedPlaylist = playlist
                    } label: {
                        MusicSearchPlaylistRow(playlist: playlist)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 5, leading: 14, bottom: 5, trailing: 14))
                }
            } header: {
                Text("歌单 · \(playlists.count) 张")
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
    }

    // MARK: - 搜索

    private func searchAfterDebounce() async {
        guard !trimmedQuery.isEmpty else {
            songs = []
            playlists = []
            errorMessage = nil
            isLoading = false
            hasSearched = false
            return
        }
        do {
            try await Task.sleep(nanoseconds: 350_000_000)
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        await runSearch()
    }

    private func runSearch() async {
        let text = trimmedQuery
        guard !text.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        songs = []
        playlists = []

        if MusicDemoData.isEnabled {
            if scope == .songs {
                songs = MusicDemoData.newSongs.filter { track in
                    track.title.localizedCaseInsensitiveContains(text)
                        || track.artist.localizedCaseInsensitiveContains(text)
                        || track.album.localizedCaseInsensitiveContains(text)
                }
            } else {
                playlists = MusicDemoData.recommendedPlaylists.filter { playlist in
                    playlist.title.localizedCaseInsensitiveContains(text)
                        || playlist.creator.localizedCaseInsensitiveContains(text)
                        || (playlist.detail ?? "").localizedCaseInsensitiveContains(text)
                }
            }
            hasSearched = true
            isLoading = false
            return
        }

        do {
            if scope == .songs {
                songs = try await NeteaseMusicAPI.searchSongs(query: text)
            } else {
                playlists = try await NeteaseMusicAPI.searchPlaylists(query: text)
            }
            hasSearched = true
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        if !Task.isCancelled {
            isLoading = false
        }
    }
}

private struct MusicSearchPlaylistRow: View {
    let playlist: MusicPlaylist

    var body: some View {
        HStack(spacing: 12) {
            MusicArtwork(source: playlist.artworkSource, title: playlist.title, symbol: "music.note")
                .frame(width: 56, height: 56)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text("\(playlist.creator) · \(playlist.trackCount) 首")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}
