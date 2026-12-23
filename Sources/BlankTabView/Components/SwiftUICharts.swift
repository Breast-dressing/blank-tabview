import Foundation
import SwiftUI

/// 近 7 天荣誉柱状图：纯 SwiftUI 绘制，替代原来的 Swift Charts `BarMark`。
struct HonorBarChart: View {
    let values: [Double]
    let labels: [String]
    var height: CGFloat = 140

    private var axisMax: Double {
        let raw = values.max() ?? 0
        guard raw > 0 else { return 3 }
        let step = Self.niceStep(raw / 3)
        let maxTick = step * 3
        // 兜底：避免极端数据出现柱高超过坐标轴。
        return max(maxTick, raw)
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .trailing) {
                    Text(axisText(axisMax))
                    Spacer(minLength: 0)
                    Text(axisText(axisMax * 2 / 3))
                    Spacer(minLength: 0)
                    Text(axisText(axisMax / 3))
                    Spacer(minLength: 0)
                    Text("0")
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 42, height: height, alignment: .trailing)

                GeometryReader { proxy in
                    ZStack(alignment: .bottomLeading) {
                        VStack(spacing: 0) {
                            gridLine
                            Spacer(minLength: 0)
                            gridLine
                            Spacer(minLength: 0)
                            gridLine
                            Spacer(minLength: 0)
                            gridLine
                        }
                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach(values.indices, id: \.self) { index in
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.accentColor)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: barHeight(value: values[index], total: proxy.size.height))
                            }
                        }
                    }
                }
                .frame(height: height)
            }

            HStack(spacing: 0) {
                ForEach(labels.indices, id: \.self) { index in
                    Text(labels[index])
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .padding(.leading, 48)
        }
        .frame(height: height + 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var gridLine: some View {
        Rectangle()
            .fill(Color(uiColor: .systemGray5))
            .frame(height: 1)
    }

    private func barHeight(value: Double, total: CGFloat) -> CGFloat {
        guard total > 0, axisMax > 0 else { return 0 }
        return max(2, total * CGFloat(value / axisMax))
    }

    private func axisText(_ value: Double) -> String {
        Fmt.thousands(Int(value.rounded()))
    }

    private var accessibilityText: String {
        labels.indices
            .map { index in
                let value = index < values.count ? values[index] : 0
                return "\(labels[index]) \(Fmt.thousands(Int(value)))"
            }
            .joined(separator: "，")
    }

    /// 让坐标轴上限落在 1 / 2 / 2.5 / 5 × 10^n 的刻度上，接近系统 Charts 的自动刻度。
    private static func niceStep(_ raw: Double) -> Double {
        guard raw > 0 else { return 1 }
        let exponent = floor(log10(raw))
        let fraction = raw / pow(10, exponent)
        let nice: Double
        if fraction <= 1 {
            nice = 1
        } else if fraction <= 2 {
            nice = 2
        } else if fraction <= 2.5 {
            nice = 2.5
        } else if fraction <= 5 {
            nice = 5
        } else {
            nice = 10
        }
        return nice * pow(10, exponent)
    }
}

/// 家族页的圆点折线图：实心圆 = 当天总荣誉，空心圆 = 当天付费荣誉，
/// 同一天的实心 / 空心圆之间用竖线相连。
/// 纯 SwiftUI `Canvas` 实现，替代原来的 Swift Charts `LineMark` / `PointMark`。
struct HonorDotLineChart: View {
    let dates: [Date]
    let totals: [Double]
    let paid: [Double]
    let chartMax: Double
    let domain: ClosedRange<Date>
    let axisLabel: (Date) -> String
    var labelStride: Int = 3
    var markerSize: CGFloat = 8
    var axisFontSize: CGFloat = 9
    var height: CGFloat = 170

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let plotHeight = max(size.height - 22, 1)

            ZStack(alignment: .topLeading) {
                Canvas { context, canvasSize in
                    // 每天一条淡色竖线。
                    for date in dates {
                        let x = xPosition(date, width: canvasSize.width)
                        var path = Path()
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: plotHeight))
                        context.stroke(
                            path,
                            with: .color(Color(uiColor: .systemGray5)),
                            style: StrokeStyle(lineWidth: 0.5)
                        )
                    }

                    // 同一天的实心 / 空心圆之间用竖线相连（与原 Charts 的系列绘制一致）。
                    for (index, date) in dates.enumerated() where index < totals.count {
                        let x = xPosition(date, width: canvasSize.width)
                        let total = totals[index]
                        let paidValue = index < paid.count ? paid[index] : 0
                        var stem = Path()
                        stem.move(to: CGPoint(x: x, y: yPosition(paidValue, plotHeight: plotHeight)))
                        stem.addLine(to: CGPoint(x: x, y: yPosition(total, plotHeight: plotHeight)))
                        context.stroke(
                            stem,
                            with: .color(Color.primary),
                            style: StrokeStyle(lineWidth: 1.2)
                        )
                    }

                    // 圆点：总荣誉实心，付费荣誉空心。
                    for (index, date) in dates.enumerated() where index < totals.count {
                        let x = xPosition(date, width: canvasSize.width)
                        let total = totals[index]
                        let paidValue = index < paid.count ? paid[index] : 0
                        let radius = markerSize / 2

                        let totalRect = CGRect(
                            x: x - radius,
                            y: yPosition(total, plotHeight: plotHeight) - radius,
                            width: markerSize,
                            height: markerSize
                        )
                        context.fill(Path(ellipseIn: totalRect), with: .color(Color.primary))

                        let paidRect = CGRect(
                            x: x - radius,
                            y: yPosition(paidValue, plotHeight: plotHeight) - radius,
                            width: markerSize,
                            height: markerSize
                        )
                        let paidPath = Path(ellipseIn: paidRect)
                        context.fill(
                            paidPath,
                            with: .color(Color(uiColor: .systemGroupedBackground))
                        )
                        context.stroke(
                            paidPath,
                            with: .color(Color.primary),
                            style: StrokeStyle(lineWidth: 1.5)
                        )
                    }
                }
                .frame(height: plotHeight)

                ForEach(Array(dates.enumerated()), id: \.offset) { index, date in
                    if index % labelStride == 0 {
                        Text(axisLabel(date))
                            .font(.system(size: axisFontSize))
                            .foregroundStyle(.secondary)
                            .position(
                                x: xPosition(date, width: size.width),
                                y: plotHeight + 12
                            )
                    }
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("荣誉值趋势图")
    }

    private func xPosition(_ date: Date, width: CGFloat) -> CGFloat {
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        guard span > 0 else { return width / 2 }
        let fraction = date.timeIntervalSince(domain.lowerBound) / span
        return width * CGFloat(min(max(fraction, 0), 1))
    }

    private func yPosition(_ value: Double, plotHeight: CGFloat) -> CGFloat {
        let upper = max(chartMax, 1)
        let fraction = min(max(value / upper, 0), 1)
        return plotHeight * (1 - CGFloat(fraction))
    }
}

/// 通用迷你柱状图（`DailyBars` 使用）。
struct SwiftUIMiniBars: View {
    let values: [Double]
    var height: CGFloat = 96

    private var maxValue: Double { max(values.max() ?? 0, 1) }

    var body: some View {
        GeometryReader { proxy in
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(values.indices, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color.accentColor.opacity(0.8))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(1, proxy.size.height * CGFloat(values[index] / maxValue)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: height)
    }
}
