import SwiftUI
import UIKit

/// 详情页三列格里的一项：皮肤与勋章都映射成这一种数据，格子 UI 只有这一套。
struct DetailTile: Identifiable {
    /// 原始数据的 id（皮肤 id / 勋章 id），用于 zoom 与点击回查。
    let id: String
    let name: String
    let subtitle: String
    let pic: String
    /// 未解锁 / 未获得：图片去色并压暗。
    let dimmed: Bool

    init(id: String, name: String, subtitle: String, pic: String, dimmed: Bool = false) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.pic = pic
        self.dimmed = dimmed
    }

    init(skin: SkinItem) {
        self.init(
            id: skin.id,
            name: skin.name,
            subtitle: skin.isUnlocked ? skin.subtitle : "待解锁",
            pic: skin.pic,
            dimmed: !skin.isUnlocked
        )
    }

    init(medal: MedalItem) {
        self.init(
            id: medal.medalId,
            name: medal.name,
            subtitle: medal.tileSubtitle,
            pic: medal.picUrl,
            dimmed: !medal.attained
        )
    }
}

/// 皮肤卡 / 勋章卡（同一套）：图片 86 / 名字 / 副文案，未解锁去色压暗。
struct DetailTileCell: View {
    let tile: DetailTile
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .saturation(tile.dimmed ? 0 : 1)
                        .opacity(tile.dimmed ? 0.55 : 1)
                } else if failed || tile.pic.isEmpty {
                    // 没图或加载失败给个静态占位，不要一直转圈。
                    Image(systemName: "rosette")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.tertiary)
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 86)
            .task(id: tile.pic) { await load() }

            Text(tile.name)
                .font(.subheadline)
                .fontWeight(.medium)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(tile.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    /// 懒加载：只有真正出现在屏幕上的格子才会去取图。
    /// 本地已有原图就直接显示，同一张图不会为弹窗再存一份。
    private func load() async {
        guard !tile.pic.isEmpty else {
            image = nil
            failed = true
            return
        }
        if let local = ImageFileStore.localImage(for: tile.pic) {
            image = local
            failed = false
            return
        }
        if let fresh = await ImageFileStore.image(for: tile.pic) {
            image = fresh
            failed = false
        } else if image == nil {
            failed = true
        }
    }
}

/// 详情页三列格（皮肤 / 勋章共用）：整块包在透明圆角矩形里，zoom 挂在矩形上。
struct DetailTileGrid: View {
    let tiles: [DetailTile]
    var zoomNamespace: Namespace.ID? = nil
    /// 划到最后一张时触发，用于分页懒加载。
    var onLastAppear: (() -> Void)? = nil
    /// 返回非空就用 `NavigationLink(value:)` 直接压栈，导航交给外层唯一的 destination；
    /// 返回 nil（例如该格子要弹窗、不跳页）才走 `onTap`。
    var destination: ((DetailTile) -> ProfileDestination?)? = nil
    let onTap: (DetailTile) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    private func cell(_ tile: DetailTile) -> some View {
        DetailTileCell(tile: tile)
            .padding(6)
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(tiles) { tile in
                Group {
                    if let route = destination?(tile) {
                        NavigationLink(value: route) {
                            cell(tile)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            onTap(tile)
                        } label: {
                            cell(tile)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.clear)
                )
                .matchedTransitionSourceIfAvailable(id: tile.id, in: zoomNamespace)
                .onAppear {
                    guard let last = tiles.last, last.id == tile.id else { return }
                    onLastAppear?()
                }
            }
        }
    }
}
