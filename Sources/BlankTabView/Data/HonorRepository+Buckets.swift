import Foundation

/// 按任意时间单位（日 / 周 / 月 / 年）聚合出来的荣誉桶。
struct HonorBucketValue: Identifiable, Hashable, Sendable {
    var start: Date
    var total: Double
    var paid: Double
    var id: Date { start }
}

extension HonorRepository {
    /// 桶的起点（日 / 周一 / 月初 / 年初）往前推 `back` 个单位。
    static func bucketStart(
        _ date: Date,
        unit: Calendar.Component,
        back: Int = 0,
        calendar: Calendar = .current
    ) -> Date? {
        let base: Date?
        switch unit {
        case .day: base = calendar.startOfDay(for: date)
        case .weekOfYear: base = calendar.dateInterval(of: .weekOfYear, for: date)?.start
        case .month: base = calendar.dateInterval(of: .month, for: date)?.start
        case .year: base = calendar.dateInterval(of: .year, for: date)?.start
        default: base = calendar.startOfDay(for: date)
        }
        guard let base else { return nil }
        return calendar.date(byAdding: unit, value: -back, to: base)
    }

    /// 近 `count` 个时间单位的荣誉桶（旧→新），`unit` 支持 day / weekOfYear / month / year。
    func familyBuckets(
        _ names: [String],
        unit: Calendar.Component,
        count: Int,
        now: Date = Date()
    ) -> [HonorBucketValue] {
        guard count > 0 else { return [] }
        let calendar = Calendar.current

        var starts: [Date] = []
        for offset in stride(from: count - 1, through: 0, by: -1) {
            guard let start = Self.bucketStart(now, unit: unit, back: offset, calendar: calendar) else { continue }
            starts.append(start)
        }
        guard let lower = starts.first else { return [] }

        var totals = Array(repeating: 0.0, count: starts.count)
        var paidTotals = Array(repeating: 0.0, count: starts.count)

        for name in names {
            for record in recordsOf(name) {
                guard let date = Fmt.parseHonorDate(record.date), date >= lower else { continue }
                guard let start = Self.bucketStart(date, unit: unit, calendar: calendar),
                      let index = starts.firstIndex(of: start) else { continue }
                totals[index] += record.valueNumber
                if Self.isPaidTask(record.taskName) { paidTotals[index] += record.valueNumber }
            }
        }

        return starts.indices.map { index in
            HonorBucketValue(start: starts[index], total: totals[index], paid: paidTotals[index])
        }
    }
}
