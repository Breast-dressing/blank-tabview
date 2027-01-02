import SwiftUI

/// 首页：左上角大标题 + 右侧齿轮；标题下方使用原生成员卡（艺人勋章 + 家族列表）。
/// 成员头像、名字和四项指标不在首页卡片展示；家族格仍可进入家族详情。
struct ProfilePage: View {
    @StateObject private var model = ProfileViewModel()
    @State private var showSettings = false
    @State private var path: [ProfileDestination] = []

    var body: some View {
        NavigationStack(path: $path) {
            PageScaffold(
                title: AppTab.profile.title,
                background: Color(uiColor: .systemGroupedBackground),
                scroll: true,
                trailing: {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 18, weight: .semibold))
                    }
                    .accessibilityLabel("设置")
                }
            ) {
                VStack(alignment: .leading, spacing: 16) {
                    cardSlot
                    ProfileCollectibleSections()

                    if let metrics = model.metrics, model.error == nil {
                        ProfileDetailSection(
                            metrics: metrics,
                            honorGroups: model.honorGroups,
                            dayLabels: model.dayLabels
                        )
                    } else if let error = model.error {
                        ProfileStateCard(
                            title: "数据加载失败",
                            message: error,
                            actionTitle: "重新加载",
                            action: { Task { await model.load(force: true) } }
                        )
                    }
                }
            }
            .navigationDestination(for: ProfileDestination.self) { route in
                destination(for: route)
            }
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            Task { await model.load(force: true) }
        }) {
            SettingsView()
        }
        .task { await model.load() }
    }

    @ViewBuilder
    private func destination(for route: ProfileDestination) -> some View {
        switch route {
        case let .rank(memberId, scheme, title, tabName, weekTabName, monthTabName):
            RankDetailView(
                memberId: memberId,
                scheme: scheme,
                title: title,
                tabName: tabName,
                weekTabName: weekTabName,
                monthTabName: monthTabName
            )
        case let .medalHall(memberId):
            MedalsHallView(memberId: memberId)
        case let .medalModule(memberId, moduleId, moduleName, tabName):
            MedalModuleView(memberId: memberId, moduleId: moduleId, moduleName: moduleName, tabName: tabName)
        case let .skins(memberId, medalId, medalName, scheme):
            SkinsView(memberId: memberId, medalId: medalId, medalName: medalName, scheme: scheme)
        case let .fanMedal(memberId, medalId, medalName, scheme):
            FanMedalDetailView(memberId: memberId, medalId: medalId, medalName: medalName, scheme: scheme)
        case let .skinSeries(route):
            SkinSeriesView(route: route)
        case let .family(family):
            FamilyDetailView(family: family)
        case let .member(memberId):
            MemberDetailView(memberId: memberId, onPush: { path.append($0) })
        case let .memberList(family):
            MemberListView(family: family)
        }
    }

    @ViewBuilder
    private var cardSlot: some View {
        if let metrics = model.metrics {
            ProfileHomeMemberCard(
                content: ProfileHomeMemberCardContent(
                    metrics: metrics,
                    families: model.families,
                    members: model.familyMembers
                ),
                weekHonor: { model.weekHonor(of: $0) },
                onTapMedal: tap(MemberEntries.skins(metrics)),
                onTapFamily: { path.append(MemberEntries.family($0)) }
            )
        } else {
            // 加载中 / 没有成员：使用同一张原生卡片的空数据样式，不显示成员头像或名字。
            ProfileHomeMemberCard(
                content: ProfileHomeMemberCardContent(
                    metrics: MemberMetrics(member: Member()),
                    families: []
                ),
                weekHonor: { _ in 0 }
            )
        }
    }

    private func tap(_ destination: ProfileDestination?) -> (() -> Void)? {
        guard let destination else { return nil }
        return { path.append(destination) }
    }
}

#Preview {
    ProfilePage()
}
