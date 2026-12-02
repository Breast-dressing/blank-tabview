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
            member = Member(itemId: memberId, title: "虞书欣的乐迷")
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
        return metrics
    }
}

extension FanMedalProfile {
    /// 仅用于 CI 截图核对。
    static let demo: FanMedalProfile = {
        var profile = FanMedalProfile()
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
                )

                memberRow
                    .padding(.horizontal, 16)

                entryCard
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(model.artistName.isEmpty ? "乐迷勋章" : model.artistName)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    private var memberRow: some View {
        HStack(spacing: 12) {
            AvatarCircle(urlString: model.member.pic, size: 46, showsRing: false)
            Text(model.member.title.isEmpty ? "未知成员" : model.member.title)
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1)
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

// MARK: - 顶部歌手头像

private struct FanMedalHero: View {
    let heroImage: String
    let signature: String
    let artistName: String

    @State private var photo: UIImage?
    @State private var signatureImage: UIImage?

    var body: some View {
        Rectangle()
            .fill(Color(uiColor: .secondarySystemGroupedBackground))
            .aspectRatio(700.0 / 513.0, contentMode: .fit)
            .overlay {
                if let photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                }
            }
            .overlay {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    if let signatureImage {
                        Image(uiImage: signatureImage)
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(.white)
                            .frame(height: 24, alignment: .leading)
                    }
                    Text(artistName.isEmpty ? "乐迷勋章" : artistName)
                        .font(.largeTitle)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .clipped()
            .task(id: heroImage) {
                photo = await ImageFileStore.image(for: heroImage)
            }
            .task(id: signature) {
                signatureImage = await ImageFileStore.image(for: signature)
            }
    }
}
