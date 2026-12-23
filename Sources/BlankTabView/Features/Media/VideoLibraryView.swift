import AVKit
import SwiftUI

/// 视频页：影视应用首页（主推大图 + 最近添加横排 + 全部影片列表）。
struct VideoLibraryView: View {
    @StateObject private var hub = MediaHub.shared
    @State private var selected: MediaItem?
    @State private var showSources = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if hub.videos.isEmpty {
                    MediaEmptyState(
                        icon: "film.stack",
                        title: "还没有视频",
                        message: "连接群晖、威联通、Nextcloud、AList 等 WebDAV 服务，或通过系统「文件」添加 NAS 共享与网盘文件夹，App 会自动扫描视频并匹配海报、简介与评分。",
                        actionTitle: "连接网盘 / NAS",
                        action: { showSources = true }
                    )
                } else {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        if let featured = hub.videos.first {
                            featuredCard(featured)
                        }
                        recentRow
                        allRow
                        if !hub.metadataStatus.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(hub.metadataStatus)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 20)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .scrollIndicators(.hidden)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("视频")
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
            .navigationDestination(item: $selected) { item in
                VideoDetailView(item: item)
            }
            .sheet(isPresented: $showSources) {
                MediaSourcesView()
            }
            .task {
                await hub.start()
                if hub.isDemoMode, selected == nil,
                   ProcessInfo.processInfo.arguments.contains("-demoVideoDetail") {
                    selected = hub.videos.first
                }
            }
        }
    }

    // MARK: - 主推

    private func featuredCard(_ item: MediaItem) -> some View {
        Button {
            selected = item
        } label: {
            ZStack(alignment: .bottomLeading) {
                MediaThumbnail(source: item.backdropImageSource, symbol: "film", contentMode: .fill)
                    .frame(height: 232)
                    .frame(maxWidth: .infinity)
                    .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.85)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        if let rating = item.ratingText {
                            MediaRatingBadge(rating: rating)
                        }
                        if let year = item.year {
                            Text(year)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        if let genre = item.genres.first {
                            Text(genre)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    Text(item.displayTitle)
                        .font(.title.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let overview = item.overview, !overview.isEmpty {
                        Text(overview)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(18)
            }
            .frame(height: 232)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Image(systemName: "play.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(.black.opacity(0.45), in: Circle())
                    .padding(14)
            }
            .padding(.horizontal, 20)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 最近添加

    private var recentRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            MediaSectionTitle(title: "最近添加", subtitle: "从你的 NAS 与网盘自动发现")
                .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(hub.videos) { item in
                        Button {
                            selected = item
                        } label: {
                            VideoPosterCard(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - 全部

    private var allRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            MediaSectionTitle(title: "全部视频", trailing: "\(hub.videos.count) 部")
                .padding(.horizontal, 20)

            VStack(spacing: 10) {
                ForEach(hub.videos) { item in
                    Button {
                        selected = item
                    } label: {
                        VideoRow(item: item)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
        }
    }
}

private struct VideoPosterCard: View {
    let item: MediaItem

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .topTrailing) {
                MediaThumbnail(source: item.primaryImageSource, symbol: "film", contentMode: .fill)
                    .frame(width: 132, height: 198)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                if let rating = item.ratingText {
                    MediaRatingBadge(rating: rating)
                        .padding(8)
                }
            }
            Text(item.displayTitle)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(item.subtitle ?? item.genres.prefix(2).joined(separator: " · "))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 132, alignment: .leading)
    }
}

private struct VideoRow: View {
    let item: MediaItem

    var body: some View {
        HStack(spacing: 12) {
            MediaThumbnail(source: item.primaryImageSource, symbol: "film", contentMode: .fill)
                .frame(width: 58, height: 86)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.displayTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    if let rating = item.ratingText {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                        Text(rating)
                            .font(.caption)
                            .monospacedDigit()
                    }
                    if let year = item.year {
                        Text("·")
                        Text(year)
                    }
                    if let genre = item.genres.first {
                        Text("·")
                        Text(genre)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let overview = item.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
    }
}

// MARK: - 影视详情

struct VideoDetailView: View {
    let item: MediaItem
    @StateObject private var hub = MediaHub.shared
    @State private var player: AVPlayer?
    @State private var showPlayer = false
    @State private var showDemoAlert = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                artwork
                titleBlock
                actionBlock
                Text(item.overview ?? "暂无简介")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                fileInfo
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(item.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $showPlayer) {
            VideoPlayerScreen(player: player)
        }
        .sheet(isPresented: $showSources) {
            MediaSourcesView()
        }
        .alert("演示模式", isPresented: $showDemoAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text("这张截图使用的是内置演示数据，没有包含真实视频文件。连接真实媒体源后即可播放。")
        }
    }

    private var artwork: some View {
        ZStack(alignment: .center) {
            MediaThumbnail(source: item.backdropImageSource, symbol: "film", contentMode: .fill)
                .frame(height: 220)
                .frame(maxWidth: .infinity)
                .clipped()
            LinearGradient(
                colors: [.black.opacity(0.1), .black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )
            Button {
                startPlayback()
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.4), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放")
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.displayTitle)
                .font(.title.weight(.bold))
            HStack(spacing: 8) {
                if let rating = item.ratingText {
                    MediaRatingBadge(rating: rating)
                }
                if let year = item.year {
                    Text(year)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                if let runtime = runtimeText {
                    Text(runtime)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let showTitle = item.showTitle,
                   let season = item.season,
                   let episode = item.episode {
                    Text("\(showTitle) · 第\(season)季 第\(episode)集")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if !item.genres.isEmpty {
                Text(item.genres.joined(separator: " · "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var runtimeText: String? {
        guard let duration = item.duration, duration > 0 else { return nil }
        let minutes = Int(duration / 60)
        return MediaFormat.runtime(minutesText: "\(minutes)")
    }

    private var actionBlock: some View {
        HStack(spacing: 12) {
            Button {
                startPlayback()
            } label: {
                Label("播放", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Button {
                selectedForSources()
            } label: {
                Label("媒体源", systemImage: "externaldrive")
                    .font(.subheadline.weight(.medium))
                    .padding(.vertical, 12)
                    .padding(.horizontal, 14)
            }
            .buttonStyle(.bordered)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var fileInfo: some View {
        InfoCard {
            LabeledRow(label: "文件名", value: item.name)
            if let connection = hub.connection(for: item.connectionId) {
                LabeledRow(label: "来源", value: connection.name)
            }
            LabeledRow(label: "路径", value: item.path)
            if let year = item.year {
                LabeledRow(label: "年份", value: year)
            }
            if let rating = item.ratingText {
                LabeledRow(label: "评分", value: "\(rating) / 10")
            }
        }
    }

    /// 详情页只有一个「媒体源」入口时，直接复用列表页的 sheet。
    @State private var showSources = false

    private func selectedForSources() {
        showSources = true
    }

    private func startPlayback() {
        guard let asset = MediaPlayback.asset(for: item) else {
            showDemoAlert = true
            return
        }
        let newPlayer = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player = newPlayer
        showPlayer = true
        newPlayer.play()
    }
}

private struct VideoPlayerScreen: View {
    let player: AVPlayer?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            }
            Button {
                player?.pause()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(11)
                    .background(.black.opacity(0.55), in: Circle())
            }
            .padding(16)
            .accessibilityLabel("关闭播放")
        }
    }
}
