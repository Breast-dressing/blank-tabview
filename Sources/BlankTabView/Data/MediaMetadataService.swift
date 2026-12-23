import Foundation

struct VideoMetadata: Sendable {
    var title: String
    var overview: String?
    var rating: Double?
    var year: String?
    var genres: [String]
    var posterURL: String?
    var backdropURL: String?
    var showTitle: String?
    var season: Int?
    var episode: Int?
}

/// 影视信息自动匹配：根据文件名清洗出片名 / 年份 / 季集，查询 Cinemeta（TMDB/IMDb 的公开镜像数据）。
enum MediaMetadataService {
    private struct SearchResponse: Decodable {
        var metas: [SearchMeta]?
    }

    private struct SearchMeta: Decodable {
        var id: String?
        var name: String?
        var releaseInfo: String?
    }

    private struct MetaResponse: Decodable {
        var meta: Meta?
    }

    private struct Meta: Decodable {
        var name: String?
        var description: String?
        var releaseInfo: String?
        var imdbRating: String?
        var poster: String?
        var background: String?
        var genres: [String]?
    }

    static func lookup(for item: MediaItem) async -> VideoMetadata? {
        let parsed = parse(name: item.name)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        guard !parsed.title.isEmpty,
              let encoded = parsed.title.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }

        let isSeries = parsed.season != nil || parsed.episode != nil
        let type = isSeries ? "series" : "movie"
        let searchURL = "https://v3-cinemeta.strem.io/catalog/\(type)/top/search=\(encoded).json"
        guard let search: SearchResponse = await fetch(searchURL), let metas = search.metas, !metas.isEmpty else {
            return nil
        }

        let candidate: SearchMeta?
        if let year = parsed.year {
            candidate = metas.first { ($0.releaseInfo ?? "").contains(year) } ?? metas.first
        } else {
            candidate = metas.first
        }
        guard let id = candidate?.id, !id.isEmpty else { return nil }

        let metaURL = "https://v3-cinemeta.strem.io/meta/\(type)/\(id).json"
        guard let response: MetaResponse = await fetch(metaURL), let meta = response.meta else { return nil }

        let title = (meta.name?.isEmpty == false ? meta.name : parsed.title) ?? parsed.title
        var year = parsed.year
        if year == nil, let info = meta.releaseInfo {
            let pattern = "(19|20)\\d{2}"
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: info, range: NSRange(info.startIndex..., in: info)) {
                year = (info as NSString).substring(with: match.range)
            }
        }

        return VideoMetadata(
            title: title,
            overview: meta.description,
            rating: meta.imdbRating.flatMap { Double($0) },
            year: year,
            genres: meta.genres ?? [],
            posterURL: meta.poster,
            backdropURL: meta.background,
            showTitle: isSeries ? title : nil,
            season: parsed.season,
            episode: parsed.episode
        )
    }

    // MARK: - 文件名解析

    /// 支持 `Oppenheimer.2023.1080p.mkv`、`The.Last.of.Us.S01E05.mkv`、`流浪地球2.2023.mp4` 等常见命名。
    static func parse(name: String) -> (title: String, season: Int?, episode: Int?, year: String?) {
        let base = (name as NSString).deletingPathExtension
        let spaced = base.replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")

        var season: Int?
        var episode: Int?
        var titlePart = spaced
        let sxePattern = "(?i)\\bS(\\d{1,2})E(\\d{1,3})\\b"
        if let regex = try? NSRegularExpression(pattern: sxePattern),
           let match = regex.firstMatch(in: spaced, range: NSRange(spaced.startIndex..., in: spaced)) {
            if match.numberOfRanges > 2 {
                season = Int((spaced as NSString).substring(with: match.range(at: 1)))
                episode = Int((spaced as NSString).substring(with: match.range(at: 2)))
            }
            titlePart = (spaced as NSString).substring(to: match.range.location)
        } else if let chinese = try? NSRegularExpression(pattern: "第\\s*(\\d{1,2})\\s*季.*第\\s*(\\d{1,3})\\s*集"),
                  let match = chinese.firstMatch(in: spaced, range: NSRange(spaced.startIndex..., in: spaced)) {
            if match.numberOfRanges > 2 {
                season = Int((spaced as NSString).substring(with: match.range(at: 1)))
                episode = Int((spaced as NSString).substring(with: match.range(at: 2)))
            }
            titlePart = (spaced as NSString).substring(to: match.range.location)
        }

        var year: String?
        if let regex = try? NSRegularExpression(pattern: "(19|20)\\d{2}"),
           let match = regex.firstMatch(in: spaced, range: NSRange(spaced.startIndex..., in: spaced)) {
            year = (spaced as NSString).substring(with: match.range)
        }

        let stopWords: Set<String> = [
            "2160p", "1080p", "720p", "480p", "4k", "uhd", "bluray", "blu", "ray",
            "web", "webrip", "webdl", "webdl", "hdtv", "dvdrip", "hdrip", "brrip",
            "x264", "x265", "h264", "h265", "hevc", "avc", "aac", "ac3", "dts", "dtshd",
            "remux", "hdr", "hdr10", "dv", "dolby", "vision", "10bit", "8bit",
            "proper", "repack", "internal", "nf", "amzn", "dsnp", "hmax", "atvp", "it",
            "complete", "season", "series", "movie", "rip", "readnfo", "multisub"
        ]

        let tokens = titlePart.components(separatedBy: CharacterSet(charactersIn: " [](){}")).filter { !$0.isEmpty }
        var titleTokens: [String] = []
        for token in tokens {
            let lower = token.lowercased()
            if stopWords.contains(lower) { break }
            if lower.range(of: "^(19|20)\\d{2}$", options: .regularExpression) != nil { break }
            if lower.range(of: "\\d{3,4}p$", options: .regularExpression) != nil { break }
            if lower.range(of: "^s\\d{1,2}$", options: .regularExpression) != nil { break }
            if lower.range(of: "^e\\d{1,3}$", options: .regularExpression) != nil { break }
            titleTokens.append(token)
        }
        let title = titleTokens.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return (title.isEmpty ? base : title, season, episode, year)
    }

    // MARK: - 网络

    private static func fetch<T: Decodable>(_ urlString: String) async -> T? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("BlankTabView/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
