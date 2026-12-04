import SwiftUI

// MARK: - Model

@MainActor
final class MemberDetailModel: ObservableObject {
    private let services = AppServices.shared
    let memberId: String

    @Published private(set) var metrics: MemberMetrics?
    @Published private(set) var groups: [HonorDayGroup] = []
    @Published private(set) var families: [Family] = []
    @Published private(set) var loading = true
    @Published private(set) var error: String?
    @Published private(set) var member: Member

    init(memberId: String) {
        self.memberId = memberId
        self.member = AppServices.shared.member(memberId)
    }

    func load() async {
        loading = true
        error = nil
        _ = await services.metrics.ensureMember(memberId)
        member = services.member(memberId)
        refreshFamilies()
        do {
            let result = try await services.metrics.load(memberId, force: true)
            metrics = result
            member = result.member
            groups = services.honors.groupsOf(result.member.title)
            refreshFamilies()
        } catch {
            metrics = nil
            groups = []
            self.error = error.localizedDescription
        }
        loading = false
    }

    /// 这个成员所属的家族：票据卡「家族」格用它（与「我的」页同一份数据源）。
    private func refreshFamilies() {
        let all = services.families.families
        guard !all.isEmpty else {
            families = []
            return
        }
        if !member.familyId.isEmpty {
            let matched = all.filter { $0.id == member.familyId }
            if !matched.isEmpty {
                families = matched
                return
            }
        }
        families = all.filter { family in
            services.store.familyMembers(family.id).contains {
                MemberId.matches($0.itemId, member.itemId)
            }
        }
    }

    /// 家族本周荣誉值：与「我的」页票据卡里那一行同口径。
    func weekHonor(for family: Family) -> Double {
        services.stats.weekHonor(family)
    }
}

// MARK: - View

struct MemberDetailView: View {
    @StateObject private var model: MemberDetailModel
    /// 「我的」页注入的同一个导航栈：票据卡上的四项 / 家族点了往栈里压详情页。
    private let onPush: ((ProfileDestination) -> Void)?

    init(memberId: String, onPush: ((ProfileDestination) -> Void)? = nil) {
        _model = StateObject(wrappedValue: MemberDetailModel(memberId: memberId))
        self.onPush = onPush
    }

    var body: some View {
        DetailScroll {
            if let metrics = model.metrics {
                ticketCard(metrics)

                ProfileDetailSection(
                    metrics: metrics,
                    honorGroups: model.groups,
                    dayLabels: DayLabels.recent7
                )

                Text("数据来源：QQ 音乐勋章馆")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else {
                // 加载中 / 失败：先露出成员本体的标题条，卡片等数据回来再出。
                MemberHeaderBar(
                    name: model.member.title,
                    pic: model.member.pic,
                    subtitle: model.member.medalText
                )

                if model.loading {
                    StateNotice(title: "正在读取成员数据…", progress: true)
                } else {
                    if let error = model.error {
                        StateNotice(title: "成员数据加载失败", message: error, actionTitle: "重试") {
                            Task { await model.load() }
                        }
                    }
                    if !model.member.artistName.isEmpty || !model.member.honor.isEmpty {
                        summaryBase
                    }
                }
            }
        }
        .navigationTitle(model.member.title.isEmpty ? "成员详情" : model.member.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    /// 成员信息：直接复用「我的」页那张票据卡（头像咬口 + 四项 + 家族格），不另写一套样式。
    private func ticketCard(_ metrics: MemberMetrics) -> some View {
        ProfileTicketCard(
            metrics: metrics,
            families: model.families,
            weekHonor: { model.weekHonor(for: $0) },
            onTapWeek: action(MemberEntries.rank(metrics, monthly: false)),
            onTapMonth: action(MemberEntries.rank(metrics, monthly: true)),
            onTapSkins: action(MemberEntries.skins(metrics)),
            onTapMedals: action(MemberEntries.medals(metrics)),
            onTapFamily: familyAction
        )
    }

    private func action(_ destination: ProfileDestination?) -> (() -> Void)? {
        guard let destination, let onPush else { return nil }
        return { onPush(destination) }
    }

    private var familyAction: ((Family) -> Void)? {
        guard let onPush else { return nil }
        return { family in onPush(.family(family)) }
    }

    private var summaryBase: some View {
        InfoCard {
            HStack(spacing: 0) {
                cell("荣誉值", Fmt.thousands(model.member.honor))
                cell("艺人", model.member.artistName.isEmpty ? "-" : model.member.artistName)
                cell("家族", "-")
                cell("乐迷值", model.member.fanBadge.isEmpty ? "-" : model.member.fanBadge)
            }
        }
    }

    private func cell(_ label: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(value.isEmpty ? "--" : value)
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    NavigationStack {
        MemberDetailView(memberId: "12345")
    }
}
