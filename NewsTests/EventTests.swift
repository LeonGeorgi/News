import XCTest
@testable import News

final class EventTests: XCTestCase {
    private func story(_ path: String, _ hour: Int, _ title: String, summary: String = "") -> Article {
        Article(id: URL(string: "https://\(path)")!, title: title, summary: summary,
                date: Date(timeIntervalSince1970: Double(hour * 3600)))
    }

    func testGermanReportsAndDifferentEventAtSameCompany() async {
        let index = EventIndex(file: nil)
        let strike = story("a.de/1", 0, "Lufthansa-Piloten streiken am Freitag",
                           summary: "Die Gewerkschaft hat die Piloten der Lufthansa am Freitag zum Streik aufgerufen.")
        let update = story("b.de/2", 3, "Am Freitag streiken die Piloten der Lufthansa",
                           summary: "Die Gewerkschaft hat die Lufthansa-Piloten für Freitag zum Streik aufgerufen.")
        let results = story("c.de/3", 4, "Lufthansa veröffentlicht Quartalszahlen",
                            summary: "Die Fluggesellschaft meldet einen höheren Gewinn als im Vorjahr.")
        let ids = await index.update([results, update, strike])
        XCTAssertEqual(ids.count, 3)
        XCTAssertEqual(ids[update.cacheKey], strike.cacheKey)
        XCTAssertEqual(ids[results.cacheKey], results.cacheKey)
    }

    func testExplainerAndShortHeadlinesJoinTheSameEventAsTheyArrive() async {
        let explainer = story("a.de/1", 0, "Was beinhaltet das Freihandelsabkommen der EU mit Indien?",
                              summary: "Jahrelang wurde verhandelt. Nun folgt die Unterschrift.")
        let report = story("b.de/2", 4, "EU und Indien unterzeichnen Freihandelsabkommen",
                           summary: "Deutsche Unternehmen erhoffen sich deutlich mehr Aufträge.")
        let flash = story("a.de/3", 5, "EU und Indien unterzeichnen Handelsabkommen")
        let different = story("b.de/4", 5, "EU und Indien unterzeichnen Forschungsabkommen")
        let index = EventIndex(file: nil)
        _ = await index.update([explainer])
        _ = await index.update([report, explainer])
        let articles = [flash, different, report, explainer]
        let ids = await index.update(articles)
        XCTAssertEqual(ids[flash.cacheKey], explainer.cacheKey)
        XCTAssertEqual(ids[report.cacheKey], explainer.cacheKey)
        XCTAssertEqual(ids[different.cacheKey], different.cacheKey)
        let groups = NewsEvent.group(articles, ids: ids, sources: [:]) { $0.id == report.id ? 8 : 6 }
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups.first?.lead.id, report.id)
        XCTAssertEqual(groups.first?.related.count, 2)
    }

    func testGermanHeadlineEvidenceWithAndWithoutEmbeddings() {
        func signature(_ title: String, vector: [Float] = []) -> EventSignature {
            EventSignature(text: title, language: "de", vector: vector, names: ["indien"], title: title)
        }
        let a = signature("EU und Indien unterzeichnen Handelsabkommen")
        let b = signature("Was beinhaltet das Freihandelsabkommen der EU mit Indien?")
        XCTAssertNotNil(a.match(b))
        XCTAssertNotNil(b.match(a))
        XCTAssertNil(a.match(signature("EU und Indien streiten über Fischereirechte")))
        let c = signature("EU und Indien unterzeichnen Freihandelsabkommen", vector: [1, 0])
        let d = signature("EU und Indien unterzeichnen Forschungsabkommen", vector: [1, 0])
        XCTAssertNil(c.match(d))
    }

    func testIncrementalMatchingAcrossLaunchesAndTimeLimit() async throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let first = story("a.de/a", 0, "Streik Frankfurt")
        let second = story("b.de/b", 72, "Streik Frankfurt am Flughafen")
        let later = story("c.de/c", 73, "Streik Frankfurt nächste Woche")
        let signature = EventSignature(text: "Frankfurt Flughafen Streik", language: "de", vector: [3, 4])
        let initial = await EventIndex(file: file).update([first]) { _ in signature }
        XCTAssertEqual(initial[first.cacheKey], first.cacheKey)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        let index = EventIndex(file: file)
        let ids = await index.update([second, first]) { item in
            XCTAssertEqual(item.id, second.id, "Existing reports must not be embedded again")
            return signature
        }
        XCTAssertEqual(ids[second.cacheKey], first.cacheKey)
        let changed = await index.update([later, second]) { item in
            XCTAssertEqual(item.id, later.id)
            return signature
        }
        XCTAssertEqual(changed[later.cacheKey], later.cacheKey)
        XCTAssertEqual(changed[second.cacheKey], first.cacheKey)
        XCTAssertNil(changed[first.cacheKey])
        let unchanged = await index.update([second, later]) { _ in
            XCTFail("Recomputed unchanged input")
            return signature
        }
        XCTAssertEqual(unchanged, changed)
    }

    func testSimilarityNeedsEvidenceAndMatchingLanguage() {
        func signature(_ text: String, _ vector: [Float], names: Set<String> = [], language: String = "de") -> EventSignature {
            EventSignature(text: text, language: language, vector: vector, names: names)
        }
        let text = "Streik legt Frankfurter Flughafen lahm"
        let strike = signature(text, [2, 0], names: ["frankfurt"])
        XCTAssertNotNil(strike.match(signature("Hunderte Flüge fallen aus", [1, 0.3], names: ["frankfurt"])))
        XCTAssertNil(strike.match(signature("Hunderte Flüge fallen aus", [1, 0.3])))
        XCTAssertNil(strike.match(signature(text, [1, 0], names: ["münchen"])))
        XCTAssertNil(strike.match(signature(text, [0, 1])))
        XCTAssertNil(strike.match(signature(text, [1, 0], language: "en")))
        XCTAssertNotNil(signature(text, []).match(signature(text + " heute", [])))
        XCTAssertNil(signature(text, []).match(signature("Flughafen beendet Streik", [])))
    }

    func testBestMatchWinsWithoutChainingRelatedStories() async {
        let a = story("a.de/a", 0, "A")
        let b = story("b.de/b", 1, "B")
        let c = story("c.de/c", 2, "C")
        let ids = await EventIndex(file: nil).update([a, b, c]) { item in
            let vectors: [String: [Float]] = ["A": [1, 0], "B": [0, 1], "C": [0.66, 0.75]]
            return EventSignature(text: "Lufthansa Streik Frankfurt", language: "de", vector: vectors[item.title]!)
        }
        XCTAssertEqual(ids[a.cacheKey], a.cacheKey)
        XCTAssertEqual(ids[b.cacheKey], b.cacheKey)
        XCTAssertEqual(ids[c.cacheKey], b.cacheKey)
    }

    func testLeadingScoreAndFilterDoNotChangeEventOrderOrID() {
        let latest = story("a.de/update", 3, "Update")
        let unrelated = story("b.de/other", 2, "Other")
        let lead = story("c.de/story", 1, "Original")
        let ids = [latest.cacheKey: lead.cacheKey]
        let sources = [latest.id: "A", unrelated.id: "B", lead.id: "C"]
        let articles = [latest, unrelated, lead]
        let groups = NewsEvent.group(articles, ids: ids, sources: sources) { $0.id == lead.id ? 9 : 4 }
        XCTAssertEqual(groups.map(\.id), [lead.cacheKey, unrelated.cacheKey])
        XCTAssertEqual(groups.first?.lead.id, lead.id)
        XCTAssertEqual(groups.first?.related.map(\.id), [latest.id])
        XCTAssertEqual(groups.first?.sources, [latest.id: "A", lead.id: "C"])

        let tied = NewsEvent.group(articles, ids: ids, sources: sources) { _ in 4 }
        XCTAssertEqual(tied.first?.lead.id, latest.id)
        let filtered = NewsEvent.group([latest], ids: ids, sources: sources) { _ in 4 }
        XCTAssertEqual(filtered.first?.id, lead.cacheKey)
        XCTAssertEqual(filtered.first?.sources, [latest.id: "A"])
        XCTAssertTrue(filtered.first?.related.isEmpty == true)
    }

    @MainActor
    func testSyndicatedCopiesKeepBothLinksButShareOneRating() {
        let first = story("a.de/story", 1, "Meldung", summary: "Derselbe Text")
        let copy = story("b.de/story", 1, "Meldung", summary: "Derselbe Text")
        let reader = NewsReader()
        reader.feeds = ["A", "B"]
        reader.contents["A"] = FeedContent(title: "A", articles: [first])
        reader.contents["B"] = FeedContent(title: "B", articles: [copy])
        let all = reader.articles(for: nil, includingCopies: true)
        let events = reader.events(for: all, in: nil)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.sources.count, 2)
        XCTAssertEqual(events.first?.related.count, 1)
        XCTAssertEqual(reader.archive.pending(all).count, 1)
        let single = reader.events(for: reader.articles(for: "A"), in: "A")
        XCTAssertEqual(single.first?.sources, [first.id: "A"])
        XCTAssertTrue(single.first?.related.isEmpty == true)
    }
}
