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

    func testScoringRequestIncludesReferenceEvents() {
        XCTAssertTrue(JSONSerialization.isValidJSONObject(Score.format))
        for reference in Score.references {
            XCTAssertTrue(Score.instructions.contains(reference.title))
        }
    }

    func testWeightedScoreIsIndependentOfConfidence() {
        for confidence in Score.Confidence.allCases {
            let assessment = Score.Assessment(reach: 9, depth: 7, duration: 8, structure: 8,
                                              uniqueness: 7, confidence: confidence)
            XCTAssertEqual(assessment.dimensions.map(\.weight), [20, 25, 25, 20, 10])
            XCTAssertEqual(assessment.total, 7.85, accuracy: 0.001)
        }
    }

    func testSavedRatingsRemainReadable() throws {
        let data = Data(#"{"old":{"value":4,"reason":"Lokale Folgen."}}"#.utf8)
        var saved = try JSONDecoder().decode([String: Score].self, from: data)
        let assessment = Score.Assessment(reach: 1, depth: 2, duration: 3, structure: 4,
                                          uniqueness: 5, confidence: .low)
        saved["new"] = Score(reason: "Folgen noch unsicher.", assessment: assessment, value: nil)
        let restored = try JSONDecoder().decode([String: Score].self, from: JSONEncoder().encode(saved))
        XCTAssertEqual(restored["old"]?.value, 4)
        XCTAssertNil(restored["old"]?.assessment)
        XCTAssertEqual(restored["new"]?.assessment?.confidence, .low)
        XCTAssertEqual(restored["new"]?.assessment?.total, 2.75)
    }

    func testScoreRequiresCompletedStream() async throws {
        let json = """
        {"assessment":{"reach":9,"depth":7,"duration":8,"structure":8,"uniqueness":7,"confidence":"mittel"},
         "reason":"Weitreichende Folgen."}
        """
        let score = try await readScore(json)
        XCTAssertEqual(score.assessment?.total, 7.85)
        XCTAssertEqual(score.assessment?.confidence, .medium)
        XCTAssertEqual(score.reason, "Weitreichende Folgen.")
        do {
            _ = try await readScore(json, complete: false)
            XCTFail("Accepted an incomplete stream")
        } catch ChatError.response {}
    }

    func testInsufficientInformationHasNoScore() async throws {
        let score = try await readScore(#"{"assessment":null,"reason":"Der Beschluss fehlt."}"#)
        XCTAssertNil(score.assessment)
        XCTAssertNil(score.value)
        XCTAssertEqual(score.reason, "Der Beschluss fehlt.")
    }

    func testRejectsOutOfRangePoints() async throws {
        let json = """
        {"assessment":{"reach":11,"depth":2,"duration":3,"structure":4,"uniqueness":5,"confidence":"hoch"},
         "reason":"Test"}
        """
        do {
            _ = try await readScore(json)
            XCTFail("Accepted a dimension outside 0...10")
        } catch ChatError.response {}
    }

    private func readScore(_ json: String, complete: Bool = true) async throws -> Score {
        let event = try JSONEncoder().encode(["type": "response.output_text.delta", "delta": json])
        return try await Score.read(AsyncStream<String> { stream in
            stream.yield("data: " + String(decoding: event, as: UTF8.self))
            if complete { stream.yield(#"data: {"type":"response.completed"}"#) }
            stream.finish()
        })
    }
}
