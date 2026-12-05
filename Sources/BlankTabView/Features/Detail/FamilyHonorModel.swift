import Foundation
import SwiftUI

// MARK: - 范围

/// 图表右下角的范围切换：日 / 周 / 月 / 年。
enum HonorRange: String, CaseIterable, Identifiable {
    case day = "日"
    case week = "周"
    case month = "月"
    case year = "年"

    var id: String { rawValue }

    var unit: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }

    /// 展示的段数。
    var count: Int {
        switch self {
        case .day: return 7
        case .week: return 8
        case .month: return 6
        case .year: return 5
        }
    }
}

// MARK: - 数据点

/// 家族每日荣誉值明细（图表下面那份记录列表用）。
struct FamilyDayRecord: Identifiable, Hashable {
    var dateKey: String
    var label: String
    var total: Double
    var id: String { dateKey }
}

/// 图表上的一段（日/周/月/年）：实心圆取 `total`，空心圆取 `paid`。
struct FamilyDayPoint: Identifiable, Hashable {
    var index: Int
    var date: Date
    var total: Double
    var paid: Double
    var id: Int { index }
}

/// 图表上的标准值横线，`from`/`to` 是当前范围里的段下标。
struct FamilyHonorStandard: Identifiable, Hashable {
    var value: Double
    var from: Int
    var to: Int
    var id: String { "\(value)-\(from)-\(to)" }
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

    /// 图表里的标准值线，空数组则不画。
    @Published private(set) var standards: [FamilyHonorStandard] = []

    /// 图表展示范围，切换后重排所有点与线。
    @Published var range: HonorRange = .day {
        didSet {
            guard oldValue != range else { return }
            refreshChart()
        }
    }

    init(family: Family) {
        self.family = family
        if ProcessInfo.processInfo.arguments.contains("-demoWeek") {
            range = .week
        }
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

    /// 按当前范围重排图表（切换范围时点、线全部移到新范围对应位置）。
    func refreshChart() {
        if isDemo {
            let demo = Self.demoChart(range)
            standards = demo.standards
            applyChart(dates: demo.dates, values: demo.values, paid: demo.paid)
            return
        }

        let buckets = services.stats.buckets(family, members: members, unit: range.unit, count: range.count)
        guard buckets.count == range.count else {
            standards = []
            chartPoints = []
            return
        }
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

    /// X 轴刻度：每段一个。
    var axisDates: [Date] {
        chartPoints.map(\.date)
    }

    /// 相邻两段的间隔。
    var chartGap: TimeInterval {
        if chartPoints.count >= 2 {
            return max(chartPoints[1].date.timeIntervalSince(chartPoints[0].date), 3600)
        }
        switch range {
        case .day: return 86_400
        case .week: return 604_800
        case .month: return 2_592_000
        case .year: return 31_536_000
        }
    }

    /// 横轴左右各留半段，首尾点与标签才不被切。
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

    /// 轴标签随范围变化。
    func axisLabel(for date: Date) -> String {
        let calendar = Calendar.current
        let isLast = chartPoints.last.map { calendar.isDate(date, inSameDayAs: $0.date) } ?? false
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        switch range {
        case .day:
            if isLast { return "今天" }
            return "\(parts.month ?? 0)/\(parts.day ?? 0)"
        case .week:
            if isLast { return "本周" }
            return "\(parts.month ?? 0)/\(parts.day ?? 0)"
        case .month:
            return "\(parts.month ?? 0)月"
        case .year:
            return "\(parts.year ?? 0)"
        }
    }

    /// 标准值线起点：对齐到第 `from` 段。
    func standardStart(_ standard: FamilyHonorStandard) -> Date {
        guard !chartPoints.isEmpty else { return chartDomain.lowerBound }
        let index = min(max(standard.from, 0), chartPoints.count - 1)
        return chartPoints[index].date.addingTimeInterval(-chartGap * 0.4)
    }

    /// 标准值线终点：对齐到第 `to` 段。
    func standardEnd(_ standard: FamilyHonorStandard) -> Date {
        guard !chartPoints.isEmpty else { return chartDomain.upperBound }
        let index = min(max(standard.to, 0), chartPoints.count - 1)
        return chartPoints[index].date.addingTimeInterval(chartGap * 0.4)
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

    private static let demoWeekValues: [Double] = [18200, 24600, 15800, 31200, 28900, 35400, 27300, 38600]
    private static let demoWeekPaid: [Double] = [6100, 8200, 4900, 11400, 9800, 13600, 9100, 15200]

    private static let demoMonthValues: [Double] = [82000, 96000, 74000, 118000, 104000, 132000]
    private static let demoMonthPaid: [Double] = [27000, 32000, 24000, 41000, 36000, 47000]

    private static let demoYearValues: [Double] = [640000, 780000, 910000, 860000, 1080000]
    private static let demoYearPaid: [Double] = [210000, 260000, 300000, 290000, 360000]

    private static func demoChart(
        _ range: HonorRange
    ) -> (dates: [Date], values: [Double], paid: [Double], standards: [FamilyHonorStandard]) {
        let calendar = Calendar.current
        let now = Date()
        let dates: [Date] = stride(from: range.count - 1, through: 0, by: -1).compactMap {
            HonorRepository.bucketStart(now, unit: range.unit, back: $0, calendar: calendar)
        }
        switch range {
        case .day:
            return (
                dates,
                demoDayValues,
                demoDayPaid,
                [
                    FamilyHonorStandard(value: 2500, from: 0, to: 3),
                    FamilyHonorStandard(value: 4500, from: 4, to: 6)
                ]
            )
        case .week:
            return (
                dates,
                demoWeekValues,
                demoWeekPaid,
                [
                    FamilyHonorStandard(value: 24000, from: 0, to: 4),
                    FamilyHonorStandard(value: 33000, from: 5, to: 7)
                ]
            )
        case .month:
            return (
                dates,
                demoMonthValues,
                demoMonthPaid,
                [
                    FamilyHonorStandard(value: 90000, from: 0, to: 2),
                    FamilyHonorStandard(value: 120000, from: 3, to: 5)
                ]
            )
        case .year:
            return (
                dates,
                demoYearValues,
                demoYearPaid,
                [
                    FamilyHonorStandard(value: 700000, from: 0, to: 2),
                    FamilyHonorStandard(value: 950000, from: 3, to: 4)
                ]
            )
        }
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
