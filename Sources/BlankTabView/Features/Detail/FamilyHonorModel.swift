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

    func load() async {
        loading = true
        error = nil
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
        let buckets = services.stats.buckets(family, members: members, from: range.start, to: range.end)
        applyChart(dates: buckets.map(\.start), values: buckets.map(\.total), paid: buckets.map(\.paid))
        refreshMemberTotals(range: range)
    }

    /// 每位成员在展示时间范围内的荣誉值合计，按合计降序。
    private func refreshMemberTotals(range: (start: Date, end: Date)) {
        let list = members.filter { !$0.title.isEmpty }
        guard !list.isEmpty else {
            memberTotals = []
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

}
