import SwiftUI
import SafariServices

struct ArticleList: View {
    let reader: NewsReader
    let source: String?
    @AppStorage("minimumScore") private var minimumScore = 0
    @AppStorage("maximumScore") private var maximumScore = 10
    @State private var showingFilter = false
    @State private var reading: Article?

    private var range: ScoreRange {
        get { ScoreRange(minimumScore, maximumScore) }
        nonmutating set {
            minimumScore = newValue.lower
            maximumScore = newValue.upper
        }
    }

    var body: some View {
        let articles = reader.articles(for: source, includingCopies: true)
        let filter = range
        let visible = filter == .all ? articles : articles.filter {
            filter.includes(reader.score(for: $0)?.displayedValue)
        }
        let count = "\(visible.count) von \(articles.count) Meldungen"
        let batch = reader.archive.pending(articles, hasProfile: !reader.profile.isEmpty)
        let sources = source.map { [$0] } ?? reader.feeds
        let failures = sources.filter { reader.failed.contains($0) }
        return List {
            if !failures.isEmpty {
                Label("Aktualisierung fehlgeschlagen für " + failures.map { reader.title(for: $0) }.joined(separator: ", "),
                      systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if filter != .all && !showingFilter && !articles.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(filter.label) · \(count)").foregroundStyle(.secondary)
                        Spacer()
                        Button("Alle") { range = .all }
                    }
                    if reader.scoring.isEmpty && !batch.isEmpty { batchAction(batch) }
                }
                .font(.subheadline)
                .buttonStyle(.borderless)
            }
            ForEach(reader.events(for: visible, in: source)) { event in
                EventRow(event: event, reader: reader) { reading = $0 }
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
        .safeAreaInset(edge: .top, spacing: 0) {
            if showingFilter { filterPanel(count: count, batch: batch) }
        }
        .navigationTitle(source.map { reader.title(for: $0) } ?? "Alle Meldungen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button {
                withAnimation(.snappy) { showingFilter.toggle() }
            } label: {
                if showingFilter {
                    Label("Fertig", systemImage: "checkmark")
                } else {
                    Label("Relevanz filtern", systemImage: filter == .all
                          ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
            }
            Button("Einstellungen", systemImage: "gearshape") { reader.settings = true }
                .disabled(!reader.scoring.isEmpty)
        }
        .refreshable { await reader.refresh(source) }
        .sheet(item: $reading) { Safari(url: $0.id) }
    }

    private func filterPanel(count: String, batch: [Article]) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(range.label).font(.headline)
                Spacer()
                Text(count).font(.subheadline).foregroundStyle(.secondary)
            }
            .monospacedDigit()
            ScoreRangeSlider(selection: Binding(get: { range }, set: { range = $0 }))
            HStack {
                ForEach([0, 5, 7, 9], id: \.self) { minimum in
                    let preset = ScoreRange(minimum, 10)
                    Button(minimum == 0 ? "Alle" : "Ab \(minimum)") { range = preset }
                        .tint(range == preset ? Color.accentColor : Color.secondary)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            if reader.scoring.isEmpty && !batch.isEmpty {
                batchAction(batch).font(.subheadline).padding(.top, 4)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    @ViewBuilder private func batchAction(_ articles: [Article]) -> some View {
        if reader.chat.active != nil {
            Button("Fehlende Bewertungen ergänzen (\(articles.count))") { reader.rate(articles) }
        } else {
            Button("ChatGPT verbinden") { reader.settings = true }
        }
    }
}

private struct EventRow: View {
    let event: NewsEvent
    let reader: NewsReader
    let open: (Article) -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            row(event.lead)
            if !event.related.isEmpty {
                Button {
                    withAnimation(.snappy) { expanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        HStack(spacing: 3) {
                            ForEach(event.sources.prefix(4), id: \.self) { source in
                                FeedIcon(urls: reader.contents[source]?.iconURLs ?? [], size: 18)
                            }
                        }
                        Text("\(event.related.count + 1) Artikel · \(event.sources.count) \(event.sources.count == 1 ? "Quelle" : "Quellen")")
                        Spacer()
                        Image(systemName: "chevron.down").rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .font(.subheadline.weight(.medium))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityValue(expanded ? "Ausgeklappt" : "Eingeklappt")
                if expanded {
                    ForEach(event.related) { article in
                        Divider()
                        row(article)
                    }
                }
            }
        }
        .padding(.vertical, 10)
    }

    private func row(_ article: Article) -> some View {
        ArticleRow(article: article, score: reader.score(for: article),
                   provisional: reader.previews[article.cacheKey] != nil,
                   scoring: reader.scoring, hasProfile: !reader.profile.isEmpty) {
            open(article)
        } rate: {
            reader.rate([article])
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
                        Text(article.publisher)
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
