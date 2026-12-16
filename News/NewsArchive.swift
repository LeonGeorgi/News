import Foundation

struct NewsArchive: Codable {
    var scores: [String: Score] = [:]
    var requests: [RequestUsage] = []

    static let file = URL.applicationSupportDirectory.appending(path: "News-v3.json")

    static func load(from file: URL = NewsArchive.file) throws -> Self {
        if FileManager.default.fileExists(atPath: file.path) {
            return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        }
        // Previous scores used a different scale. Keep the original file and carry over usage only.
        let directory = file.deletingLastPathComponent()
        let archives = ["News-v2.json", "News.json"].map { directory.appending(path: $0) }
        guard let previous = archives.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else { return Self() }
        struct History: Decodable { let requests: [RequestUsage] }
        let history = try JSONDecoder().decode(History.self, from: Data(contentsOf: previous))
        return Self(requests: history.requests)
    }

    func save(to file: URL = NewsArchive.file) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }

    func pending(_ articles: [Article]) -> [Article] {
        var seen = Set<String>()
        var pending: [Article] = []
        for article in articles where scores[article.cacheKey] == nil && seen.insert(article.cacheKey).inserted {
            pending.append(article)
            if pending.count == ScoreBatch.limit { break }
        }
        return pending
    }
}
