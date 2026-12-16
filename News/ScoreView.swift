import SwiftUI

struct ScoreView: View {
    let score: Score
    let title: String
    @State private var showingDetails = false

    var body: some View {
        if let assessment = score.assessment {
            Button { showingDetails = true } label: {
                HStack {
                    Text("\(Int(assessment.total.rounded()))/10").bold().monospacedDigit()
                    Text("Historische Bedeutung")
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
                .font(.subheadline)
            }
            .buttonStyle(.borderless)
            .sheet(isPresented: $showingDetails) {
                ScoreDetails(title: title, assessment: assessment, reason: score.reason)
            }
        } else {
            HStack(alignment: .firstTextBaseline) {
                if let value = score.value {
                    Text("\(value)/10").bold().foregroundStyle(.tint)
                } else {
                    Image(systemName: "questionmark.circle").accessibilityLabel("Zu wenig Informationen")
                }
                Text(score.reason)
            }
            .font(.subheadline)
        }
    }
}

private struct ScoreDetails: View {
    let title: String
    let assessment: Score.Assessment
    let reason: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(title).font(.system(.headline, design: .serif))
                        Text("\(assessment.total, format: .number.precision(.fractionLength(1)))/10")
                            .font(.largeTitle.bold()).foregroundStyle(.tint)
                        Text(reason)
                    }
                    .padding(.vertical, 4)
                    LabeledContent("Prognosesicherheit", value: assessment.confidence.rawValue.capitalized)
                }
                Section {
                    ForEach(assessment.dimensions, id: \.title) { dimension in
                        LabeledContent {
                            Text("\(dimension.points)/10").monospacedDigit()
                        } label: {
                            Text(dimension.title)
                            Text("Gewicht \(dimension.weight) %")
                        }
                    }
                } header: {
                    Text("Fünf Dimensionen")
                } footer: {
                    Text("Der Gesamtwert ist der gewichtete Mittelwert. Die Prognosesicherheit wird separat ausgewiesen.")
                }
                Section {
                    DisclosureGroup("Vergleichswerte") {
                        ForEach(Score.references, id: \.title) { reference in
                            LabeledContent(reference.title, value: reference.points,
                                           format: .number.precision(.fractionLength(1)))
                        }
                    }
                } footer: {
                    Text("Die Beispiele dienen als Orientierung für die KI. Die Bewertungen sind Schätzungen.")
                }
            }
            .navigationTitle("Historische Bedeutung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fertig") { dismiss() } }
        }
    }
}
