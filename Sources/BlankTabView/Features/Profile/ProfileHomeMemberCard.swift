import SwiftUI
import UIKit

/// 首页成员卡的内容：只保留艺人勋章和家族列表，不包含成员头像、名字或四项指标。
struct ProfileHomeMemberCardContent: Equatable {
    let medalImageURL: String?
    let artistName: String
    let medalLevel: String
    let medalNameplate: String
    let families: [Family]

    init(metrics: MemberMetrics, families: [Family]) {
        let fan = metrics.fan
        let imageURL = fan?.pic.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.medalImageURL = imageURL.isEmpty ? nil : imageURL

        let memberArtist = metrics.member.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fanArtist = fan?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.artistName = memberArtist.isEmpty
            ? (fanArtist.isEmpty ? "--" : fanArtist)
            : memberArtist

        let fanLevel = fan?.levelText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let memberLevel = metrics.member.medal.trimmingCharacters(in: .whitespacesAndNewlines)
        self.medalLevel = fanLevel.isEmpty
            ? (memberLevel.isEmpty ? "--" : memberLevel)
            : fanLevel

        let badge = metrics.member.fanBadge.trimmingCharacters(in: .whitespacesAndNewlines)
        self.medalNameplate = badge.isEmpty ? "--" : badge
        self.families = Array(families.prefix(4))
    }
}

/// 首页成员卡：使用系统原生 `GroupBox`，左侧为艺人勋章，右侧为最多两行、每行两个的家族入口。
struct ProfileHomeMemberCard: View {
    let content: ProfileHomeMemberCardContent
    let weekHonor: (Family) -> Double
    var onTapMedal: (() -> Void)?
    var onTapFamily: ((Family) -> Void)?

    var body: some View {
        GroupBox {
            HStack(alignment: .top, spacing: 14) {
                medalColumn
                Divider()
                familyColumn
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .groupBoxStyle(ProfileHomeCardGroupBoxStyle())
    }

    private var medalColumn: some View {
        VStack(spacing: 6) {
            medalArtwork

            Text(content.artistName)
                .font(.footnote)
                .fontWeight(.medium)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .accessibilityLabel("艺人 \(content.artistName)")

            Text("\(content.medalLevel) \(content.medalNameplate)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .accessibilityLabel("勋章等级 \(content.medalLevel)，勋章铭牌 \(content.medalNameplate)")
        }
        .frame(width: 104, alignment: .center)
    }

    @ViewBuilder
    private var medalArtwork: some View {
        if let onTapMedal {
            Button(action: onTapMedal) {
                ProfileHomeMedalArtwork(urlString: content.medalImageURL)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("乐迷皮肤")
            .accessibilityHint("打开乐迷皮肤")
        } else {
            ProfileHomeMedalArtwork(urlString: content.medalImageURL)
                .accessibilityLabel("艺人勋章图片")
        }
    }

    private var familyColumn: some View {
        Group {
            if content.families.isEmpty {
                Text("还没有家族，去右上角设置里添加")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 10, alignment: .leading),
                        GridItem(.flexible(), spacing: 10, alignment: .leading)
                    ],
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(content.families) { family in
                        familyButton(family)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func familyButton(_ family: Family) -> some View {
        let name = family.name.isEmpty ? "未命名家族" : family.name
        let weeklyHonor = Fmt.thousands(weekHonor(family))
        return Button {
            onTapFamily?(family)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundStyle(.primary)
                .lineLimit(2)

            Text("\(weeklyHonor)荣誉值")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .disabled(onTapFamily == nil)
        .accessibilityLabel("\(name)，本周荣誉值 \(weeklyHonor)")
        .accessibilityHint("查看家族详情")
    }
}

/// iOS 27 的 `GroupBox` 默认表面色与页面分组底色相同，看起来没有卡片；
/// 这里只替换为与首页其它卡片一致的系统分组表面、圆角和内边距。
private struct ProfileHomeCardGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            }
    }
}

/// 艺人勋章图片：使用统一的 QQ 图床加载入口，失败时回退到系统勋章符号。
private struct ProfileHomeMedalArtwork: View {
    let urlString: String?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "medal")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 96, height: 96)
        .task(id: urlString) {
            guard let urlString, !urlString.isEmpty else {
                image = nil
                return
            }
            if let cached = RemoteImageLoader.cached(urlString) {
                image = cached
                return
            }
            image = await RemoteImageLoader.image(for: urlString)
        }
    }
}
