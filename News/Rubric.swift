import Foundation

struct Criterion: Identifiable {
    let id: String
    let title: String
    let weight: Int
    let levels: [String]

    init(_ id: String, _ title: String, _ weight: Int, _ levels: [String]) {
        self.id = id
        self.title = title
        self.weight = weight
        self.levels = levels
    }

    var instructions: String {
        let scale = levels.enumerated().map { "\($0.offset) \($0.element)" }.joined(separator: " · ")
        return "\(id) – \(title) – \(scale)"
    }
}

struct Rubric: Identifiable {
    let id: String
    let title: String
    let question: String
    let criteria: [Criterion]

    var instructions: String {
        ([title, question] + criteria.map(\.instructions)).joined(separator: "\n")
    }

    func total(_ points: [String: Int]) -> Double? {
        var sum = 0
        for criterion in criteria {
            guard let value = points[criterion.id], criterion.levels.indices.contains(value) else { return nil }
            sum += value * criterion.weight
        }
        return Double(sum) / 100
    }

    static let current = Rubric(
        id: "current", title: "Gegenwart",
        question: "Was würde der betroffenen Öffentlichkeit am Tag der Meldung entgehen?",
        criteria: [
            Criterion("impact", "Unmittelbare Folgen", 30, [
                "Keine", "Kurze Irritation", "Kleine Unannehmlichkeit", "Ein Termin fällt aus",
                "Tagesablauf ändert sich", "Mehrere Tage eingeschränkt", "Arbeit oder Einkommen beeinträchtigt",
                "Grundversorgung eingeschränkt", "Grundversorgung fällt aus", "Existenz akut bedroht",
                "Unmittelbare Lebensgefahr"
            ]),
            Criterion("context", "Bedeutung fürs Verständnis", 25, [
                "Wiederholung", "Randdetail", "Ergänzendes Beispiel", "Neue Einzelheit",
                "Schließt eine Wissenslücke", "Erklärt eine Ursache", "Verändert die Einordnung",
                "Korrigiert eine zentrale Annahme", "Erklärt den Verlauf einer wichtigen Entwicklung",
                "Erklärt mehrere große Entwicklungen", "Ordnet das aktuelle Weltgeschehen grundlegend neu"
            ]),
            Criterion("urgency", "Zeit bis ein Nachteil droht", 20, [
                "Kein Zeitdruck", "Über 1 Jahr", "Über 3 Monate bis 1 Jahr", "Über 1 bis 3 Monate",
                "Über 1 Woche bis 1 Monat", "Über 3 bis 7 Tage", "Über 1 bis 3 Tage",
                "Über 6 bis 24 Stunden", "Über 1 bis 6 Stunden", "Über 10 bis 60 Minuten", "Bis 10 Minuten"
            ]),
            Criterion("scope", "Gesellschaftliche Tragweite", 15, [
                "Privatsache", "Einzelne Gruppe", "Einrichtung oder Betrieb", "Gemeinde",
                "Stadt oder Landkreis", "Region", "Landesweiter Sektor", "Ganzes Land",
                "Mehrere Länder", "Mehrere Weltregionen", "Weltweit"
            ]),
            Criterion("decisions", "Anstehende Entscheidungen", 10, [
                "Keine Entscheidung", "Optionale Präferenz", "Kleine Alltagswahl", "Tagesplanung",
                "Wochenplanung", "Reise oder größerer Kauf", "Vertrag oder berufliche Wahl",
                "Wahl oder öffentliche Weichenstellung", "Wohnort oder langfristige Bindung",
                "Existenzsicherung", "Schutz von Leben"
            ])
        ])

    static let history = Rubric(
        id: "history", title: "Zeitgeschichte",
        question: "Wie bedeutsam dürften die Folgen in 30 Jahren sein?",
        criteria: [
            Criterion("reach", "Menschen mit spürbaren Folgen", 20, [
                "Niemand", "1–9", "10–99", "100–999", "1.000–9.999", "10.000–99.999",
                "100.000–999.999", "1 bis unter 10 Mio.", "10 bis unter 100 Mio.",
                "100 Mio. bis unter 1 Mrd.", "Ab 1 Mrd."
            ]),
            Criterion("depth", "Veränderungstiefe", 25, [
                "Keine", "Kurze Irritation", "Kleine Umstellung", "Neue Gewohnheit",
                "Ein Lebensbereich verändert", "Mehrere Lebensbereiche verändert",
                "Lebensplanung ändert sich", "Erwerbsgrundlage verändert", "Grundrechte verändert",
                "Existenzgrundlage umgewälzt", "Lebensweise grundlegend umgewälzt"
            ]),
            Criterion("duration", "Dauer der Folgen", 25, [
                "Keine Folgen", "Bis 1 Tag", "Über 1 bis 7 Tage", "Über 1 Woche bis 1 Monat",
                "Über 1 Monat bis 1 Jahr", "Über 1 bis 3 Jahre", "Über 3 bis 10 Jahre",
                "Über 10 bis 30 Jahre", "Über 30 bis 60 Jahre", "Über 60 bis 100 Jahre", "Über 100 Jahre"
            ]),
            Criterion("structure", "Strukturveränderung", 20, [
                "Keine", "Einzelfall", "Ablauf angepasst", "Interne Regel geändert", "Branchenstandard geändert",
                "Gesetz oder Infrastruktur geändert", "Institution neu geordnet", "Ganzer Sektor neu geordnet",
                "Staats- oder Wirtschaftsordnung verändert", "Internationale Ordnung verändert",
                "Globale Gesellschaftsordnung verändert"
            ]),
            Criterion("uniqueness", "Vergleichbare Ereignisse weltweit", 10, [
                "Kein neues Ereignis", "Täglich oder häufiger", "1–6 Mal pro Woche", "1–3 Mal pro Monat",
                "2–11 Mal pro Jahr", "Jährlich", "Alle 2–5 Jahre", "Alle 6–15 Jahre", "Alle 16–50 Jahre",
                "Seltener als alle 50 Jahre", "Ohne historisches Vorbild"
            ])
        ])

    static let personal = Rubric(
        id: "personal", title: "Persönlich",
        question: "Welche konkreten Folgen hat die Meldung für die Person mit diesem Profil?",
        criteria: [
            Criterion("connection", "Direkte Betroffenheit", 40, [
                "Kein Bezug oder nur Interesse", "Entferntes Umfeld", "Eigene Branche am Rand",
                "Eigene Region am Rand", "Eigene Gruppe indirekt", "Genutzter Dienst betroffen",
                "Konkreter Plan berührt", "Eigener Alltag direkt betroffen", "Eigene Rechte oder Pflichten betroffen",
                "Eigene Existenzgrundlage betroffen", "Eigene Sicherheit akut betroffen"
            ]),
            Criterion("consequence", "Persönliche Folgen", 40, [
                "Keine", "Geringer Mehraufwand", "Kleine Ausgabe oder Verzögerung", "Termin ändern",
                "Tagesplan ändern", "Reise oder größere Ausgabe umplanen", "Wochenlang eingeschränkt",
                "Beruf oder Einkommen verändert", "Wohnen oder Aufenthaltsrecht verändert",
                "Existenz bedroht", "Lebensgefahr"
            ]),
            Criterion("action", "Eigener Handlungsbedarf", 20, [
                "Keiner", "Bei Gelegenheit nachlesen", "Entwicklung beobachten", "Eigene Angaben prüfen",
                "Optionen vergleichen", "Plan anpassen", "Termin oder Unterlagen organisieren",
                "Verbindlich entscheiden", "Pflicht oder Frist erfüllen", "Schweren Schaden abwenden",
                "Sofort Schutz suchen"
            ])
        ])
}
