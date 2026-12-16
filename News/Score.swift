import Foundation

struct Score: Codable {
    let reason: String
    let value: Int?

    static let question = "Wie bedeutsam wäre die Informationslücke, wenn du von dieser Entwicklung nie erfahren würdest?"
    static let principle = """
    Gesellschaftliche, historische oder persönliche Bedeutung allein kann die Höchstwertung rechtfertigen. \
    Auch ohne Dringlichkeit oder persönlichen Bezug zählt die historische Bedeutung voll.
    """
    static let levels = [
        "Kein neuer Informationsgewinn",
        "Nahezu bedeutungslos",
        "Geringer Informationswert",
        "Hauptsächlich bei besonderem Interesse relevant",
        "Wissenswert, aber verzichtbar",
        "Sinnvolle Erweiterung des Allgemeinwissens",
        "Deutlich relevant für das Verständnis des Geschehens",
        "Wesentlich für einen gut informierten Menschen",
        "Eine der wichtigsten Entwicklungen ihres Bereichs",
        "Von herausragender Bedeutung",
        "Von außergewöhnlicher, fundamentaler Bedeutung"
    ]
}
