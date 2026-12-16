import Foundation

struct Score: Codable {
    let reason: String
    let assessment: Assessment?
    let value: Int? // Only present in ratings saved before the five dimensions were introduced.

    enum Confidence: String, Codable, CaseIterable {
        case low = "niedrig"
        case medium = "mittel"
        case high = "hoch"
    }

    struct Assessment: Codable {
        let reach, depth, duration, structure, uniqueness: Int
        let confidence: Confidence

        var dimensions: [(title: String, points: Int, weight: Int)] {
            [
                ("Tragweite", reach, 20),
                ("Veränderungstiefe", depth, 25),
                ("Dauerhaftigkeit", duration, 25),
                ("Strukturveränderung", structure, 20),
                ("Historische Einzigartigkeit", uniqueness, 10)
            ]
        }

        var total: Double {
            Double(dimensions.reduce(0) { $0 + $1.points * $1.weight }) / 100
        }
    }

    static let references: [(title: String, points: Double)] = [
        ("Trennung eines prominenten Paars", 0.1),
        ("Zweitägiger Bahnstreik", 0.8),
        ("Deutschland gewinnt die Fußball-WM 2014", 1.8),
        ("Rücktritt eines Ministers", 2.1),
        ("Einzelne Leitzinsänderung der EZB", 2.8),
        ("Regulärer Regierungswechsel", 4.2),
        ("Einführung des Euro-Bargelds 2002", 7.0),
        ("Brexit-Referendum 2016", 7.2),
        ("Veröffentlichung von ChatGPT 2022", 7.8),
        ("Russische Vollinvasion der Ukraine 2022", 8.2),
        ("Fall der Berliner Mauer 1989", 8.9),
        ("Einführung des World Wide Web", 9.0),
        ("COVID-19-Pandemie", 9.1),
        ("Auflösung der Sowjetunion 1991", 9.6),
        ("Beginn des Zweiten Weltkriegs 1939", 10.0)
    ]

    static var saved: [String: Score] {
        get {
            guard let data = UserDefaults.standard.data(forKey: "scores") else { return [:] }
            return (try? JSONDecoder().decode([String: Score].self, from: data)) ?? [:]
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "scores") }
    }
}
