import XCTest
@testable import News

final class NewsTests: XCTestCase {
    func testInclusiveScoreRanges() {
        for lower in 0...10 {
            for upper in lower...10 {
                let range = ScoreRange(lower, upper)
                XCTAssertEqual((0...10).filter { range.includes($0) }, Array(lower...upper))
                XCTAssertEqual(range.includes(nil), lower == 0 && upper == 10)
            }
        }
    }

    func testScoreRangeHandles() {
        let range = ScoreRange(4, 7)
        XCTAssertEqual(range.handle(start: 5, target: 5), .lower)
        XCTAssertEqual(range.handle(start: 6, target: 6), .upper)
        XCTAssertEqual(range.moving(.lower, to: -1), ScoreRange(0, 7))
        XCTAssertEqual(range.moving(.upper, to: 11), ScoreRange(4, 10))
        XCTAssertEqual(range.moving(.upper, to: 3), ScoreRange(4, 4))

        let single = range.moving(.lower, to: 9)
        XCTAssertEqual(single, ScoreRange(7, 7))
        XCTAssertNil(single.handle(start: 7, target: 7))
        XCTAssertEqual(single.handle(start: 7, target: 6), .lower)
        XCTAssertEqual(single.handle(start: 7, target: 8), .upper)
    }

    func testRSS() throws {
        let xml = """
        <rss><channel><title><![CDATA[Stadt & Land]]></title>
        <image><title>Logo</title></image>
        <item>
          <title>Stadt &amp; Region</title>
          <link>https://example.org/news</link>
          <description><![CDATA[Ein <b>neues</b> Gesetz]]></description>
          <pubDate>Wed, 16 Dec 2026 10:00:00 +0100</pubDate>
        </item><item><title>Ohne URL</title></item></channel></rss>
        """
        let content = try Feed().parse(Data(xml.utf8))
        XCTAssertEqual(content.title, "Stadt & Land")
        XCTAssertEqual(content.articles.count, 1)
        let first = try XCTUnwrap(content.articles.first)
        XCTAssertEqual(first.title, "Stadt & Region")
        XCTAssertEqual(first.summary, "Ein neues Gesetz")
        XCTAssertEqual(first.date?.ISO8601Format(), "2026-12-16T09:00:00Z")
    }

    func testAtom() throws {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom"><title>Politik &amp; Wirtschaft</title><entry>
          <title>Reform</title><link href="https://example.org/story"/>
          <link rel="self" href="https://example.org/entry.xml"/>
          <updated>2026-12-16T09:00:00.000Z</updated><summary>Ein Test</summary>
        </entry></feed>
        """
        let content = try Feed().parse(Data(xml.utf8))
        XCTAssertEqual(content.title, "Politik & Wirtschaft")
        let first = try XCTUnwrap(content.articles.first)
        XCTAssertEqual(first.id.absoluteString, "https://example.org/story")
        XCTAssertNotNil(first.date)
    }

    func testEmptyFeedAndInvalidSource() throws {
        let empty = try Feed().parse(Data("<rss><channel><title>Leer</title></channel></rss>".utf8))
        XCTAssertEqual(empty.title, "Leer")
        XCTAssertTrue(empty.articles.isEmpty)
        XCTAssertThrowsError(try Feed().parse(Data("<html><title>Login</title></html>".utf8)))
    }

    @MainActor
    func testFeedsStaySeparateAndOnlyMergeInAllNews() async {
        let reader = NewsReader()
        let a = "https://example.org/sports.xml"
        let b = "https://example.org/travel.xml"
        reader.feeds = [a, b]
        let shared = sample(1)
        let copy = Article(id: URL(string: "https://other.org/copy")!, title: shared.title,
                           summary: shared.summary, date: shared.date)
        reader.contents[a] = FeedContent(title: "Sport", articles: [shared, sample(2)])
        reader.contents[b] = FeedContent(title: nil, articles: [copy, sample(3)])
        XCTAssertEqual(reader.title(for: a), "Sport")
        XCTAssertEqual(reader.title(for: b), "example.org")
        XCTAssertEqual(reader.articles(for: a).map(\.id), [shared.id, sample(2).id])
        XCTAssertEqual(reader.articles(for: b).map(\.id), [copy.id, sample(3).id])
        XCTAssertEqual(reader.articles(for: nil).count, 3)

        reader.archive.scores[shared.cacheKey] = Score(reason: "Test", assessment: nil, value: nil)
        let batch = reader.archive.pending(reader.articles(for: b), hasProfile: false)
        XCTAssertEqual(batch.map(\.id), [sample(3).id])
        reader.feeds = [b]
        XCTAssertEqual(reader.articles(for: nil).count, 2)
        XCTAssertEqual(reader.articles(for: nil).first?.id, copy.id)
    }

    func testLocalSignInCallback() async throws {
        let login = OAuth(account: nil)
        for try await event in try Loopback.listen(state: login.state) {
            switch event {
            case .ready(let redirect):
                XCTAssertEqual(redirect.host, "127.0.0.1")
                let url = login.authorize(redirect: redirect, hostID: "urn:uuid:" + UUID().uuidString)
                let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
                XCTAssertEqual(components.query("client_id"), "dynamic_agent_client")
                XCTAssertEqual(components.query("redirect_uri"), redirect.absoluteString)
                XCTAssertEqual(components.query("code_challenge")?.count, 43)
                let callback = redirect.appending(queryItems: [
                    URLQueryItem(name: "state", value: login.state), URLQueryItem(name: "code", value: "test")
                ])
                _ = try await URLSession.shared.data(from: callback)
            case .callback(let callback):
                XCTAssertEqual(callback.query("code"), "test")
                return
            }
        }
        XCTFail("Missing callback")
    }

    func testScalesMatchInstructionsAndSchema() throws {
        let general = Score.instructions(personal: false)
        let personal = Score.instructions(personal: true)
        let schema = try JSONSerialization.data(withJSONObject: Score.format(personal: true))
        let generalSchema = try JSONSerialization.data(withJSONObject: Score.format(personal: false))
        for rubric in [Rubric.current, .history, .personal] {
            XCTAssertEqual(rubric.criteria.map(\.weight).reduce(0, +), 100)
            for criterion in rubric.criteria {
                XCTAssertEqual(criterion.levels.count, 11)
                XCTAssertEqual(Set(criterion.levels).count, 11)
                XCTAssertTrue(personal.contains(criterion.instructions))
                XCTAssertTrue(String(decoding: schema, as: UTF8.self).contains("\"\(criterion.id)\""))
                XCTAssertEqual(general.contains(criterion.instructions), rubric.id != "personal")
            }
        }
        XCTAssertFalse(String(decoding: generalSchema, as: UTF8.self).contains("\"personal\""))
        for reference in Score.references { XCTAssertTrue(general.contains(reference.title)) }
    }

    func testWeightsAndMaximum() {
        XCTAssertEqual(Rubric.history.criteria.map(\.weight), [20, 25, 25, 20, 10])
        XCTAssertEqual(Rubric.current.criteria.map(\.weight), [30, 25, 20, 15, 10])
        XCTAssertEqual(Rubric.personal.criteria.map(\.weight), [40, 40, 20])
        for confidence in Score.Confidence.allCases {
            var assessment = Score.Assessment(reach: 9, depth: 7, duration: 8, structure: 8,
                                              uniqueness: 7, confidence: confidence)
            assessment.current = ["impact": 3, "context": 2, "urgency": 1, "scope": 4, "decisions": 5]
            XCTAssertEqual(assessment.best?.total, 7.85)
            XCTAssertEqual(assessment.best?.id, "history")
            assessment.current = ["impact": 10, "context": 8, "urgency": 10, "scope": 6, "decisions": 8]
            XCTAssertEqual(assessment.best?.total, 8.7)
            XCTAssertEqual(assessment.best?.id, "current")
        }
    }

    func testProfileIsOptionalAndCanBeRemoved() async throws {
        let json = """
        {"assessment":{"reach":1,"depth":2,"duration":3,"structure":4,"uniqueness":5,"confidence":"mittel",
          "current":{"impact":3,"context":2,"urgency":1,"scope":4,"decisions":5},
          "personal":{"connection":9,"consequence":8,"action":10},"personalReason":"Direkte Folgen."},
         "reason":"Eine neue Regel."}
        """
        let score = try await readScore(json, personal: true)
        XCTAssertEqual(score.assessment?.best?.total, 8.8)
        XCTAssertEqual(score.displayedValue, 9)
        XCTAssertFalse(score.needsUpdate(hasProfile: true))
        let general = score.withoutProfile
        XCTAssertNil(general.assessment?.personalReason)
        XCTAssertNil(general.assessment?.personal)
        XCTAssertEqual(general.assessment?.ratings.count, 2)
        XCTAssertEqual(general.displayedValue, 3)
        XCTAssertTrue(general.needsUpdate(hasProfile: true))
        XCTAssertFalse(general.needsUpdate(hasProfile: false))
        do {
            _ = try await readScore(json)
            XCTFail("Accepted personal values without a profile")
        } catch ChatError.response {}
    }

    func testSavedRatingsRemainReadable() throws {
        let data = Data("""
        {"old":{"value":4,"reason":"Lokale Folgen."},
         "history":{"reason":"Folgen noch unsicher.","assessment":
           {"reach":1,"depth":2,"duration":3,"structure":4,"uniqueness":5,"confidence":"niedrig"}}}
        """.utf8)
        let saved = try JSONDecoder().decode([String: Score].self, from: data)
        let restored = try JSONDecoder().decode([String: Score].self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(restored["old"]?.displayedValue, 4)
        XCTAssertEqual(restored["history"]?.assessment?.best?.total, 2.75)
        XCTAssertTrue(restored.values.allSatisfy { $0.needsUpdate(hasProfile: false) })
    }

    func testScoreRequiresCompletedStream() async throws {
        let json = """
        {"assessment":{"reach":9,"depth":7,"duration":8,"structure":8,"uniqueness":7,"confidence":"mittel",
          "current":{"impact":0,"context":0,"urgency":0,"scope":0,"decisions":0}},
         "reason":"Weitreichende Folgen."}
        """
        let score = try await readScore(json)
        XCTAssertEqual(score.assessment?.best?.total, 7.85)
        XCTAssertEqual(score.assessment?.confidence, .medium)
        XCTAssertEqual(score.reason, "Weitreichende Folgen.")
        do {
            _ = try await readScore(json, complete: false)
            XCTFail("Accepted an incomplete stream")
        } catch ChatError.response {}
    }

    func testInsufficientInformationHasNoScore() async throws {
        let score = try await readScore(#"{"assessment":null,"reason":"Der Beschluss fehlt."}"#)
        XCTAssertNil(score.displayedValue)
        XCTAssertFalse(score.needsUpdate(hasProfile: false))
        XCTAssertEqual(score.reason, "Der Beschluss fehlt.")
    }

    func testRejectsOutOfRangeAndMissingPoints() async throws {
        let json = """
        {"assessment":{"reach":10,"depth":2,"duration":3,"structure":4,"uniqueness":5,"confidence":"hoch",
          "current":{"impact":11,"context":0,"urgency":0,"scope":0,"decisions":0}},
         "reason":"Test"}
        """
        do {
            _ = try await readScore(json)
            XCTFail("Accepted a dimension outside 0...10")
        } catch ChatError.response {}
        XCTAssertNil(Rubric.personal.total(["connection": 2, "action": 5]))
    }

    private func readScore(_ json: String, complete: Bool = true, personal: Bool = false) async throws -> Score {
        let article = sample(1)
        let batch = try ScoreBatch([article], profile: personal ? "Test" : "")
        let output = #"{"results":[{"id":1,"score":\#(json)}]}"#
        let scores = try await batch.read(stream(output, complete: complete), usage: { _ in })
        return try XCTUnwrap(scores[article.cacheKey])
    }

    private func sample(_ index: Int) -> Article {
        Article(id: URL(string: "https://example.org/\(index)")!, title: "Titel \(index)",
                summary: "Meldung \(index)", date: Date(timeIntervalSince1970: 1000))
    }

    private func delta(_ text: String) throws -> String {
        let event = try JSONEncoder().encode(["type": "response.output_text.delta", "delta": text])
        return "data: " + String(decoding: event, as: UTF8.self)
    }

    private let end = #"data: {"type":"response.completed","response":{"usage":{"input_tokens":3000,"output_tokens":500,"total_tokens":3500,"input_tokens_details":{"cached_tokens":2048},"output_tokens_details":{"reasoning_tokens":100}}}}"#

    private func stream(_ output: String, complete: Bool = true) throws -> AsyncStream<String> {
        let line = try delta(output)
        return AsyncStream { stream in
            stream.yield(line)
            if complete { stream.yield(self.end) }
            stream.finish()
        }
    }

    @MainActor
    func testPreviewAppearsBeforeTheNextArticleAndBeforeCompletion() async throws {
        let items = [sample(1), sample(2)]
        let batch = try ScoreBatch(items, profile: "")
        let (lines, sender) = AsyncStream<String>.makeStream()
        let appeared = expectation(description: "Second article was rated first")
        var counts: [Int] = []
        let reading = Task {
            try await batch.read(lines, preview: { previews in
                counts.append(previews.count)
                if previews.count == 1 {
                    XCTAssertEqual(previews[items[1].cacheKey]?.displayedValue, 8)
                    XCTAssertNil(previews[items[0].cacheKey])
                    appeared.fulfill()
                }
            }, usage: { _ in })
        }

        let first = #"""
        {"results":[{"id":2,"score":{"assessment":{"reach":9,"depth":7,"duration":8,"structure":8,
        "uniqueness":7,"confidence":"mittel","current":{"impact":0,"context":0,"urgency":0,"scope":0,
        "decisions":0}},"reason":"Klammern }{, \"Zitat\" und \\ in 東京."}}
        """#
        for character in first { sender.yield(try delta(String(character))) }
        await fulfillment(of: [appeared], timeout: 5)
        XCTAssertEqual(counts, [1])
        sender.yield(try delta(#",{"id":1,"score":{"assessment":null,"reason":"Unklar."}}]}"#))
        sender.yield(end)
        sender.finish()
        let results = try await reading.value
        XCTAssertEqual(counts, [1, 2])
        XCTAssertEqual(results[items[1].cacheKey]?.reason, "Klammern }{, \"Zitat\" und \\ in 東京.")
        XCTAssertEqual(results[items[0].cacheKey]?.reason, "Unklar.")
    }

    @MainActor
    func testInterruptedStreamOnlyPreviewsCompleteItems() async throws {
        let batch = try ScoreBatch([sample(1), sample(2)], profile: "")
        let prefix = #"{"results":[{"id":1,"score":{"assessment":null,"reason":"Unklar."}},{"id":2,"score":{"reason":"Halb"#
        var previewCount = 0
        do {
            _ = try await batch.read(stream(prefix, complete: false), preview: {
                previewCount = $0.count
            }, usage: { _ in })
            XCTFail("An interrupted stream must not return final scores")
        } catch ChatError.response {}
        XCTAssertEqual(previewCount, 1)
    }

    func testStableBatchBody() throws {
        let items = (1...11).map(sample)
        let selected = NewsArchive().pending(items, hasProfile: true)
        XCTAssertEqual(selected.count, 10)
        XCTAssertThrowsError(try ScoreBatch(items, profile: ""))
        let batch = try ScoreBatch(selected, profile: "Profiltext")
        let body = try batch.body(model: "test")
        XCTAssertEqual(body, try batch.body(model: "test"))
        let request = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let input = try XCTUnwrap(request["input"] as? [[String: String]])
        XCTAssertEqual(input.count, 2)
        XCTAssertEqual(String(decoding: body, as: UTF8.self).components(separatedBy: "Profiltext").count, 2)
        let content = try XCTUnwrap(input.last?["content"])
        let data = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: [[String: Any]]])
        XCTAssertEqual(data["articles"]?.compactMap { $0["id"] as? Int }, Array(1...10))
        let single = try ScoreBatch([sample(1)], profile: "Profiltext").body(model: "test")
        let other = try XCTUnwrap(JSONSerialization.jsonObject(with: single) as? [String: Any])
        for key in ["instructions", "text", "prompt_cache_key"] {
            XCTAssertEqual(request[key] as? NSObject, other[key] as? NSObject)
        }
    }

    @MainActor
    func testReorderedResultsAndTokenBreakdown() async throws {
        let items = (1...10).map(sample)
        let batch = try ScoreBatch(items, profile: "")
        let rows = (1...10).reversed().map { id in
            #"{"id":\#(id),"score":{"assessment":null,"reason":"Text \#(id)"}}"#
        }
        var tokens: TokenCounts?
        let output = #"{"results":[\#(rows.joined(separator: ","))]}"#
        var progress: [Int] = []
        let scores = try await batch.read(stream(output), preview: {
            progress.append($0.count)
        }, usage: { tokens = $0 })
        XCTAssertEqual(progress, Array(1...10))
        XCTAssertEqual(scores.count, 10)
        for (index, article) in items.enumerated() {
            XCTAssertEqual(scores[article.cacheKey]?.reason, "Text \(index + 1)")
        }
        XCTAssertEqual(tokens?.total, 3500)
        XCTAssertEqual(tokens?.input_tokens_details?.cached_tokens, 2048)
        XCTAssertEqual(tokens?.output_tokens_details?.reasoning_tokens, 100)
    }

    @MainActor
    func testInvalidBatchIDsStillReportUsage() async throws {
        let batch = try ScoreBatch([sample(1), sample(2)], profile: "")
        for ids in [[1], [1, 1], [1, 3]] {
            let rows = ids.map { #"{"id":\#($0),"score":{"assessment":null,"reason":"Test"}}"# }
            let json = #"{"results":[\#(rows.joined(separator: ","))]}"#
            var tokens: TokenCounts?
            var updates = 0
            do {
                _ = try await batch.read(stream(json), preview: { _ in updates += 1 }, usage: { tokens = $0 })
                XCTFail("Invalid IDs accepted")
            } catch ChatError.response {}
            XCTAssertEqual(tokens?.total, 3500)
            XCTAssertEqual(updates, 1)
        }
    }

    func testDeduplicationAndPersistence() throws {
        let first = sample(1)
        let copy = Article(id: URL(string: "https://other.org/b")!, title: first.title,
                           summary: first.summary, date: first.date)
        let tracked = Article(id: URL(string: "https://example.org/1?utm_source=rss&fbclid=abc")!,
                              title: first.title, summary: first.summary, date: first.date)
        XCTAssertEqual(tracked.id, first.id)
        XCTAssertEqual(Article.unique([first, tracked, copy, sample(2)]).count, 2)
        XCTAssertEqual(Article.canonical(URL(string: "https://test.org/?id=5&utm_medium=a")!).absoluteString,
                       "https://test.org/?id=5")

        let updated = Article(id: first.id, title: first.title, summary: "Neue Fakten",
                              date: first.date?.addingTimeInterval(10))
        XCTAssertEqual(Article.unique([first, updated]).first?.summary, updated.summary)

        var archive = NewsArchive()
        archive.scores[first.id.absoluteString] = Score(reason: "Test", assessment: nil, value: nil)
        XCTAssertTrue(archive.migrate([first]))
        archive.requests.append(RequestUsage(model: "test", count: 1))
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try archive.save(to: url)
        let restored = try NewsArchive.load(from: url)
        XCTAssertEqual(restored.requests.first?.model, "test")
        XCTAssertEqual(restored.pending([copy, tracked, updated], hasProfile: false).map(\.cacheKey),
                       [updated.cacheKey])
    }
}
