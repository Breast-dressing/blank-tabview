import SwiftUI
import UIKit

// MARK: - 顶部歌手头像

/// 顶部：歌手头像（正方形）+ 它沿 y 轴镜像后拼在下方的一块。
/// 两块先合成一张图（1:2），再在接缝处做一段平滑渐变：
/// 先按平滑曲线把镜像块渐变模糊，再在同一段里淡出到透明，
/// 所以接缝处看不出分界线，镜像块自然融进页面底色。
struct FanMedalHero: View {
    let heroImage: String
    let signature: String
    let artistName: String
    /// 分隔线下方的内容（成员信息），压在头图下缘淡淡的渐变上。
    private let footer: AnyView

    @State private var composite: UIImage?
    @State private var signatureImage: UIImage?

    /// 接缝往下渐变的长度（相对正方形边长），渐变完就收尾，不留大块空白。
    static let fadeScale: CGFloat = 0.3
    /// 宽高比：正方形 + 渐变那一段。
    static let aspect: CGFloat = 1 / (1 + fadeScale)

    init(
        heroImage: String,
        signature: String,
        artistName: String,
        @ViewBuilder footer: () -> some View
    ) {
        self.heroImage = heroImage
        self.signature = signature
        self.artistName = artistName
        self.footer = AnyView(footer())
    }

    var body: some View {
        artwork
    }

    private var artwork: some View {
        Color.clear
            .aspectRatio(Self.aspect, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    // 合成图是 1:2，容器只留「正方形 + 渐变段」，所以按宽度定高、顶部对齐，多出来的部分裁掉。
                    ZStack(alignment: .topLeading) {
                        if let composite {
                            Image(uiImage: composite)
                                .resizable()
                                .frame(width: width, height: width * 2, alignment: .top)
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            if let signatureImage {
                                Image(uiImage: signatureImage)
                                    .renderingMode(.template)
                                    .resizable()
                                    .scaledToFit()
                                    .foregroundStyle(.white)
                                    .frame(height: 24, alignment: .leading)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(artistName.isEmpty ? "乐迷勋章" : artistName)
                                    .font(.largeTitle)
                                    .fontWeight(.bold)
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.6)
                                    .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
                                // 紧贴艺人名字的下一行。
                                Text("乐迷勋章")
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.85))
                            }
                            Divider()
                            footer
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 16)
                        // 整块压在头图下缘：名字贴近拼接处，成员信息落在渐隐后的位置上。
                        .frame(width: width, alignment: .leading)
                        .frame(height: proxy.size.height, alignment: .bottom)
                    }
                    .frame(width: width, height: proxy.size.height, alignment: .top)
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

/// 沿 y 轴镜像 + 接缝处的渐变模糊 / 平滑渐隐。
private enum HeroReflection {
    private static let context = CIContext()

    /// - Parameters:
    ///   - radiusScale: 模糊半径相对正方形边长的比例。
    ///   - fadeScale: 接缝往下渐变的长度（相对正方形边长）。
    static func heroComposite(
        of image: UIImage,
        radiusScale: CGFloat = 0.06,
        fadeScale: CGFloat = FanMedalHero.fadeScale
    ) -> UIImage? {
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

        // 上面一块是原图，下面一块沿 y 轴镜像（上下翻转，接缝处正好连续）。
        let top = source.transformed(by: CGAffineTransform(translationX: 0, y: side))
        let reflection = source
            .transformed(by: CGAffineTransform(scaleX: 1, y: -1))
            .transformed(by: CGAffineTransform(translationX: 0, y: side))
        let composite = top.composited(over: reflection).cropped(to: extent)

        // 渐变段：接缝在 y = side，往下 fadeScale * side 结束（CI 坐标 y 向上）。
        let seamY = side
        let fadeEndY = seamY - side * fadeScale

        // 平滑渐变（smoothstep 曲率，两端斜率为 0），接缝处不会有可见的分界线。
        // 模糊的起点放在接缝上方，接缝处的镜像痕迹会被糊掉；透明从接缝开始同一段淡出。
        guard
            let alphaMask = smoothRamp(from: seamY, color0: .white, to: fadeEndY, color1: .black, extent: extent),
            let blurMask = smoothRamp(from: seamY + side * 0.18, color0: .black, to: fadeEndY, color1: .white, extent: extent)
        else { return nil }

        // 第一步：渐变模糊。先对完整的镜像图做模糊，模糊读到的都是图自己的颜色，不会掺进页面底色。
        // 先把边缘像素向外钳制：否则模糊在左右两边会采样到图外（透明/白），边缘泛白。
        guard let blur = CIFilter(name: "CIMaskedVariableBlur") else { return nil }
        blur.setValue(composite.clampedToExtent(), forKey: kCIInputImageKey)
        blur.setValue(blurMask, forKey: "inputMask")
        blur.setValue(side * radiusScale, forKey: kCIInputRadiusKey)

        // 第二步：渐变透明。再把模糊结果沿平滑曲线淡出到完全透明。
        guard let blurred = blur.outputImage?.cropped(to: extent),
              let fade = CIFilter(name: "CIBlendWithMask") else { return nil }
        fade.setValue(blurred, forKey: kCIInputImageKey)
        fade.setValue(CIImage(color: .clear).cropped(to: extent), forKey: kCIInputBackgroundImageKey)
        fade.setValue(alphaMask, forKey: kCIInputMaskImageKey)

        guard let output = fade.outputImage,
              let rendered = context.createCGImage(
                output,
                from: extent,
                format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
              ) else { return nil }
        return UIImage(cgImage: rendered)
    }

    /// 竖直方向的平滑渐变（smoothstep 曲率）：起始点颜色、结束点颜色，两端斜率为 0。
    private static func smoothRamp(
        from y0: CGFloat,
        color0: CIColor,
        to y1: CGFloat,
        color1: CIColor,
        extent: CGRect
    ) -> CIImage? {
        CIFilter(name: "CISmoothLinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: y0),
            "inputPoint1": CIVector(x: 0, y: y1),
            "inputColor0": color0,
            "inputColor1": color1
        ])?.outputImage?.cropped(to: extent)
    }
}
