import SwiftUI
import SafariServices

struct ArticleList: View {
    let reader: NewsReader
    let source: String?
    @AppStorage("minimumScore") private var minimumScore = 0
    @State private var reading: Article?

    var body: some View {
        let articles = reader.articles(for: source)
        let visible = articles.filter {
            minimumScore == 0 || (reader.score(for: $0)?.displayedValue ?? -1) >= minimumScore
        }
        let batch = reader.archive.pending(articles, hasProfile: !reader.profile.isEmpty)
        let sources = source.map { [$0] } ?? reader.feeds
        let failures = sources.filter { reader.failed.contains($0) }
        return List {
            if !failures.isEmpty {
                Label("Aktualisierung fehlgeschlagen für " + failures.map { reader.title(for: $0) }.joined(separator: ", "),
                      systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if minimumScore > 0 && !articles.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ab \(minimumScore)/10 · \(visible.count) von \(articles.count) Meldungen")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if reader.scoring.isEmpty {
                        if !batch.isEmpty {
                            batchAction(batch)
                        } else if visible.isEmpty {
                            Button("Alle Meldungen anzeigen") { minimumScore = 0 }
                        }
                    }
                }
                .font(.footnote)
            }
            ForEach(visible) { article in
                ArticleRow(article: article, score: reader.score(for: article),
                           provisional: reader.previews[article.cacheKey] != nil,
                           scoring: reader.scoring, hasProfile: !reader.profile.isEmpty) {
                    reading = article
                } rate: {
                    reader.rate([article])
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if articles.isEmpty && failures.isEmpty {
                if sources.contains(where: reader.isLoading) {
                    ProgressView()
                } else {
                    ContentUnavailableView("Keine Meldungen", systemImage: "newspaper")
                }
            }
        }
        .navigationTitle(source.map { reader.title(for: $0) } ?? "Alle Meldungen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Picker("Mindestwert", selection: $minimumScore) {
                    Text("Alle Meldungen").tag(0)
                    Text("Ab 5 · Ausführlich").tag(5)
                    Text("Ab 7 · Gut informiert").tag(7)
                    Text("Ab 9 · Das Wichtigste").tag(9)
                }
                if !batch.isEmpty && reader.scoring.isEmpty { batchAction(batch) }
            } label: {
                Label("Relevanz filtern", systemImage: minimumScore > 0
                      ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
            Button("Einstellungen", systemImage: "gearshape") { reader.settings = true }
                .disabled(!reader.scoring.isEmpty)
        }
        .refreshable { await reader.refresh(source) }
        .sheet(item: $reading) { Safari(url: $0.id) }
    }

    @ViewBuilder private func batchAction(_ articles: [Article]) -> some View {
        if reader.chat.active != nil {
            Button("Fehlende Bewertungen ergänzen (\(articles.count))") { reader.rate(articles) }
        } else {
            Button("ChatGPT verbinden") { reader.settings = true }
        }
    }
}

private struct ArticleRow: View {
    let article: Article
    let score: Score?
    let provisional: Bool
    let scoring: Set<String>
    let hasProfile: Bool
    let open: () -> Void
    let rate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text((article.id.host ?? "").replacingOccurrences(of: "www.", with: ""))
                        Spacer()
                        if let date = article.date { Text(date, style: .relative) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    Text(article.title)
                        .font(.system(.title3, design: .serif, weight: .semibold))
                    if !article.summary.isEmpty {
                        Text(article.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let score {
                ScoreView(score: score, title: article.title)
            }
            if provisional {
                Text("Vorläufig").font(.caption).foregroundStyle(.secondary)
            } else if scoring.contains(article.cacheKey) {
                HStack { ProgressView(); Text("Wird eingeordnet …") }.font(.footnote)
            } else if score?.needsUpdate(hasProfile: hasProfile) ?? true {
                Button(score == nil ? "Relevanz bewerten" : "Bewertung aktualisieren",
                       systemImage: "chart.bar", action: rate)
                    .buttonStyle(.borderless).font(.subheadline)
                    .disabled(!scoring.isEmpty)
            }
        }
        .padding(.vertical, 10)
    }
}

struct Safari: UIViewControllerRepresentable {
    let url: URL

    @Environment(\.dismiss) private var dismiss

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let dismiss: DismissAction
        init(_ dismiss: DismissAction) { self.dismiss = dismiss }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { dismiss() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(dismiss) }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let safari = SFSafariViewController(url: url)
        safari.delegate = context.coordinator
        return safari
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
