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
                    artistName: model.artistName
                )

                memberRow
                    .padding(.horizontal, 16)

                entryCard
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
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
        return .skins(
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

/// 顶部：歌手头像 + 它沿 x 轴镜像后的下半截。
/// 镜像块整块都走 `CIMaskedVariableBlur`，遮罩在拼接处为 0、往下渐变到满强度，
/// 于是接缝处无缝、越往下越糊（Apple Music 艺人页那种延伸）。
private struct FanMedalHero: View {
    let heroImage: String
    let signature: String
    let artistName: String

    @State private var photo: UIImage?
    @State private var reflection: UIImage?
    @State private var signatureImage: UIImage?

    private static let ratio: CGFloat = 700.0 / 513.0

    var body: some View {
        VStack(spacing: 0) {
            tile {
                if let photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                }
            } overlay: {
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
            }

            tile {
                if let reflection {
                    Image(uiImage: reflection)
                        .resizable()
                        .scaledToFill()
                }
            } overlay: {
                EmptyView()
            }
        }
        .task(id: heroImage) { await loadHero() }
        .task(id: signature) {
            signatureImage = await ImageFileStore.image(for: signature)
        }
    }

    /// 固定成歌手头像的原始比例，两块严丝合缝地拼在一起。
    private func tile<Content: View>(
        @ViewBuilder content: () -> Content,
        @ViewBuilder overlay: () -> some View
    ) -> some View {
        Color(uiColor: .secondarySystemGroupedBackground)
            .aspectRatio(Self.ratio, contentMode: .fit)
            .overlay { content() }
            .overlay(alignment: .bottomLeading) { overlay() }
            .clipped()
    }

    private func loadHero() async {
        guard let image = await ImageFileStore.image(for: heroImage) else { return }
        photo = image
        reflection = HeroReflection.blurredMirror(of: image, aspect: Self.ratio)
    }
}

/// 镜像 + 渐变模糊：镜像块整块作为模糊区，接缝清晰、往下逐渐变糊。
private enum HeroReflection {
    private static let context = CIContext()

    /// `aspect` 是展示格的宽高比（与 `FanMedalHero.ratio` 一致）：
    /// 先按它把原图居中裁成同一比例，模糊遮罩才能真正从拼接处那一行开始算，
    /// 否则方形头像被 `scaledToFill` 裁掉上沿，接缝一进来就已经是糊的。
    static func blurredMirror(of image: UIImage, aspect: CGFloat, radiusScale: CGFloat = 0.05) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let full = CGRect(x: 0, y: 0, width: cg.width, height: cg.height)
        let source = CIImage(cgImage: cg)

        // 居中裁成展示格的比例。
        var crop = full
        let current = full.width / full.height
        if current > aspect {
            let width = full.height * aspect
            crop = CGRect(x: (full.width - width) / 2, y: 0, width: width, height: full.height)
        } else if current < aspect {
            let height = full.width / aspect
            crop = CGRect(x: 0, y: (full.height - height) / 2, width: full.width, height: height)
        }
        let extent = CGRect(x: 0, y: 0, width: crop.width, height: crop.height)

        // 沿 x 轴镜像：水平翻转、平移回原位、裁到展示格。
        let mirrored = source
            .transformed(by: CGAffineTransform(scaleX: -1, y: 1))
            .transformed(by: CGAffineTransform(translationX: full.width, y: 0))
            .cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))

        // 遮罩：上边（拼接处）黑 = 不模糊，底部白 = 模糊拉满。
        guard let gradient = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: extent.height),
            "inputPoint1": CIVector(x: 0, y: 0),
            "inputColor0": CIColor(red: 0, green: 0, blue: 0),
            "inputColor1": CIColor(red: 1, green: 1, blue: 1)
        ])?.outputImage?.cropped(to: extent) else { return nil }

        guard let blur = CIFilter(name: "CIMaskedVariableBlur") else { return nil }
        blur.setValue(mirrored, forKey: kCIInputImageKey)
        blur.setValue(gradient, forKey: "inputMask")
        blur.setValue(extent.width * radiusScale, forKey: kCIInputRadiusKey)

        guard let output = blur.outputImage,
              let rendered = context.createCGImage(output, from: extent) else { return nil }
        return UIImage(cgImage: rendered)
    }
}
