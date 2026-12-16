import SwiftUI

@main
struct NewsApp: App {
    init() {
        let defaults = UserDefaults.standard
        defaults.set(Demo.scene == "Filter" ? "Ungelesen" : "Alle", forKey: "readFilter")
        defaults.set(Demo.scene == "Filter" ? 5 : 0, forKey: "minimumScore")
        defaults.set(Demo.scene == "Filter" ? 9 : 10, forKey: "maximumScore")
    }

    var body: some Scene {
        WindowGroup { NewsView() }
    }
}

struct NewsView: View {
    private struct Destination: Hashable {
        let source: String?
    }

    @State private var reader = NewsReader()
    @State private var path: [Destination] = []
    @State private var adding = false
    @State private var address = ""

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !reader.feeds.isEmpty {
                    Section {
                        NavigationLink(value: Destination(source: nil)) {
                            HStack {
                                Label("Alle Meldungen", systemImage: "newspaper").font(.headline)
                                Spacer()
                                unreadBadge(reader.articles(for: nil), total: true)
                            }
                        }
                    }
                    Section {
                        ForEach(reader.feeds, id: \.self) { source in
                            NavigationLink(value: Destination(source: source)) {
                                feedRow(source)
                            }
                        }
                        .onDelete { reader.feeds.remove(atOffsets: $0) }
                    } header: {
                        HStack {
                            Text("Meine Feeds")
                            Spacer()
                            Text("Ungelesen")
                        }
                    }
                }
            }
            .overlay {
                if reader.feeds.isEmpty {
                    ContentUnavailableView {
                        Label("Keine Feeds", systemImage: "newspaper")
                    } description: {
                        Text("Füge einen RSS- oder Atom-Feed hinzu.")
                    } actions: {
                        Button("Feed hinzufügen") { adding = true }
                    }
                }
            }
            .navigationTitle("News")
            .toolbar {
                Button("Feed hinzufügen", systemImage: "plus") { adding = true }
                Button("Einstellungen", systemImage: "gearshape") { reader.settings = true }
                    .disabled(!reader.scoring.isEmpty)
            }
            .refreshable { await reader.refresh() }
            .navigationDestination(for: Destination.self) { destination in
                if Demo.scene == "Skala" {
                    ScaleView(selected: 8)
                } else {
                    ArticleList(reader: reader, source: destination.source)
                }
            }
            .alert("Feed hinzufügen", isPresented: $adding) {
                TextField("https://…", text: $address)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                Button("Abbrechen", role: .cancel) { address = "" }
                Button("Hinzufügen") {
                    if let newFeed { reader.feeds.append(newFeed) }
                    address = ""
                }
                .disabled(newFeed == nil)
            } message: {
                Text("Gib die HTTPS-Adresse des RSS- oder Atom-Feeds ein.")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !reader.scoring.isEmpty {
                let count = reader.previews.count
                let total = reader.scoring.count
                ProgressView(value: Double(count), total: Double(total)) {
                    Text("\(count) von \(total) bewertet")
                        .font(.subheadline.weight(.medium)).monospacedDigit()
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
                .background(.bar)
            }
        }
        .task {
            if reader.contents.isEmpty {
                reader.showSamples()
                if Demo.scene != "Home" {
                    await Task.yield()
                    path = [Destination(source: nil)]
                }
            }
        }
        .sheet(isPresented: $reader.settings, onDismiss: reader.settingsClosed) {
            SettingsView(feeds: $reader.feeds, contents: reader.contents, profile: $reader.profile, chat: reader.chat,
                         wantsScore: reader.pending != nil, requests: reader.archive.requests)
        }
        .alert("News", isPresented: .init(
            get: { reader.error != nil }, set: { _ in reader.error = nil }
        )) { Button("OK") {} } message: { Text(reader.error ?? "") }
    }

    private var newFeed: String? {
        Feed.newAddress(address, excluding: reader.feeds)
    }

    @ViewBuilder private func unreadBadge(_ articles: [Article], total: Bool = false) -> some View {
        let count = reader.unreadCount(in: articles)
        if count > 0 {
            Text(total ? "\(count) ungelesen" : "\(count)")
                .font(.subheadline.monospacedDigit().weight(.medium))
                .foregroundStyle(total ? Color.accentColor : Color.secondary)
                .accessibilityLabel("\(count) ungelesen")
                .fixedSize(horizontal: true, vertical: false)
        } else if !articles.isEmpty {
            Image(systemName: "checkmark").foregroundStyle(.secondary)
                .accessibilityLabel("Alles gelesen")
        }
    }

    private func feedRow(_ source: String) -> some View {
        let feed = reader.contents[source]
        let title = reader.title(for: source)
        let sameTitle = reader.feeds.contains { $0 != source && reader.title(for: $0) == title }
        return HStack(spacing: 12) {
            FeedIcon(urls: feed?.iconURLs ?? [], size: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body).lineLimit(2)
                if reader.failed.contains(source) {
                    Label("Aktualisierung fehlgeschlagen", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary)
                } else if sameTitle {
                    Text(source)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            if let feed {
                unreadBadge(feed.articles)
            } else if reader.isLoading(source) {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.vertical, 6)
    }
}
