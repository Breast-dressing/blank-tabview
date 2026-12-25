import Foundation

/// Original artist reference model from NeoMusic's Netease layer.
struct NeteaseArtistReference: Codable, Sendable, Equatable, Identifiable {
    let id: Int64
    let name: String
    var artworkURL: URL?
    var shareURL: URL? { URL(string: "https://music.163.com/#/artist?id=\(id)") }
}

/// The artwork URL normalization subset used by the public online payloads.
enum NeteaseArtworkURL {
    private static let nonSquareAvatar = "5639395138885805.jpg"
    private static let squareAvatar = "https://p1.music.126.net/VnZiScyynLG7atLIZ2YPkw==/18686200114669622.jpg"

    static func artist(img1v1Url: String?, picUrl: String?) -> URL? {
        let square = img1v1Url?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let chosen = square.isEmpty ? picUrl : (square.contains(nonSquareAvatar) ? squareAvatar : square)
        return NeteaseMusicClient.url(chosen)
    }
}
