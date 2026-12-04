import Charts
import SwiftUI

// MARK: - Model

/// 家族每日荣誉值明细（图表下面那份记录列表用）。
struct FamilyDayRecord: Identifiable, Hashable {
    var dateKey: String
    var label: String
    var total: Double
    var id: String { dateKey }
}

@MainActor
final class FamilyDetailModel: ObservableObject {
    private let services = AppServices.shared
    let family: Family

    @Published private(set) var members: [Member] = []
    @Published private(set) var loading = true
    @Published private(set) var error: String?
    @Published private(set) var weekTotal: Double = 0
    @Published private(set) var lastWeekTotal: Double = 0
    @Published private(set) var dayValues: [Double] = Array(repeating: 0, count: 7)
    @Published private(set) var hasHonorData = false
    @Published private(set) var dayRecords: [FamilyDayRecord] = []
    @Published var expanded = false

    init(family: Family) {
        self.family = family
    }

    /// 最新家族数据（总荣誉缺失时会重新拉一次详情）。
    var currentFamily: Family {
        services.families.families.first { $0.id == family.id } ?? family
    }

    /// 总荣誉：接口原文直出，不做任何处理。
    var honorText: String {
        let honor = currentFamily.honor
        return honor.isEmpty ? "--" : honor
    }

    /// 仅用于 CI 截图核对。
    static let demoFamily = Family(
        id: "demo-family",
        name: "石榴裙",
        sign: "每天多攒一点荣誉值",
        honor: "1,284,600",
        rank: "12",
        pkWin: "98",
        members: "36"
    )

    private var isDemo: Bool {
        ProcessInfo.processInfo.arguments.contains("-demoFamily")
    }

    func load() async {
        loading = true
        error = nil
        if isDemo {
            members = Self.demoMembers
            reconcileHonor(Self.demoDayValues, hasData: true)
            loading = false
            return
        }
        if FamilyRepository.hasHonor(currentFamily) == false {
            _ = await services.families.refreshStats(family)
        }
        let serviceRef = services
        let familyRef = family
        do {
            let list = try await AsyncTimeout.run(seconds: 30) {
                try await serviceRef.families.loadMembers(familyRef, force: true)
            }
            members = list
        } catch {
            let cached = services.store.familyMembers(family.id)
            members = cached
            self.error = cached.isEmpty ? error.localizedDescription : nil
        }
        computeHonor()
        loading = false
    }

    func computeHonor() {
        let totals = services.stats.weekTotals(family, members: members, days: 14)
        let values = totals.values
        guard values.count == 14 else { return }
        reconcileHonor(Array(values.suffix(7)), hasData: totals.hasData, lastWeek: values.prefix(7))
    }

    /// 近 7 天 → 本周 / 上周 / 图表 / 明细一次性对齐。
    private func reconcileHonor(_ last7: [Double], hasData: Bool, lastWeek: ArraySlice<Double>? = nil) {
        if let lastWeek {
            lastWeekTotal = lastWeek.reduce(0, +)
        } else {
            lastWeekTotal = Self.demoLastWeekTotal
        }
        weekTotal = last7.reduce(0, +)
        dayValues = last7
        hasHonorData = hasData
        buildDayRecords(last7)
    }

    /// 最近 7 天逐日明细，记录列表按新→旧展示。
    private func buildDayRecords(_ values: [Double]) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let records: [FamilyDayRecord] = values.enumerated().compactMap { offset, value in
            guard let date = calendar.date(byAdding: .day, value: offset - (values.count - 1), to: today) else {
                return nil
            }
            let key = Fmt.date(date)
            return FamilyDayRecord(dateKey: key, label: Fmt.dayLabel(key), total: value)
        }
        dayRecords = records.reversed()
    }

    /// 图表上方那句结论，对照上 / 本周差值。
    var honorSummary: String {
        guard hasHonorData else { return "还没有导入荣誉记录。" }
        let diff = weekTotal - lastWeekTotal
        if diff > 0 { return "本周家族荣誉比上周多 \(Fmt.thousands(diff))。" }
        if diff < 0 { return "本周家族荣誉比上周少 \(Fmt.thousands(-diff))。" }
        return "本周家族荣誉与上周持平。"
    }

    var topMembers: [Member] { Array(members.prefix(5)) }

    /// 不达标：荣誉值 < 500，按荣誉升序。
    var belowThreshold: [Member] {
        let list = members
            .filter { Fmt.parseNumber($0.honor) < 500 }
            .sorted { Fmt.parseNumber($0.honor) < Fmt.parseNumber($1.honor) }
        return expanded ? list : Array(list.prefix(3))
    }

    var belowCount: Int { members.filter { Fmt.parseNumber($0.honor) < 500 }.count }

    // MARK: - 截图用数据

    private static let demoDayValues: [Double] = [1260, 3480, 2150, 4620, 5180, 3860, 6140]
    private static let demoLastWeekTotal: Double = 15800

    private static let demoMembers: [Member] = [
        Member(itemId: "d1", title: "书欣的小尾巴", honor: "128460", medal: "V87", artistName: "虞书欣"),
        Member(itemId: "d2", title: "柚子不加糖", honor: "96210", medal: "V72", artistName: "虞书欣"),
        Member(itemId: "d3", title: "阿柚", honor: "73400", medal: "V65", artistName: "虞书欣"),
        Member(itemId: "d4", title: "晚风", honor: "4820", medal: "V31", artistName: "虞书欣"),
        Member(itemId: "d5", title: "半糖去冰", honor: "320", medal: "V12", artistName: "虞书欣")
    ]
}

// MARK: - View

struct FamilyDetailView: View {
    @StateObject private var model: FamilyDetailModel

    init(family: Family) {
        _model = StateObject(wrappedValue: FamilyDetailModel(family: family))
    }

    var body: some View {
        DetailScroll {
            profileCard
            honorCard
            membersCard
            if model.belowCount > 0 { belowCard }

            if model.loading {
                StateNotice(title: "正在读取家族成员…", progress: true)
            } else if let error = model.error {
                StateNotice(title: "成员加载失败", message: error, actionTitle: "重试") {
                    Task { await model.load() }
                }
            }
        }
        .navigationTitle(model.currentFamily.name.isEmpty ? "家族详情" : model.currentFamily.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    private var profileCard: some View {
        InfoCard {
            HStack(spacing: 12) {
                AvatarCircle(urlString: model.currentFamily.avatar, size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.currentFamily.name.isEmpty ? "家族" : model.currentFamily.name)
                        .font(.system(size: 19, weight: .bold))
                        .lineLimit(1)
                    if !model.currentFamily.sign.isEmpty {
                        Text(model.currentFamily.sign)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }

            HStack(alignment: .top, spacing: 0) {
                stat("总荣誉值", model.honorText)
                stat("周排名", Fmt.rank(model.currentFamily.rank))
                stat("PK胜场", model.currentFamily.pkWin)
                memberCountStat
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var memberCountStat: some View {
        NavigationLink(value: ProfileDestination.memberList(model.currentFamily)) {
            VStack(spacing: 5) {
                Text("\(model.currentFamily.memberCount)")
                    .font(.system(size: 18, weight: .bold))
                    .monospacedDigit()
                HStack(spacing: 2) {
                    Text("成员数").font(.system(size: 11))
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var honorCard: some View {
        FamilyHonorCard(model: model)
    }

    private var membersCard: some View {
        InfoCard {
            HStack {
                Text("成员")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                NavigationLink(value: ProfileDestination.memberList(model.currentFamily)) {
                    HStack(spacing: 2) {
                        Text("查看全部")
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if model.topMembers.isEmpty {
                Text(model.loading ? "正在读取成员…" : "暂无成员数据")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(model.topMembers) { member in
                        NavigationLink(value: ProfileDestination.member(member.itemId)) {
                            MemberSimpleRow(member: member)
                        }
                        .buttonStyle(.plain)
                        if member.itemId != model.topMembers.last?.itemId {
                            Divider().padding(.leading, 44)
                        }
                    }
                }
            }
        }
    }

    private var belowCard: some View {
        InfoCard {
            HStack {
                Text("待提升成员")
                    .font(.system(size: 16, weight: .semibold))
                Text("\(model.belowCount) 人")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            VStack(spacing: 0) {
                ForEach(model.belowThreshold) { member in
                    HStack(spacing: 10) {
                        AvatarCircle(urlString: member.pic, size: 32)
                        Text(member.title)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                        Text("荣誉 \(member.honor)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Plate(text: "未达标", filled: true)
                    }
                    .padding(.vertical, 7)
                }
            }

            if model.belowCount > 3 {
                Button(model.expanded ? "收起" : "展开全部") {
                    model.expanded.toggle()
                }
                .font(.system(size: 12))
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
        }
    }
}

// MARK: - 家族荣誉卡

/// 照 Health 步数卡那种结构：图标标题 + 结论句 + 分隔线 + 两个大数字 + 原生折线图 + 逐日明细。
struct FamilyHonorCard: View {
    @ObservedObject var model: FamilyDetailModel

    private struct DayPoint: Identifiable {
        let index: Int
        let value: Double
        var id: Int { index }
    }

    private var dayPoints: [DayPoint] {
        model.dayValues.enumerated().map { DayPoint(index: $0.offset, value: $0.element) }
    }

    private var dayMax: Double {
        max(model.dayValues.max() ?? 0, 1)
    }

    var body: some View {
        InfoCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.orange)
                    Text("家族荣誉")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.orange)
                }

                Text(model.honorSummary)
                    .font(.system(size: 17, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)

                Divider()
                    .padding(.vertical, 14)

                HStack(alignment: .top, spacing: 12) {
                    heroStat(label: "本周", value: model.weekTotal, color: .orange)
                    Spacer(minLength: 12)
                    heroStat(label: "上周", value: model.lastWeekTotal, color: .secondary)
                }

                if model.hasHonorData {
                    honorChart
                    honorAxis
                } else {
                    Text("还没有导入荣誉记录，导入后这里会按天汇总。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                }

                Divider()
                    .padding(.vertical, 12)

                dayRecordList
            }
        }
    }

    private func heroStat(label: String, value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                Text(label)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Fmt.thousands(value))
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(color)
                Text("荣誉")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color.opacity(0.85))
            }
        }
    }

    private var honorChart: some View {
        Chart(dayPoints) { point in
            AreaMark(
                x: .value("日", point.index),
                y: .value("荣誉值", point.value)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [Color.orange.opacity(0.22), Color.orange.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            LineMark(
                x: .value("日", point.index),
                y: .value("荣誉值", point.value)
            )
            .foregroundStyle(Color.orange)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.monotone)

            if point.index == dayPoints.count - 1 {
                PointMark(
                    x: .value("日", point.index),
                    y: .value("荣誉值", point.value)
                )
                .foregroundStyle(Color.orange)
                .symbolSize(36)
            }
        }
        .chartYScale(domain: 0...dayMax)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 140)
        .padding(.top, 10)
    }

    private var honorAxis: some View {
        VStack(spacing: 5) {
            DashedRule()
            HStack {
                Text(DayLabels.recent7.first ?? "")
                Spacer()
                Text("今天")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var dayRecordList: some View {
        if model.dayRecords.isEmpty {
            Text("暂无荣誉值记录")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        } else {
            VStack(spacing: 0) {
                ForEach(model.dayRecords) { record in
                    HStack {
                        Text(record.label)
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text("+\(Fmt.thousands(record.total))")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.orange)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }
}

// MARK: - 行

struct MemberSimpleRow: View {
    let member: Member

    var body: some View {
        HStack(spacing: 10) {
            AvatarCircle(urlString: member.pic, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.title.isEmpty ? "未知成员" : member.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                if !member.medalText.isEmpty {
                    Text(member.medalText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Text("荣誉 \(member.honor)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

#Preview {
    NavigationStack {
        FamilyDetailView(family: Family(id: "1", name: "石榴裙"))
    }
}
