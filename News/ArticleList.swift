import SwiftUI
import SafariServices

struct ArticleList: View {
    let reader: NewsReader
    let source: String?
    @AppStorage("minimumScore") private var minimumScore = 0
    @AppStorage("maximumScore") private var maximumScore = 10
    @AppStorage("readFilter") private var readFilter: ReadFilter = .all
    @State private var showingFilter = Demo.scene == "Filter"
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
        let matching = reader.filtered(articles, by: readFilter)
        let visible = filter == .all ? matching : matching.filter {
            filter.includes(reader.score(for: $0)?.displayedValue)
        }
        let active = [readFilter == .all ? nil : readFilter.rawValue, filter == .all ? nil : filter.label]
            .compactMap { $0 }.joined(separator: " · ")
        let count = "\(visible.count) von \(articles.count) Meldungen"
        let batch = reader.archive.pending(matching, hasProfile: !reader.profile.isEmpty)
        let sources = source.map { [$0] } ?? reader.feeds
        let failures = sources.filter { reader.failed.contains($0) }
        return List {
            if !failures.isEmpty {
                Label("Aktualisierung fehlgeschlagen für " + failures.map { reader.title(for: $0) }.joined(separator: ", "),
                      systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if !active.isEmpty && !showingFilter && !articles.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(active) · \(count)").foregroundStyle(.secondary)
                        Spacer()
                        Button("Alle") {
                            readFilter = .all
                            range = .all
                        }
                    }
                    if reader.scoring.isEmpty && !batch.isEmpty { batchAction(batch) }
                }
                .font(.subheadline)
                .buttonStyle(.borderless)
            }
            if !articles.isEmpty && visible.isEmpty {
                if matching.isEmpty && readFilter == .unread {
                    ContentUnavailableView("Alles gelesen", systemImage: "checkmark.circle")
                } else if matching.isEmpty && readFilter == .read {
                    ContentUnavailableView("Noch nichts gelesen", systemImage: "envelope.open")
                } else {
                    ContentUnavailableView("Keine passenden Meldungen", systemImage: "line.3.horizontal.decrease.circle")
                }
            }
            ForEach(reader.events(for: visible, in: source)) { event in
                EventRow(event: event, reader: reader) { article in
                    reading = article
                    if !reader.isRead(article) { reader.setRead(true, for: [article]) }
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
                    Label("Meldungen filtern", systemImage: active.isEmpty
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
            Picker("Lesestatus", selection: $readFilter) {
                ForEach(ReadFilter.allCases, id: \.self) { status in
                    Text(status.rawValue).tag(status)
                }
            }
            .pickerStyle(.segmented)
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
                    Button(minimum == 0 ? "0–10" : "Ab \(minimum)") { range = preset }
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
    @State private var expanded = Demo.scene == "Gruppe"

    var body: some View {
        let articles = [event.lead] + event.related
        let unread = reader.unreadCount(in: articles)
        let grouped = articles.count > 1
        VStack(alignment: .leading, spacing: 12) {
            row(event.lead)
            if grouped {
                Button {
                    withAnimation(.snappy) { expanded.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        HStack(spacing: 3) {
                            ForEach(event.sources.prefix(4), id: \.self) { source in
                                FeedIcon(urls: reader.contents[source]?.iconURLs ?? [], size: 18)
                            }
                        }
                        let count = unread > 0 && unread < articles.count
                            ? "\(unread) von \(articles.count) ungelesen" : "\(articles.count) Artikel"
                        Text("\(count) · \(event.sources.count) \(event.sources.count == 1 ? "Quelle" : "Quellen")")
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
        .swipeActions(edge: .trailing, allowsFullSwipe: !grouped) {
            let label = unread > 0 ? "Als gelesen" : "Als ungelesen"
            Button(grouped ? "Alle \(label.lowercased())" : label,
                   systemImage: unread > 0 ? "envelope.open" : "envelope.badge") {
                reader.setRead(unread > 0, for: articles)
            }
            .tint(.blue)
        }
    }

    private func row(_ article: Article) -> some View {
        ArticleRow(article: article, reader: reader) { open(article) }
    }
}

private struct ArticleRow: View {
    let article: Article
    let reader: NewsReader
    let open: () -> Void

    var body: some View {
        let read = reader.isRead(article)
        let score = reader.score(for: article)
        let action = read ? "Als ungelesen markieren" : "Als gelesen markieren"
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        if !read {
                            Circle().fill(.blue).frame(width: 8, height: 8).accessibilityHidden(true)
                        }
                        Text(article.publisher)
                        Spacer()
                        if let date = article.date { Text(date, style: .relative) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    Text(article.title)
                        .font(.system(.title3, design: .serif, weight: read ? .regular : .semibold))
                    if !article.summary.isEmpty {
                        Text(article.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(read ? "Gelesen" : "Ungelesen")
            .accessibilityAction(named: Text(action)) { reader.setRead(!read, for: [article]) }
            .contextMenu {
                Button(action, systemImage: read ? "envelope.badge" : "envelope.open") {
                    reader.setRead(!read, for: [article])
                }
            }

            if let score {
                ScoreView(score: score, title: article.title)
            }
            if reader.previews[article.cacheKey] != nil {
                Text("Vorläufig").font(.caption).foregroundStyle(.secondary)
            } else if reader.scoring.contains(article.cacheKey) {
                HStack { ProgressView(); Text("Wird eingeordnet …") }.font(.footnote)
            } else if score?.needsUpdate(hasProfile: !reader.profile.isEmpty) ?? true {
                Button(score == nil ? "Relevanz bewerten" : "Bewertung aktualisieren",
                       systemImage: "chart.bar") { reader.rate([article]) }
                    .buttonStyle(.borderless).font(.subheadline)
                    .disabled(!reader.scoring.isEmpty)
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
