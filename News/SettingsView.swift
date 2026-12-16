import SwiftUI

struct SettingsView: View {
    @Binding var feeds: [String]
    let contents: [String: FeedContent]
    @Binding var profile: String
    let chat: ChatGPT
    let wantsScore: Bool
    let requests: [RequestUsage]

    @Environment(\.dismiss) private var dismiss
    @AppStorage("planExplained") private var planExplained = false
    @State private var address = ""
    @State private var login = false
    @State private var account: Account?
    @State private var welcome = false
    @State private var error: String?
    @State private var signingOut = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(chat.accounts) { saved in
                        Button {
                            if saved.tokens != nil && saved.id != chat.active?.id {
                                do { try chat.select(saved) }
                                catch { self.error = error.localizedDescription }
                            } else {
                                account = saved
                                login = true
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(saved.email).foregroundStyle(.primary)
                                    Text(saved.id.suffix(6)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if saved.id == chat.active?.id { Image(systemName: "checkmark") }
                            }
                        }
                    }
                    Button(chat.accounts.isEmpty ? "Continue with ChatGPT" : "Weiteres Konto hinzufügen") {
                        account = nil
                        login = true
                    }
                    NavigationLink("Tokenverbrauch") { UsageView(requests: requests) }
                    if chat.active != nil {
                        Link("Nutzung verwalten", destination: URL(string: "https://chatgpt.com/settings/usage")!)
                        Button("Abmelden", role: .destructive) {
                            signingOut = true
                            Task {
                                defer { signingOut = false }
                                do { try await chat.signOut() }
                                catch { self.error = error.localizedDescription }
                            }
                        }
                    }
                } header: {
                    Text("Relevanz")
                } footer: {
                    Text("Pro Anfrage werden Titel, Datum und Feed-Auszüge von bis zu \(ScoreBatch.limit) Artikeln an ChatGPT gesendet. Das verbraucht Kontingent deines Tarifs. Lesen ist ohne Anmeldung möglich.")
                }

                Section {
                    TextField("Wohnort, Beruf oder konkrete Pläne", text: $profile, axis: .vertical)
                        .lineLimit(2...5)
                } header: {
                    Text("Persönliches Profil (optional)")
                } footer: {
                    Text("Dein Profil wird lokal gespeichert und bei jeder Bewertung an ChatGPT gesendet. Lass das Feld leer, um persönliche Relevanz auszuschalten. Änderungen entfernen bisherige persönliche Teilwerte.")
                }

                Section {
                    ForEach([Rubric.current, .history, .personal]) { rubric in
                        NavigationLink(rubric.title) { ScaleView(rubric: rubric) }
                    }
                } header: {
                    Text("Bewertungsskalen")
                } footer: {
                    Text("Der höchste Teilwert entscheidet. Der Filter nutzt den gerundeten Wert aus der Liste.")
                }

                Section("Feeds") {
                    ForEach(feeds, id: \.self) { feed in
                        HStack(spacing: 12) {
                            FeedIcon(urls: contents[feed]?.iconURLs ?? [])
                            Text(feed).font(.subheadline)
                        }
                    }
                    .onDelete { feeds.remove(atOffsets: $0) }
                    HStack {
                        TextField("https://…", text: $address)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                            .onSubmit(addFeed)
                        Button("Hinzufügen", systemImage: "plus.circle.fill", action: addFeed)
                            .labelStyle(.iconOnly).disabled(newFeed == nil)
                    }
                }
            }
            .disabled(signingOut)
            .interactiveDismissDisabled(signingOut)
            .navigationTitle(wantsScore ? "Artikel bewerten" : "Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(wantsScore && chat.active != nil ? "Bewerten" : "Fertig") { dismiss() }
                    .disabled(signingOut)
            }
            .sheet(isPresented: $login, onDismiss: {
                if chat.active != nil && !planExplained { welcome = true }
            }) {
                SignInView(chat: chat, account: account)
            }
            .alert("Du nutzt deinen ChatGPT-Tarif", isPresented: $welcome) {
                Button("Verstanden") {
                    planExplained = true
                    if wantsScore { dismiss() }
                }
            } message: {
                Text("Bewertungen nutzen dein Kontingent oder Guthaben. Du kannst die Nutzung in ChatGPT verwalten.")
            }
            .alert("ChatGPT", isPresented: .init(get: { error != nil }, set: { _ in error = nil })) {
                Button("OK") {}
            } message: { Text(error ?? "") }
        }
    }

    private var newFeed: String? {
        Feed.newAddress(address, excluding: feeds)
    }

    private func addFeed() {
        guard let newFeed else { return }
        feeds.append(newFeed)
        address = ""
    }
}

private struct SignInView: View {
    let chat: ChatGPT
    let account: Account?
    @Environment(\.dismiss) private var dismiss
    @State private var url: URL?
    @State private var error: String?

    var body: some View {
        ZStack {
            if let error {
                ContentUnavailableView("Anmeldung fehlgeschlagen", systemImage: "person.crop.circle.badge.exclamationmark",
                                       description: Text(error))
            } else if let url {
                Safari(url: url)
            } else {
                ProgressView()
            }
        }
        .task {
            do {
                try await chat.signIn(account) { url = $0 }
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
