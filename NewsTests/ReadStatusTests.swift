import XCTest
@testable import News

final class ReadStatusTests: XCTestCase {
    private func article(_ path: String, _ summary: String) -> Article {
        Article(id: URL(string: "https://\(path)")!, title: "Bahnstreik", summary: summary,
                date: Date(timeIntervalSince1970: 1000))
    }

    @MainActor
    func testReadStatusSurvivesRestartAndFollowsCopiesAcrossFeeds() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let reader = NewsReader(defaults: defaults)
        let original = article("a.de/1", "Streik angekündigt.")
        let copy = article("b.de/2", original.summary)
        let update = article("a.de/1", "Streik abgesagt.")
        reader.feeds = ["A", "B"]
        reader.contents["A"] = FeedContent(title: "A", articles: [original])
        reader.contents["B"] = FeedContent(title: "B", articles: [copy])

        XCTAssertEqual(reader.unreadCount(in: reader.articles(for: nil)), 1)
        reader.setRead(true, for: [original])
        XCTAssertEqual(reader.unreadCount(in: reader.articles(for: "B")), 0)

        let restored = NewsReader(defaults: defaults)
        XCTAssertTrue(restored.isRead(copy))
        XCTAssertFalse(restored.isRead(update))
        restored.setRead(false, for: [copy])
        XCTAssertFalse(NewsReader(defaults: defaults).isRead(original))
    }

    @MainActor
    func testReadAndScoreFiltersBeforeGrouping() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let reader = NewsReader(defaults: defaults)
        let first = article("a.de/1", "Streik angekündigt.")
        let update = article("b.de/2", "Weitere Verbindungen fallen aus.")
        let other = article("c.de/3", "Streik in einem anderen Land.")
        let all = [update, first, other]
        let ids = [update.cacheKey: first.cacheKey]
        reader.archive.scores[first.cacheKey] = Score(reason: "Test", assessment: nil, value: 9)
        reader.archive.scores[update.cacheKey] = Score(reason: "Test", assessment: nil, value: 6)
        XCTAssertEqual(reader.unreadCount(in: all), 3)
        reader.setRead(true, for: [first])
        XCTAssertEqual(reader.filtered(all, by: .all).count, 3)
        XCTAssertEqual(reader.filtered(all, by: .read).map(\.id), [first.id])
        let unread = reader.filtered(all, by: .unread)
        XCTAssertEqual(unread.map(\.id), [update.id, other.id])
        let visible = unread.filter { ScoreRange(5, 10).includes(reader.score(for: $0)?.displayedValue) }
        let event = try XCTUnwrap(NewsEvent.group(visible, ids: ids, sources: [:]) {
            reader.score(for: $0)?.displayedValue
        }.first)
        XCTAssertEqual(event.id, first.cacheKey)
        XCTAssertEqual(event.lead.id, update.id)
        XCTAssertTrue(event.related.isEmpty)

        reader.setRead(true, for: [event.lead] + event.related)
        XCTAssertEqual(reader.filtered(all, by: .unread).map(\.id), [other.id])
        reader.setRead(false, for: [first, update])
        XCTAssertEqual(reader.unreadCount(in: all), 3)
    }
}
