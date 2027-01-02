// swift-tools-version: 6.2
import Foundation
import PackageDescription

let packageBase = URL(filePath: Context.packageDirectory, directoryHint: .isDirectory).resolvingSymlinksInPath()
let lnPopupControllerTargetPrefix = "Vendor/LNPopupController/LNPopupController/"
let lnPopupControllerPrivateStart = URL(
    filePath: "\(lnPopupControllerTargetPrefix)LNPopupController/Private",
    relativeTo: packageBase
)

func lnPopupControllerRelativePath(_ url: URL) -> String {
    var path = url.resolvingSymlinksInPath().path
    path.replace(packageBase.path, with: "")
    path = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    return String(path.dropFirst(lnPopupControllerTargetPrefix.count))
}

var lnPopupControllerCSettings: [PackageDescription.CSetting] = [
    .headerSearchPath(lnPopupControllerRelativePath(lnPopupControllerPrivateStart)),
]
if let enumerator = FileManager.default.enumerator(
    at: lnPopupControllerPrivateStart,
    includingPropertiesForKeys: [.isDirectoryKey],
    options: [.skipsHiddenFiles, .skipsPackageDescendants]
) {
    for case let fileURL as URL in enumerator {
        if (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            lnPopupControllerCSettings.append(.headerSearchPath(lnPopupControllerRelativePath(fileURL)))
        }
    }
}

let package = Package(
    name: "MusicUI",
    defaultLocalization: "zh-Hans",
    platforms: [.iOS("27.0")],
    products: [
        .library(name: "MusicUICore", targets: ["MusicUICore"]),
        .library(name: "MusicUIPlayer", targets: ["MusicUIPlayer"]),
        .library(name: "MusicUIPopup", targets: ["MusicUIPopup"]),
        .library(name: "MusicUINavigation", targets: ["MusicUINavigation"]),
        .library(name: "MusicUIPages", targets: ["MusicUIPages"]),
        .library(name: "MusicUI", targets: ["MusicUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/LeoNatan/LNSwiftUIUtils.git", from: "1.1.5"),
        .package(url: "https://github.com/LeoNatan/LNSystemMarqueeLabel", from: "0.1.2"),
    ],
    targets: [
        .target(
            name: "LNPopupController-ObjC",
            dependencies: [
                .product(name: "LNSystemMarqueeLabel", package: "LNSystemMarqueeLabel"),
            ],
            path: "Vendor/LNPopupController/LNPopupController",
            exclude: ["Info.plist", "LNPopupController/Private/Swift"],
            publicHeadersPath: "include",
            cSettings: lnPopupControllerCSettings
        ),
        .target(
            name: "LNPopupController-SwiftPrivate",
            dependencies: ["LNPopupController-ObjC"],
            path: "Vendor/LNPopupController/LNPopupController/LNPopupController/Private/Swift",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "LNPopupController",
            dependencies: ["LNPopupController-ObjC"],
            path: "Vendor/LNPopupController/LNPopupController+Swift",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "LNPopupUI",
            dependencies: [
                .product(name: "LNSwiftUIUtils", package: "LNSwiftUIUtils"),
                "LNPopupController",
                "LNPopupController-ObjC",
                "LNPopupController-SwiftPrivate",
            ],
            path: "Vendor/LNPopupUI/Sources/LNPopupUI",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(name: "MusicUICore", resources: [.process("Resources")]),
        .target(
            name: "MusicUIPlayer",
            dependencies: ["MusicUICore"],
            resources: [.process("Resources")]
        ),
        .target(
            name: "MusicUIPopup",
            dependencies: [
                "MusicUICore",
                "MusicUIPlayer",
                "LNPopupUI",
            ],
            resources: [.process("Resources")]
        ),
        .target(name: "MusicUINavigation", dependencies: ["MusicUICore"], resources: [.process("Resources")]),
        .target(name: "MusicUIPages", dependencies: ["MusicUICore", "MusicUINavigation"], resources: [.process("Resources")]),
        .target(name: "MusicUI", dependencies: ["MusicUICore", "MusicUIPlayer", "MusicUIPopup", "MusicUINavigation", "MusicUIPages"]),
    ],
    swiftLanguageModes: [.v6],
    cxxLanguageStandard: .gnucxx20
)
