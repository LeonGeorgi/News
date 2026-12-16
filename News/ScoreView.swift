import SwiftUI

struct ScoreView: View {
    let score: Score
    let title: String
    @State private var showingDetails = false

    var body: some View {
        Button { showingDetails = true } label: {
            Group {
                if let value = score.value {
                    Text("\(value)/10")
                        .font(.subheadline.bold().monospacedDigit())
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color(.secondarySystemFill), in: Capsule())
                } else {
                    Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(score.value.map { "Relevanz \($0) von 10" } ?? "Zu wenig Informationen")
        .accessibilityHint("Zeigt die Begründung")
        .task {
            if Demo.scene == "Score" && title.hasPrefix("Bahnstreik") {
                try? await Task.sleep(for: .seconds(1))
                showingDetails = true
            }
        }
        .sheet(isPresented: $showingDetails) {
            NavigationStack {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(title).font(.system(.title2, design: .serif, weight: .semibold))
                            if let value = score.value {
                                Text("\(value)/10").font(.largeTitle.bold()).foregroundStyle(.tint)
                                Text(Score.levels[value]).font(.headline)
                            } else {
                                Label("Zu wenig Informationen", systemImage: "questionmark.circle")
                                    .font(.headline)
                            }
                            Text(score.reason)
                        }
                        .padding(.vertical, 8)
                    }
                    NavigationLink("Bewertungsskala") { ScaleView(selected: score.value) }
                }
                .listStyle(.insetGrouped)
                .navigationTitle("Relevanz bei Veröffentlichung")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Fertig") { showingDetails = false } }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

struct ScaleView: View {
    var selected: Int? = nil

    var body: some View {
        List {
            Section {
                Text(Score.question).font(.headline)
                Text(Score.principle)
            }
            Section {
                ForEach(Score.levels.indices.reversed(), id: \.self) { value in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(value)").monospacedDigit().bold()
                            .frame(width: 24, alignment: .trailing)
                        Text(Score.levels[value])
                        if value == selected {
                            Spacer()
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                }
            } footer: {
                Text("Ein Fragezeichen bedeutet, dass die Meldung zu wenig Informationen für eine Bewertung enthält.")
            }
        }
        .navigationTitle("Bewertungsskala")
        .navigationBarTitleDisplayMode(.inline)
    }
}
