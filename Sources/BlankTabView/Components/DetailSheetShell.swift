import SwiftUI
import UIKit

/// 皮肤详情与奖章详情共用的弹窗外壳：标题栏（关闭 / 分享）、固定高度、圆角、zoom 过渡，
/// 内容区固定为 `DetailSheetContent`（媒体区 + 两行文本 + 玻璃「打开」按钮）。
/// 两端的字号字重全部来自 `DetailSheetContent`，这里不单独设置任何字号。
struct DetailSheetShell<Media: View>: View {
    let title: String
    let primary: String
    let secondary: String
    /// 有链接就分享链接，没有就分享文字。
    var shareURL: URL? = nil
    var shareText: String = ""
    let zoomID: String
    var zoomNamespace: Namespace.ID? = nil
    let onOpen: () -> Void
    let media: Media

    @Environment(\.dismiss) private var dismiss

    init(
        title: String,
        primary: String,
        secondary: String,
        shareURL: URL? = nil,
        shareText: String = "",
        zoomID: String,
        zoomNamespace: Namespace.ID? = nil,
        onOpen: @escaping () -> Void,
        @ViewBuilder media: () -> Media
    ) {
        self.title = title
        self.primary = primary
        self.secondary = secondary
        self.shareURL = shareURL
        self.shareText = shareText
        self.zoomID = zoomID
        self.zoomNamespace = zoomNamespace
        self.onOpen = onOpen
        self.media = media()
    }

    var body: some View {
        NavigationStack {
            DetailSheetContent(
                primary: primary,
                secondary: secondary,
                onOpen: onOpen
            ) {
                media
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let shareURL {
                        ShareLink(item: shareURL) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    } else {
                        ShareLink(item: shareText) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
        // 高度、圆角、底部安全区处理与皮肤详情完全一致。
        .detailSheetChrome(height: DetailSheetMetrics.height, cornerRadius: 36)
        .zoomNavigationTransitionIfAvailable(id: zoomID, in: zoomNamespace)
    }
}
