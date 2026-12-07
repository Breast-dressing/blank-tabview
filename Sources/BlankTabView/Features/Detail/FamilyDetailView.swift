import Charts
import SwiftUI
import UIKit

// MARK: - View

struct FamilyDetailView: View {
    @StateObject private var model: FamilyDetailModel
    /// 内容顶部的全局 Y：用于判断页面标题是否已被工具栏遮住。
    @State private var contentTopY: CGFloat?
    /// 页面标题被遮住后，才在工具栏显示标题。
    @State private var showsBarTitle = false
    /// 分享用的荣誉图片（按当前展示范围渲染）。
    @State private var shareURL: URL?

    /// 页面标题（.title 一行）完全滚出可视区所需的位移：上内边距 8 + 标题行高 34。
    private let titleHideOffset: CGFloat = 42

    init(family: Family) {
        _model = StateObject(wrappedValue: FamilyDetailModel(family: family))
    }

    var body: some View {
        DetailScroll {
            FamilyHonorSection(model: model)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: ContentTopKey.self, value: geo.frame(in: .global).minY)
                    }
                )
            membersCard

            if model.loading {
                StateNotice(title: "正在读取家族成员…", progress: true)
            } else if let error = model.error {
                StateNotice(title: "成员加载失败", message: error, actionTitle: "重试") {
                    Task { await model.load() }
                }
            }
        }
        .onPreferenceChange(ContentTopKey.self) { y in
            guard let start = contentTopY else {
                contentTopY = y
                return
            }
            let scrolled = start - y
            let hidden = scrolled > titleHideOffset
            if hidden != showsBarTitle { showsBarTitle = hidden }
        }
        .navigationTitle(showsBarTitle ? (model.currentFamily.name.isEmpty ? "家族详情" : model.currentFamily.name) : "")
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
                // 分享：优先分享按当前展示范围渲染的图片，渲染未就绪时退回文本。
                if let shareURL {
                    ShareLink(item: shareURL) {
                        Image(systemName: "square.and.arrow.up")
                    }
                } else {
                    ShareLink(item: shareText) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .task {
            await model.load()
            renderShareImage()
        }
        .onChange(of: model.memberTotals) { _, _ in
            renderShareImage()
        }
    }

    private var shareText: String {
        let family = model.currentFamily
        return "\(family.name) · 总荣誉值 \(model.honorText)"
    }

    /// 把「家族名 + 累计荣誉值 + 族长/PK + 右上角缩略图表 + 每位成员区间荣誉值」渲染成一张 PNG 供分享。
    @MainActor private func renderShareImage() {
        guard !model.chartPoints.isEmpty else {
            shareURL = nil
            return
        }
        let card = FamilyShareCard(
            familyName: model.currentFamily.name.isEmpty ? "家族" : model.currentFamily.name,
            totalText: model.rangeTotalText,
            leaderText: model.shareLeaderText,
            pkText: model.sharePKText,
            points: model.chartPoints,
            chartMax: model.chartMax,
            chartDomain: model.chartDomain,
            axisLabel: { model.axisLabel(for: $0) },
            members: model.memberTotals
        )
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage, let data = image.pngData() else {
            shareURL = nil
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("family-honor.png")
        guard (try? data.write(to: url, options: .atomic)) != nil else {
            shareURL = nil
            return
        }
        shareURL = url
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
                            RankMemberRow(item: rankRow(member), showsPraise: false)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                        if member.itemId != model.displayMembers.last?.itemId {
                            Divider().padding(.leading, 58)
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
            FamilyHonorChart(
                points: model.chartPoints,
                chartMax: model.chartMax,
                chartDomain: model.chartDomain,
                axisLabel: { model.axisLabel(for: $0) }
            )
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
        HStack(alignment: .top, spacing: 10) {
            // 标题下面那行直接跟展示时间。
            VStack(alignment: .leading, spacing: 4) {
                Text(model.currentFamily.name.isEmpty ? "家族" : model.currentFamily.name)
                    .font(.title)
                    .fontWeight(.bold)
                    .lineLimit(1)

                Button {
                    editingRange = true
                } label: {
                    HStack(spacing: 3) {
                        Text(model.rangeLabel)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(Fmt.thousands(model.rangeTotal))
                        .font(.title3)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("荣誉值")
                        .font(.footnote)
                }
                Button {
                    targetDraft = String(Int(honorTarget))
                    editingTarget = true
                } label: {
                    Text("目标\(Fmt.thousands(honorTarget))荣誉值")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }
            .layoutPriority(1)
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
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.title3)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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
}

// MARK: - 圆点图表

/// 实心圆=当天最终荣誉值，空心圆=当天付费荣誉值，两圆之间用线段相连。
/// 页面与分享图片共用这一套原生 Mark，样式只有一处实现。
struct FamilyHonorChart: View {
    var points: [FamilyDayPoint]
    var chartMax: Double
    var chartDomain: ClosedRange<Date>
    var axisLabel: (Date) -> String
    /// 日期标签的间隔天数：3 表示第 1、4、7 天各标一次；nil 表示只标第一天。
    var labelStride: Int? = 3
    /// 只标首尾两天（分享图缩略图用）。
    var labelsAtEnds = false
    /// 圆点直径。
    var markerSize: CGFloat = 9
    /// 刻度日期字号。
    var axisFontSize: CGFloat = 9
    /// 图表高度，nil 表示跟随外层高度。
    var height: CGFloat? = 170
    /// 图表底色（空心圆的内部填充也用这个色）。
    var background: Color = Color(uiColor: .systemGroupedBackground)

    /// 该刻度是否显示日期：`labelStride` 为 nil 时只显示第一天。
    /// 刻度值必须保留全部日期，只把文字留空——少给 value 会让 Charts 按更长的间隔重算刻度和居中位置。
    private func showsLabel(at day: Date) -> Bool {
        guard let index = points.firstIndex(where: { abs($0.date.timeIntervalSince(day)) < 60 }) else { return false }
        if labelsAtEnds { return index == 0 || index == points.count - 1 }
        guard let labelStride else { return index == 0 }
        return index % labelStride == 0
    }

    var body: some View {
        Chart {
            ForEach(points) { point in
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
                        .frame(width: markerSize, height: markerSize)
                }

                PointMark(
                    x: .value("时间", point.date),
                    y: .value("付费荣誉值", point.paid)
                )
                .foregroundStyle(Color.primary)
                .symbol {
                    Circle()
                        .strokeBorder(Color.primary, lineWidth: 1.5)
                        .background(Circle().fill(background))
                        .frame(width: markerSize, height: markerSize)
                }
            }
        }
        .chartYScale(domain: 0...chartMax)
        .chartYAxis(.hidden)
        .chartXScale(domain: chartDomain)
        .chartXAxis {
            AxisMarks(values: points.map(\.date)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Color(uiColor: .systemGray5))
            }
            // 标签值整体左移半天，落回刻度线正上方（日期轴默认按“一天区间”居中）。
            // 最后一个刻度的标签会被 Charts 挤向左侧（右侧没有下一天可居中），实测约 7.5pt，这里补回。
            AxisMarks(values: points.map { $0.date.addingTimeInterval(-43_200) }) { value in
                AxisValueLabel(centered: true) {
                    if let date = value.as(Date.self) {
                        let day = date.addingTimeInterval(43_200)
                        if showsLabel(at: day) {
                            Text(axisLabel(day))
                                .font(.system(size: axisFontSize))
                                .foregroundStyle(.secondary)
                                .offset(x: isLastDay(day) ? 7.5 : 0)
                        }
                    }
                }
            }
        }
        .frame(height: height)
        .background(background)
    }

    /// 是否是最后一个刻度（只给最后一个标签做位置补偿）。
    private func isLastDay(_ day: Date) -> Bool {
        guard let last = points.last?.date else { return false }
        return abs(day.timeIntervalSince(last)) < 60
    }
}

// MARK: - 分享图片

/// 分享卡片：家族名 + 累计荣誉值 + 族长/PK + 右上角缩略图表 + 每位成员的区间荣誉值。
struct FamilyShareCard: View {
    var familyName: String
    var totalText: String
    var leaderText: String
    var pkText: String
    var points: [FamilyDayPoint]
    var chartMax: Double
    var chartDomain: ClosedRange<Date>
    var axisLabel: (Date) -> String
    var members: [FamilyMemberTotal]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(familyName)
                        .font(.largeTitle)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(totalText)
                            .font(.title3)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                        Text("RYZ")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Text(leaderText)
                        Text(pkText)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 4)
                // 右上角缩略图表：只标首尾两天的刻度日期，上下与左侧文字块对齐。
                FamilyHonorChart(
                    points: points,
                    chartMax: chartMax,
                    chartDomain: chartDomain,
                    axisLabel: axisLabel,
                    labelStride: nil,
                    labelsAtEnds: true,
                    markerSize: 5,
                    axisFontSize: 7,
                    height: nil,
                    background: Color.white
                )
                .frame(width: 132)
                .frame(maxHeight: .infinity, alignment: .top)
            }

            // 成员：一行两名，不加分隔线。
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 20, alignment: .leading),
                    GridItem(.flexible(), spacing: 20, alignment: .leading)
                ],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(members) { member in
                    HStack(spacing: 6) {
                        Text(member.name)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 4)
                        Text(String(Int(member.total.rounded())))
                            .font(.system(size: 15, weight: .semibold))
                            .monospacedDigit()
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 390, alignment: .leading)
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

// MARK: - 分享图片（截图核对用）

/// 仅用于 CI 截图核对：把分享图片的内容直接铺在屏幕上。
struct FamilyShareCardDemo: View {
    @StateObject private var model = FamilyDetailModel(family: FamilyDetailModel.demoFamily)

    var body: some View {
        ScrollView {
            FamilyShareCard(
                familyName: model.currentFamily.name,
                totalText: model.rangeTotalText,
                leaderText: model.shareLeaderText,
                pkText: model.sharePKText,
                points: model.chartPoints,
                chartMax: model.chartMax,
                chartDomain: model.chartDomain,
                axisLabel: { model.axisLabel(for: $0) },
                members: model.memberTotals
            )
            .padding(24)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .task { await model.load() }
    }
}

// MARK: - 滚动探测

/// 内容顶部的全局坐标，用来判断页面标题是否已被工具栏遮住。
private struct ContentTopKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - 成员行

extension FamilyDetailView {
    /// 家族成员 → 榜单行数据：铭牌沿用成员勋章，副文案换成荣誉值。
    fileprivate func rankRow(_ member: Member) -> RankMember {
        RankMember(
            position: 0,
            title: member.title,
            pic: member.pic,
            itemId: member.itemId,
            wearTexts: member.medalText.isEmpty ? [] : [member.medalText],
            honorTexts: [],
            descTexts: ["荣誉值 \(member.honor)"]
        )
    }
}

#Preview {
    NavigationStack {
        FamilyDetailView(family: Family(id: "1", name: "石榴裙"))
    }
}
