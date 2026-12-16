import Foundation
import Observation

enum ReadFilter: String, CaseIterable {
    case all = "Alle"
    case unread = "Ungelesen"
    case read = "Gelesen"
}

@MainActor @Observable
final class NewsReader {
    let chat = ChatGPT()
    private let defaults: UserDefaults
    private var readKeys: Set<String>
    var feeds: [String]
    var contents: [String: FeedContent] = [:]
    var failed = Set<String>()
    var settings = false
    var pending: Article?
    private(set) var scoring = Set<String>()
    private(set) var previews: [String: Score] = [:]
    var archive = NewsArchive()
    private let eventIndex = EventIndex()
    private(set) var eventIDs: [String: String] = [:]
    var profile: String
    var error: String?
    private var loaded = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        feeds = defaults.stringArray(forKey: "feeds") ?? ["https://www.tagesschau.de/index~rss2.xml"]
        profile = defaults.string(forKey: "profile") ?? ""
        readKeys = Set(defaults.stringArray(forKey: "readArticles") ?? [])
    }

    func isRead(_ article: Article) -> Bool { readKeys.contains(article.cacheKey) }

    func setRead(_ read: Bool, for articles: [Article]) {
        let keys = articles.map(\.cacheKey)
        if read { readKeys.formUnion(keys) } else { readKeys.subtract(keys) }
        defaults.set(Array(readKeys), forKey: "readArticles")
    }

    func unreadCount(in articles: [Article]) -> Int {
        articles.reduce(0) { $0 + (isRead($1) ? 0 : 1) }
    }

    func filtered(_ articles: [Article], by status: ReadFilter) -> [Article] {
        guard status != .all else { return articles }
        return articles.filter { isRead($0) == (status == .read) }
    }

    func title(for source: String) -> String {
        contents[source]?.title ?? URL(string: source)?.host ?? source
    }

    func articles(for source: String?, includingCopies: Bool = false) -> [Article] {
        if let source { return contents[source]?.articles ?? [] }
        return Article.unique(feeds.flatMap { contents[$0]?.articles ?? [] }, includingCopies: includingCopies)
    }

    func score(for article: Article) -> Score? {
        previews[article.cacheKey] ?? archive.scores[article.cacheKey]
    }

    func isLoading(_ source: String) -> Bool {
        contents[source] == nil && !failed.contains(source)
    }

    func refresh(_ source: String? = nil) async {
        if !loaded {
            do {
                archive = try NewsArchive.load()
                loaded = true
            } catch {
                self.error = "Bewertungen konnten nicht geladen werden. \(error.localizedDescription)"
            }
        }
        let addresses = source.map { [$0] } ?? feeds
        await withTaskGroup(of: (String, FeedContent?).self) { group in
            for address in addresses {
                group.addTask {
                    guard let url = URL(string: address) else { return (address, nil) }
                    return (address, try? await Feed.load(url))
                }
            }
            for await (address, content) in group {
                guard !Task.isCancelled, feeds.contains(address) else { continue }
                if let content {
                    contents[address] = content
                    failed.remove(address)
                    if archive.migrate(content.articles) { persist() }
                } else {
                    failed.insert(address)
                }
            }
        }
        guard !Task.isCancelled else { return }
        let ids = await eventIndex.update(articles(for: nil))
        if !Task.isCancelled { eventIDs = ids }
    }

    func updateFeeds() async {
        defaults.set(feeds, forKey: "feeds")
        contents = contents.filter { feeds.contains($0.key) }
        failed.formIntersection(feeds)
        await refresh()
    }

    func settingsClosed() {
        saveProfile()
        if let pending, chat.active != nil { rate([pending]) }
        pending = nil
    }

    private func persist() {
        guard loaded else { return }
        do { try archive.save() }
        catch { self.error = "Speichern fehlgeschlagen. \(error.localizedDescription)" }
    }

    private func saveProfile() {
        profile = profile.trimmingCharacters(in: .whitespacesAndNewlines)
        guard profile != (defaults.string(forKey: "profile") ?? "") else { return }
        archive.scores = archive.scores.mapValues(\.withoutProfile)
        persist()
        defaults.set(profile, forKey: "profile")
    }

    func rate(_ items: [Article]) {
        guard scoring.isEmpty, loaded, let first = items.first else { return }
        guard chat.active != nil else {
            self.pending = first
            settings = true
            return
        }
        let pending = archive.pending(Article.unique(items), hasProfile: !profile.isEmpty)
        guard !pending.isEmpty else { return }
        scoring = Set(pending.map(\.cacheKey))
        Task {
            defer {
                previews.removeAll()
                scoring.removeAll()
            }
            do {
                let batch = try ScoreBatch(pending, profile: profile)
                let results = try await chat.score(batch, preview: { self.previews = $0 }) {
                    self.archive.requests.append($0)
                }
                archive.scores.merge(results) { _, new in new }
            } catch { self.error = error.localizedDescription }
            persist()
        }
    }
}
