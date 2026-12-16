import Foundation
import Observation
import Security

struct Tokens: Codable {
    let accessToken, refreshToken, scope: String
    let idToken: String?
    let expiresIn: TimeInterval
}

struct Account: Codable, Identifiable {
    let id, subject, email: String
    var tokens: Tokens?
    var updated = Date()
}

@MainActor @Observable
final class ChatGPT {
    private var session = Session.load()
    var accounts: [Account] { session.accounts }
    var active: Account? { accounts.first { $0.id == session.activeID } }

    func signIn(_ account: Account?, present: (URL) -> Void) async throws {
        let login = OAuth(account: account)
        try session.save()
        var redirect: URL?
        for try await event in try Loopback.listen(state: login.state) {
            switch event {
            case .ready(let url):
                redirect = url
                present(login.authorize(redirect: url, hostID: session.hostID))
            case .callback(let callback):
                guard let redirect else { throw ChatError.login }
                let verified = try await login.exchange(callback, redirect: redirect)
                try Task.checkCancellation()
                try select(verified)
                return
            }
        }
        throw CancellationError()
    }

    func select(_ account: Account) throws {
        session.accounts.removeAll { $0.id == account.id }
        session.accounts.insert(account, at: 0)
        session.activeID = account.tokens == nil ? nil : account.id
        try session.save()
    }

    func signOut() async throws {
        guard var account = active, let tokens = account.tokens else { return }
        let revoked: Void? = try? await OAuth.revoke(tokens.refreshToken, clientID: account.id)
        account.tokens = nil
        try select(account)
        if revoked == nil { throw ChatError.revocation }
    }

    func accessToken() async throws -> String {
        guard var account = active, let tokens = account.tokens else { throw ChatError.login }
        if account.updated.addingTimeInterval(tokens.expiresIn - 30) > Date.now { return tokens.accessToken }

        let refreshed = try await OAuth.tokens([
            "grant_type": "refresh_token", "refresh_token": tokens.refreshToken, "client_id": account.id
        ])
        account.tokens = refreshed
        account.updated = .now
        try select(account)
        return refreshed.accessToken
    }
}

private struct Session: Codable {
    var hostID = "urn:uuid:" + UUID().uuidString.lowercased()
    var accounts: [Account] = []
    var activeID: String?

    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "News.ChatGPT",
        kSecAttrAccount as String: "session"
    ]

    static func load() -> Session {
        var query = Self.query
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data, let session = try? JSONDecoder().decode(Self.self, from: data)
        else { return Session() }
        return session
    }

    func save() throws {
        let attributes: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(self),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemUpdate(Self.query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = Self.query.merging(attributes) { _, new in new }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ChatError.storage }
    }
}

enum ChatError: LocalizedError {
    case login, permission, limit, response, revocation, storage

    static func api(_ code: String?) -> ChatError {
        switch code {
        case "subscription_sharing_usage_limit_exceeded": .limit
        case "subscription_sharing_usage_unavailable": .permission
        default: .response
        }
    }

    var errorDescription: String? {
        switch self {
        case .login: "Bitte melde dich in den Einstellungen erneut bei ChatGPT an."
        case .permission: "Dein ChatGPT-Tarif ist für diese App nicht freigegeben."
        case .limit: "Dein ChatGPT-Limit ist erreicht. Prüfe die Nutzung in den Einstellungen."
        case .response: "ChatGPT hat keine gültige Bewertung geliefert."
        case .revocation: "Lokal abgemeldet. Trenne die Verbindung bei Bedarf auch in ChatGPT."
        case .storage: "Die Anmeldung konnte nicht im Schlüsselbund gespeichert werden."
        }
    }
}
