import SwiftUI
import UIKit

/// 首页的两个图片收藏架：票夹和卡册。
/// 媒体库根目录按导航栏标签归档，当前使用 `<根目录>/首页/票夹` 与 `<根目录>/首页/卡册`。
enum ProfileCollectibleKind: String, CaseIterable, Identifiable {
    case tickets
    case cards

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tickets: "票夹"
        case .cards: "卡册"
        }
    }

    var folderName: String { title }
    var tabFolderName: String { "首页" }

    var systemImage: String {
        switch self {
        case .tickets: "ticket"
        case .cards: "photo"
        }
    }

    /// 票根按横版 2:1；小卡按常见 55×85 mm 的 11:17。
    var aspectRatio: CGFloat {
        switch self {
        case .tickets: 2
        case .cards: 11.0 / 17.0
        }
    }

    var cardSize: CGSize {
        switch self {
        case .tickets: CGSize(width: 200, height: 100)
        case .cards: CGSize(width: 110, height: 170)
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .tickets: 8
        case .cards: 10
        }
    }

    var emptyHint: String {
        "把图片放进网盘 / NAS 的「\(tabFolderName)/\(folderName)」文件夹后会自动显示。"
    }
}

/// 从媒体库图片中按 `<首页>/<票夹或卡册>` 文件夹筛选。
enum ProfileCollectibleCatalog {
    static func images(
        for kind: ProfileCollectibleKind,
        from images: [MediaItem]
    ) -> [MediaItem] {
        let required = [kind.tabFolderName, kind.folderName].map { $0.lowercased() }
        return images
            .filter { item in
                item.kind == .image && contains(required, in: item.path)
            }
            .sorted { lhs, rhs in
                let order = lhs.name.localizedStandardCompare(rhs.name)
                if order == .orderedSame { return lhs.id < rhs.id }
                return order == .orderedAscending
            }
    }

    /// 路径中必须按顺序出现完整文件夹层级，允许两侧有媒体源根路径及更深的内容目录。
    static func contains(_ required: [String], in path: String) -> Bool {
        let components = path
            .split(whereSeparator: { $0 == "/" || $0 == "\\" })
            .map { component -> String in
                let decoded = String(component).removingPercentEncoding ?? String(component)
                return decoded
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
            }
        guard !required.isEmpty, components.count >= required.count else { return false }
        for start in 0...(components.count - required.count) {
            if Array(components[start..<(start + required.count)]) == required {
                return true
            }
        }
        return false
    }
}

/// 首页成员卡下方的票夹、卡册两个横向收藏架。
struct ProfileCollectibleSections: View {
    @StateObject private var mediaHub = MediaHub.shared
    @State private var viewer: ProfileCollectibleViewer?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            shelf(for: .tickets)
            shelf(for: .cards)
        }
        .padding(.horizontal, -20)
        .task {
            await mediaHub.start()
        }
        .fullScreenCover(item: $viewer) { context in
            PhotoViewer(items: context.items, initialID: context.initialID)
        }
    }

    @ViewBuilder
    private func shelf(for kind: ProfileCollectibleKind) -> some View {
        let items = ProfileCollectibleCatalog.images(for: kind, from: mediaHub.images)
        ProfileCollectibleShelf(kind: kind, items: items) { item in
            viewer = ProfileCollectibleViewer(items: items, initialID: item.id)
        }
    }
}

private struct ProfileCollectibleShelf: View {
    let kind: ProfileCollectibleKind
    let items: [MediaItem]
    let onOpen: (MediaItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MediaSectionTitle(title: kind.title, trailing: "\(items.count) 张")
                .padding(.horizontal, 20)

            if items.isEmpty {
                Text(kind.emptyHint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    }
                    .padding(.horizontal, 20)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items) { item in
                            Button {
                                onOpen(item)
                            } label: {
                                ProfileCollectibleCard(kind: kind, item: item)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(kind.title)图片，\(item.name)")
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, 20, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
    }
}

private struct ProfileCollectibleCard: View {
    let kind: ProfileCollectibleKind
    let item: MediaItem

    var body: some View {
        ProfileCollectibleImage(source: item.primaryImageSource, symbol: kind.systemImage)
            .frame(width: kind.cardSize.width, height: kind.cardSize.height)
            .clipShape(
                RoundedRectangle(cornerRadius: kind.cornerRadius, style: .continuous)
            )
    }
}

private struct ProfileCollectibleImage: View {
    let source: MediaImageSource?
    let symbol: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(uiColor: .tertiarySystemFill)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(.tertiary)
            }
        }
        .task(id: source) {
            image = nil
            guard let source else { return }
            if let cached = MediaImageStore.cachedImage(for: source) {
                image = cached
                return
            }
            image = await MediaImageStore.image(for: source)
        }
    }
}

private struct ProfileCollectibleViewer: Identifiable {
    let id = UUID()
    let items: [MediaItem]
    let initialID: String
}
