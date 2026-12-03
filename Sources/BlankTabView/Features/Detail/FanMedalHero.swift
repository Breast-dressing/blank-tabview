import SwiftUI
import UIKit

// MARK: - 顶部歌手头像

/// 顶部：歌手头像（正方形）+ 它沿 y 轴镜像后拼在下方的一块。
/// 两块先合成一张图（1:2），再在接缝处做一段平滑渐变：
/// 先沿平滑曲线淡出到透明，紧接着在同一段里把模糊加上去，
/// 所以接缝处看不出分界线，镜像块自然融进页面底色。
struct FanMedalHero: View {
    let heroImage: String
    let signature: String
    let artistName: String

    @State private var composite: UIImage?
    @State private var signatureImage: UIImage?

    /// 接缝往下渐变的长度（相对正方形边长），渐变完就收尾，不留大块空白。
    static let fadeScale: CGFloat = 0.3
    /// 宽高比：正方形 + 渐变那一段。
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
                    // 合成图是 1:2，容器只留「正方形 + 渐变段」，所以按宽度定高、顶部对齐，多出来的部分裁掉。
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

/// 沿 y 轴镜像 + 接缝处的平滑渐隐 / 渐变模糊。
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

        // 渐变段：合成图 1:2，接缝在上下一半的分界处（p = 0.5），往下 fadeScale 结束。
        let fadeStart: CGFloat = 0.5
        let fadeEnd = 0.5 + fadeScale / 2
        let pixels = max(Int(extent.height), 2)

        guard
            let alphaMask = verticalRamp(pixels: pixels, width: extent.width, from: fadeStart, to: fadeEnd, rising: false),
            let blurMask = verticalRamp(pixels: pixels, width: extent.width, from: fadeStart, to: fadeEnd, rising: true)
        else { return nil }

        // 第一步：渐变透明。接缝处仍不透明（斜率为 0），往下平滑淡出到完全透明。
        guard let fade = CIFilter(name: "CIBlendWithMask") else { return nil }
        fade.setValue(composite, forKey: kCIInputImageKey)
        fade.setValue(CIImage(color: .clear).cropped(to: extent), forKey: kCIInputBackgroundImageKey)
        fade.setValue(alphaMask, forKey: kCIInputMaskImageKey)

        // 第二步：渐变模糊。同一段里模糊从 0 涨到拉满，越往下越糊。
        guard let faded = fade.outputImage,
              let blur = CIFilter(name: "CIMaskedVariableBlur") else { return nil }
        blur.setValue(faded, forKey: kCIInputImageKey)
        blur.setValue(blurMask, forKey: "inputMask")
        blur.setValue(side * radiusScale, forKey: kCIInputRadiusKey)

        guard let output = blur.outputImage,
              let rendered = context.createCGImage(
                output,
                from: extent,
                format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
              ) else { return nil }
        return UIImage(cgImage: rendered)
    }

    /// 竖直方向的平滑渐变遮罩（1 × pixels 的灰度图，横向拉满）。
    /// - Parameters:
    ///   - start/end: 渐变区间，0 是图顶、1 是图底。
    ///   - rising: true = 0 → 1（给模糊用），false = 1 → 0（给透明用）。
    private static func verticalRamp(
        pixels: Int,
        width: CGFloat,
        from start: CGFloat,
        to end: CGFloat,
        rising: Bool
    ) -> CIImage? {
        let space = CGColorSpace(name: CGColorSpace.genericGrayGamma2_2) ?? CGColorSpaceCreateDeviceGray()
        let span = max(end - start, 0.001)
        var bytes = [UInt8](repeating: 0, count: pixels)
        for row in 0..<pixels {
            let p = (CGFloat(row) + 0.5) / CGFloat(pixels)
            var t = (p - start) / span
            t = min(max(t, 0), 1)
            // smoothstep：两端斜率为 0，接缝处不会出现可见的分界线。
            let eased = t * t * (3 - 2 * t)
            let value = rising ? eased : 1 - eased
            bytes[row] = UInt8((value * 255).rounded())
        }
        guard
            let provider = CGDataProvider(data: Data(bytes) as CFData),
            let mask = CGImage(
                width: 1,
                height: pixels,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: 1,
                space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
            )
        else { return nil }
        return CIImage(cgImage: mask).transformed(by: CGAffineTransform(scaleX: width, y: 1))
    }
}
