import SwiftUI
import UIKit

extension SkinItem: Identifiable {}

/// 单个皮肤详情：与奖章详情共用同一个弹窗外壳 `DetailSheetShell`。
struct SkinDetailSheet: View {
    let skin: SkinItem
    let seriesName: String
    let uin: String
    var zoomNamespace: Namespace.ID? = nil
    /// 截图 / 调试时用本地图片，避免依赖网络。
    var localImage: UIImage? = nil

    @State private var image: UIImage?

    private var link: String {
        let safeId = skin.id.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? skin.id
        let safeUin = uin.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? uin
        return "https://i2.y.qq.com/n3/medal_collection/pages/medal_collection_v3/skin_detail.html"
            + "?_hidehd=1&_fontscale=1&skin_id=\(safeId)&enc_uin=\(safeUin)"
    }

    /// 原来的「限定编号 / 获得时间」位置改为展示皮肤名字。
    private var primaryText: String {
        skin.name
    }

    /// 第二行：限定编号 + 获得时间（编号在前，没有编号就不显示、不用占位符）+ 已获得人数。
    /// 未获得时既没有编号也没有获得时间，直接显示「未获得」。
    private var secondaryText: String {
        let count = skin.userCount > 0 ? "\(Fmt.thousands(skin.userCount)) 人已获得" : ""
        guard skin.isUnlocked else {
            return count.isEmpty ? "未获得" : "未获得  \(count)"
        }
        var pieces: [String] = []
        if !skin.seqNo.isEmpty { pieces.append(skin.seqNo) }
        if !skin.unlockedDate.isEmpty { pieces.append(skin.unlockedDate) }
        if !count.isEmpty { pieces.append(count) }
        return pieces.joined(separator: "  ")
    }

    private var shareURL: URL {
        URL(string: link) ?? URL(string: "https://y.qq.com")!
    }

    var body: some View {
        DetailSheetShell(
            title: seriesName,
            primary: primaryText,
            secondary: secondaryText,
            shareURL: shareURL,
            zoomID: skin.id,
            zoomNamespace: zoomNamespace,
            onOpen: openInQQMusic
        ) {
            DetailSheetImage(image: image)
        }
        .task(id: skin.pic) {
            // 和格子用同一份本地原图：有就直接读，没有才下载并原样落盘。
            if let localImage {
                image = localImage
            } else if let local = ImageFileStore.localImage(for: skin.pic) {
                image = local
            } else {
                image = await ImageFileStore.image(for: skin.pic)
            }
        }
    }

    /// 用 QQ 音乐打开这张皮肤对应的页面。
    private func openInQQMusic() {
        guard let url = URL(string: link) else { return }
        UIApplication.shared.open(url)
    }
}

extension Color {
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard !text.isEmpty else { return nil }
        if text.count == 3 {
            text = text.map { "\($0)\($0)" }.joined()
        }
        guard text.count == 6, let value = UInt64(text, radix: 16) else { return nil }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        self = Color(red: red, green: green, blue: blue)
    }
}
