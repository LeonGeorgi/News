import Accelerate
import Foundation
import NaturalLanguage

// Each event keeps its original reference article. A series of loosely related
// updates must not gradually turn one event into a whole topic.
actor EventIndex {
    private struct Event: Codable {
        let id: String
        let date: Date
        let signature: EventSignature
        var members: Set<String>
    }

    private let file: URL?
    private lazy var events: [Event] = {
        guard let file, let data = try? Data(contentsOf: file) else { return [] }
        return (try? PropertyListDecoder().decode([Event].self, from: data)) ?? []
    }()
    private var models: [NLLanguage: NLEmbedding] = [:]

    init(file: URL? = URL.cachesDirectory.appending(path: "NewsEvents-v2.plist")) {
        self.file = file
    }

    func update(_ articles: [Article], now: Date = .now,
                describe: ((Article) -> EventSignature)? = nil) -> [String: String] {
        let active = Set(articles.map(\.cacheKey))
        var ids: [String: String] = [:]
        for event in events {
            for member in event.members { ids[member] = event.id }
        }
        if active == Set(ids.keys) { return ids }

        let pending = articles.filter { ids[$0.cacheKey] == nil }.sorted {
            let a = $0.date ?? now, b = $1.date ?? now
            return a == b ? $0.cacheKey < $1.cacheKey : a < b
        }
        for article in pending where ids[article.cacheKey] == nil {
            if Task.isCancelled { return [:] }
            let date = article.date ?? now
            let signature = describe?(article) ?? self.signature(for: article)
            var best: (index: Int, similarity: Float)?
            for index in events.indices {
                let event = events[index]
                guard abs(date.timeIntervalSince(event.date)) <= 72 * 3600,
                      let similarity = event.signature.match(signature),
                      similarity > (best?.similarity ?? 0) else { continue }
                best = (index, similarity)
            }

            let key = article.cacheKey
            if let best {
                events[best.index].members.insert(key)
                ids[key] = events[best.index].id
            } else {
                events.append(Event(id: key, date: date, signature: signature, members: [key]))
                ids[key] = key
            }
        }

        for index in events.indices { events[index].members.formIntersection(active) }
        events.removeAll { $0.members.isEmpty }
        if let file, let data = try? PropertyListEncoder().encode(events) {
            try? data.write(to: file, options: .atomic)
        }
        return ids.filter { active.contains($0.key) }
    }

    private func signature(for article: Article) -> EventSignature {
        let text = article.title == article.summary ? article.title : article.title + ". " + String(article.summary.prefix(240))
        let language = NLLanguageRecognizer.dominantLanguage(for: text) ?? .undetermined
        if models[language] == nil { models[language] = NLEmbedding.sentenceEmbedding(for: language) }
        let vector = models[language]?.vector(for: text)?.map(Float.init) ?? []

        var names = Set<String>()
        if NLTagger.availableTagSchemes(for: .word, language: language).contains(.nameType) {
            let tagger = NLTagger(tagSchemes: [.nameType])
            tagger.string = text
            let range = text.startIndex..<text.endIndex
            tagger.setLanguage(language, range: range)
            tagger.enumerateTags(in: range, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation]) { tag, range in
                if tag == .personalName || tag == .placeName || tag == .organizationName {
                    names.insert(text[range].lowercased())
                }
                return true
            }
        }
        return EventSignature(text: text, language: language.rawValue, vector: vector, names: names, title: article.title)
    }
}

struct EventSignature: Codable {
    private let language: String
    private let vector: [Float]
    private let words: Set<String>
    private let names: Set<String>
    private let headline: Set<String>

    init(text: String, language: String, vector: [Float], names: Set<String> = [], title: String = "") {
        self.language = language
        self.names = names
        // German headlines often share nouns and acronyms even when the summaries differ.
        headline = Set(title.split { !$0.isLetter && !$0.isNumber }
            .filter { $0.first?.isUppercase == true && ($0.count >= 4 || ($0.count >= 2 && $0.allSatisfy(\.isUppercase))) }
            .map { $0.lowercased() })
        let length = vector.isEmpty ? 0 : sqrt(vDSP.dot(vector, vector))
        self.vector = length > 0 ? vector.map { $0 / length } : []
        let terms = text.lowercased().split { !$0.isLetter && !$0.isNumber }
        words = Set(terms.filter { $0.count >= 4 }.map(String.init))
            .subtracting(["sich", "eine", "einen", "einer", "einem", "sind", "wird", "werden", "wurde",
                          "auch", "nach", "über", "noch", "dass", "nicht", "mehr", "with", "from", "that"])
    }

    func match(_ other: Self) -> Float? {
        guard language == other.language else { return nil }
        if language == "de", let same = sameHeadlineSubject(as: other) {
            return same ? 1 : nil
        }
        let hasVectors = !vector.isEmpty && vector.count == other.vector.count
        let cosine = hasVectors ? vDSP.dot(vector, other.vector) : 0
        if hasVectors && cosine < 0.55 { return nil }
        let sharedName = !names.isDisjoint(with: other.names)
        if !names.isEmpty && !other.names.isEmpty && !sharedName { return nil }
        let common = words.intersection(other.words).count
        guard sharedName || common >= 2 else { return nil }
        let overlap = Float(common) / Float(max(1, min(words.count, other.words.count)))

        // Without a model, only group near-identical reports.
        guard hasVectors else {
            return common >= 4 && overlap >= 0.8 ? overlap : nil
        }
        let similarity = cosine + min(overlap, 0.6) * 0.25 + (sharedName ? 0.06 : 0)
        return similarity >= 0.78 ? similarity : nil
    }

    // Require two matching anchors plus a distinctive noun. "Handelsabkommen" can
    // also appear in "Freihandelsabkommen". The two parties alone aren't enough.
    private func sameHeadlineSubject(as other: Self) -> Bool? {
        guard headline.count >= 3, headline.count == other.headline.count else { return nil }
        if headline == other.headline {
            return headline.contains { $0.count >= 8 } ? true : nil
        }
        guard headline.intersection(other.headline).count == headline.count - 1,
              let a = headline.subtracting(other.headline).first,
              let b = other.headline.subtracting(headline).first,
              min(a.count, b.count) >= 8 else { return nil }
        return a.hasSuffix(b) || b.hasSuffix(a)
    }
}
