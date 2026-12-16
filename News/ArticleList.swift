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
        let events = reader.events(for: visible, in: source)
        let count = "\(events.count) \(events.count == 1 ? "Ereignis" : "Ereignisse") · \(visible.count) Artikel"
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
                        Button("Zurücksetzen") {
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
            ForEach(events) { event in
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
        }
        .refreshable { await reader.refresh(source) }
        .sheet(item: $reading) { Safari(url: $0.id) }
    }

    private func filterPanel(count: String, batch: [Article]) -> some View {
        VStack(spacing: 10) {
            Picker("Lesestatus", selection: $readFilter) {
                ForEach(ReadFilter.allCases, id: \.self) { status in
                    Text(status.rawValue).tag(status)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Text(range.label).font(.subheadline.bold())
                Spacer()
                Text(count).font(.footnote).foregroundStyle(.secondary)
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
        VStack(alignment: .leading, spacing: 0) {
            row(event.lead, compact: false)
            if grouped {
                let others = event.related.count
                let left = reader.unreadCount(in: event.related)
                Button {
                    withAnimation(.snappy) { expanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(others == 1 ? "1 weiterer Artikel" : "\(others) weitere Artikel")
                        if left > 0 {
                            Text("· \(left) ungelesen")
                        }
                        Image(systemName: "chevron.down")
                            .font(.caption.bold())
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                        Spacer()
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if expanded {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(event.related) { article in
                            row(article, compact: true).padding(.bottom, 8)
                        }
                    }
                    .padding(.leading, 24)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color(.separator)).frame(width: 2)
                    }
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 5, leading: 24, bottom: grouped && !expanded ? 2 : 16, trailing: 20))
        .swipeActions(edge: .trailing, allowsFullSwipe: !grouped) {
            let label = unread > 0 ? "Als gelesen" : "Als ungelesen"
            Button(grouped ? "Alle \(label.lowercased())" : label,
                   systemImage: unread > 0 ? "envelope.open" : "envelope.badge") {
                reader.setRead(unread > 0, for: articles)
            }
            .tint(.blue)
        }
    }

    private func row(_ article: Article, compact: Bool) -> some View {
        let source = event.feedByArticle[article.id]
        return ArticleRow(article: article, feed: source.flatMap { reader.contents[$0] },
                          compact: compact, reader: reader) { open(article) }
    }
}

private struct ArticleRow: View {
    let article: Article
    let feed: FeedContent?
    let compact: Bool
    let reader: NewsReader
    let open: () -> Void

    var body: some View {
        let read = reader.isRead(article)
        let score = reader.score(for: article)
        let action = read ? "Als ungelesen markieren" : "Als gelesen markieren"
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                FeedIcon(urls: feed?.iconURLs ?? [], size: 16)
                Text(feed?.title ?? article.publisher)
                    .font(.footnote.weight(.medium)).lineLimit(1)
                if let date = article.date {
                    Text(date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let score, score.assessment?.best != nil {
                    ScoreView(score: score, title: article.title)
                        .fixedSize(horizontal: true, vertical: false)
                } else if reader.scoring.contains(article.cacheKey) {
                    ProgressView().controlSize(.small)
                } else if score == nil {
                    Button("Bewerten", systemImage: "chart.bar") { reader.rate([article]) }
                        .font(.footnote)
                        .buttonStyle(.borderless)
                        .disabled(!reader.scoring.isEmpty)
                }
            }
            .frame(minHeight: 44)
            Button(action: open) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(article.title)
                        .font(.system(compact ? .body : .title3, design: .serif, weight: read ? .regular : .semibold))
                        .foregroundStyle(read ? Color.secondary : Color.primary)
                        .overlay(alignment: .topLeading) {
                            if !read {
                                Circle().fill(.blue).frame(width: 8, height: 8)
                                    .offset(x: -16, y: compact ? 6 : 8).accessibilityHidden(true)
                            }
                        }
                    if !compact && !read && !article.summary.isEmpty && article.summary != article.title {
                        Text(article.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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

            if let score, score.assessment?.best == nil {
                ScoreView(score: score, title: article.title)
            }
            if reader.previews[article.cacheKey] != nil {
                Text("Vorläufig").font(.caption).foregroundStyle(.secondary)
            } else if let score, !reader.scoring.contains(article.cacheKey), score.needsUpdate(hasProfile: !reader.profile.isEmpty) {
                Button("Bewertung aktualisieren",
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
