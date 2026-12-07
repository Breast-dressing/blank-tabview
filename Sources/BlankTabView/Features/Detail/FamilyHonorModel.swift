import Foundation
import SwiftUI

// MARK: - 数据点

/// 图表上的一天：上端取 `total`，下端取 `paid`。
struct FamilyDayPoint: Identifiable, Hashable {
    var index: Int
    var date: Date
    var total: Double
    var paid: Double
    var id: Int { index }
}

// MARK: - 成员合计

/// 展示时间范围内某位成员的荣誉值合计（分享图片用）。
struct FamilyMemberTotal: Identifiable, Hashable {
    var id: String
    var name: String
    var total: Double
}

// MARK: - Model

@MainActor
final class FamilyDetailModel: ObservableObject {
    private let services = AppServices.shared
    let family: Family

    @Published private(set) var members: [Member] = []
    @Published private(set) var loading = true
    @Published private(set) var error: String?
    @Published private(set) var chartPoints: [FamilyDayPoint] = []
    /// 展示时间范围内每位成员的荣誉值合计（按合计降序）。
    @Published private(set) var memberTotals: [FamilyMemberTotal] = []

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
        leader: "书欣的小尾巴",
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
        refreshChart()
        loading = false
    }

    /// 按当前展示范围重算图表。
    func refreshChart() {
        let range = displayRange
        if isDemo {
            let demo = Self.demoChart(from: range.start, to: range.end)
            applyChart(dates: demo.dates, values: demo.totals, paid: demo.paid)
            refreshMemberTotals(range: range, memberTotal: demo.totals.reduce(0, +))
            return
        }
        let buckets = services.stats.buckets(family, members: members, from: range.start, to: range.end)
        applyChart(dates: buckets.map(\.start), values: buckets.map(\.total), paid: buckets.map(\.paid))
        refreshMemberTotals(range: range, memberTotal: nil)
    }

    /// 每位成员在展示时间范围内的荣誉值合计，按合计降序。
    private func refreshMemberTotals(range: (start: Date, end: Date), memberTotal demoTotal: Double?) {
        let list = members.filter { !$0.title.isEmpty }
        guard !list.isEmpty else {
            memberTotals = []
            return
        }
        if let demoTotal {
            // 截图用数据：按成员总荣誉占比分摊区间合计，保证与图表总量一致。
            let weights = list.map { max(Fmt.parseNumber($0.honor), 0) }
            let sum = weights.reduce(0, +)
            memberTotals = list.indices
                .map { index -> FamilyMemberTotal in
                    let member = list[index]
                    let share = sum > 0 ? demoTotal * weights[index] / sum : demoTotal / Double(list.count)
                    return FamilyMemberTotal(id: member.itemId, name: member.title, total: share.rounded())
                }
                .sorted { $0.total > $1.total }
            return
        }
        memberTotals = list
            .map { member in
                let total = services.honors
                    .familyBuckets([member.title], from: range.start, to: range.end)
                    .reduce(0) { $0 + $1.total }
                return FamilyMemberTotal(id: member.itemId, name: member.title, total: total)
            }
            .sorted { $0.total > $1.total }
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

    /// 分享图上的时间范围：完整日期，如 2025.11.30至2025.12.07。
    var shareRangeLabel: String {
        let range = displayRange
        return "\(Self.dotDay(range.start))至\(Self.dotDay(range.end))"
    }

    /// 当前展示时间范围内的荣誉值总和。
    var rangeTotal: Double {
        chartPoints.reduce(0) { $0 + $1.total }
    }

    /// 分享图第二行：族长。
    var shareLeaderText: String {
        let name = currentFamily.leader.trimmingCharacters(in: .whitespacesAndNewlines)
        return "族长：\(name.isEmpty ? "--" : name)"
    }

    /// 分享图第二行：PK 胜场。
    var sharePKText: String {
        let wins = currentFamily.pkWin.trimmingCharacters(in: .whitespacesAndNewlines)
        return "PK：\(wins.isEmpty ? "--" : wins)"
    }

    /// 分享图上的累计荣誉值：纯数字，不带千分位。
    var rangeTotalText: String { String(Int(rangeTotal.rounded())) }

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

    /// X 轴刻度文案：月/日，两位数字。
    func axisLabel(for date: Date) -> String {
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        return String(format: "%02d/%02d", parts.month ?? 0, parts.day ?? 0)
    }

    private static func slashDay(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)/\(parts.day ?? 0)"
    }

    private static func dotDay(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d.%02d.%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// 不达标：荣誉值 < 500，按荣誉升序。
    var belowMembers: [Member] {
        members
            .filter { Fmt.parseNumber($0.honor) < 500 }
            .sorted { Fmt.parseNumber($0.honor) < Fmt.parseNumber($1.honor) }
    }

    /// 成员列表：不达标的排前面，最多展示 5 名。
    var displayMembers: [Member] {
        let below = belowMembers
        let ids = Set(below.map(\.itemId))
        let rest = members.filter { !ids.contains($0.itemId) }
        return Array((below + rest).prefix(5))
    }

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
        demoMember("d5", "半糖去冰", "V12", "320"),
        demoMember("d6", "小鹿乱撞", "V58", "58300"),
        demoMember("d7", "橘子汽水", "V44", "41200"),
        demoMember("d8", "云朵收藏家", "V39", "35600"),
        demoMember("d9", "桃桃乌龙", "V35", "30150"),
        demoMember("d10", "不吃香菜", "V33", "27800"),
        demoMember("d11", "咸鱼翻身", "V29", "22400"),
        demoMember("d12", "夏至未至", "V27", "19800"),
        demoMember("d13", "苏打水", "V24", "16300"),
        demoMember("d14", "阿喵", "V22", "14200"),
        demoMember("d15", "一颗糖", "V20", "12600"),
        demoMember("d16", "米粒", "V18", "10800"),
        demoMember("d17", "卷卷", "V17", "9700"),
        demoMember("d18", "木木", "V16", "8600"),
        demoMember("d19", "南风知我意", "V15", "7800"),
        demoMember("d20", "甜筒", "V14", "6900"),
        demoMember("d21", "布丁", "V13", "6100"),
        demoMember("d22", "七喜", "V12", "5400"),
        demoMember("d23", "小满", "V11", "4700"),
        demoMember("d24", "慢慢", "V10", "4100"),
        demoMember("d25", "星星泡饭", "V9", "3500"),
        demoMember("d26", "鹿鹿", "V8", "2900"),
        demoMember("d27", "阿呆", "V7", "2300"),
        demoMember("d28", "小饼干", "V6", "1700"),
        demoMember("d29", "糯米团", "V5", "1100"),
        demoMember("d30", "月球背面", "V4", "260")
    ]

    private static func demoMember(_ id: String, _ title: String, _ medal: String, _ honor: String) -> Member {
        Member(itemId: id, title: title, medal: medal, honor: honor, artistName: "虞书欣")
    }
}
