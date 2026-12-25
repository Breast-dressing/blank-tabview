import Foundation

struct MusicLyricsLine: Identifiable, Hashable {
    let id: Int
    let time: Double
    let text: String
    let translation: String?
}

struct MusicLyrics: Hashable {
    var lines: [MusicLyricsLine]
    var plainText: String
    var source: String
    var isTimed: Bool = true

    var isEmpty: Bool {
        lines.allSatisfy { line in
            line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && (line.translation ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } && plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static let empty = MusicLyrics(lines: [], plainText: "", source: "")

    /// 当前播放时间对应的歌词行；还未到第一句时返回第一句，播完返回最后一句。
    func lineIndex(at time: Double) -> Int? {
        guard !lines.isEmpty else { return nil }
        if !isTimed { return nil }
        var result: Int?
        for (index, line) in lines.enumerated() {
            if line.time <= time + 0.08 {
                result = index
            } else {
                break
            }
        }
        return result ?? 0
    }
}

/// LRC 解析：支持一行多时间戳、`[offset:ms]` 与网易云翻译歌词。
enum MusicLyricsParser {
    private static let timeExpression = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#
    )
    private static let offsetExpression = try! NSRegularExpression(
        pattern: #"\[offset:\s*([+-]?\d+)\s*\]"#,
        options: [.caseInsensitive]
    )

    static func parse(
        original: String,
        translation: String = "",
        source: String = ""
    ) -> MusicLyrics {
        let translated = parseSingle(translation)
        let base = parseSingle(original)
        guard !base.isEmpty else {
            return .empty
        }
        guard !translated.isEmpty else {
            return base.withSource(source)
        }

        let translatedByTime = Dictionary(
            translated.lines.filter { !$0.text.isEmpty }.map { (roundedMS($0.time), $0.text) },
            uniquingKeysWith: { first, _ in first }
        )
        let merged = base.lines.map { line -> MusicLyricsLine in
            MusicLyricsLine(
                id: line.id,
                time: line.time,
                text: line.text,
                translation: translatedByTime[roundedMS(line.time)]
            )
        }
        return MusicLyrics(lines: merged, plainText: base.plainText, source: source, isTimed: base.isTimed)
    }

    static func parseSingle(_ raw: String) -> MusicLyrics {
        let text = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .empty }

        var offsetSeconds = 0.0
        if let match = offsetExpression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text),
           let milliseconds = Double(text[range]) {
            offsetSeconds = milliseconds / 1000
        }

        var entries: [(time: Double, text: String)] = []
        var untimed: [String] = []
        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let nsRange = NSRange(line.startIndex..., in: line)
            let matches = timeExpression.matches(in: line, range: nsRange)
            let lyric = timeExpression.stringByReplacingMatches(in: line, range: nsRange, withTemplate: "")
                .trimmingCharacters(in: .whitespaces)

            if matches.isEmpty {
                if !line.hasPrefix("["), !lyric.isEmpty {
                    untimed.append(line)
                }
                continue
            }
            for match in matches {
                guard let minuteRange = Range(match.range(at: 1), in: line),
                      let secondRange = Range(match.range(at: 2), in: line),
                      let minutes = Double(line[minuteRange]),
                      let seconds = Double(line[secondRange]) else { continue }
                var fraction = 0.0
                if match.range(at: 3).location != NSNotFound,
                   let fractionRange = Range(match.range(at: 3), in: line) {
                    let digits = String(line[fractionRange])
                    if let value = Double(digits) {
                        switch digits.count {
                        case 1: fraction = value / 10
                        case 2: fraction = value / 100
                        default: fraction = value / 1000
                        }
                    }
                }
                entries.append((
                    time: max(0, minutes * 60 + seconds + fraction + offsetSeconds),
                    text: lyric
                ))
            }
        }

        if entries.isEmpty {
            let lines = untimed.enumerated().map { index, value in
                MusicLyricsLine(id: index, time: 0, text: value, translation: nil)
            }
            return MusicLyrics(
                lines: lines,
                plainText: untimed.joined(separator: "\n"),
                source: "",
                isTimed: false
            )
        }

        entries.sort { $0.time < $1.time }
        let lines = entries.enumerated().map { index, entry in
            MusicLyricsLine(id: index, time: entry.time, text: entry.text, translation: nil)
        }
        return MusicLyrics(
            lines: lines,
            plainText: lines.map(\.text).joined(separator: "\n"),
            source: "",
            isTimed: true
        )
    }

    private static func roundedMS(_ time: Double) -> Int {
        Int((time * 1000).rounded())
    }
}

private extension MusicLyrics {
    func withSource(_ source: String) -> MusicLyrics {
        MusicLyrics(lines: lines, plainText: plainText, source: source, isTimed: isTimed)
    }
}

/// 歌词来源：演示词、网易云在线歌词、本地同目录 `.lrc`。
enum MusicLyricsService {
    static func load(for track: MusicTrack) async throws -> MusicLyrics {
        if MusicDemoData.isEnabled, let demo = MusicDemoData.lyrics(for: track) {
            return demo
        }
        if let onlineID = track.onlineID, !track.isLocal {
            return try await NeteaseMusicAPI.lyrics(songID: onlineID)
        }
        if let path = track.localItem?.localPath, !path.isEmpty {
            if let sidecar = sidecarLyrics(for: path) {
                return sidecar
            }
        }
        return .empty
    }

    private static func sidecarLyrics(for audioPath: String) -> MusicLyrics? {
        let url = URL(fileURLWithPath: audioPath)
            .deletingPathExtension()
            .appendingPathExtension("lrc")
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        let text: String?
        if let utf8 = String(data: data, encoding: .utf8) {
            text = utf8
        } else if let utf16 = String(data: data, encoding: .utf16) {
            text = utf16
        } else {
            text = nil
        }
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return MusicLyricsParser.parse(original: text, source: "同目录 LRC")
    }
}
