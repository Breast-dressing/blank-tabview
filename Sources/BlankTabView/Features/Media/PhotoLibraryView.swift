import SwiftUI
import UIKit

/// 图片页：相册风格的时间分组网格 + 全屏查看器。
struct PhotoLibraryView: View {
    @StateObject private var hub = MediaHub.shared
    @State private var viewerItem: MediaItem?
    @State private var showSources = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                if hub.images.isEmpty {
                    MediaEmptyState(
                        icon: "photo.on.rectangle.angled",
                        title: "还没有图片",
                        message: "连接 NAS 或网盘后，App 会自动扫描图片并按时间分组展示。也可以从 iCloud Drive、OneDrive、Google Drive 或 SMB 文件夹导入。",
                        actionTitle: "连接网盘 / NAS",
                        action: { showSources = true }
                    )
                } else {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        ForEach(groups) { group in
                            monthSection(group)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .scrollIndicators(.hidden)
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            .navigationTitle("图片")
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
            .fullScreenCover(item: $viewerItem) { item in
                PhotoViewer(items: hub.images, initialID: item.id)
            }
            .task {
                await hub.start()
                if hub.isDemoMode, viewerItem == nil,
                   ProcessInfo.processInfo.arguments.contains("-demoPhotoViewer") {
                    viewerItem = hub.images.first
                }
            }
        }
    }

    private var groups: [PhotoMonthGroup] {
        let calendar = Calendar.current
        var buckets: [DateComponents: [MediaItem]] = [:]
        for item in hub.images {
            let date = item.modifiedAt ?? item.addedAt
            let key = calendar.dateComponents([.year, .month], from: date)
            buckets[key, default: []].append(item)
        }
        return buckets.map { key, list in
            let title = "\(key.year ?? 0)年\(key.month ?? 0)月"
            return PhotoMonthGroup(
                id: title,
                title: title,
                items: list.sorted { ($0.modifiedAt ?? $0.addedAt) > ($1.modifiedAt ?? $1.addedAt) }
            )
        }
        .sorted { lhs, rhs in
            let ld = lhs.items.first?.modifiedAt ?? lhs.items.first?.addedAt ?? .distantPast
            let rd = rhs.items.first?.modifiedAt ?? rhs.items.first?.addedAt ?? .distantPast
            return ld > rd
        }
    }

    private func monthSection(_ group: PhotoMonthGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(group.title)
                    .font(.title3.weight(.bold))
                Text("\(group.items.count) 张")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)

            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(group.items) { item in
                    Button {
                        viewerItem = item
                    } label: {
                        MediaThumbnail(source: item.primaryImageSource, symbol: "photo", contentMode: .fill)
                            .aspectRatio(1, contentMode: .fit)
                            .clipped()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct PhotoMonthGroup: Identifiable {
    let id: String
    let title: String
    let items: [MediaItem]
}

// MARK: - 全屏查看

struct PhotoViewer: View {
    let items: [MediaItem]
    let initialID: String

    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var showsChrome = true

    init(items: [MediaItem], initialID: String) {
        self.items = items
        self.initialID = initialID
        let start = items.firstIndex { $0.id == initialID } ?? 0
        _index = State(initialValue: start)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            TabView(selection: $index) {
                ForEach(Array(items.enumerated()), id: \.element.id) { offset, item in
                    ZoomablePhoto(item: item)
                        .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()

            if showsChrome {
                chrome
            }
        }
        .statusBarHidden()
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                showsChrome.toggle()
            }
        }
    }

    private var chrome: some View {
        VStack {
            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(.black.opacity(0.35), in: Circle())
                }
                .accessibilityLabel("关闭")

                Spacer()

                Text("\(min(index + 1, max(items.count, 1))) / \(items.count)")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.35), in: Capsule())
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)

            Spacer()

            if items.indices.contains(index) {
                Text(items[index].name)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1)
                    .padding(.bottom, 20)
            }
        }
    }
}

private struct ZoomablePhoto: View {
    let item: MediaItem
    @State private var image: UIImage?
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .scaleEffect(scale)
            .clipped()
            .contentShape(Rectangle())
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        scale = min(max(lastScale * value.magnification, 1), 5)
                    }
                    .onEnded { _ in
                        lastScale = scale
                        if scale < 1.05 {
                            withAnimation(.snappy) {
                                scale = 1
                                lastScale = 1
                            }
                        }
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.snappy) {
                    if scale > 1 {
                        scale = 1
                        lastScale = 1
                    } else {
                        scale = 2
                        lastScale = 2
                    }
                }
            }
        }
        .clipped()
        .task(id: item.id) {
            guard let source = item.primaryImageSource else { return }
            if let cached = MediaImageStore.cachedImage(for: source) {
                image = cached
            } else {
                image = await MediaImageStore.image(for: source)
            }
        }
    }
}
