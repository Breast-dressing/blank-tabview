import Charts
import SwiftUI
import UIKit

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

/// 标题 + 本日/本周两个数 + 圆点图表 + 范围切换 + 逐日明细。
struct FamilyHonorCard: View {
    @ObservedObject var model: FamilyDetailModel

    var body: some View {
        InfoCard {
            VStack(alignment: .leading, spacing: 12) {
                header
                honorChart
                rangePicker
                dayRecordList
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("荣誉值贡献")
                .font(.system(size: 17, weight: .semibold))
            Spacer(minLength: 8)
            headerStat("本日荣誉值", Fmt.thousands(model.todayTotal))
            headerStat("本周荣誉值", Fmt.thousands(model.weekTotal))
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

    /// 右下角原生分段控件，切换图表范围。
    private var rangePicker: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Picker("范围", selection: $model.range) {
                ForEach(HonorRange.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 180)
        }
    }

    /// 实心圆=该段最终荣誉值，空心圆=该段付费荣誉值；只连两圆，空心圆下方不落线。全部用 Swift Charts 原生 Mark。
    private var honorChart: some View {
        Chart {
            ForEach(model.standards) { standard in
                RuleMark(
                    xStart: .value("起", model.standardStart(standard)),
                    xEnd: .value("止", model.standardEnd(standard)),
                    y: .value("标准值", standard.value)
                )
                .lineStyle(StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                .foregroundStyle(Color(uiColor: .systemGray2))
                .annotation(position: .bottom, alignment: .leading, spacing: 3) {
                    Text("RYZ \(Fmt.abbreviated(standard.value))")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(model.chartPoints) { point in
                LineMark(
                    x: .value("时间", point.date),
                    y: .value("付费荣誉值", point.paid),
                    series: .value("段", point.index)
                )
                .foregroundStyle(Color.primary)
                .lineStyle(StrokeStyle(lineWidth: 1.2))

                LineMark(
                    x: .value("时间", point.date),
                    y: .value("荣誉值", point.total),
                    series: .value("段", point.index)
                )
                .foregroundStyle(Color.primary)
                .lineStyle(StrokeStyle(lineWidth: 1.2))

                PointMark(
                    x: .value("时间", point.date),
                    y: .value("荣誉值", point.total)
                )
                .foregroundStyle(Color.primary)
                .symbol {
                    Circle()
                        .fill(Color.primary)
                        .frame(width: 9, height: 9)
                }

                PointMark(
                    x: .value("时间", point.date),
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
        .chartYScale(domain: 0...model.chartMax)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color(uiColor: .systemGray5))
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(Fmt.abbreviated(number))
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
                            .font(.system(size: 9))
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
