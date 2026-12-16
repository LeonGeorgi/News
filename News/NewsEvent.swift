import Foundation

struct NewsEvent: Identifiable {
    let id: String
    let lead: Article
    let related: [Article]
    let sources: [String]
    let feedByArticle: [URL: String]

    // Input is filtered and newest first. Keep event order stable while scores stream in.
    static func group(_ articles: [Article], ids: [String: String], sources: [URL: String],
                      score: (Article) -> Int?) -> [NewsEvent] {
        func eventID(_ article: Article) -> String { ids[article.cacheKey] ?? article.cacheKey }
        var groups = Dictionary(grouping: articles, by: eventID)
        return articles.compactMap { newest in
            let id = eventID(newest)
            guard let members = groups.removeValue(forKey: id) else { return nil }
            let lead = members.max { (score($0) ?? -1) < (score($1) ?? -1) } ?? newest
            var publishers = Set<String>()
            var feeds = Set<String>()
            let publisherFeeds = members.compactMap { article -> String? in
                guard let feed = sources[article.id], publishers.insert(article.publisher).inserted,
                      feeds.insert(feed).inserted else { return nil }
                return feed
            }
            return NewsEvent(id: id, lead: lead, related: members.filter { $0.id != lead.id }, sources: publisherFeeds, feedByArticle: sources)
        }
    }
}

extension Article {
    var publisher: String { (id.host ?? "").replacingOccurrences(of: "www.", with: "") }
}

extension NewsReader {
    func events(for articles: [Article], in source: String?) -> [NewsEvent] {
        var sources: [URL: String] = [:]
        for feed in source.map({ [$0] }) ?? feeds {
            for article in contents[feed]?.articles ?? [] { sources[article.id] = feed }
        }
        return NewsEvent.group(articles, ids: eventIDs, sources: sources) { score(for: $0)?.displayedValue }
    }
}
