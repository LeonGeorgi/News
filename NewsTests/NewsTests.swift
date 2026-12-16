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

    func testScoreRequiresCompletedStream() async throws {
        let delta = #"data: {"type":"response.output_text.delta","delta":"{\"value\":4,\"reason\":\"Lokale Folgen.\"}"}"#
        let complete = #"data: {"type":"response.completed"}"#
        let score = try await Score.read(AsyncStream<String> { stream in
            stream.yield(delta)
            stream.yield(complete)
            stream.finish()
        })
        XCTAssertEqual(score.value, 4)
        XCTAssertEqual(score.reason, "Lokale Folgen.")
        do {
            _ = try await Score.read(AsyncStream<String> { $0.yield(delta); $0.finish() })
            XCTFail("Accepted an incomplete stream")
        } catch ChatError.response {}
    }
}
