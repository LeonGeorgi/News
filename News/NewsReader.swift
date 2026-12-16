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

enum Demo {
    static let scene = UserDefaults.standard.string(forKey: "demoScene") ?? "Home"
}

extension NewsReader {
    func showSamples() {
        let outlets = [
            ("Morgenpost", "morgenpost.example", "M"),
            ("Stadtfunk", "stadtfunk.example", "S"),
            ("Weltblick", "weltblick.example", "W"),
            ("Fokus Japan", "fokus-japan.example", "J"),
            ("Technikreport", "technikreport.example", "T"),
            ("Elbzeitung", "elbzeitung.example", "E"),
            ("Draußen", "draussen.example", "D")
        ]
        feeds = outlets.map { "https://\($0.1)/feed" }
        var items = [[Article]](repeating: [], count: outlets.count)
        var seen: [Article] = []
        var keys: [String] = []
        func add(_ source: Int, _ minutes: Int, _ title: String, _ text: String, _ rating: Int?,
                 _ read: Bool = false, group: Int? = nil, history: Int = 2, personal: Int = 0) {
            let url = URL(string: "https://\(outlets[source].1)/\(minutes)")!
            let a = Article(id: url, title: title, summary: text,
                            date: Date().addingTimeInterval(-Double(minutes * 60)))
            if let group { eventIDs[a.cacheKey] = keys[group] }
            keys.append(a.cacheKey)
            items[source].append(a)
            if read { seen.append(a) }
            guard let rating else { return }
            var score = Score.Assessment(reach: history, depth: history, duration: history, structure: history,
                                         uniqueness: history, confidence: .medium)
            score.current = ["impact":rating, "context":rating, "urgency":rating, "scope":rating, "decisions":rating]
            score.personal = ["connection":personal, "consequence":personal, "action":personal]
            if minutes == 6 {
                score.current = ["impact":6,"context":7,"urgency":9,"scope":7,"decisions":8]
                score.personal = ["connection":9,"consequence":7,"action":9]
                score.personalReason = "Deine geplante Bahnfahrt könnte betroffen sein. Prüfe vor der Abfahrt, welche Züge fahren."
            }
            let reason = minutes == 6
                ? "Der Streik betrifft den Fernverkehr am Freitag. Wer reisen will, muss kurzfristig umplanen."
                : "Die Entscheidung hat kurzfristig spürbare Folgen. Wie lange sie anhalten, ist noch offen."
            archive.scores[a.cacheKey] = Score(reason: reason, assessment: score, value: nil)
        }
        add(0, 6, "Bahnstreik am Freitag trifft den Fernverkehr", "Die Gewerkschaft hat zu einem 24-stündigen Streik aufgerufen. Die Bahn will am Abend einen Ersatzfahrplan vorlegen.", 7, group: nil, personal: 8)
        add(1, 11, "Welche Züge am Freitag noch fahren", "Auf den wichtigsten Strecken sollen einzelne Verbindungen bestehen bleiben. Im Regionalverkehr gibt es Unterschiede.", 6, true, group: 0)
        add(3, 18, "Tokio verlängert die Öffnungszeiten der Bezirksämter", "An zwei Abenden pro Woche sollen die Schalter bis 20 Uhr geöffnet bleiben. Der Versuch startet im Januar.", 4, true, personal: 6)
        add(2, 27, "Neue Regeln für den Schutz der Weltmeere beschlossen", "Die Vertragsstaaten einigen sich auf gemeinsame Standards für Schutzgebiete auf hoher See.", 5, history: 7)
        add(5, 33, "Bahnausfälle auch in Sachsen erwartet", "Der Warnstreik am Freitag betrifft auch die Verbindungen von Dresden nach Berlin und Leipzig.", 5, group: 0)
        add(4, 45, "Neue Satelliten liefern genauere Karten für den Hochwasserschutz", "Ein frei verfügbarer Datensatz soll kleinere Gemeinden bei der Planung unterstützen.", nil, true)
        add(6, 53, "Winterpause für die Hütten am Alpenhauptkamm", "Die letzten bewirtschafteten Hütten schließen nach dem Wochenende.", 2, true)
        add(3, 68, "Nachtzüge zwischen Tokio und Nagano im Gespräch", "Eine neue Verbindung soll die Anreise in die Berge erleichtern.", 5, personal: 7)
        add(2, 79, "Forschungsschiff kartiert den Nordatlantik", "Das Team kehrt nach drei Monaten auf See zurück.", 3)
        add(4, 98, "Kompaktere Akkus für den Nahverkehr", "Ein Pilotprojekt erprobt die neue Technik in Linienbussen.", 4)
        add(0, 142, "Städte wollen mehr Platz für Radfahrer schaffen", "Die ersten Bauarbeiten sollen im Frühling beginnen.", 6)
        add(5, 180, "Das neue Elbufer nimmt Gestalt an", "Entlang des Ufers entstehen neue Grünflächen.", 4, true)
        add(1, 210, "Bibliotheken öffnen künftig auch sonntags", "In drei Stadtteilen beginnt die Erprobung.", 3)
        add(2, 230, "Abkommen zum Meeresschutz steht", "Mehrere Staaten wollen gemeinsam neue Schutzgebiete auf hoher See ausweisen.", 6, true, group: 3)
        add(3, 319, "Kyoto plant zusätzliche Busverbindungen", "Die neuen Linien verbinden den Hauptbahnhof mit dem Westen der Stadt.", 3)
        add(0, 381, "Kommunen investieren in Wärmenetze", "Die Projekte werden über zehn Jahre gefördert.", 6)
        for (index, outlet) in outlets.enumerated() {
            contents[feeds[index]] = FeedContent(title: outlet.0, articles: items[index],
                                               iconURLs: [URL(string: "demo://icon/\(outlet.2)")!])
        }
        setRead(true, for: seen)
    }
}
