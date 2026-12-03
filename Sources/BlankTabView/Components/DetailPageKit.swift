import SwiftUI

/// 详情页统一骨架：分组灰底 + 成员信息平铺 + 间距 20 的内容流。
/// 乐迷皮肤页、「乐迷皮肤」的系列详情、「已获得奖章」及奖章系列页全部复用它。
struct DetailPageScaffold<Content: View>: View {
    let header: MemberSectionHeader
    let content: Content

    init(header: MemberSectionHeader, @ViewBuilder content: () -> Content) {
        self.header = header
        self.content = content()
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                // 成员信息直接平铺，左右与下方内容边缘对齐。
                header
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)

                content
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }
}

/// 页面里的系列块：标题行（标题 + 右侧文字和箭头）+ 内容（三列格）。
/// `card: true` 套白色圆角卡（乐迷皮肤列表页）；`card: false` 直接平铺在页面背景上，
/// 与系列详情页、「已获得奖章」页一致。乐迷皮肤与已获得奖章共用这一套。
struct SeriesSection<Content: View>: View {
    let title: String
    let trailing: String?
    let onTrailingTap: (() -> Void)?
    /// 有值就把「全部」做成值路由的 NavigationLink（不再自己维护 isPresented 状态）。
    var trailingLink: ProfileDestination? = nil
    let card: Bool
    let content: Content

    init(
        title: String,
        trailing: String? = nil,
        onTrailingTap: (() -> Void)? = nil,
        trailingLink: ProfileDestination? = nil,
        card: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.trailing = trailing
        self.onTrailingTap = onTrailingTap
        self.trailingLink = trailingLink
        self.card = card
        self.content = content()
    }

    private var showsHeader: Bool { !title.isEmpty || trailing != nil }

    private func trailingLabel(_ text: String) -> some View {
        HStack(spacing: 2) {
            Text(text)
                .font(.footnote)
                .monospacedDigit()
            Image(systemName: "chevron.right")
                .font(.footnote)
                .fontWeight(.semibold)
        }
        .foregroundStyle(.secondary)
        .contentShape(Rectangle())
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.headline)
                .lineLimit(1)

            Spacer(minLength: 8)

            if let trailing {
                if let trailingLink {
                    NavigationLink(value: trailingLink) {
                        trailingLabel(trailing)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        onTrailingTap?()
                    } label: {
                        trailingLabel(trailing)
                    }
                    .buttonStyle(.plain)
                    .disabled(onTrailingTap == nil)
                }
            }
        }
    }

    @ViewBuilder
    var body: some View {
        if card {
            VStack(alignment: .leading, spacing: 10) {
                if showsHeader { header }
                content
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .padding(.horizontal, 16)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if showsHeader {
                    header.padding(.horizontal, 16)
                }
                content
                    .padding(.horizontal, 16)
            }
        }
    }
}

/// 详情页的状态提示（加载中 / 失败 / 空）/ 与内容左对齐。
struct DetailPageNotice: View {
    let notice: StateNotice

    init(_ notice: StateNotice) {
        self.notice = notice
    }

    var body: some View {
        notice.padding(.horizontal, 16)
    }
}
