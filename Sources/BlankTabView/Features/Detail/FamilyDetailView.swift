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
            FamilyHonorSection(model: model)
            membersCard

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
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // 导入 HAR：解析逻辑暂未接入。
                Button {
                } label: {
                    Image(systemName: "plus")
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .task { await model.load() }
    }

    private var shareText: String {
        let family = model.currentFamily
        return "\(family.name) · 总荣誉值 \(model.honorText)"
    }

    private var membersCard: some View {
        InfoCard {
            HStack {
                Text("成员")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Text("\(model.currentFamily.memberCount)名")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            if model.displayMembers.isEmpty {
                Text(model.loading ? "正在读取成员…" : "暂无成员数据")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(model.displayMembers) { member in
                        NavigationLink(value: ProfileDestination.member(member.itemId)) {
                            MemberSimpleRow(member: member)
                        }
                        .buttonStyle(.plain)
                        if member.itemId != model.displayMembers.last?.itemId {
                            Divider().padding(.leading, 44)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 荣誉值贡献（页面内直接铺开）

/// 家族名 + 区间荣誉值 + 展示时间 + 圆点图表 + 三张统计卡，不套卡片。
struct FamilyHonorSection: View {
    @ObservedObject var model: FamilyDetailModel
    @State private var editingRange = false
    @State private var editingTarget = false
    @State private var targetDraft = ""
    @AppStorage("familyHonorTarget") private var honorTarget = 10_000

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            honorChart
            statCards
        }
        .sheet(isPresented: $editingRange) {
            rangeEditor
        }
        .sheet(isPresented: $editingTarget) {
            targetEditor
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Text(model.currentFamily.name.isEmpty ? "家族" : model.currentFamily.name)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Fmt.thousands(model.rangeTotal))荣誉值")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Button {
                        targetDraft = String(Int(honorTarget))
                        editingTarget = true
                    } label: {
                        Text("目标\(Fmt.thousands(honorTarget))荣誉值")
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
                .layoutPriority(1)
            }

            Button {
                editingRange = true
            } label: {
                HStack(spacing: 3) {
                    Text(model.rangeLabel)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    /// 图表下方并排的三张统计卡。
    private var statCards: some View {
        HStack(spacing: 10) {
            statCard("总荣誉值", model.honorText)
            statCard("PK胜场", model.currentFamily.pkWin)
            statCard("周排名", Fmt.rank(model.currentFamily.rank))
        }
    }

    private func statCard(_ label: String, _ value: String) -> some View {
        InfoCard(padding: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(value)
                    .font(.system(size: 16, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 点击展示时间后弹出：系统 DatePicker 选起止日期。
    private var rangeEditor: some View {
        NavigationStack {
            Form {
                DatePicker("开始", selection: $model.rangeStart, in: ...model.rangeEnd, displayedComponents: .date)
                DatePicker("结束", selection: $model.rangeEnd, in: model.rangeStart...Date(), displayedComponents: .date)
            }
            .navigationTitle("展示时间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { editingRange = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    /// 点击目标后弹出：设置目标荣誉值。
    private var targetEditor: some View {
        NavigationStack {
            Form {
                TextField("目标荣誉值", text: $targetDraft)
                    .keyboardType(.numberPad)
            }
            .navigationTitle("目标荣誉值")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        if let value = Int(targetDraft), value > 0 {
                            honorTarget = value
                        }
                        editingTarget = false
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    /// 实心圆=当天最终荣誉值，空心圆=当天付费荣誉值，两圆之间用线段相连。全部用 Swift Charts 原生 Mark。
    private var honorChart: some View {
        Chart {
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
                        .background(Circle().fill(Color(uiColor: .systemGroupedBackground)))
                        .frame(width: 9, height: 9)
                }
            }
        }
        .chartYScale(domain: 0...model.chartMax)
        .chartYAxis(.hidden)
        .chartXScale(domain: model.chartDomain)
        .chartXAxis {
            AxisMarks(values: model.chartPoints.map(\.date)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color(uiColor: .systemGray5))
            }
            // 标签值整体左移半天，落回刻度线正上方（日期轴默认按“一天区间”居中）。
            AxisMarks(values: model.chartPoints.map { $0.date.addingTimeInterval(-43_200) }) { value in
                AxisValueLabel(centered: true) {
                    if let date = value.as(Date.self) {
                        Text(model.axisLabel(for: date.addingTimeInterval(43_200)))
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(height: 170)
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
