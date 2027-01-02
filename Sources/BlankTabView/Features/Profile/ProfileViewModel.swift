import Foundation
import SwiftUI

/// 「我的」页的状态机：选中成员 → 补全成员资料 → 拉指标 → 荣誉分组；不依赖 UI。
/// 选中 ID 一律经 `MemberId.canonical` 归一化；家族本周荣誉统一走 `FamilyStatsService`。
@MainActor
final class ProfileViewModel: ObservableObject {
    private let services = AppServices.shared

    @Published private(set) var families: [Family] = []
    @Published private(set) var metrics: MemberMetrics?
    @Published private(set) var honorGroups: [HonorDayGroup] = []
    @Published private(set) var familyMembers: [Member] = []
    @Published private(set) var loading = true
    @Published private(set) var error: String?
    @Published private(set) var memberId: String?

    private var lastMemberId: String?
    private var refreshedFamilyStats = false
    private var familyMembersTask: Task<Void, Never>?

    func load(force: Bool = false) async {
        // 仅用于 CI 截图与 SwiftUI 图表核对：填充一套完整的「我的」页演示数据。
        if ProcessInfo.processInfo.arguments.contains("-demoProfile") {
            loadDemo()
            return
        }
        await refreshFamilyStatsIfNeeded(force: force)
        families = services.families.families

        var resolved = services.store.selectedMemberId.flatMap { raw -> String? in
            let canonical = MemberId.canonical(raw)
            return canonical.isEmpty ? nil : canonical
        }

        // 没手动选过成员时，若仅有一个家族成员就自动选上，避免“我的”页空白
        if resolved == nil {
            let cached = services.families.allMembersCached()
            if cached.count == 1 {
                let canonical = MemberId.canonical(cached[0].member.itemId)
                if !canonical.isEmpty {
                    services.store.setSelectedMember(canonical)
                    resolved = canonical
                }
            }
        }

        let changed = resolved != lastMemberId
        lastMemberId = resolved
        memberId = resolved
        if changed {
            metrics = nil
            honorGroups = []
            familyMembers = []
            error = nil
        }

        guard let resolved else {
            metrics = nil
            honorGroups = []
            familyMembersTask?.cancel()
            familyMembersTask = nil
            familyMembers = []
            loading = false
            return
        }

        loading = true
        // 头像 / 名字 / 铭牌先靠家族成员补齐，避免第一屏就是“未知”
        _ = await services.metrics.ensureMember(resolved)

        do {
            let result = try await services.metrics.load(resolved, force: force)
            metrics = result
            honorGroups = services.honors.groupsOf(result.member.title)
            error = nil
        } catch {
            // 接口挂了也要先显示成员资料，四个入口显示 “--”，错误单独提示
            let fallback = services.member(resolved)
            metrics = MemberMetrics(member: fallback, familyName: metrics?.familyName ?? "")
            honorGroups = services.honors.groupsOf(fallback.title)
            self.error = error.localizedDescription
        }
        let currentMember = metrics?.member ?? services.member(resolved)
        loadFamilyMembersIfNeeded(memberId: resolved, familyId: currentMember.familyId)
        loading = false
    }

    /// 首页成员卡只展示选中成员所属家族的前三个头像；加载失败时保留已有缓存。
    private func loadFamilyMembersIfNeeded(memberId: String, familyId: String) {
        familyMembersTask?.cancel()
        guard let family = services.families.familyOfMember(
            memberId,
            hintFamilyId: familyId.isEmpty ? nil : familyId
        ) else {
            familyMembers = []
            return
        }
        familyMembersTask = Task { [weak self] in
            guard let self else { return }
            guard let members = try? await self.services.families.loadMembers(family) else { return }
            guard !Task.isCancelled, self.memberId == memberId else { return }
            self.familyMembers = members
        }
    }

    /// 演示数据：成员卡、近 7 天图表、乐迷值与荣誉记录都有内容。
    private func loadDemo() {
        familyMembersTask?.cancel()
        familyMembersTask = nil
        families = [
            Family(
                id: "demo-family",
                name: "石榴裙",
                leader: "书欣的小尾巴",
                honor: "1,284,600",
                rank: "12",
                pkWin: "98",
                members: "36",
                weekHonor: "128460"
            ),
            Family(
                id: "demo-family-2",
                name: "虞你同行",
                members: "28",
                weekHonor: "52340"
            ),
            Family(
                id: "demo-family-3",
                name: "书欣小窝",
                members: "19",
                weekHonor: "22800"
            ),
            Family(
                id: "demo-family-4",
                name: "月亮船",
                members: "14",
                weekHonor: "9600"
            )
        ]

        let member = Member(
            itemId: "demo-member",
            title: "书欣的小尾巴",
            medal: "V87",
            fanBadge: "NO.0128",
            honor: "128460",
            artistName: "虞书欣",
            familyId: "demo-family"
        )
        var metrics = MemberMetrics(member: member, familyName: "石榴裙")
        familyMembers = [
            member,
            Member(
                itemId: "demo-member-2",
                title: "阿梨",
                artistName: "虞书欣",
                familyId: "demo-family"
            ),
            Member(
                itemId: "demo-member-3",
                title: "月亮邮差",
                artistName: "虞书欣",
                familyId: "demo-family"
            )
        ]
        metrics.weekRank = 12
        metrics.monthRank = 8
        metrics.weekTabName = "周榜"
        metrics.monthTabName = "月榜"
        metrics.rankScheme = "https://i2.y.qq.com/n3/medal?medal_id=3069960&enc_uin=demo-member"
        metrics.skinMedalId = "3069960"
        metrics.skinMedalName = "虞书欣的乐迷"
        metrics.skinMedalScheme = metrics.rankScheme
        metrics.skinCount = 9
        metrics.medalDesc = "24"
        metrics.fan = FanMedal(
            name: "乐迷值",
            pic: "https://y.gtimg.cn/music/photo_new/T001M9840031rIlo4Xka96_1.png",
            levelText: "V87",
            alias: "传奇乐迷",
            rankTitle: "乐迷榜",
            rankDesc: "第 12 名",
            current: 50546,
            upper: 60000
        )
        metrics.dailyHonor = [1260, 3480, 2150, 4620, 5180, 3860, 6140]
        metrics.hasHonorData = true
        self.metrics = metrics
        self.memberId = member.itemId

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let samples: [(String, Double, Int)] = [
            ("每日听歌", 1260, 0),
            ("分享歌曲", 320, 0),
            ("每日听歌", 980, -1),
            ("邀请新用户", 520, -1),
            ("每日听歌", 660, -2)
        ]
        var grouped: [String: [HonorRecord]] = [:]
        for (index, sample) in samples.enumerated() {
            guard let day = calendar.date(byAdding: .day, value: sample.2, to: today) else { continue }
            let date = formatter.string(from: day.addingTimeInterval(43_200))
            let record = HonorRecord(
                id: "demo-\(index)",
                taskName: sample.0,
                date: date,
                value: "\(Int(sample.1))"
            )
            grouped[Fmt.dateKey(date), default: []].append(record)
        }
        honorGroups = grouped.map { key, records in
            HonorDayGroup(
                dateKey: key,
                records: records,
                total: records.reduce(0) { $0 + $1.valueNumber },
                timestamp: records.compactMap { Fmt.parseHonorDate($0.date) }.first
            )
        }
        .sorted { ($0.timestamp ?? .distantPast) > ($1.timestamp ?? .distantPast) }

        error = nil
        loading = false
    }

    /// 家族页里总荣誉缺失（旧数据 / 分享链接）时补拉一次详情，避免卡片一直是空。
    private func refreshFamilyStatsIfNeeded(force: Bool = false) async {
        let current = services.families.families
        guard force || !refreshedFamilyStats else { return }
        refreshedFamilyStats = true
        for family in current where FamilyRepository.hasHonor(family) == false {
            _ = await services.families.refreshStats(family)
        }
    }

    /// 家族本周荣誉值（唯一来源）。
    func weekHonor(of family: Family) -> Double {
        services.stats.weekHonor(family)
    }

    /// 近 7 天横坐标：11/18 … 11/24
    var dayLabels: [String] { DayLabels.recent7 }
}
