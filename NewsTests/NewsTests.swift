import XCTest
@testable import News

final class NewsTests: XCTestCase {
    func testRSS() throws {
        let xml = """
        <rss><channel><item>
          <title>Stadt &amp; Land</title>
          <link>https://example.org/news</link>
          <description><![CDATA[Ein <b>neues</b> Gesetz]]></description>
          <pubDate>Wed, 16 Dec 2026 10:00:00 +0100</pubDate>
        </item><item><title>Ohne URL</title></item></channel></rss>
        """
        let articles = try Feed().parse(Data(xml.utf8))
        XCTAssertEqual(articles.count, 1)
        let first = try XCTUnwrap(articles.first)
        XCTAssertEqual(first.title, "Stadt & Land")
        XCTAssertEqual(first.summary, "Ein neues Gesetz")
        XCTAssertEqual(first.date?.ISO8601Format(), "2026-12-16T09:00:00Z")
    }

    func testAtom() throws {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom"><entry>
          <title>Reform</title><link href="https://example.org/story"/>
          <link rel="self" href="https://example.org/entry.xml"/>
          <updated>2026-12-16T09:00:00.000Z</updated><summary>Ein Test</summary>
        </entry></feed>
        """
        let first = try XCTUnwrap(Feed().parse(Data(xml.utf8)).first)
        XCTAssertEqual(first.id.absoluteString, "https://example.org/story")
        XCTAssertNotNil(first.date)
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
        let event = try JSONEncoder().encode(["type": "response.output_text.delta", "delta": json])
        return try await Score.read(AsyncStream<String> { stream in
            stream.yield("data: " + String(decoding: event, as: UTF8.self))
            if complete { stream.yield(#"data: {"type":"response.completed"}"#) }
            stream.finish()
        }, personal: personal)
    }
}
