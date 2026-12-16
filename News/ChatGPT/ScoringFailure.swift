import Foundation

struct ScoringFailure: LocalizedError {
    let status: Int?
    let code: String?
    let parameter: String?
    let requestID: String?
    let rejectedOptions: Bool

    init(response: HTTPURLResponse, data: Data) {
        let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let error = body?["error"] as? [String: Any] ?? body
        status = response.statusCode
        code = error?["code"] as? String
        parameter = error?["param"] as? String
        requestID = response.value(forHTTPHeaderField: "x-request-id")

        // Some gateways only send a detail string. Never persist the raw response.
        let message = (error?["message"] ?? body?["detail"]) as? String
        let hint = [parameter, message].compactMap { $0 }.joined(separator: " ").lowercased()
        rejectedOptions = [400, 422].contains(response.statusCode) && (
            code == "invalid_json_schema" || hint.contains("prompt_cache") || hint.contains("prompt cache") ||
            hint.contains("minitems") || hint.contains("maxitems") ||
            hint.contains("instructions") || hint.contains("developer message")
        )
    }

    init(code: String?, parameter: String?) {
        self.code = code
        self.parameter = parameter
        status = nil
        requestID = nil
        rejectedOptions = false
    }

    var errorDescription: String? {
        let message: String
        switch (status ?? 0, code ?? "") {
        case (401, _): message = ChatError.login.localizedDescription
        case (403, _): message = "ChatGPT hat den Zugriff abgelehnt."
        case (429, _), (_, "subscription_sharing_usage_limit_exceeded"):
            message = ChatError.limit.localizedDescription
        case (500...599, _), (_, "subscription_sharing_usage_unavailable"):
            message = "ChatGPT ist vorübergehend nicht verfügbar. Bitte versuche es später erneut."
        default: message = "ChatGPT konnte die Anfrage nicht verarbeiten."
        }
        let details = [status.map { "HTTP \($0)" }, code, parameter].compactMap { $0 }.joined(separator: " · ")
        return details.isEmpty ? message : "\(message)\n\(details)"
    }
}
