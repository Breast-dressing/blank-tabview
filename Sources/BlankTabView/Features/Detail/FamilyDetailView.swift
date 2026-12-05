import Charts
import SwiftUI
import UIKit

// MARK: - Model

/// 家族每日荣誉值明细（图表下面那份记录列表用）。
struct FamilyDayRecord: Identifiable, Hashable {
    var dateKey: String
    var label: String
    var total: Double
    var id: String { dateKey }
}

/// 图表上的一天（近 7 天）：实心圆取 `total`，空心圆取 `paid`。
struct FamilyDayPoint: Identifiable, Hashable {
    var index: Int
    var date: Date
    var total: Double
    var paid: Double
    var id: Int { index }

    /// 标签落在当天正中（点按整天分箱）。
    var midDate: Date { date.addingTimeInterval(43200) }
}

/// 图表上的标准值横线，`from`/`to` 是近 7 天的下标区间（0 最早、6 今天）。
struct FamilyHonorStandard: Identifiable, Hashable {
    var value: Double
    var from: Int
    var to: Int
    var id: String { "\(value)-\(from)-\(to)" }
}

@MainActor
final class FamilyDetailModel: ObservableObject {
    private let services = AppServices.shared
    let family: Family

    @Published private(set) var members: [Member] = []
    @Published private(set) var loading = true
    @Published private(set) var error: String?
    @Published private(set) var weekTotal: Double = 0
    @Published private(set) var dayRecords: [FamilyDayRecord] = []
    @Published private(set) var chartPoints: [FamilyDayPoint] = []
    @Published private(set) var hasHonorData = false
    @Published var expanded = false

    /// 图表里的标准值线，空数组则不画。
    @Published var standards: [FamilyHonorStandard] = []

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
            standards = Self.demoStandards
            reconcileHonor(Self.demoWeekValues, paid: Self.demoPaidValues, hasData: true)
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

    /// 图表只画最近 7 天。
    static let historyDays = 7

    func computeHonor() {
        let totals = services.stats.weekTotals(family, members: members, days: Self.historyDays)
        let paid = services.stats.weekPaidTotals(family, members: members, days: Self.historyDays)
        guard totals.values.count == Self.historyDays else { return }
        reconcileHonor(totals.values, paid: paid.values, hasData: totals.hasData)
    }

    /// 近 7 天 → 本周合计 / 图表 / 明细一次性对齐。
    private func reconcileHonor(_ values: [Double], paid: [Double], hasData: Bool) {
        weekTotal = values.reduce(0, +)
        hasHonorData = hasData
        buildChart(values, paid: paid)
        buildDayRecords(values)
    }

    /// 近 7 天逐日数据点。
    private func buildChart(_ values: [Double], paid: [Double]) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var points: [FamilyDayPoint] = []
        for offset in 0..<values.count {
            guard let date = calendar.date(byAdding: .day, value: offset - (values.count - 1), to: today) else {
                continue
            }
            points.append(
                FamilyDayPoint(
                    index: offset,
                    date: date,
                    total: values[offset],
                    paid: offset < paid.count ? paid[offset] : 0
                )
            )
        }
        chartPoints = points
    }

    /// 本日荣誉值：最后一天。
    var todayTotal: Double {
        chartPoints.last?.total ?? 0
    }

    /// 每天一个轴标签，取当天中午。
    var axisDates: [Date] {
        chartPoints.map(\.midDate)
    }

    /// 轴标签：今天 / 11/28
    func axisLabel(for date: Date) -> String {
        let calendar = Calendar.current
        if let last = chartPoints.last, calendar.isDate(date, inSameDayAs: last.date) { return "今天" }
        let parts = calendar.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)/\(parts.day ?? 0)"
    }

    /// 点按整天分箱，横轴左右各留半天，首尾标签才不被切。
    var chartDomain: ClosedRange<Date> {
        let calendar = Calendar.current
        guard let first = chartPoints.first?.midDate, let last = chartPoints.last?.midDate else {
            let now = Date()
            return now...(now.addingTimeInterval(86400))
        }
        let start = calendar.date(byAdding: .hour, value: -12, to: first) ?? first
        let end = calendar.date(byAdding: .hour, value: 12, to: last) ?? last
        return start...end
    }

    /// 标准值线起点（`from` 那天的 0 点）。
    func standardStart(_ standard: FamilyHonorStandard) -> Date {
        let index = max(standard.from, 0)
        guard index < chartPoints.count else { return chartDomain.lowerBound }
        return chartPoints[index].date
    }

    /// 标准值线终点（`to` 那天的 24 点）。
    func standardEnd(_ standard: FamilyHonorStandard) -> Date {
        let index = min(standard.to, chartPoints.count - 1)
        guard index >= 0, index < chartPoints.count else { return chartDomain.upperBound }
        return chartPoints[index].date.addingTimeInterval(86400)
    }

    /// 最近 7 天逐日明细，记录列表按新→旧展示。
    private func buildDayRecords(_ values: [Double]) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var records: [FamilyDayRecord] = []
        for offset in 0..<values.count {
            guard let date = calendar.date(byAdding: .day, value: offset - (values.count - 1), to: today) else {
                continue
            }
            let key = Fmt.date(date)
            records.append(FamilyDayRecord(dateKey: key, label: Fmt.dayLabel(key), total: values[offset]))
        }
        dayRecords = records.reversed()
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

    private static let demoWeekValues: [Double] = [1260, 3480, 2150, 4620, 5180, 3860, 6140]

    private static let demoPaidValues: [Double] = [320, 1280, 460, 1520, 2380, 940, 2960]

    private static let demoStandards: [FamilyHonorStandard] = [
        FamilyHonorStandard(value: 2500, from: 0, to: 3),
        FamilyHonorStandard(value: 4500, from: 4, to: 6)
    ]

    private static let demoMembers: [Member] = [
        demoMember("d1", "书欣的小尾巴", "V87", "128460"),
        demoMember("d2", "柚子不加糖", "V72", "96210"),
        demoMember("d3", "阿柚", "V65", "73400"),
        demoMember("d4", "晚风", "V31", "4820"),
        demoMember("d5", "半糖去冰", "V12", "320")
    ]

    private static func demoMember(_ id: String, _ title: String, _ medal: String, _ honor: String) -> Member {
        Member(itemId: id, title: title, medal: medal, honor: honor, artistName: "虞书欣")
    }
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

// MARK: - 荣誉值贡献卡

/// 标题 + 本日/本周两个数 + 近 7 天圆点图 + 逐日明细。
struct FamilyHonorCard: View {
    @ObservedObject var model: FamilyDetailModel

    private var dayMax: Double {
        max((model.chartPoints.map(\.total).max() ?? 0) * 1.12, 1)
    }

    var body: some View {
        InfoCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 14) {
                    Text("荣誉值贡献")
                        .font(.system(size: 17, weight: .semibold))
                    Spacer(minLength: 8)
                    headerStat("本日荣誉值", Fmt.thousands(model.todayTotal))
                    headerStat("本周荣誉值", Fmt.thousands(model.weekTotal))
                }

                Divider()
                    .padding(.vertical, 12)

                if model.hasHonorData {
                    honorChart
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

    private func headerStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
        }
    }

    /// 实心圆=当日最终荣誉值，空心圆=当日付费荣誉值；只连两圆，空心圆下方不落线。全部用 Swift Charts 原生 Mark。
    private var honorChart: some View {
        Chart {
            ForEach(model.standards) { standard in
                RuleMark(
                    xStart: .value("起", model.standardStart(standard)),
                    xEnd: .value("止", model.standardEnd(standard)),
                    y: .value("标准值", standard.value)
                )
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .foregroundStyle(Color(uiColor: .systemGray))
                .annotation(position: .top, alignment: .leading, spacing: 2) {
                    Text("标准值 \(Fmt.thousands(standard.value))")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(model.chartPoints) { point in
                LineMark(
                    x: .value("日", point.midDate),
                    y: .value("付费荣誉值", point.paid),
                    series: .value("段", point.index * 2)
                )
                .foregroundStyle(Color.primary)
                .lineStyle(StrokeStyle(lineWidth: 1.2))

                LineMark(
                    x: .value("日", point.midDate),
                    y: .value("荣誉值", point.total),
                    series: .value("段", point.index * 2 + 1)
                )
                .foregroundStyle(Color.primary)
                .lineStyle(StrokeStyle(lineWidth: 1.2))

                PointMark(
                    x: .value("日", point.midDate),
                    y: .value("荣誉值", point.total)
                )
                .foregroundStyle(Color.primary)
                .symbol {
                    Circle()
                        .fill(Color.primary)
                        .frame(width: 9, height: 9)
                }

                PointMark(
                    x: .value("日", point.midDate),
                    y: .value("付费荣誉值", point.paid)
                )
                .foregroundStyle(Color.primary)
                .symbol {
                    Circle()
                        .strokeBorder(Color.primary, lineWidth: 1.5)
                        .background(Circle().fill(Color(uiColor: .systemBackground)))
                        .frame(width: 9, height: 9)
                }
            }
        }
        .chartYScale(domain: 0...dayMax)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color(uiColor: .systemGray5))
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(Fmt.thousands(number))
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartXScale(domain: model.chartDomain)
        .chartXAxis {
            AxisMarks(values: model.axisDates) { value in
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(model.axisLabel(for: date))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(height: 170)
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
