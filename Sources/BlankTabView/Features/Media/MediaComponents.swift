import SwiftUI
import UIKit

/// 统一的媒体图片视图：远程图片带 WebDAV 鉴权，本地 / 演示资源直接读缓存。
struct MediaThumbnail: View {
    let source: MediaImageSource?
    var symbol: String = "photo"
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(uiColor: .tertiarySystemFill)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(.tertiary)
            }
        }
        .task(id: source) {
            guard let source else {
                image = nil
                return
            }
            if let cached = MediaImageStore.cachedImage(for: source) {
                image = cached
                return
            }
            image = await MediaImageStore.image(for: source)
        }
    }
}

struct MediaSectionTitle: View {
    let title: String
    var subtitle: String? = nil
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title3.weight(.bold))
                if let subtitle {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct MediaRatingBadge: View {
    let rating: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "star.fill")
                .font(.caption2)
            Text(rating)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
        }
        .foregroundStyle(.yellow)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(.black.opacity(0.55), in: Capsule())
    }
}

struct MediaEmptyState: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 42, weight: .regular))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 48)
        .frame(maxWidth: .infinity)
    }
}

enum MediaFormat {
    static func duration(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "--:--" }
        let total = Int(seconds.rounded())
        let minutes = total / 60
        let secs = total % 60
        if minutes >= 60 {
            return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    static func runtime(minutesText: String?) -> String {
        guard let minutesText else { return "" }
        let numbers = minutesText.filter { $0.isNumber }
        guard let minutes = Int(numbers) else { return "" }
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 { return "\(hours) 小时 \(mins) 分钟" }
        return "\(mins) 分钟"
    }

    static func relativeTime(since date: Date, now: Date = Date()) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60))分钟前" }
        if seconds < 86_400 { return "\(Int(seconds / 3600))小时前" }
        if seconds < 2_592_000 { return "\(Int(seconds / 86_400))天前" }
        return "\(Int(seconds / 2_592_000))个月前"
    }
}

/// 三个媒体页共用的工具栏按钮：打开媒体源管理。
struct MediaSourcesToolbarModifier: ViewModifier {
    @State private var showSources = false

    func body(content: Content) -> some View {
        content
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
    }
}

extension View {
    func mediaSourcesToolbar() -> some View {
        modifier(MediaSourcesToolbarModifier())
    }
}
