import Foundation

struct NewsArchive: Codable {
    var scores: [String: Score] = [:]
    var requests: [RequestUsage] = []

    static let file = URL.applicationSupportDirectory.appending(path: "News.json")

    static func load(from file: URL = NewsArchive.file) throws -> Self {
        if FileManager.default.fileExists(atPath: file.path) {
            return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        }
        // Prior versions keyed scores by the source URL, including tracking parameters.
        var archive = Self()
        if let data = UserDefaults.standard.data(forKey: "scores") {
            let legacy = try JSONDecoder().decode([String: Score].self, from: data)
            for (key, score) in legacy {
                if let url = URL(string: key) { archive.scores[Article.canonical(url).absoluteString] = score }
            }
        }
        return archive
    }

    func save(to file: URL = NewsArchive.file) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
        if file == Self.file { UserDefaults.standard.removeObject(forKey: "scores") }
    }

    mutating func migrate(_ articles: [Article]) -> Bool {
        var changed = false
        for article in articles {
            if let previous = scores.removeValue(forKey: article.id.absoluteString) {
                if scores[article.cacheKey] == nil { scores[article.cacheKey] = previous }
                changed = true
            }
        }
        return changed
    }

    func pending(_ articles: [Article], hasProfile: Bool) -> [Article] {
        Array(articles.lazy.filter { article in
            self.scores[article.cacheKey]?.needsUpdate(hasProfile: hasProfile) ?? true
        }.prefix(ScoreBatch.limit))
    }
}
