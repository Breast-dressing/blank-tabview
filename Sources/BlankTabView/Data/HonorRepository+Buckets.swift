import Foundation

/// 按天聚合出来的荣誉桶。
struct HonorBucketValue: Identifiable, Hashable, Sendable {
    var start: Date
    var total: Double
    var paid: Double
    var id: Date { start }
}

extension HonorRepository {
    /// `[from, to]` 之间每天的荣誉桶（旧→新，含首尾两天）。
    func familyBuckets(
        _ names: [String],
        from start: Date,
        to end: Date,
        calendar: Calendar = .current
    ) -> [HonorBucketValue] {
        let lower = calendar.startOfDay(for: min(start, end))
        let upper = calendar.startOfDay(for: max(start, end))

        var days: [Date] = []
        var cursor = lower
        while cursor <= upper, days.count < 366 {
            days.append(cursor)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        guard !days.isEmpty else { return [] }

        var totals = Array(repeating: 0.0, count: days.count)
        var paidTotals = Array(repeating: 0.0, count: days.count)

        for name in names {
            for record in recordsOf(name) {
                guard let date = Fmt.parseHonorDate(record.date) else { continue }
                let day = calendar.startOfDay(for: date)
                guard let index = days.firstIndex(of: day) else { continue }
                totals[index] += record.valueNumber
                if Self.isPaidTask(record.taskName) { paidTotals[index] += record.valueNumber }
            }
        }

        return days.indices.map { index in
            HonorBucketValue(start: days[index], total: totals[index], paid: paidTotals[index])
        }
    }
}
