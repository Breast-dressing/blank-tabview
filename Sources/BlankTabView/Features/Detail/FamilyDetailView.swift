import Charts
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - View

struct FamilyDetailView: View {
    @StateObject private var model: FamilyDetailModel
    /// 内容顶部的全局 Y：用于判断页面标题是否已被工具栏遮住。
    @State private var contentTopY: CGFloat?
    /// 页面标题被遮住后，才在工具栏显示标题。
    @State private var showsBarTitle = false
    /// 分享用的荣誉图片（按当前展示范围渲染）。
    @State private var shareURL: URL?
    /// 是否正在选择要导入的文件。
    @State private var isImportingFile = false

    /// 页面标题（.title 一行）完全滚出可视区所需的位移：上内边距 8 + 标题行高 34。
    private let titleHideOffset: CGFloat = 42
    /// 图片还没渲染好时的兜底分享内容（文本文件）。
    private let fallbackShareURL: URL

    init(family: Family) {
        _model = StateObject(wrappedValue: FamilyDetailModel(family: family))
        fallbackShareURL = Self.makeTextShare("\(family.name) · 家族荣誉")
    }

    /// 把兜底文本写成临时文件，保证分享入口从第一帧起就有内容、按钮不会中途换一个。
    private static func makeTextShare(_ text: String) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("family-honor.txt")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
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
                // 导入文件：解析逻辑待后续添加。
                Button {
                    isImportingFile = true
                } label: {
                    Image(systemName: "plus")
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                // 分享：优先分享按当前展示范围渲染的图片。
                // 始终只保留一个 ShareLink、内容固定为 URL，避免换分支导致工具栏按钮被重建、凭空闪一次按压效果。
                ShareLink(item: shareURL ?? fallbackShareURL) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .fileImporter(
            isPresented: $isImportingFile,
            allowedContentTypes: [.data],
            allowsMultipleSelection: false
        ) { _ in
            // 文件解析逻辑待后续添加。
        }
        .task {
            await model.load()
            renderShareImage()
        }
        .onChange(of: model.memberTotals) { _, _ in
            renderShareImage()
        }
    }

    /// 把「家族名 + 累计荣誉值 + 日期范围 + 每位成员区间荣誉值」渲染成一张 PNG 供分享。
    @MainActor private func renderShareImage() {
        guard !model.chartPoints.isEmpty else {
            shareURL = nil
            return
        }
        let card = FamilyShareCard(
            familyName: model.currentFamily.name.isEmpty ? "家族" : model.currentFamily.name,
            rangeLabel: model.shareRangeLabel,
            totalText: model.rangeTotalText,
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
/// 只在家族详情页使用。
struct FamilyHonorChart: View {
    var points: [FamilyDayPoint]
    var chartMax: Double
    var chartDomain: ClosedRange<Date>
    var axisLabel: (Date) -> String

    /// 图表的固定尺寸口径。
    private let markerSize: CGFloat = 9
    private let axisFontSize: CGFloat = 9
    private let chartHeight: CGFloat = 170
    /// 日期标签的间隔天数：3 表示第 1、4、7 天各标一次。
    private let labelStride = 3

    /// 该刻度是否显示日期。
    /// 刻度值必须保留全部日期，只把文字留空——少给 value 会让 Charts 按更长的间隔重算刻度和居中位置。
    private func showsLabel(at day: Date) -> Bool {
        guard let index = points.firstIndex(where: { abs($0.date.timeIntervalSince(day)) < 60 }) else { return false }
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
                        .background(Circle().fill(Color(uiColor: .systemGroupedBackground)))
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
        .frame(height: chartHeight)
    }

    /// 是否是最后一个刻度（只给最后一个标签做位置补偿）。
    private func isLastDay(_ day: Date) -> Bool {
        guard let last = points.last?.date else { return false }
        return abs(day.timeIntervalSince(last)) < 60
    }
}

// MARK: - 分享图片

/// 分享卡片：家族名 + 累计荣誉值 + 日期范围 + 每位成员的区间荣誉值。
struct FamilyShareCard: View {
    var familyName: String
    var rangeLabel: String
    var totalText: String
    var members: [FamilyMemberTotal]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(familyName)
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(totalText)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                    Text("荣誉值")
                        .font(.caption)
                }
                Text(rangeLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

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
                    // 名字过长时先省略名字；数值固定占满自身宽度，不省略、不缩小、不被名字压到。
                    HStack(spacing: 6) {
                        Text(member.name)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(String(Int(member.total.rounded())))
                            .font(.caption)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 390, alignment: .leading)
        .background(Color.white)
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
                rangeLabel: model.shareRangeLabel,
                totalText: model.rangeTotalText,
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
