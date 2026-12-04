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

/// 柱状图的一天（近 35 天）。
struct FamilyDayPoint: Identifiable, Hashable {
    var index: Int
    var date: Date
    var total: Double
    var isCurrentWeek: Bool
    var id: Int { index }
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
    @Published private(set) var dayRecords: [FamilyDayRecord] = []
    @Published private(set) var chartPoints: [FamilyDayPoint] = []
    @Published private(set) var hasHonorData = false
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
            reconcileHonor(Self.demoOlderValues + Self.demoLastWeekValues + Self.demoWeekValues, hasData: true)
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

    /// 柱状图取近 35 天。
    static let historyDays = 35

    func computeHonor() {
        let totals = services.stats.weekTotals(family, members: members, days: Self.historyDays)
        let values = totals.values
        guard values.count == Self.historyDays else { return }
        reconcileHonor(values, hasData: totals.hasData)
    }

    /// 近 35 天 → 柱状图 / 本周 / 上周 / 明细一次性对齐。
    private func reconcileHonor(_ values: [Double], hasData: Bool) {
        let week = Array(values.suffix(7))
        let previous = Array(values.suffix(14).prefix(7))
        weekTotal = week.reduce(0, +)
        lastWeekTotal = previous.reduce(0, +)
        hasHonorData = hasData
        buildChart(values)
        buildDayRecords(week)
    }

    /// 近 35 天逐日柱子；最后 7 天是详情列表里那一周。
    private func buildChart(_ values: [Double]) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let weekStart = values.count - 7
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
                    isCurrentWeek: offset >= weekStart
                )
            )
        }
        chartPoints = points
    }

    /// 柱子太多，轴标签每 7 天一个，最后一个固定是今天。
    var axisDates: [Date] {
        var dates = chartPoints.filter { $0.index % 7 == 0 }.map(\.date)
        if let last = chartPoints.last?.date, dates.last != last { dates.append(last) }
        return dates
    }

    /// 轴标签：今天 / 11/28
    func axisLabel(for date: Date) -> String {
        let calendar = Calendar.current
        if let last = chartPoints.last, calendar.isDate(date, inSameDayAs: last.date) { return "今天" }
        let parts = calendar.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)/\(parts.day ?? 0)"
    }

    /// 详情列表那一周的第一天。
    var weekStartDate: Date? {
        chartPoints.first { $0.isCurrentWeek }?.date
    }

    /// 柱子按整天分箱（左边界对齐），横轴左右各留半天多，柱子和首尾标签才不被切。
    var chartDomain: ClosedRange<Date> {
        let calendar = Calendar.current
        guard let first = chartPoints.first?.date, let last = chartPoints.last?.date else {
            let now = Date()
            return now...(now.addingTimeInterval(86400))
        }
        let start = calendar.date(byAdding: .hour, value: -14, to: first) ?? first
        let end = calendar.date(byAdding: .hour, value: 38, to: last) ?? last
        return start...end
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

    private static let demoWeekValues: [Double] = [1260, 3480, 2150, 4620, 5180, 3860, 6140]
    private static let demoLastWeekValues: [Double] = [1800, 2200, 1600, 2400, 2600, 2100, 3100]
    private static let demoOlderValues: [Double] = [
        2100, 1800, 2600, 1400, 3100, 2200, 1900,
        2400, 1700, 2800, 1300, 3600, 2000, 2500,
        1600, 2900, 1200, 3300, 2700, 1500, 2300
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

// MARK: - 家族荣誉卡

/// 照 Health 步数卡那种结构：图标标题 + 结论句 + 分隔线 + 两个大数字 + 近 35 天柱状图 + 逐日明细。
struct FamilyHonorCard: View {
    @ObservedObject var model: FamilyDetailModel

    private var dayMax: Double {
        max(model.chartPoints.map(\.total).max() ?? 0, 1)
    }

    /// 详情列表那一周的高亮带：对齐最后 7 个整天。
    private var weekBand: (start: Date, end: Date) {
        let calendar = Calendar.current
        guard let start = model.weekStartDate, let last = model.chartPoints.last?.date else {
            let now = Date()
            return (now, now)
        }
        let day = calendar.date(byAdding: .day, value: 1, to: last) ?? last
        return (start, day)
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
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(color)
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

    /// 逐日柱子、近一周高亮带、坐标轴全部交给 Swift Charts，不再自绘。
    private var honorChart: some View {
        Chart {
            RectangleMark(
                xStart: .value("开始", weekBand.start),
                xEnd: .value("结束", weekBand.end),
                yStart: .value("底", 0),
                yEnd: .value("顶", dayMax)
            )
            .foregroundStyle(Color.orange.opacity(0.10))
            .annotation(position: .overlay, alignment: .top) {
                Text("本周")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.orange)
                    .padding(.top, 2)
            }

            ForEach(model.chartPoints) { point in
                BarMark(
                    x: .value("日", point.date, unit: .day),
                    y: .value("荣誉", point.total)
                )
                .foregroundStyle(point.isCurrentWeek ? Color.orange : Color.orange.opacity(0.45))
                .cornerRadius(1.5)
            }
        }
        .chartYScale(domain: 0...dayMax)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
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
        .frame(height: 150)
        .padding(.top, 8)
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
