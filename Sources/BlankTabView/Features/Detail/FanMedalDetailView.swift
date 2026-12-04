import SwiftUI
import UIKit

// MARK: - Model

@MainActor
final class FanMedalModel: ObservableObject {
    private let services = AppServices.shared

    let memberId: String
    let medalId: String
    let medalName: String
    let scheme: String

    /// 艺术家信息（歌手头像 / 签名 / 艺人名）来自勋章页 SSR。
    @Published private(set) var profile = FanMedalProfile()
    /// 周榜 / 月榜 / 乐迷皮肤 / 已获得奖章的数量。
    @Published private(set) var metrics: MemberMetrics?
    @Published private(set) var member: Member
    @Published private(set) var loading = true

    private let isDemo: Bool

    init(memberId: String, medalId: String, medalName: String, scheme: String) {
        self.memberId = memberId
        self.medalId = medalId
        self.medalName = medalName
        self.scheme = scheme
        self.member = AppServices.shared.member(memberId)
        self.isDemo = ProcessInfo.processInfo.arguments.contains("-demoFanMedal")
    }

    /// 顶部显示的名字：优先勋章页里的艺人名，拿不到再退回成员资料里的艺人。
    var artistName: String {
        let name = profile.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        return member.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func load() async {
        loading = true

        if isDemo {
            profile = .demo
            // 成员昵称（真实数据取 SSR 的 Basic.Nick），截图里才能和第一行的「XX的乐迷」区分开。
            member = Member(
                itemId: memberId,
                title: "书欣的小尾巴",
                pic: "https://y.gtimg.cn/music/photo_new/T001R300x300M0000031rIlo4Xka96_9.jpg"
            )
            metrics = Self.demoMetrics(member: member)
            loading = false
            return
        }

        if let result = try? await services.metrics.load(memberId, force: true) {
            metrics = result
            member = result.member
        }
        if let fresh = try? await services.api.fetchFanMedalProfile(scheme) {
            profile = fresh
        }
        loading = false
    }

    private static func demoMetrics(member: Member) -> MemberMetrics {
        var metrics = MemberMetrics(member: member)
        metrics.weekRank = 12
        metrics.monthRank = 8
        metrics.skinCount = 9
        metrics.medalDesc = "24"
        // 对应艺人的乐迷值（真实数据来自勋章详情接口的 FanMedalDetail）。
        metrics.fan = FanMedal(
            name: "乐迷值",
            levelText: "V87",
            alias: "传奇乐迷",
            rankTitle: "乐迷榜",
            rankDesc: "第 12 名",
            current: 50546,
            upper: 60000
        )
        return metrics
    }
}

extension FanMedalProfile {
    /// 仅用于 CI 截图核对。
    static let demo: FanMedalProfile = {
        var profile = FanMedalProfile()
        // 一张真实歌手头像，截图里才能核对镜像 + 渐变模糊的接缝。
        profile.heroImage = "https://y.gtimg.cn/music/photo_new/T001R800x800M0000031rIlo4Xka96_9.jpg"
        profile.artistName = "虞书欣"
        profile.level = 87
        profile.section = "传奇乐迷"
        return profile
    }()
}

// MARK: - View

/// 「已获得奖章 → 乐迷」里的那枚乐迷勋章自己的详情页：与乐迷皮肤页不共用布局。
/// 顶部是歌手头像（左下角盖艺人名字，参考 Apple Music 艺人页），下面才是成员与四个数值。
struct FanMedalDetailView: View {
    @StateObject private var model: FanMedalModel
    @State private var pull = Pull()

    /// 下拉回弹：stretch 是拉出来的距离，width 是内容宽度（用来算头图缩放）。
    private struct Pull: Equatable {
        var stretch: CGFloat = 0
        var width: CGFloat = 1
    }

    init(memberId: String, medalId: String, medalName: String, scheme: String) {
        _model = StateObject(
            wrappedValue: FanMedalModel(
                memberId: memberId,
                medalId: medalId,
                medalName: medalName,
                scheme: scheme
            )
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                FanMedalHero(
                    heroImage: model.profile.heroImage,
                    signature: model.profile.signature,
                    artistName: model.artistName
                ) {
                    memberRow
                }
                // 下拉时头图跟着放大并顶住屏幕顶部，页面底色不会从上面漏出来。
                .scaleEffect(heroScale, anchor: .top)
                .offset(y: -pull.stretch)

                entryCard
                    .padding(.horizontal, 16)

                fanValueCard
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 28)
        }
        .ignoresSafeArea(edges: .top)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Pull.self) { geometry in
            Pull(
                stretch: max(0, -geometry.contentOffset.y),
                width: max(geometry.containerSize.width, 1)
            )
        } action: { _, newValue in
            pull = newValue
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        // 导航栏透明：头图压在工具栏图层下面，栏里的返回键浮在图上方。
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    /// 头图原始高度 = 宽度 / aspect；按拉出的距离等比放大。
    private var heroScale: CGFloat {
        let height = pull.width / FanMedalHero.aspect
        guard height > 0, pull.stretch > 0 else { return 1 }
        return 1 + pull.stretch / height
    }

    private var memberRow: some View {
        HStack(spacing: 12) {
            AvatarCircle(urlString: model.member.pic, size: 46, showsRing: false)
            VStack(alignment: .leading, spacing: 3) {
                // 第一行：「艺人名字」的乐迷。
                Text("\(model.artistName)的乐迷")
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(1)
                // 第二行：成员自己的名字。
                Text(model.member.title.isEmpty ? "未知成员" : model.member.title)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var entryCard: some View {
        InfoCard {
            HStack(alignment: .top, spacing: 0) {
                entry("周榜", model.metrics?.displayWeekRank ?? "--", rankDestination(monthly: false))
                entry("月榜", model.metrics?.displayMonthRank ?? "--", rankDestination(monthly: true))
                entry("乐迷皮肤", model.metrics?.displaySkinCount ?? "--", skinsDestination)
                entry("已获得奖章", model.metrics?.medalDesc ?? "--", .medalHall(memberId: model.memberId))
            }
        }
    }

    /// 对应艺人的乐迷值：与成员详情页同一份数据（MemberMetrics.fan）。
    @ViewBuilder
    private var fanValueCard: some View {
        if let fan = model.metrics?.fan, fan.hasProgress {
            InfoCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(fan.name.isEmpty ? "乐迷值" : fan.name)
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Text("\(Fmt.thousands(fan.current))/\(Fmt.thousands(fan.upper))")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: fan.percent)
                        .tint(Color.accentColor)
                    if !fan.rankTitle.isEmpty {
                        Text(fan.rankDesc.isEmpty ? fan.rankTitle : "\(fan.rankTitle)·\(fan.rankDesc)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func rankDestination(monthly: Bool) -> ProfileDestination? {
        guard let metrics = model.metrics else { return nil }
        return MemberEntries.rank(metrics, monthly: monthly)
    }

    private var skinsDestination: ProfileDestination? {
        guard !model.medalId.isEmpty else { return nil }
        return .skins(
            memberId: model.memberId,
            medalId: model.medalId,
            medalName: model.medalName,
            scheme: model.scheme
        )
    }

    @ViewBuilder
    private func entry(_ label: String, _ value: String, _ destination: ProfileDestination?) -> some View {
        if let destination {
            NavigationLink(value: destination) {
                entryCell(label, value, enabled: true)
            }
            .buttonStyle(.plain)
        } else {
            entryCell(label, value, enabled: false)
        }
    }

    private func entryCell(_ label: String, _ value: String, enabled: Bool) -> some View {
        VStack(spacing: 5) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 2) {
                Text(label)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if enabled {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                }
            }
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}
