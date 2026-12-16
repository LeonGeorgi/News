import Foundation
import CryptoKit

struct Article: Identifiable {
    let id: URL
    let title: String
    let summary: String
    let date: Date?
    let cacheKey: String

    init(id: URL, title: String, summary: String, date: Date?) {
        self.id = Self.canonical(id)
        self.title = title
        self.summary = summary
        self.date = date

        // Match exact copies across feeds. A headline alone is not enough.
        let day = date.map { String($0.ISO8601Format().prefix(10)) } ?? ""
        let source = summary.isEmpty ? self.id.absoluteString : ""
        let text = [day, source, title, summary].joined(separator: "\u{0}")
        cacheKey = Data(SHA256.hash(data: Data(text.precomposedStringWithCanonicalMapping.utf8))).base64URL
    }

    static func canonical(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let original = parts.percentEncodedQueryItems else { return url }
        let kept = original.filter { item in
            let name = item.name.lowercased()
            return !name.hasPrefix("utm_") && !["gclid", "fbclid", "msclkid", "dclid", "mc_cid", "mc_eid"].contains(name)
        }
        guard kept.count != original.count else { return url }
        parts.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return parts.url ?? url
    }

    static func unique(_ items: [Article], includingCopies: Bool = false) -> [Article] {
        var urls = Set<URL>()
        var content = Set<String>()
        return items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            .filter { urls.insert($0.id).inserted && (includingCopies || content.insert($0.cacheKey).inserted) }
    }
}

struct FeedContent {
    let title: String?
    let articles: [Article]
    var iconURLs: [URL] = []
}

final class Feed: NSObject, XMLParserDelegate {
    private var title: String?
    private var website, icon, logo: String?
    private var elements: [String] = []
    private var hasChannel = false
    private var articles: [Article] = []
    private var fields: [String: String]?
    private var text = ""

    static func newAddress(_ input: String, excluding feeds: [String]) -> String? {
        let address = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: address), url.scheme == "https", url.host != nil,
              !feeds.contains(address) else { return nil }
        return address
    }

    static func load(_ url: URL) async throws -> FeedContent {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try Feed().parse(data, baseURL: response.url ?? url)
    }

    func parse(_ data: Data, baseURL: URL? = nil) throws -> FeedContent {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse(), hasChannel || !articles.isEmpty else { throw URLError(.cannotParseResponse) }
        return FeedContent(title: title, articles: Article.unique(articles), iconURLs: iconURLs(relativeTo: baseURL))
    }

    private func iconURLs(relativeTo baseURL: URL?) -> [URL] {
        func resolve(_ value: String?) -> URL? {
            guard let value, !value.isEmpty, let url = URL(string: value, relativeTo: baseURL),
                  var parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
                  ["http", "https"].contains(parts.scheme ?? ""), parts.host != nil else { return nil }
            parts.scheme = "https"
            return parts.url
        }

        let site = resolve(website) ?? baseURL
        let favicon = site.flatMap { URL(string: "/favicon.ico", relativeTo: $0)?.absoluteURL }
        let touchIcon = site.flatMap { URL(string: "/apple-touch-icon.png", relativeTo: $0)?.absoluteURL }
        var seen = Set<URL>()
        return [resolve(icon), favicon, resolve(logo), touchIcon].compactMap { $0 }.filter { seen.insert($0).inserted }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        elements.append(name)
        if name == "channel" || name == "feed" { hasChannel = true }
        text = ""
        if name == "item" || name == "entry" { fields = [:] }
        if name == "link", let url = attributes["href"] {
            let rel = attributes["rel"] ?? "alternate"
            if elements.dropLast().last == "feed" {
                if rel == "alternate" { website = url }
                if rel == "icon" { icon = url }
            } else if rel == "alternate" {
                fields?["link"] = url
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        text += String(decoding: data, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
                qualifiedName: String?) {
        elements.removeLast()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if elements.last == "channel" || elements.last == "feed" {
            switch name {
            case "title":
                let name = plain(value)
                if !name.isEmpty { title = name }
            case "link" where !value.isEmpty: website = value
            case "icon": icon = value
            case "logo": logo = value
            default: break
            }
        } else if name == "url", elements.suffix(2) == ["channel", "image"] {
            logo = value
        }
        guard fields != nil else { return }
        if !value.isEmpty { fields?[name] = value }
        guard name == "item" || name == "entry", let item = fields else { return }
        fields = nil

        guard let title = item["title"], let link = item["link"] ?? item["guid"],
              let url = URL(string: link), ["http", "https"].contains(url.scheme ?? ""),
              url.host != nil else { return }

        let summary = item["description"] ?? item["summary"] ?? item["content:encoded"] ?? item["content"] ?? ""
        let date = item["pubDate"] ?? item["published"] ?? item["updated"] ?? item["dc:date"]
        articles.append(Article(id: url, title: plain(title), summary: plain(summary),
                                date: date.flatMap(Self.date)))
    }

    private static let rssDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, d MMM yyyy HH:mm:ss Z"
        return formatter
    }()

    private static func date(_ value: String) -> Date? {
        rssDate.date(from: value) ?? (try? Date(value, strategy: .iso8601))
            ?? (try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }

    private func plain(_ value: String) -> String {
        value.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
