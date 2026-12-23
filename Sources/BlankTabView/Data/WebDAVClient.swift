import Foundation

struct MediaSourceError: LocalizedError, Sendable {
    let message: String

    var errorDescription: String? { message }

    init(_ message: String) {
        self.message = message
    }
}

struct WebDAVEntry: Hashable, Sendable {
    var url: URL
    var name: String
    var isDirectory: Bool
    var size: Int64?
    var modifiedAt: Date?
}

/// 轻量 WebDAV 客户端：只实现本项目需要的 PROPFIND（列目录）与 GET（下载）。
final class WebDAVClient: @unchecked Sendable {
    let baseURL: URL
    private let username: String
    private let password: String
    private let session: URLSession

    init(connection: MediaConnection) throws {
        let text = connection.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            throw MediaSourceError("WebDAV 地址格式不正确，请填写 http:// 或 https:// 开头的完整地址")
        }
        // WebDAV 目录地址统一以 / 结尾，避免部分服务器对无斜杠路径返回重定向。
        if text.hasSuffix("/") {
            self.baseURL = url
        } else {
            self.baseURL = URL(string: text + "/") ?? url
        }

        let stored = MediaCredentialStore.credentials(for: connection.id)
        self.username = stored?.username ?? connection.username
        self.password = stored?.password ?? ""

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 90
        configuration.httpAdditionalHeaders = [
            "User-Agent": "BlankTabView/1.0 (iOS)"
        ]
        self.session = URLSession(configuration: configuration)
    }

    private var authorizationHeader: String? {
        guard !username.isEmpty || !password.isEmpty else { return nil }
        let raw = "\(username):\(password)"
        return "Basic " + Data(raw.utf8).base64EncodedString()
    }

    /// PROPFIND Depth:1，返回该目录下的直接子项（不含目录自身）。
    func list(_ url: URL) async throws -> [WebDAVEntry] {
        var request = URLRequest(url: url)
        request.httpMethod = "PROPFIND"
        request.timeoutInterval = 30
        request.setValue("1", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let authorizationHeader {
            request.setValue(authorizationHeader, forHTTPHeaderField: "Authorization")
        }
        let body = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:">
          <d:prop>
            <d:displayname/>
            <d:getcontentlength/>
            <d:getlastmodified/>
            <d:resourcetype/>
            <d:getcontenttype/>
          </d:prop>
        </d:propfind>
        """
        request.httpBody = Data(body.utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw Self.friendly(error, url: url)
        } catch {
            throw MediaSourceError("WebDAV 请求失败：\(error.localizedDescription)")
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200, 207:
            break
        case 401:
            throw MediaSourceError("用户名或密码不正确（HTTP 401）")
        case 403:
            throw MediaSourceError("没有访问该目录的权限（HTTP 403）")
        case 404:
            throw MediaSourceError("WebDAV 路径不存在（HTTP 404）")
        case 405, 501:
            throw MediaSourceError("服务器不支持 WebDAV 的 PROPFIND 请求（HTTP \(status)）")
        default:
            throw MediaSourceError("WebDAV 服务器返回异常（HTTP \(status)）")
        }

        let parser = WebDAVMultistatusParser(data: data)
        let rawEntries = parser.parse()
        let currentPath = Self.normalizedPath(url)
        let decodedCurrent = currentPath.removingPercentEncoding ?? currentPath

        return rawEntries.compactMap { raw -> WebDAVEntry? in
            let href = raw.href.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !href.isEmpty else { return nil }
            let resolved = Self.resolve(href: href, relativeTo: url)
            guard var resolved else { return nil }
            if raw.isDirectory, !resolved.absoluteString.hasSuffix("/") {
                resolved = URL(string: resolved.absoluteString + "/") ?? resolved
            }
            let path = Self.normalizedPath(resolved)
            let decodedPath = path.removingPercentEncoding ?? path
            // 去掉当前目录自身，避免无限递归。
            if decodedPath == decodedCurrent { return nil }

            let rawName = raw.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = resolved.lastPathComponent.removingPercentEncoding ?? resolved.lastPathComponent
            let name = rawName.isEmpty ? fallback : rawName
            guard !name.isEmpty else { return nil }

            return WebDAVEntry(
                url: resolved,
                name: name,
                isDirectory: raw.isDirectory,
                size: raw.size,
                modifiedAt: raw.modifiedAt
            )
        }
    }

    /// 验证地址与凭据是否可用。
    @discardableResult
    func testConnection() async throws -> Int {
        let entries = try await list(baseURL)
        return entries.count
    }

    private static func resolve(href: String, relativeTo base: URL) -> URL? {
        if let url = URL(string: href, relativeTo: base)?.absoluteURL {
            return url
        }
        let encoded = href.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? href
        return URL(string: encoded, relativeTo: base)?.absoluteURL
    }

    private static func normalizedPath(_ url: URL) -> String {
        var path = url.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    private static func friendly(_ error: URLError, url: URL) -> MediaSourceError {
        let host = url.host ?? ""
        let suffix = host.isEmpty ? "" : "（\(host)）"
        switch error.code {
        case .cannotFindHost, .dnsLookupFailed:
            return MediaSourceError("找不到服务器\(suffix)，请检查地址或当前网络")
        case .cannotConnectToHost:
            return MediaSourceError("无法连接到服务器\(suffix)，请检查端口与网络")
        case .timedOut:
            return MediaSourceError("连接服务器超时\(suffix)")
        case .notConnectedToInternet, .networkConnectionLost:
            return MediaSourceError("网络不可用，请检查网络连接")
        case .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return MediaSourceError("服务器证书校验失败\(suffix)。建议使用有效 HTTPS 证书，或在「文件」App 中通过 SMB 访问")
        default:
            return MediaSourceError("WebDAV 连接失败\(suffix)：\(error.localizedDescription)")
        }
    }
}

/// 解析 WebDAV multistatus XML。只抓取本项目需要的字段。
private final class WebDAVMultistatusParser: NSObject, XMLParserDelegate {
    struct RawEntry {
        var href = ""
        var name = ""
        var isDirectory = false
        var size: Int64?
        var modifiedAt: Date?
    }

    private let data: Data
    private var entries: [RawEntry] = []
    private var current: RawEntry?
    private var activeTag: String?
    private var text = ""

    init(data: Data) {
        self.data = data
    }

    func parse() -> [RawEntry] {
        guard let parser = XMLParser(data: data) else { return [] }
        parser.delegate = self
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.parse()
        return entries
    }

    private func localName(_ elementName: String) -> String {
        (elementName.split(separator: ":").last.map(String.init) ?? elementName).lowercased()
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let tag = localName(elementName)
        switch tag {
        case "response":
            current = RawEntry()
            activeTag = nil
            text = ""
        case "href", "displayname", "getcontentlength", "getlastmodified":
            activeTag = tag
            text = ""
        case "collection":
            current?.isDirectory = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard activeTag != nil else { return }
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard activeTag != nil, let string = String(data: CDATABlock, encoding: .utf8) else { return }
        text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = localName(elementName)
        if tag == "response" {
            if let entry = current, !entry.href.isEmpty {
                entries.append(entry)
            }
            current = nil
            activeTag = nil
            return
        }
        guard tag == activeTag else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch tag {
        case "href":
            current?.href = value
        case "displayname":
            current?.name = value
        case "getcontentlength":
            current?.size = Int64(value)
        case "getlastmodified":
            current?.modifiedAt = Self.date(from: value)
        default:
            break
        }
        activeTag = nil
        text = ""
    }

    private static let formatters: [DateFormatter] = {
        let patterns = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        ]
        return patterns.map { format in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
            return formatter
        }
    }()

    private static func date(from value: String) -> Date? {
        guard !value.isEmpty else { return nil }
        for formatter in formatters {
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }
}
