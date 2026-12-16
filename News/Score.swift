import Foundation

struct Score: Codable {
    let reason: String
    var assessment: Assessment?
    let value: Int? // Only present in ratings saved before the five dimensions were introduced.

    enum Confidence: String, Codable, CaseIterable {
        case low = "niedrig"
        case medium = "mittel"
        case high = "hoch"
    }

    struct Assessment: Codable {
        // Keep the original historical fields readable in existing installations.
        let reach, depth, duration, structure, uniqueness: Int
        let confidence: Confidence
        var current: [String: Int]?
        var personal: [String: Int]?
        var personalReason: String?

        var history: [String: Int] {
            ["reach": reach, "depth": depth, "duration": duration, "structure": structure, "uniqueness": uniqueness]
        }

        var ratings: [Rating] {
            [Rating(.current, current), Rating(.history, history), Rating(.personal, personal)].compactMap { $0 }
        }

        var best: Rating? { ratings.max { $0.total < $1.total } }
    }

    struct Rating: Identifiable {
        let rubric: Rubric
        let points: [String: Int]
        let total: Double
        var id: String { rubric.id }

        init?(_ rubric: Rubric, _ points: [String: Int]?) {
            guard let points, let total = rubric.total(points) else { return nil }
            self.rubric = rubric
            self.points = points
            self.total = total
        }
    }

    var displayedValue: Int? {
        assessment?.best.map { Int($0.total.rounded()) } ?? value
    }

    func needsUpdate(hasProfile: Bool) -> Bool {
        guard let assessment else { return value != nil }
        return assessment.current == nil || (hasProfile && assessment.personal == nil)
    }

    var withoutProfile: Score {
        var general = self
        general.assessment?.personal = nil
        general.assessment?.personalReason = nil
        return general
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
