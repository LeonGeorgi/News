import CryptoKit
import Foundation

struct OAuth {
    static let issuer = URL(string: "https://auth.openai.com")!
    static let resource = URL(string: "https://api.openai.com/v1")!
    private static let scopes = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"

    let account: Account?
    let state = UUID().uuidString
    let nonce = UUID().uuidString
    private let verifier = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).base64URL }

    init(account: Account?) { self.account = account }

    func authorize(redirect: URL, hostID: String) -> URL {
        var params = [
            "response_type": "code", "redirect_uri": redirect.absoluteString,
            "client_id": account?.id ?? "dynamic_agent_client",
            "ext_agent_host_id": hostID, "scope": Self.scopes, "resource": Self.resource.absoluteString,
            "state": state, "nonce": nonce, "code_challenge_method": "S256",
            "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        ]
        if account == nil { params["agent_name_hint"] = "News" }
        params["id_token_hint"] = account?.tokens?.idToken
        return Self.issuer.appending(path: "api/accounts/authorize")
            .appending(queryItems: params.map { URLQueryItem(name: $0.key, value: $0.value) })
    }

    func exchange(_ callback: URLComponents, redirect: URL) async throws -> Account {
        guard callback.query("state") == state, callback.query("error") == nil,
              let code = callback.query("code"), let id = callback.query("client_id") ?? account?.id,
              id != "dynamic_agent_client", account == nil || account?.id == id else { throw ChatError.login }

        let tokens = try await Self.tokens([
            "grant_type": "authorization_code", "client_id": id, "code": code,
            "code_verifier": verifier, "redirect_uri": redirect.absoluteString
        ])
        guard let jwt = tokens.idToken else { throw ChatError.login }
        let identity = try await Identity.verify(jwt, audience: id, nonce: nonce)
        guard account == nil || identity.sub == account?.subject else { throw ChatError.login }
        return Account(id: id, subject: identity.sub, email: identity.email, tokens: tokens)
    }

    static func tokens(_ params: [String: String]) async throws -> Tokens {
        var form = params
        form["resource"] = resource.absoluteString
        let data = try await post(form, to: issuer.appending(path: "api/accounts/oauth/token"))
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let tokens = try decoder.decode(Tokens.self, from: data)
        guard tokens.scope.split(separator: " ").contains("chatgpt.tokens.use.direct") else {
            throw ChatError.permission
        }
        return tokens
    }

    static func revoke(_ refresh: String, clientID: String) async throws {
        struct Configuration: Decodable { let revocation_endpoint: URL }
        let (data, _) = try await URLSession.shared.data(from: issuer.appending(path: ".well-known/openid-configuration"))
        let endpoint = try JSONDecoder().decode(Configuration.self, from: data).revocation_endpoint
        _ = try await post(["token": refresh, "token_type_hint": "refresh_token", "client_id": clientID],
                           to: endpoint)
    }

    private static func post(_ params: [String: String], to url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ChatError.login }
        return data
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
