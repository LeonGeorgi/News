import SwiftUI

struct ScoreView: View {
    let score: Score
    let title: String
    @State private var showingDetails = false

    var body: some View {
        if let assessment = score.assessment, let best = assessment.best {
            Button { showingDetails = true } label: {
                HStack(spacing: 6) {
                    Text(best.rubric.title)
                        .font(.caption).foregroundStyle(.secondary)
                    Text("\(Int(best.total.rounded()))/10")
                        .font(.subheadline.bold().monospacedDigit())
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color(.secondarySystemFill), in: Capsule())
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .task {
                if Demo.scene == "Score" && title.hasPrefix("Bahnstreik") {
                    try? await Task.sleep(for: .seconds(1))
                    showingDetails = true
                }
            }
            .sheet(isPresented: $showingDetails) {
                ScoreDetails(title: title, assessment: assessment, reason: score.reason, best: best)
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
    let best: Score.Rating
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(title).font(.system(.title2, design: .serif, weight: .semibold))
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(best.total, format: .number.precision(.fractionLength(1)))/10")
                                .font(.largeTitle.bold()).foregroundStyle(.tint)
                            Text(best.rubric.title).font(.headline)
                        }
                        if best.id == Rubric.personal.id, let personal = assessment.personalReason {
                            Text(personal)
                            Text(reason).font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            Text(reason)
                            if let personal = assessment.personalReason {
                                Text(personal).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }
                Section {
                    ForEach(assessment.ratings) { rating in
                        NavigationLink {
                            ScaleView(rubric: rating.rubric, points: rating.points)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(rating.rubric.title)
                                    Spacer()
                                    Text("\(rating.total, format: .number.precision(.fractionLength(1)))/10")
                                        .monospacedDigit().bold(rating.id == best.id)
                                }
                                ProgressView(value: rating.total, total: 10)
                                    .tint(rating.id == best.id ? Color.accentColor : Color.secondary)
                                    .accessibilityHidden(true)
                                if rating.id == Rubric.history.id {
                                    Text("Prognosesicherheit \(assessment.confidence.rawValue)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 5)
                        }
                    }
                } header: {
                    Text("Teilwerte")
                } footer: {
                    if assessment.current == nil {
                        Text("Diese frühere Bewertung enthält nur die historische Bedeutung.")
                    } else {
                        Text("Der höchste Teilwert bestimmt die Gesamtbewertung.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Relevanz bei Veröffentlichung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fertig") { dismiss() } }
        }
    }
}

struct ScaleView: View {
    let rubric: Rubric
    var points: [String: Int] = [:]

    var body: some View {
        List {
            Section {
                ForEach(rubric.criteria) { criterion in
                    let value = points[criterion.id]
                    DisclosureGroup {
                        ForEach(criterion.levels.indices, id: \.self) { index in
                            HStack(alignment: .firstTextBaseline) {
                                Text("\(index)").monospacedDigit().frame(width: 24, alignment: .trailing)
                                Text(criterion.levels[index])
                                if index == value { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                            .font(.subheadline)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(criterion.title)
                                Spacer()
                                if let value { Text("\(value)/10").monospacedDigit().bold() }
                            }
                            if let value { Text(criterion.levels[value]).font(.subheadline) }
                            Text("Gewicht \(criterion.weight) %").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(rubric.question).textCase(nil)
            } footer: {
                Text("Die Punkte werden nach Gewicht gemittelt. Bei Zeitspannen gilt die kleinste passende Obergrenze.")
            }
            if rubric.id == Rubric.history.id {
                Section {
                    DisclosureGroup("Historische Vergleichswerte") {
                        ForEach(Score.references, id: \.title) { reference in
                            LabeledContent(reference.title, value: reference.points,
                                           format: .number.precision(.fractionLength(1)))
                        }
                    }
                }
            }
        }
        .navigationTitle(rubric.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
