import SwiftUI
import UIKit

// MARK: - 顶部歌手头像

/// 顶部：歌手头像（正方形）+ 它沿 y 轴镜像后拼在下方的一块。
/// 两块先合成一张图（1:2），再整体走 `CIMaskedVariableBlur`：
/// 遮罩从拼接处上方一点开始由黑转白，所以渐变模糊横跨拼接区域——
/// 接缝处已经是轻微模糊，越往下越糊；再往下一小段渐变到完全透明，
/// 让镜像块自然融进页面底色（Apple Music 艺人页那种延伸）。
struct FanMedalHero: View {
    let heroImage: String
    let signature: String
    let artistName: String

    @State private var composite: UIImage?
    @State private var signatureImage: UIImage?

    /// 镜像块从接缝往下的渐隐距离（相对正方形边长）——渐隐完就收尾，不留大块空白。
    static let fadeScale: CGFloat = 0.25
    /// 宽高比：正方形 + 渐隐那一段。
    static let aspect: CGFloat = 1 / (1 + fadeScale)

    var body: some View {
        artwork
    }

    private var artwork: some View {
        Color.clear
            .aspectRatio(Self.aspect, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width
                    // 合成图是 1:2，容器只留「正方形 + 渐隐段」，所以按宽度定高、顶部对齐，多出来的部分裁掉。
                    ZStack(alignment: .topLeading) {
                        if let composite {
                            Image(uiImage: composite)
                                .resizable()
                                .frame(width: width, height: width * 2, alignment: .top)
                        }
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
                        .frame(width: width, height: width, alignment: .bottomLeading)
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

/// 沿 y 轴镜像 + 跨拼接处的渐变模糊 + 镜像块渐隐。
private enum HeroReflection {
    private static let context = CIContext()

    /// - Parameters:
    ///   - radiusScale: 模糊半径相对正方形边长的比例（镜像块底部拉满）。
    ///   - seamBand: 渐变起始线在拼接处**上方**多远的比例，让模糊过渡盖住接缝。
    ///   - fadeScale: 镜像块从接缝往下一小段渐隐到透明的比例。
    static func heroComposite(
        of image: UIImage,
        radiusScale: CGFloat = 0.05,
        seamBand: CGFloat = 0.18,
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

        guard let blurred = blur.outputImage else { return nil }

        // 镜像块的渐隐：接缝处还是不透明的模糊，往下 fadeScale 之后就完全透明，
        // 背景（页面底色）能透出来。
        guard let alphaMask = CIFilter(name: "CILinearGradient", parameters: [
            // CI 坐标里 y 向上：接缝白，往下（y 变小）渐黑 → 屏幕上是镜像块往下渐隐。
            "inputPoint0": CIVector(x: 0, y: seamY),
            "inputPoint1": CIVector(x: 0, y: seamY - side * fadeScale),
            "inputColor0": CIColor(red: 1, green: 1, blue: 1),
            "inputColor1": CIColor(red: 0, green: 0, blue: 0)
        ])?.outputImage else { return nil }

        guard let blend = CIFilter(name: "CIBlendWithMask") else { return nil }
        blend.setValue(blurred, forKey: kCIInputImageKey)
        blend.setValue(CIImage(color: .clear).cropped(to: extent), forKey: kCIInputBackgroundImageKey)
        blend.setValue(alphaMask, forKey: kCIInputMaskImageKey)

        guard let output = blend.outputImage,
              let rendered = context.createCGImage(
                output,
                from: extent,
                format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
              ) else { return nil }
        return UIImage(cgImage: rendered)
    }
}
