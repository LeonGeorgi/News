import Foundation

struct Score: Codable {
    let reason: String
    let value: Int?

    static let question = "Wie bedeutsam wäre die Informationslücke, wenn du von dieser Entwicklung nie erfahren würdest?"
    static let principle = """
    Entscheidend ist, was die Meldung neu belegt. Die Bedeutung des Themas allein zählt nicht. \
    Bei Ankündigungen, Angeboten und Vorschlägen zählt nur die bereits erkennbare Wirkung. \
    Eine mögliche Umsetzung zählt erst, wenn sie tatsächlich erfolgt. \
    Auch ohne Dringlichkeit oder persönlichen Bezug zählt die historische Bedeutung voll. \
    Die meisten Meldungen liegen bei 3 bis 6. Ab 8 braucht es eine außergewöhnliche Entwicklung.
    """
    static let levels = [
        "Kein neuer Informationsgewinn",
        "Marginale Information",
        "Geringfügige Entwicklung",
        "Hauptsächlich für Interessierte relevant",
        "Wissenswerte Einzelentwicklung",
        "Informative Nachricht mit begrenzter Tragweite",
        "Wichtiger Beitrag zum Verständnis einer größeren Entwicklung",
        "Bedeutende Entwicklung, die ein gut informierter Mensch kennen sollte",
        "Einschneidende Entwicklung mit erheblicher gesellschaftlicher oder persönlicher Tragweite",
        "Außergewöhnlicher Wendepunkt mit weitreichenden Folgen",
        "Epochales Ereignis oder existenzielle persönliche Bedeutung"
    ]
}
