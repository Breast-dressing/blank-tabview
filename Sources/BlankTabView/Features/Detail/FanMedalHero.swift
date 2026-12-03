import SwiftUI
import UIKit

// MARK: - 顶部歌手头像

/// 顶部：歌手头像（正方形）+ 它沿 y 轴镜像后拼在下方的一块。
/// 两块先合成一张图（1:2），再整体走 `CIMaskedVariableBlur`：
/// 遮罩从拼接处上方一点开始由黑转白，所以渐变模糊横跨拼接区域——
/// 接缝处已经是轻微模糊，越往下越糊（Apple Music 艺人页那种延伸）。
/// 图顶上方再补一条状态栏高度的镜像模糊，让图顶正好对齐安全区。
struct FanMedalHero: View {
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
                    // opaque: true —— 不让模糊把框外当透明，否则整条会泛白。
                    .blur(radius: 12, opaque: true)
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
