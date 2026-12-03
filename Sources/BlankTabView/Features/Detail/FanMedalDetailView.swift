import SwiftUI
import UIKit

// MARK: - Model

@MainActor
final class FanMedalModel: ObservableObject {
    private let services = AppServices.shared

    let memberId: String
    let medalId: String
    let medalName: String
    let scheme: String

    /// 艺术家信息（歌手头像 / 签名 / 艺人名）来自勋章页 SSR。
    @Published private(set) var profile = FanMedalProfile()
    /// 周榜 / 月榜 / 乐迷皮肤 / 已获得奖章的数量。
    @Published private(set) var metrics: MemberMetrics?
    @Published private(set) var member: Member
    @Published private(set) var loading = true

    private let isDemo: Bool

    init(memberId: String, medalId: String, medalName: String, scheme: String) {
        self.memberId = memberId
        self.medalId = medalId
        self.medalName = medalName
        self.scheme = scheme
        self.member = AppServices.shared.member(memberId)
        self.isDemo = ProcessInfo.processInfo.arguments.contains("-demoFanMedal")
    }

    /// 顶部显示的名字：优先勋章页里的艺人名，拿不到再退回成员资料里的艺人。
    var artistName: String {
        let name = profile.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        return member.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func load() async {
        loading = true

        if isDemo {
            profile = .demo
            member = Member(itemId: memberId, title: "虞书欣的乐迷")
            metrics = Self.demoMetrics(member: member)
            loading = false
            return
        }

        if let result = try? await services.metrics.load(memberId, force: true) {
            metrics = result
            member = result.member
        }
        if let fresh = try? await services.api.fetchFanMedalProfile(scheme) {
            profile = fresh
        }
        loading = false
    }

    private static func demoMetrics(member: Member) -> MemberMetrics {
        var metrics = MemberMetrics(member: member)
        metrics.weekRank = 12
        metrics.monthRank = 8
        metrics.skinCount = 9
        metrics.medalDesc = "24"
        return metrics
    }
}

extension FanMedalProfile {
    /// 仅用于 CI 截图核对。
    static let demo: FanMedalProfile = {
        var profile = FanMedalProfile()
        // 一张真实歌手头像，截图里才能核对镜像 + 渐变模糊的接缝。
        profile.heroImage = "https://y.gtimg.cn/music/photo_new/T001R800x800M0000031rIlo4Xka96_9.jpg"
        profile.artistName = "虞书欣"
        profile.level = 87
        profile.section = "传奇乐迷"
        return profile
    }()
}

// MARK: - View

/// 「已获得奖章 → 乐迷」里的那枚乐迷勋章自己的详情页：与乐迷皮肤页不共用布局。
/// 顶部是歌手头像（左下角盖艺人名字，参考 Apple Music 艺人页），下面才是成员与四个数值。
struct FanMedalDetailView: View {
    @StateObject private var model: FanMedalModel

    init(memberId: String, medalId: String, medalName: String, scheme: String) {
        _model = StateObject(
            wrappedValue: FanMedalModel(
                memberId: memberId,
                medalId: medalId,
                medalName: medalName,
                scheme: scheme
            )
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                FanMedalHero(
                    heroImage: model.profile.heroImage,
                    signature: model.profile.signature,
                    artistName: model.artistName,
                    topInset: Self.topSafeInset
                )

                memberRow
                    .padding(.horizontal, 16)

                entryCard
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 28)
        }
        .ignoresSafeArea(edges: .top)
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        // 导航栏透明：头图压在工具栏图层下面，栏里的返回键浮在图上方。
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
    }

    /// 状态栏高度：内容整体上移到屏幕顶部后，头图顶部要让出的那一条。
    private static var topSafeInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .safeAreaInsets.top ?? 0
    }

    private var memberRow: some View {
        HStack(spacing: 12) {
            AvatarCircle(urlString: model.member.pic, size: 46, showsRing: false)
            Text(model.member.title.isEmpty ? "未知成员" : model.member.title)
                .font(.system(size: 17, weight: .bold))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private var entryCard: some View {
        InfoCard {
            HStack(alignment: .top, spacing: 0) {
                entry("周榜", model.metrics?.displayWeekRank ?? "--", rankDestination(monthly: false))
                entry("月榜", model.metrics?.displayMonthRank ?? "--", rankDestination(monthly: true))
                entry("乐迷皮肤", model.metrics?.displaySkinCount ?? "--", skinsDestination)
                entry("已获得奖章", model.metrics?.medalDesc ?? "--", .medalHall(memberId: model.memberId))
            }
        }
    }

    private func rankDestination(monthly: Bool) -> ProfileDestination? {
        guard let metrics = model.metrics else { return nil }
        return MemberEntries.rank(metrics, monthly: monthly)
    }

    private var skinsDestination: ProfileDestination? {
        guard !model.medalId.isEmpty else { return nil }
        return Destination.skins(
            memberId: model.memberId,
            medalId: model.medalId,
            medalName: model.medalName,
            scheme: model.scheme
        )
    }

    @ViewBuilder
    private func entry(_ label: String, _ value: String, _ destination: ProfileDestination?) -> some View {
        if let destination {
            NavigationLink(value: destination) {
                entryCell(label, value, enabled: true)
            }
            .buttonStyle(.plain)
        } else {
            entryCell(label, value, enabled: false)
        }
    }

    private func entryCell(_ label: String, _ value: String, enabled: Bool) -> some View {
        VStack(spacing: 5) {
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            HStack(spacing: 2) {
                Text(label)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if enabled {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                }
            }
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

// MARK: - 顶部歌手头像

/// 顶部：歌手头像（正方形）+ 它沿 y 轴镜像后拼在下方的一块。
/// 两块先合成一张图（1:2），再整体走 `CIMaskedVariableBlur`：
/// 遮罩从拼接处上方一点开始由黑转白，所以渐变模糊横跨拼接区域——
/// 接缝处已经是轻微模糊，越往下越糊（Apple Music 艺人页那种延伸）。
private struct FanMedalHero: View {
    let heroImage: String
    let signature: String
    let artistName: String
    /// 状态栏那一条的高度：用镜像模糊把图延伸上去，图顶部正好对齐安全区。
    let topInset: CGFloat

    @State private var composite: UIImage?
    @State private var signatureImage: UIImage?

    /// 头像本身是 1:1，拼上镜像后整块是 1:2。
    private static let aspect: CGFloat = 0.5

    var body: some View {
        VStack(spacing: 0) {
            statusBarExtension
            artwork
        }
    }

    /// 状态栏那一条：头图顶部的镜像 + 模糊，顶部对齐安全区的那部分由它铺满。
    @ViewBuilder
    private var statusBarExtension: some View {
        if topInset > 0, let composite {
            GeometryReader { proxy in
                Image(uiImage: composite)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.width * 2)
                    // 围着底边上下翻转：镜像块的底边就是头图的顶边，接缝连续。
                    .scaleEffect(x: 1, y: -1, anchor: .bottom)
                    .blur(radius: 18)
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
                    .clipped()
            }
            .frame(height: topInset)
        }
    }

    private var artwork: some View {
        Color(uiColor: .secondarySystemGroupedBackground)
            .aspectRatio(Self.aspect, contentMode: .fit)
            .overlay {
                if let composite {
                    Image(uiImage: composite)
                        .resizable()
                        .scaledToFill()
                }
            }
            .overlay {
                GeometryReader { proxy in
                    VStack(alignment: .leading, spacing: 8) {
                        if let signatureImage {
                            Image(uiImage: signatureImage)
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .foregroundStyle(.white)
                                .frame(height: 24, alignment: .leading)
                        }
                        Text(artistName.isEmpty ? "乐迷勋章" : artistName)
                            .font(.largeTitle)
                            .fontWeight(.bold)
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                            .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                    // 名字贴在原图（上面那个方块）的左下角，也就是拼接处。
                    .frame(width: proxy.size.width, height: proxy.size.width, alignment: .bottomLeading)
                }
            }
            .clipped()
            .task(id: heroImage) { await loadHero() }
            .task(id: signature) {
                signatureImage = await ImageFileStore.image(for: signature)
            }
    }

    private func loadHero() async {
        guard let image = await ImageFileStore.image(for: heroImage) else { return }
        composite = HeroReflection.heroComposite(of: image)
    }
}

/// 沿 y 轴镜像 + 跨拼接处的渐变模糊。
private enum HeroReflection {
    private static let context = CIContext()

    /// - Parameters:
    ///   - radiusScale: 模糊半径相对正方形边长的比例（镜像块底部拉满）。
    ///   - seamBand: 渐变起始线在拼接处**上方**多远的比例，让模糊过渡盖住接缝。
    static func heroComposite(of image: UIImage, radiusScale: CGFloat = 0.05, seamBand: CGFloat = 0.18) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let full = CGRect(x: 0, y: 0, width: cg.width, height: cg.height)

        // 头像先居中裁成正方形。
        let side = min(full.width, full.height)
        let square = CGRect(
            x: (full.width - side) / 2,
            y: (full.height - side) / 2,
            width: side,
            height: side
        )
        let source = CIImage(cgImage: cg).cropped(to: square)
            .transformed(by: CGAffineTransform(translationX: -square.minX, y: -square.minY))
        let extent = CGRect(x: 0, y: 0, width: side, height: side * 2)
        let seamY = side

        // 上面一块是原图，下面一块沿 y 轴镜像（上下翻转，接缝处正好连续）。
        let top = source.transformed(by: CGAffineTransform(translationX: 0, y: side))
        let reflection = source
            .transformed(by: CGAffineTransform(scaleX: 1, y: -1))
            .transformed(by: CGAffineTransform(translationX: 0, y: side))
        let composite = top.composited(over: reflection).cropped(to: extent)

        // 遮罩：底部白 = 模糊拉满，往上过拼接处继续收，到接缝上方 seamBand 处为黑 = 不模糊。
        guard let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0),
            "inputPoint1": CIVector(x: 0, y: seamY + side * seamBand),
            "inputColor0": CIColor(red: 1, green: 1, blue: 1),
            "inputColor1": CIColor(red: 0, green: 0, blue: 0)
        ])?.outputImage?.cropped(to: extent) else { return nil }

        guard let blur = CIFilter(name: "CIMaskedVariableBlur") else { return nil }
        blur.setValue(composite, forKey: kCIInputImageKey)
        blur.setValue(gradient, forKey: "inputMask")
        blur.setValue(side * radiusScale, forKey: kCIInputRadiusKey)

        guard let output = blur.outputImage,
              let rendered = context.createCGImage(output, from: extent) else { return nil }
        return UIImage(cgImage: rendered)
    }
}
