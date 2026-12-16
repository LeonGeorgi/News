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

    static func unique(_ items: [Article]) -> [Article] {
        var urls = Set<URL>()
        var content = Set<String>()
        return items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            .filter { urls.insert($0.id).inserted && content.insert($0.cacheKey).inserted }
    }
}

final class Feed: NSObject, XMLParserDelegate {
    private var articles: [Article] = []
    private var fields: [String: String]?
    private var text = ""

    static func load(_ url: URL) async throws -> [Article] {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try Feed().parse(data)
    }

    func parse(_ data: Data) throws -> [Article] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        guard parser.parse(), !articles.isEmpty else { throw URLError(.cannotParseResponse) }
        return articles
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        text = ""
        if name == "item" || name == "entry" { fields = [:] }
        if name == "link", let url = attributes["href"], (attributes["rel"] ?? "alternate") == "alternate" {
            fields?["link"] = url
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        text += String(decoding: data, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?,
                qualifiedName: String?) {
        guard fields != nil else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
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
