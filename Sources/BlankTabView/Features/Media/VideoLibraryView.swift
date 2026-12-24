import AVKit
import Combine
import SwiftUI
import UIKit

/// 影视页：系统分组背景 + 成员详情同款镜像头图，继续观看信息压在镜像渐隐上。
struct VideoLibraryView: View {
    @StateObject private var hub = MediaHub.shared
    @StateObject private var watchProgress = MediaWatchProgressStore.shared
    @State private var selected: MediaItem?
    @State private var showSources = false
    @State private var showSearch = false
    @State private var selectedConnectionID: UUID?
    @State private var featuredIndex = 0

    private var sourceVideos: [MediaItem] {
        guard let selectedConnectionID else { return hub.videos }
        return hub.videos.filter { $0.connectionId == selectedConnectionID }
    }

    private var featuredVideos: [MediaItem] {
        Array(sourceVideos.prefix(3))
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ZStack {
                    Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                    if sourceVideos.isEmpty {
                        emptyState
                    } else {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 24) {
                                heroWithContinue(width: proxy.size.width)
                                allRow
                                metadataStatus
                            }
                            .padding(.bottom, 28)
                        }
                        .scrollIndicators(.hidden)
                        .ignoresSafeArea(edges: .top)
                    }
                }
            }
            .navigationTitle(AppTab.video.title)
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbarTitleLeading()
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(heroToolbarColorScheme, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    searchButton
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    sourceMenu
                }
            }
            .navigationDestination(item: $selected) { item in
                VideoDetailView(item: item)
            }
            .sheet(isPresented: $showSources) {
                MediaSourcesView()
            }
            .sheet(isPresented: $showSearch) {
                VideoSearchView(videos: sourceVideos)
            }
            .task {
                await hub.start()
                if hub.isDemoMode, selected == nil,
                   ProcessInfo.processInfo.arguments.contains("-demoVideoDetail") {
                    selected = sourceVideos.first
                }
            }
            .onChange(of: sourceVideos.count) { _, newCount in
                if featuredIndex >= max(1, min(newCount, 3)) {
                    featuredIndex = 0
                }
            }
            .onChange(of: hub.connections.map(\.id)) { _, ids in
                if let selectedConnectionID, !ids.contains(selectedConnectionID) {
                    self.selectedConnectionID = nil
                }
            }
        }
    }

    // MARK: - 工具栏

    private var sourceMenu: some View {
        Menu {
            Button {
                selectedConnectionID = nil
            } label: {
                Label("全部媒体源", systemImage: "rectangle.stack")
            }
            Divider()
            ForEach(hub.connections) { connection in
                Button {
                    selectedConnectionID = connection.id
                } label: {
                    Label(connection.name, systemImage: connection.kind.systemImage)
                }
            }
            Divider()
            if !hub.isDemoMode {
                Button {
                    Task { await hub.scanAll(force: true) }
                } label: {
                    Label("扫描全部媒体源", systemImage: "arrow.clockwise")
                }
            }
            Button {
                showSources = true
            } label: {
                Label("媒体源管理", systemImage: "externaldrive")
            }
        } label: {
            Text(sourceLabel)
                .lineLimit(1)
        }
        .accessibilityLabel("数据源：\(sourceLabel)")
    }

    private var sourceLabel: String {
        if let selectedConnectionID,
           let connection = hub.connections.first(where: { $0.id == selectedConnectionID }) {
            return connection.name
        }
        return "全部媒体源"
    }

    /// 头图在工作时导航栏图标压在图片上，用白色；媒体库为空时回到系统默认配色。
    private var heroToolbarColorScheme: ColorScheme? {
        sourceVideos.isEmpty ? nil : .dark
    }

    private var searchButton: some View {
        Button {
            showSearch = true
        } label: {
            Label("搜索", systemImage: "magnifyingglass")
        }
        .accessibilityLabel("搜索影视")
    }

    // MARK: - 沉浸式主推

    private var featuredMirrorSource: MediaImageSource? {
        guard featuredVideos.indices.contains(featuredIndex) else { return nil }
        let item = featuredVideos[featuredIndex]
        return item.primaryImageSource ?? item.backdropImageSource
    }

    /// 头图分页器：主图是正方形，使用 SwiftUI 原生 page 指示器，指示器位于图片内的底部。
    private func heroCarousel(width: CGFloat) -> some View {
        TabView(selection: $featuredIndex) {
            ForEach(Array(featuredVideos.enumerated()), id: \.element.id) { index, item in
                Button {
                    selected = item
                } label: {
                    heroPage(item, width: width)
                }
                .buttonStyle(.plain)
                .tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .frame(width: width, height: width)
    }

    /// 主图下方是成员详情同款镜像；继续观看区域从主图下缘开始，直接压在镜像上。
    private func heroWithContinue(width: CGFloat) -> some View {
        let mirrorHeight = width * FanMedalHero.fadeScale
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Color.clear.frame(width: width, height: width)
                MediaHeroMirror(source: featuredMirrorSource)
                    .frame(width: width, height: mirrorHeight)
            }
            .frame(width: width, alignment: .top)
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                heroCarousel(width: width)
                continueWatchingSection
                    .padding(.top, 12)
            }
            .frame(width: width, alignment: .top)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func heroPage(_ item: MediaItem, width: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            MediaHeroSquareImage(source: item.primaryImageSource ?? item.backdropImageSource)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

            heroGradient
                .allowsHitTesting(false)

            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    if let rating = item.ratingText {
                        MediaRatingBadge(rating: rating)
                    }
                    if let year = item.year {
                        Text(year)
                    }
                    if !item.genres.isEmpty {
                        Text(item.genres.prefix(2).joined(separator: " / "))
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.9))

                Text(item.displayTitle)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)

                if let overview = item.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.84))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .lineSpacing(3)
                }
            }
            .frame(width: max(width - 60, 200))
            .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
            // 给图片底部原生分页指示器留出空间，避免压住简介。
            .padding(.bottom, 48)
            .frame(maxWidth: .infinity, alignment: .bottom)
        }
    }

    private var heroGradient: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.5), location: 0.0),
                .init(color: .black.opacity(0.05), location: 0.18),
                .init(color: .clear, location: 0.38)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - 继续观看

    private var continueEntries: [ContinueWatchingEntry] {
        watchProgress.continueEntries(from: sourceVideos)
    }

    private var continueWatchingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("继续观看")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 1)
                Spacer(minLength: 8)
                Text("\(continueEntries.count) 部")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
            }
            .padding(.horizontal, 20)

            if continueEntries.isEmpty {
                Text("开始播放后，这里会记录观看进度")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .background(
                        Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .padding(.horizontal, 20)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(continueEntries) { entry in
                            Button {
                                selected = entry.item
                            } label: {
                                ContinueWatchingCard(item: entry.item, progress: entry.progress)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    // MARK: - 全部

    private var allRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            MediaSectionTitle(title: "全部视频", trailing: "\(sourceVideos.count) 部")
                .padding(.horizontal, 20)

            VStack(spacing: 10) {
                ForEach(sourceVideos) { item in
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

    // MARK: - 状态

    @ViewBuilder
    private var metadataStatus: some View {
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

    private var emptyState: some View {
        ScrollView {
            MediaEmptyState(
                icon: "film.stack",
                title: "还没有视频",
                message: "连接群晖、威联通、Nextcloud、AList 等 WebDAV 服务，或通过系统「文件」添加 NAS 共享与网盘文件夹，App 会自动扫描视频并匹配海报、简介与评分。",
                actionTitle: "连接网盘 / NAS",
                action: { showSources = true }
            )
            .padding(.top, 24)
        }
        .scrollIndicators(.hidden)
    }
}

/// 主推海报的顶部方形裁切（避开海报底部自带的片名）。
private enum MediaHeroArtwork {
    static func topSquareCrop(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let side = min(cg.width, cg.height)
        let rect = CGRect(x: (cg.width - side) / 2, y: 0, width: side, height: side)
        guard let cropped = cg.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }
}

/// 主推方形主图，配合 SwiftUI 原生 page 指示器。
private struct MediaHeroSquareImage: View {
    let source: MediaImageSource?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.black
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "film")
                    .font(.system(size: 42, weight: .regular))
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: source) {
            guard let source,
                  let image = await MediaImageStore.image(for: source) else {
                self.image = nil
                return
            }
            self.image = MediaHeroArtwork.topSquareCrop(image) ?? image
        }
    }
}

/// 主图下方的镜像渐隐；只显示反射部分，铺在继续观看区域后面。
private struct MediaHeroMirror: View {
    let source: MediaImageSource?
    @State private var composite: UIImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Color.clear
                if let composite {
                    Image(uiImage: composite)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: proxy.size.width, height: proxy.size.width * 2, alignment: .top)
                        .offset(y: -proxy.size.width)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
            .clipped()
        }
        .task(id: source) {
            guard let source,
                  let image = await MediaImageStore.image(for: source) else {
                composite = nil
                return
            }
            let prepared = MediaHeroArtwork.topSquareCrop(image) ?? image
            guard let reflection = HeroReflection.heroComposite(of: prepared) else {
                composite = nil
                return
            }
            composite = reflection
        }
    }
}

private struct ContinueWatchingCard: View {
    let item: MediaItem
    let progress: MediaWatchProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .bottom) {
                MediaThumbnail(source: item.backdropImageSource, symbol: "film", contentMode: .fill)
                    .frame(width: 170, height: 96)
                    .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.75)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 6) {
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        Text("已观看 \(MediaFormat.duration(progress.position))")
                        Spacer(minLength: 2)
                        Image(systemName: "play.fill")
                            .font(.system(size: 9, weight: .bold))
                        Spacer(minLength: 2)
                        Text(MediaFormat.relativeTime(since: progress.updatedAt))
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                    ProgressView(value: progress.fraction)
                        .progressViewStyle(.linear)
                        .tint(.white)
                        .accessibilityLabel("观看进度")
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
                .padding(.top, 26)
            }
            .frame(width: 170, height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text(item.displayTitle)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 170, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        if let season = item.season, let episode = item.episode {
            return "第\(season)季 · 第\(episode)集"
        }
        if let year = item.year {
            return year
        }
        return item.genres.prefix(2).joined(separator: " · ")
    }
}

private struct VideoSearchView: View {
    let videos: [MediaItem]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var results: [MediaItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return videos }
        return videos.filter { item in
            [
                item.displayTitle,
                item.name,
                item.year ?? "",
                item.showTitle ?? "",
                item.genres.joined(separator: " ")
            ].contains { $0.localizedCaseInsensitiveContains(trimmed) }
        }
    }

    var body: some View {
        NavigationStack {
            List(results) { item in
                NavigationLink {
                    VideoDetailView(item: item)
                } label: {
                    VideoSearchResultRow(item: item)
                }
            }
            .listStyle(.plain)
            .overlay {
                if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("搜索影视")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "片名、年份、类型"
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct VideoSearchResultRow: View {
    let item: MediaItem

    var body: some View {
        HStack(spacing: 12) {
            MediaThumbnail(source: item.primaryImageSource, symbol: "film", contentMode: .fill)
                .frame(width: 46, height: 64)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.displayTitle)
                    .font(.headline)
                    .lineLimit(1)
                if !meta.isEmpty {
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let overview = item.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private var meta: String {
        [item.year, item.genres.prefix(2).joined(separator: " · ")]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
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
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    detailHero(width: proxy.size.width)

                    VStack(alignment: .leading, spacing: 18) {
                        if !detailMetaText.isEmpty {
                            Text(detailMetaText)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        actionBlock
                        overviewSection
                        fileInfo
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 18)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .fullScreenCover(isPresented: $showPlayer) {
            VideoPlayerScreen(player: player, item: item)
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

    /// 详情页顶部：与影视页相同的海报顶部方形封面 + 镜像渐隐。
    private func detailHero(width: CGFloat) -> some View {
        let mirrorHeight = width * FanMedalHero.fadeScale
        let source = item.primaryImageSource ?? item.backdropImageSource
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Color.clear.frame(width: width, height: width)
                MediaHeroMirror(source: source)
                    .frame(width: width, height: mirrorHeight)
            }
            .frame(width: width, alignment: .top)
            .allowsHitTesting(false)

            ZStack(alignment: .bottom) {
                MediaHeroSquareImage(source: source)
                    .frame(width: width, height: width)
                    .clipped()

                detailHeroGradient

                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        if let rating = item.ratingText {
                            MediaRatingBadge(rating: rating)
                        }
                        if let year = item.year {
                            Text(year)
                        }
                        if let runtime = runtimeText {
                            Text(runtime)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.9))

                    Text(item.displayTitle)
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                .frame(width: max(width - 60, 200))
                .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .bottom)
            }
            .frame(width: width, height: width)
        }
        .frame(width: width, height: width + mirrorHeight)
    }

    private var detailHeroGradient: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.45), location: 0.0),
                .init(color: .clear, location: 0.24),
                .init(color: .clear, location: 0.55),
                .init(color: .black.opacity(0.55), location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var detailMetaText: String {
        var parts: [String] = []
        if let showTitle = item.showTitle,
           let season = item.season,
           let episode = item.episode {
            parts.append("\(showTitle) · 第\(season)季 第\(episode)集")
        }
        if !item.genres.isEmpty {
            parts.append(item.genres.joined(separator: " · "))
        }
        return parts.joined(separator: " · ")
    }

    private var overviewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            MediaSectionTitle(title: "简介")
            Text(item.overview ?? "暂无简介")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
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
        let savedPosition = MediaWatchProgressStore.shared.position(for: item.id)
        let newPlayer = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        if savedPosition > 5 {
            newPlayer.seek(to: CMTime(seconds: savedPosition, preferredTimescale: 600))
        }
        player = newPlayer
        showPlayer = true
        newPlayer.play()
        MediaWatchProgressStore.shared.record(
            itemID: item.id,
            position: max(savedPosition, 1),
            duration: item.duration ?? 0
        )
    }
}

private struct VideoPlayerScreen: View {
    let player: AVPlayer?
    let item: MediaItem
    @Environment(\.dismiss) private var dismiss
    private let progressTicker = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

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
        .onReceive(progressTicker) { _ in
            saveProgress()
        }
        .onDisappear {
            saveProgress()
        }
    }

    private func saveProgress() {
        guard let player else { return }
        let current = player.currentTime().seconds
        guard current.isFinite, current > 0.5 else { return }
        var duration = player.currentItem?.duration.seconds ?? 0
        if !duration.isFinite || duration <= 0 {
            duration = item.duration ?? 0
        }
        MediaWatchProgressStore.shared.record(
            itemID: item.id,
            position: current,
            duration: duration
        )
    }
}
