import XCTest
import UIKit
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
        <link>http://publisher.example/region/</link>
        <image><title>Logo</title><url>https://cdn.example/logo.png</url><link>https://cdn.example/</link></image>
        <item>
          <title>Stadt &amp; Region</title>
          <link>https://example.org/news</link>
          <description><![CDATA[Ein <b>neues</b> Gesetz]]></description>
          <pubDate>Wed, 16 Dec 2026 10:00:00 +0100</pubDate>
        </item><item><title>Ohne URL</title></item></channel></rss>
        """
        let content = try Feed().parse(Data(xml.utf8))
        XCTAssertEqual(content.title, "Stadt & Land")
        XCTAssertEqual(content.iconURLs.map(\.absoluteString), [
            "https://publisher.example/favicon.ico", "https://cdn.example/logo.png",
            "https://publisher.example/apple-touch-icon.png"
        ])
        XCTAssertEqual(content.articles.count, 1)
        let first = try XCTUnwrap(content.articles.first)
        XCTAssertEqual(first.title, "Stadt & Region")
        XCTAssertEqual(first.summary, "Ein neues Gesetz")
        XCTAssertEqual(first.date?.ISO8601Format(), "2026-12-16T09:00:00Z")
    }

    func testAtom() throws {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom"><title>Politik &amp; Wirtschaft</title>
        <link href="https://publisher.example/politik"/>
        <link rel="self" href="https://feeds.example/news/atom.xml"/>
        <icon>icon.png</icon><logo>/logo.png</logo>
        <entry>
          <title>Reform</title><link href="https://example.org/story"/>
          <link rel="self" href="https://example.org/entry.xml"/>
          <updated>2026-12-16T09:00:00.000Z</updated><summary>Ein Test</summary>
        </entry></feed>
        """
        let content = try Feed().parse(Data(xml.utf8), baseURL: URL(string: "https://feeds.example/news/atom.xml"))
        XCTAssertEqual(content.title, "Politik & Wirtschaft")
        XCTAssertEqual(content.iconURLs.map(\.absoluteString), [
            "https://feeds.example/news/icon.png", "https://publisher.example/favicon.ico",
            "https://feeds.example/logo.png", "https://publisher.example/apple-touch-icon.png"
        ])
        let first = try XCTUnwrap(content.articles.first)
        XCTAssertEqual(first.id.absoluteString, "https://example.org/story")
        XCTAssertNotNil(first.date)
    }

    func testMissingWebsiteUsesFeedHostWithoutQuery() throws {
        let xml = "<feed><icon>file:///unknown</icon><logo>/favicon.ico</logo></feed>"
        let source = URL(string: "https://feeds.example/news/atom.xml?key=private")
        let feed = try Feed().parse(Data(xml.utf8), baseURL: source)
        XCTAssertEqual(feed.iconURLs.map(\.absoluteString), [
            "https://feeds.example/favicon.ico", "https://feeds.example/apple-touch-icon.png"
        ])
    }

    @MainActor
    func testFeedIconStopsAtFirstReadableImage() async throws {
        let urls = ["missing", "invalid", "favicon.ico", "unused"].map { URL(string: "https://example.org/\($0)")! }
        // A 16 × 16 PNG inside an ICO container.
        let ico = try XCTUnwrap(Data(base64Encoded:
            "AAABAAEAEBAAAAAAIABWAAAAFgAAAIlQTkcNChoKAAAADUlIRFIAAAAQAAAAEAgGAAAAH/P/YQAAAB1JREFUeJxjNK/7/5+BAsBEieZRA0YNGDVgMBkAADS5AtNe8jwcAAAAAElFTkSuQmCC"))
        var requested: [URL] = []
        let icon = await FeedIcon.load(urls) { request in
            let url = try XCTUnwrap(request.url)
            requested.append(url)
            let response = HTTPURLResponse(url: url, statusCode: url == urls[0] ? 404 : 200,
                                           httpVersion: nil, headerFields: nil)!
            return (url == urls[1] ? Data("Not an image".utf8) : ico, response)
        }
        XCTAssertEqual(requested, Array(urls.prefix(3)))
        XCTAssertEqual(icon?.size, CGSize(width: 16, height: 16))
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

        reader.archive.scores[shared.cacheKey] = Score(reason: "Test", value: nil)
        let batch = reader.archive.pending(reader.articles(for: b))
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

    func testSingleScaleMatchesInstructionsAndSchema() throws {
        let prompt = Score.instructions
        XCTAssertTrue(prompt.contains(Score.question))
        XCTAssertTrue(prompt.contains(Score.principle))
        XCTAssertTrue(prompt.contains("historische Bedeutung"))
        XCTAssertTrue(prompt.contains("Ab 8 braucht es eine außergewöhnliche Entwicklung"))
        XCTAssertTrue(prompt.contains("Eine mögliche Umsetzung zählt erst, wenn sie tatsächlich erfolgt"))
        XCTAssertTrue(Score.levels[8].contains("Einschneidende Entwicklung"))
        XCTAssertTrue(Score.levels[10].contains("Epochales Ereignis"))
        XCTAssertEqual(Score.levels.count, 11)
        for (index, label) in Score.levels.enumerated() {
            XCTAssertTrue(prompt.contains("\(index) \(label)"))
        }

        typealias Schema = [String: Any]
        let schema = try XCTUnwrap(Score.format["schema"] as? Schema)
        let results = try XCTUnwrap((schema["properties"] as? [String: Schema])?["results"])
        let item = try XCTUnwrap(results["items"] as? Schema)
        let fields = try XCTUnwrap(item["properties"] as? [String: Schema])
        XCTAssertEqual(Set(fields.keys), ["id", "score", "reason"])
        XCTAssertEqual(fields["id"]?["maximum"] as? Int, ScoreBatch.limit)
        XCTAssertEqual(fields["score"]?["minimum"] as? Int, 0)
        XCTAssertEqual(fields["score"]?["maximum"] as? Int, 10)
        XCTAssertEqual(fields["score"]?["type"] as? [String], ["integer", "null"])
    }

    func testNoProfileSendsOnlyInstructionsAndArticles() throws {
        let body = try ScoreBatch([sample(1)], profile: "").body(model: "test")
        let request = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let input = try XCTUnwrap(request["input"] as? [[String: Any]])
        XCTAssertEqual(input.compactMap { $0["role"] as? String }, ["developer", "user"])
        XCTAssertFalse(String(decoding: body, as: UTF8.self).contains("\"profile\""))
    }

    @MainActor
    func testChangingProfileInvalidatesScoresButKeepsUsageAndReadStatus() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("Tokio", forKey: "profile")
        let reader = NewsReader(defaults: defaults)
        let article = sample(1)
        reader.setRead(true, for: [article])
        reader.archive.requests.append(RequestUsage(model: "test", count: 1))
        for profile in ["Kyoto", ""] {
            reader.archive.scores[article.cacheKey] = Score(reason: "Test", value: 9)
            reader.profile += " "
            reader.settingsClosed()
            XCTAssertEqual(reader.score(for: article)?.value, 9)
            reader.profile = profile
            reader.settingsClosed()
            XCTAssertNil(reader.score(for: article))
            XCTAssertEqual(reader.archive.pending([article]).count, 1)
            XCTAssertEqual(reader.archive.requests.count, 1)
            XCTAssertTrue(reader.isRead(article))
            XCTAssertEqual(defaults.string(forKey: "profile"), profile)
        }
    }

    func testOldArchiveImportsOnlyUsageWithoutOverwritingOldScores() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let legacy = folder.appending(path: "News.json")
        let current = folder.appending(path: NewsArchive.file.lastPathComponent)
        let requests = try JSONEncoder().encode([RequestUsage(model: "previous", count: 4)])
        let data = Data("""
        {"scores":{"old":{"value":8,"reason":"Test"},"weighted":{"reason":"Alt","assessment":
        {"reach":7,"depth":6,"duration":4,"structure":5,"uniqueness":7,"confidence":"mittel"}}},
        "requests":\(String(decoding: requests, as: UTF8.self))}
        """.utf8)
        try data.write(to: legacy)
        var archive = try NewsArchive.load(from: current)
        XCTAssertEqual(archive.requests.first?.count, 4)
        XCTAssertTrue(archive.scores.isEmpty)
        archive.scores["new"] = Score(reason: "Neue Fakten", value: 7)
        try archive.save(to: current)
        let restored = try NewsArchive.load(from: current)
        XCTAssertEqual(restored.scores["new"]?.value, 7)
        XCTAssertEqual(restored.requests.count, 1)
        XCTAssertEqual(try Data(contentsOf: legacy), data)
    }

    func testRecalibrationKeepsLatestUsageAndMakesOldScoresPending() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let article = sample(1)
        var old = NewsArchive()
        try old.save(to: folder.appending(path: "News.json"))
        old.scores[article.cacheKey] = Score(reason: "Vorherige Skala", value: 9)
        old.requests.append(RequestUsage(model: "test", count: 20))
        try old.save(to: folder.appending(path: "News-v2.json"))

        let current = folder.appending(path: NewsArchive.file.lastPathComponent)
        let archive = try NewsArchive.load(from: current)
        XCTAssertEqual(archive.requests.first?.count, 20)
        XCTAssertNil(archive.scores[article.cacheKey])
        XCTAssertEqual(archive.pending([article]).map(\.id), [article.id])
    }

    func testScoreRequiresCompletedStream() async throws {
        let json = #"{"id":1,"score":10,"reason":"Ein historischer Wendepunkt."}"#
        let score = try await readScore(json, personal: true)
        XCTAssertEqual(score.value, 10)
        XCTAssertEqual(score.reason, "Ein historischer Wendepunkt.")
        do {
            _ = try await readScore(json, complete: false)
            XCTFail("Accepted incomplete stream")
        } catch ChatError.interrupted {}
    }

    func testInsufficientInformationIsDistinctFromZero() async throws {
        let unknown = try await readScore(#"{"id":1,"score":null,"reason":"Der Beschluss fehlt."}"#)
        let repeated = try await readScore(#"{"id":1,"score":0,"reason":"Wiederholung."}"#)
        XCTAssertNil(unknown.value)
        XCTAssertEqual(repeated.value, 0)
        XCTAssertFalse(ScoreRange(0, 0).includes(unknown.value))
        XCTAssertTrue(ScoreRange(0, 0).includes(repeated.value))
    }

    func testRejectsMalformedScores() async throws {
        for json in [
            #"{"id":1,"score":-1,"reason":"Test"}"#,
            #"{"id":1,"score":11,"reason":"Test"}"#,
            #"{"id":1,"score":2.5,"reason":"Test"}"#,
            #"{"id":1,"score":8,"reason":"  "}"#,
            #"{"id":1,"assessment":null,"reason":"Veraltete Antwort"}"#
        ] {
            do {
                _ = try await readScore(json)
                XCTFail("Accepted invalid result \(json)")
            } catch {}
        }
    }

    private func readScore(_ json: String, complete: Bool = true, personal: Bool = false) async throws -> Score {
        let article = sample(1)
        let batch = try ScoreBatch([article], profile: personal ? "Test" : "")
        let output = #"{"results":[\#(json)]}"#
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
                    XCTAssertEqual(previews[items[1].cacheKey]?.value, 8)
                    XCTAssertNil(previews[items[0].cacheKey])
                    appeared.fulfill()
                }
            }, usage: { _ in })
        }

        let first = #"""
        {"results":[{"id":2,"score":8,"reason":"Klammern }{, \"Zitat\" und \\ in 東京."}
        """#
        for character in first { sender.yield(try delta(String(character))) }
        await fulfillment(of: [appeared], timeout: 5)
        XCTAssertEqual(counts, [1])
        sender.yield(try delta(#",{"id":1,"score":null,"reason":"Unklar."}]}"#))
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
        let prefix = #"{"results":[{"id":1,"score":null,"reason":"Unklar."},{"id":2,"reason":"Halb"#
        var previewCount = 0
        do {
            _ = try await batch.read(stream(prefix, complete: false), preview: {
                previewCount = $0.count
            }, usage: { _ in })
            XCTFail("An interrupted stream must not return final scores")
        } catch ChatError.interrupted {}
        XCTAssertEqual(previewCount, 1)
    }

    private func rejection(_ status: Int, _ body: String) -> ScoringFailure {
        let response = HTTPURLResponse(url: OAuth.resource, statusCode: status, httpVersion: nil,
                                       headerFields: ["x-request-id": "req_test"])!
        return ScoringFailure(response: response, data: Data(body.utf8))
    }

    @MainActor
    func testSingleArticleAfterRejectedCacheOption() async throws {
        let chat = ChatGPT()
        let article = sample(1)
        let batch = try ScoreBatch([article], profile: "Profiltext")
        var requests: [[String: Any]] = []
        let lines = try await chat.openStream(batch, model: "test") { body in
            requests.append(try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any]))
            if requests.count == 1 {
                throw self.rejection(400, #"{"error":{"code":"unsupported_parameter","param":"prompt_cache_options"}}"#)
            }
            return try self.stream("""
            {"results":[{"id":1,"score":3,"reason":"Neue Regel."}]}
            """)
        }
        let results = try await batch.read(lines, usage: { _ in })
        XCTAssertEqual(results[article.cacheKey]?.value, 3)
        XCTAssertEqual(requests.count, 2)
        XCTAssertNotNil(requests.first?["prompt_cache_options"])
        let fallback = try XCTUnwrap(requests.last)
        XCTAssertNil(fallback["prompt_cache_options"])
        XCTAssertNil(fallback["prompt_cache_key"])
        XCTAssertEqual(fallback["instructions"] as? String, Score.instructions)
        let original = try XCTUnwrap(requests.first?["input"] as? [[String: Any]])
        XCTAssertEqual(fallback["input"] as? NSArray, Array(original.dropFirst()) as NSArray)
        XCTAssertEqual(fallback["stream"] as? Bool, true)
        XCTAssertEqual(fallback["store"] as? Bool, false)
        let next = try await chat.openStream(batch, model: "test") { $0 }
        XCTAssertEqual(next, try batch.body(model: "test", basic: true))
    }

    @MainActor
    func testOnlyRetryRejectedOptionsOnce() async throws {
        let chat = ChatGPT()
        let batch = try ScoreBatch([sample(1)], profile: "")
        for (status, reason, attempts) in [
            (400, #"{"detail":"Unknown parameter prompt_cache_breakpoint"}"#, 2),
            (400, #"{"error":{"code":"invalid_json_schema","param":"text.format.schema"}}"#, 2),
            (400, #"{"error":{"code":"context_length_exceeded","param":"input"}}"#, 1),
            (429, #"{"error":{"code":"subscription_sharing_usage_limit_exceeded"}}"#, 1),
            (503, #"{"detail":"Internal routing unavailable"}"#, 1)
        ] {
            var calls = 0
            do {
                try await chat.openStream(batch, model: "test") { _ -> Void in
                    calls += 1
                    throw self.rejection(status, reason)
                }
                XCTFail("Expected rejection")
            } catch let failure as ScoringFailure {
                XCTAssertEqual(failure.requestID, "req_test")
                XCTAssertTrue(failure.localizedDescription.contains("HTTP \(status)"))
            }
            XCTAssertEqual(calls, attempts)
        }
    }

    func testStreamFailureReportsCodeAndParameter() async throws {
        let batch = try ScoreBatch([sample(1)], profile: "")
        let lines = AsyncStream<String> { sender in
            sender.yield(#"data:{"type":"response.failed","response":{"error":{"code":"invalid_request","param":"input"}}}"#)
            sender.finish()
        }
        do {
            _ = try await batch.read(lines, usage: { _ in })
            XCTFail("Expected stream failure")
        } catch let failure as ScoringFailure {
            XCTAssertEqual(failure.code, "invalid_request")
            XCTAssertEqual(failure.parameter, "input")
            XCTAssertFalse(failure.rejectedOptions)
        }
    }

    func testStableBatchBody() throws {
        let items = (1...21).map(sample)
        let selected = NewsArchive().pending(items)
        XCTAssertEqual(selected.count, 20)
        XCTAssertThrowsError(try ScoreBatch(items, profile: ""))
        let batch = try ScoreBatch(selected, profile: "Profiltext")
        let body = try batch.body(model: "test")
        XCTAssertEqual(body, try batch.body(model: "test"))
        let request = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let input = try XCTUnwrap(request["input"] as? [[String: Any]])
        XCTAssertNil(request["instructions"])
        XCTAssertEqual(input.compactMap { $0["role"] as? String }, ["developer", "user", "user"])
        XCTAssertEqual(request["prompt_cache_options"] as? [String: String], ["mode": "explicit"])
        let rules = try XCTUnwrap((input.first?["content"] as? [[String: Any]])?.first)
        XCTAssertEqual(rules["type"] as? String, "input_text")
        XCTAssertEqual(rules["text"] as? String, Score.instructions)
        XCTAssertEqual(rules["prompt_cache_breakpoint"] as? [String: String], ["mode": "explicit"])
        XCTAssertEqual(String(decoding: body, as: UTF8.self).components(separatedBy: "Profiltext").count, 2)
        let content = try XCTUnwrap(input.last?["content"] as? String)
        let data = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: [[String: Any]]])
        XCTAssertEqual(data["articles"]?.compactMap { $0["id"] as? Int }, Array(1...20))
        let single = try ScoreBatch([sample(21)], profile: "Anderes Profil").body(model: "test")
        let other = try XCTUnwrap(JSONSerialization.jsonObject(with: single) as? [String: Any])
        let otherInput = try XCTUnwrap(other["input"] as? [[String: Any]])
        XCTAssertEqual(input.first?["content"] as? NSArray, otherInput.first?["content"] as? NSArray)
        for key in ["text", "prompt_cache_key"] {
            XCTAssertEqual(request[key] as? NSObject, other[key] as? NSObject)
        }
    }

    @MainActor
    func testReorderedResultsAndTokenBreakdown() async throws {
        let items = (1...20).map(sample)
        let batch = try ScoreBatch(items, profile: "")
        let rows = (1...20).reversed().map { id in
            #"{"id":\#(id),"score":\#(id % 11),"reason":"Text \#(id)"}"#
        }
        var tokens: TokenCounts?
        let output = #"{"results":[\#(rows.joined(separator: ","))]}"#
        var progress: [Int] = []
        let scores = try await batch.read(stream(output), preview: {
            progress.append($0.count)
        }, usage: { tokens = $0 })
        XCTAssertEqual(progress, Array(1...20))
        XCTAssertEqual(scores.count, 20)
        for (index, article) in items.enumerated() {
            XCTAssertEqual(scores[article.cacheKey]?.reason, "Text \(index + 1)")
            XCTAssertEqual(scores[article.cacheKey]?.value, (index + 1) % 11)
        }
        XCTAssertEqual(tokens?.total, 3500)
        XCTAssertEqual(tokens?.input_tokens_details?.cached_tokens, 2048)
        XCTAssertEqual(tokens?.output_tokens_details?.reasoning_tokens, 100)
    }

    @MainActor
    func testInvalidBatchIDsStillReportUsage() async throws {
        let batch = try ScoreBatch([sample(1), sample(2)], profile: "")
        for ids in [[1], [1, 1], [1, 3]] {
            let rows = ids.map { #"{"id":\#($0),"score":5,"reason":"Test"}"# }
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
        archive.scores[first.cacheKey] = Score(reason: "Test", value: nil)
        archive.requests.append(RequestUsage(model: "test", count: 1))
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try archive.save(to: url)
        let restored = try NewsArchive.load(from: url)
        XCTAssertEqual(restored.requests.first?.model, "test")
        XCTAssertEqual(restored.pending([copy, tracked, updated]).map(\.cacheKey),
                       [updated.cacheKey])
    }
}
