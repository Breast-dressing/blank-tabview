import Foundation
import SwiftUI

// MARK: - 数据点

/// 家族每日荣誉值明细（图表下面那份记录列表用）。
struct FamilyDayRecord: Identifiable, Hashable {
    var dateKey: String
    var label: String
    var total: Double
    var id: String { dateKey }
}

/// 图表上的一天：上端取 `total`，下端取 `paid`。
struct FamilyDayPoint: Identifiable, Hashable {
    var index: Int
    var date: Date
    var total: Double
    var paid: Double
    var id: Int { index }
}

// MARK: - Model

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
    @Published var expanded = false

    /// 图表展示的日期范围（含首尾），改动后自动重算。
    @Published var rangeStart: Date {
        didSet { refreshChart() }
    }

    @Published var rangeEnd: Date {
        didSet { refreshChart() }
    }

    /// 图表最多回看的天数，避免一次画太多点。
    static let maxDays = 92

    init(family: Family) {
        self.family = family
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        rangeEnd = today
        rangeStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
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
            reconcileHonor(Self.demoDayValues)
            refreshChart()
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
        refreshChart()
        loading = false
    }

    /// 明细列表固定看最近 7 天。
    static let historyDays = 7

    func computeHonor() {
        let totals = services.stats.weekTotals(family, members: members, days: Self.historyDays)
        guard totals.values.count == Self.historyDays else { return }
        reconcileHonor(totals.values)
    }

    /// 本周荣誉值 + 明细列表。
    private func reconcileHonor(_ values: [Double]) {
        weekTotal = values.reduce(0, +)
        buildDayRecords(values)
    }

    /// 按当前展示范围重算图表。
    func refreshChart() {
        let range = displayRange
        if isDemo {
            let demo = Self.demoChart(from: range.start, to: range.end)
            applyChart(dates: demo.dates, values: demo.totals, paid: demo.paid)
            return
        }
        let buckets = services.stats.buckets(family, members: members, from: range.start, to: range.end)
        applyChart(dates: buckets.map(\.start), values: buckets.map(\.total), paid: buckets.map(\.paid))
    }

    private func applyChart(dates: [Date], values: [Double], paid: [Double]) {
        var points: [FamilyDayPoint] = []
        for index in dates.indices {
            points.append(
                FamilyDayPoint(
                    index: index,
                    date: dates[index],
                    total: index < values.count ? values[index] : 0,
                    paid: index < paid.count ? paid[index] : 0
                )
            )
        }
        chartPoints = points
    }

    /// 本日荣誉值：最近 7 天的最后一天。
    var todayTotal: Double {
        dayRecords.first?.total ?? 0
    }

    /// 实际展示的范围：结束不晚于今天，跨度不超过 `maxDays`。
    private var displayRange: (start: Date, end: Date) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let end = min(calendar.startOfDay(for: rangeEnd), today)
        let limit = calendar.date(byAdding: .day, value: -(Self.maxDays - 1), to: end) ?? end
        let start = max(min(calendar.startOfDay(for: rangeStart), end), limit)
        return (start, end)
    }

    /// 图表顶部展示的时间文案。
    var rangeLabel: String {
        let range = displayRange
        let calendar = Calendar.current
        let head = Self.slashDay(range.start)
        if calendar.isDate(range.end, inSameDayAs: Date()) {
            return "\(head) – 今天"
        }
        return "\(head) – \(Self.slashDay(range.end))"
    }

    /// X 轴刻度：最多 6 个，末位固定是最后一天。
    var axisDates: [Date] {
        let count = chartPoints.count
        guard count > 0 else { return [] }
        let step = max(1, Int(ceil(Double(count) / 6.0)))
        var dates: [Date] = []
        var index = 0
        while index < count {
            dates.append(chartPoints[index].date)
            index += step
        }
        if let last = chartPoints.last?.date, dates.last != last {
            dates.append(last)
        }
        return dates
    }

    /// 相邻两天的间隔。
    var chartGap: TimeInterval { 86_400 }

    /// 横轴左右各留半天，首尾点与标签才不被切。
    var chartDomain: ClosedRange<Date> {
        guard let first = chartPoints.first?.date, let last = chartPoints.last?.date else {
            let now = Date()
            return now...(now.addingTimeInterval(86_400))
        }
        let half = chartGap / 2
        return first.addingTimeInterval(-half)...last.addingTimeInterval(half)
    }

    /// Y 轴上限：完全没有数据时也给一段可视范围，图表照常显示。
    var chartMax: Double {
        let peak = max(chartPoints.map { max($0.total, $0.paid) }.max() ?? 0, 0)
        return peak > 0 ? peak * 1.12 : 1_000
    }

    /// 轴标签：最后一天写「今天」，其余写月/日。
    func axisLabel(for date: Date) -> String {
        let calendar = Calendar.current
        if let last = chartPoints.last?.date, calendar.isDate(date, inSameDayAs: last) {
            return "今天"
        }
        return Self.monthDay(date)
    }

    private static func slashDay(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)/\(parts.day ?? 0)"
    }

    private static func monthDay(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)月\(parts.day ?? 0)日"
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

    private static let demoDayValues: [Double] = [1260, 3480, 2150, 4620, 5180, 3860, 6140]
    private static let demoDayPaid: [Double] = [320, 1280, 460, 1520, 2380, 940, 2960]

    private static func demoChart(
        from start: Date,
        to end: Date
    ) -> (dates: [Date], totals: [Double], paid: [Double]) {
        let calendar = Calendar.current
        let last = calendar.startOfDay(for: end)
        var dates: [Date] = []
        var totals: [Double] = []
        var paid: [Double] = []
        var day = calendar.startOfDay(for: start)
        var index = 0
        while day <= last, index < 400 {
            dates.append(day)
            let boost = 1 + Double(index / demoDayValues.count) * 0.12
            totals.append((demoDayValues[index % demoDayValues.count] * boost).rounded())
            paid.append((demoDayPaid[index % demoDayPaid.count] * boost).rounded())
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
            index += 1
        }
        return (dates, totals, paid)
    }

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
