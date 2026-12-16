import SwiftUI
import SafariServices

@main
struct NewsApp: App {
    var body: some Scene {
        WindowGroup { NewsView() }
    }
}

struct NewsView: View {
    @State private var chat = ChatGPT()
    @State private var feeds = UserDefaults.standard.stringArray(forKey: "feeds")
        ?? ["https://www.tagesschau.de/index~rss2.xml"]
    @State private var articles: [Article] = []
    @State private var failedFeeds: [String] = []
    @State private var loading = true
    @State private var reading: Article?
    @State private var settings = false
    @State private var pending: Article?
    @State private var scoring: URL?
    @State private var scores = Score.saved
    @State private var profile = UserDefaults.standard.string(forKey: "profile") ?? ""
    @AppStorage("minimumScore") private var minimumScore = 0
    @State private var error: String?

    private var visibleArticles: [Article] {
        guard minimumScore > 0 else { return articles }
        return articles.filter { (scores[$0.id.absoluteString]?.displayedValue ?? -1) >= minimumScore }
    }

    private var nextBatch: [Article] {
        Array(articles.lazy.filter { article in
            self.scores[article.id.absoluteString]?.needsUpdate(hasProfile: !self.profile.isEmpty) ?? true
        }.prefix(10))
    }

    var body: some View {
        NavigationStack {
            List {
                if !failedFeeds.isEmpty {
                    Label("Feed nicht verfügbar: " + failedFeeds.joined(separator: ", "),
                          systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if minimumScore > 0 && !articles.isEmpty {
                    filterStatus
                }
                ForEach(visibleArticles) { article in
                    ArticleRow(article: article, score: scores[article.id.absoluteString],
                               scoring: scoring, hasProfile: !profile.isEmpty) {
                        reading = article
                    } rate: {
                        if chat.active != nil { rate([article]) }
                        else {
                            pending = article
                            settings = true
                        }
                    }
                }
            }
            .listStyle(.plain)
            .overlay {
                if articles.isEmpty && failedFeeds.isEmpty {
                    if loading { ProgressView() }
                    else {
                        ContentUnavailableView {
                            Label("Keine Feeds", systemImage: "newspaper")
                        } description: {
                            Text("Füge die HTTPS-Adresse eines RSS- oder Atom-Feeds hinzu.")
                        } actions: {
                            Button("Feed hinzufügen") { settings = true }
                        }
                    }
                }
            }
            .navigationTitle("News")
            .toolbar {
                Menu {
                    Picker("Mindestwert", selection: $minimumScore) {
                        Text("Alle Meldungen").tag(0)
                        Text("Ab 5 · Ausführlich").tag(5)
                        Text("Ab 7 · Gut informiert").tag(7)
                        Text("Ab 9 · Das Wichtigste").tag(9)
                    }
                } label: {
                    Label("Relevanz filtern", systemImage: minimumScore > 0
                          ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                Button("Einstellungen", systemImage: "gearshape") { settings = true }
                    .disabled(scoring != nil)
            }
            .task(id: feeds) { await refresh() }
            .refreshable { await refresh() }
            .sheet(item: $reading) { Safari(url: $0.id) }
            .sheet(isPresented: $settings, onDismiss: {
                saveProfile()
                if let pending, chat.active != nil { rate([pending]) }
                pending = nil
            }) {
                SettingsView(feeds: $feeds, profile: $profile, chat: chat, wantsScore: pending != nil)
            }
            .alert("Bewertung fehlgeschlagen", isPresented: .init(
                get: { error != nil }, set: { _ in error = nil }
            )) { Button("OK") {} } message: { Text(error ?? "") }
        }
    }

    private var filterStatus: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Ab \(minimumScore)/10 · \(visibleArticles.count) von \(articles.count) Meldungen")
                .font(.subheadline).foregroundStyle(.secondary)
            if scoring != nil {
                HStack { ProgressView(); Text("Bewertung läuft …") }
            } else if !nextBatch.isEmpty {
                if chat.active != nil {
                    Button("Fehlende Bewertungen ergänzen (\(nextBatch.count))") { rate(nextBatch) }
                } else {
                    Button("ChatGPT verbinden") { settings = true }
                }
            } else if visibleArticles.isEmpty {
                Button("Alle Meldungen anzeigen") { minimumScore = 0 }
            }
        }
        .font(.footnote)
    }

    private func saveProfile() {
        profile = profile.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaults = UserDefaults.standard
        guard profile != (defaults.string(forKey: "profile") ?? "") else { return }
        scores = scores.mapValues(\.withoutProfile)
        Score.saved = scores
        defaults.set(profile, forKey: "profile")
    }

    private func refresh() async {
        UserDefaults.standard.set(feeds, forKey: "feeds")
        loading = true
        var items: [Article] = []
        var failures: [String] = []
        for feed in feeds {
            guard let url = URL(string: feed) else { continue }
            do { items += try await Feed.load(url) }
            catch { failures.append(url.host ?? feed) }
        }
        guard !Task.isCancelled else { return }
        var seen = Set<URL>()
        articles = items.filter { seen.insert($0.id).inserted }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        failedFeeds = failures
        loading = false
    }

    private func rate(_ items: [Article]) {
        guard scoring == nil, let first = items.first else { return }
        scoring = first.id
        Task {
            defer { scoring = nil }
            do {
                for article in items {
                    scoring = article.id
                    scores[article.id.absoluteString] = try await chat.score(article, profile: profile)
                    Score.saved = scores
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct ArticleRow: View {
    let article: Article
    let score: Score?
    let scoring: URL?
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
            if scoring == article.id {
                HStack { ProgressView(); Text("Wird eingeordnet …") }.font(.footnote)
            } else if score?.needsUpdate(hasProfile: hasProfile) ?? true {
                Button(score == nil ? "Relevanz bewerten" : "Bewertung aktualisieren",
                       systemImage: "chart.bar", action: rate)
                    .buttonStyle(.borderless).font(.subheadline)
                    .disabled(scoring != nil)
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
