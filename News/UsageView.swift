import SwiftUI

struct TokenCounts: Codable {
    struct Input: Codable { let cached_tokens: Int? }
    struct Output: Codable { let reasoning_tokens: Int? }

    let input_tokens: Int
    let output_tokens: Int
    let input_tokens_details: Input?
    let output_tokens_details: Output?
    let total_tokens: Int?

    var total: Int { total_tokens ?? (input_tokens + output_tokens) }
}

struct RequestUsage: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let model: String
    let count: Int
    var tokens: TokenCounts?
    var success = false
    var failure: String?
    var requestID: String?
}

struct UsageView: View {
    let requests: [RequestUsage]

    var body: some View {
        List {
            if !requests.isEmpty {
                Section {
                    LabeledContent("Erfasste Tokens", value: requests.compactMap(\.tokens).reduce(0) { $0 + $1.total },
                                   format: .number)
                } footer: {
                    Text("Cache-Treffer zählen zur Eingabe, Reasoning-Tokens zur Ausgabe. Die Zahlen stammen aus den Antworten von ChatGPT und zeigen kein verbleibendes Abo-Kontingent.")
                }
            }
            ForEach(requests.reversed()) { entry in
                DisclosureGroup {
                    LabeledContent("Modell", value: entry.model)
                    if let failure = entry.failure {
                        Text(failure).font(.footnote).textSelection(.enabled)
                    }
                    if let requestID = entry.requestID {
                        LabeledContent("Anfrage-ID", value: requestID).font(.footnote).textSelection(.enabled)
                    }
                    if let tokens = entry.tokens {
                        LabeledContent("Eingabe", value: tokens.input_tokens, format: .number)
                        if let cached = tokens.input_tokens_details?.cached_tokens {
                            LabeledContent("Davon aus dem Cache", value: cached, format: .number)
                        }
                        LabeledContent("Ausgabe", value: tokens.output_tokens, format: .number)
                        if let reasoning = tokens.output_tokens_details?.reasoning_tokens {
                            LabeledContent("Davon Reasoning", value: reasoning, format: .number)
                        }
                    }
                } label: {
                    LabeledContent {
                        if let tokens = entry.tokens {
                            Text("\(tokens.total) Tokens").monospacedDigit()
                        } else {
                            Text("Keine Angabe")
                        }
                    } label: {
                        Text("\(entry.count) Artikel")
                        Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                        if !entry.success { Text("Fehlgeschlagen").foregroundStyle(.orange) }
                    }
                }
            }
        }
        .overlay {
            if requests.isEmpty {
                ContentUnavailableView("Noch keine Anfragen", systemImage: "chart.bar")
            }
        }
        .navigationTitle("Tokenverbrauch")
    }
}
