import Foundation

struct WordForm: Hashable {
    let form: String
    let tags: String
}

struct Word: Identifiable, Hashable {
    let id: Int            // frequency rank, 1 = most important
    let lemma: String
    let pos: String
    let head: String
    let gloss: String      // short answer used in quizzes
    let glosses: [String]
    let level: String      // CEFR band from rank
    let fields: [String]
    let category: String
    let forms: [WordForm]
    let imageCandidate: Bool

    static func == (a: Word, b: Word) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var posLabel: String { Content.posNames[pos] ?? pos }

    /// Gender / aspect info pulled out of the Wiktionary headword line.
    var grammarNote: String {
        var parts: [String] = []
        let h = " " + head + " "
        if pos == "noun" {
            if h.contains(" m anim") { parts.append("masculine animate") }
            else if h.contains(" m inan") { parts.append("masculine inanimate") }
            else if h.contains(" m ") { parts.append("masculine") }
            else if h.contains(" f ") { parts.append("feminine") }
            else if h.contains(" n ") { parts.append("neuter") }
        } else if pos == "verb" {
            let tokens = head.split(separator: " ").map(String.init)
            let aspect = tokens.count > 1 ? tokens[1] : ""
            if aspect == "impf" { parts.append("imperfective") }
            else if aspect == "pf" { parts.append("perfective") }
            else if aspect.hasPrefix("biasp") || (head.contains("impf") && head.contains(" pf")) && !head.contains("(") {
                parts.append("bi-aspectual")
            }
            if let r = head.range(of: #"\((?:im)?perfective [^)]+\)"#, options: .regularExpression) {
                parts.append(String(head[r]).trimmingCharacters(in: CharacterSet(charactersIn: "()")))
            }
        }
        return parts.joined(separator: " · ")
    }

    /// Distinct single-token forms (for "pick the right form" exercises).
    var distinctForms: [String] {
        var seen = Set<String>(), out: [String] = []
        for f in forms where !f.form.contains(" ") {
            let k = f.form.lowercased()
            if !seen.contains(k) { seen.insert(k); out.append(f.form) }
        }
        return out
    }
}

struct Phrase: Identifiable, Hashable {
    let id: Int
    let cs: String
    let en: String
    let level: String
    let register: String
    let field: String
    let pair: String?
    let source: String
    let maxRank: Int
}

/// Read-only bundled content: 10,000 ranked words, phrases, and which word forms occur in which phrase.
final class Content {
    static let shared = Content()

    static let posNames = ["noun": "noun", "verb": "verb", "adj": "adjective", "adv": "adverb",
                           "pron": "pronoun", "prep": "preposition", "conj": "conjunction",
                           "num": "numeral", "particle": "particle", "intj": "interjection", "det": "determiner"]
    static let fields = ["government", "jobs", "legal", "business", "technology", "medicine", "film", "tennis"]
    static let fieldNames = ["government": "Government", "jobs": "Job search", "legal": "Legal", "business": "Business",
                             "technology": "Technology", "medicine": "Medicine", "film": "Film",
                             "tennis": "Tennis", "general": "General"]
    static let fieldIcons = ["government": "building.columns", "jobs": "doc.text.magnifyingglass", "legal": "scale.3d", "business": "briefcase",
                             "technology": "cpu", "medicine": "cross.case", "film": "film",
                             "tennis": "tennisball", "general": "text.bubble"]
    static let levels = ["A1", "A2", "B1", "B2", "C1"]

    let words: [Word]
    let phrases: [Phrase]
    private let phraseIndex: [Int: Int]
    /// word id -> [(phrase id, surface form in that phrase)]
    let phrasesByWord: [Int: [(Int, String)]]
    let wordsByPos: [String: [Int]]
    let pairs: [String: [Int]]
    let sourceNote: String

    private init() {
        let path = Bundle.main.path(forResource: "czech", ofType: "sqlite")
            ?? ProcessInfo.processInfo.environment["CZECH_DB"]
            ?? FileManager.default.currentDirectoryPath + "/../data/czech.sqlite"
        let db = try! SQLiteDB(path: path, readOnly: true)

        words = db.query("SELECT * FROM words ORDER BY id").map { r in
            let forms = (try? JSONSerialization.jsonObject(with: Data(r.string("forms").utf8))) as? [[String]] ?? []
            let glosses = (try? JSONSerialization.jsonObject(with: Data(r.string("glosses").utf8))) as? [String] ?? []
            return Word(id: r.int("id"), lemma: r.string("lemma"), pos: r.string("pos"), head: r.string("head"),
                        gloss: r.string("gloss"), glosses: glosses, level: r.string("level"),
                        fields: r.string("fields").split(separator: ",").map(String.init),
                        category: r.string("category"),
                        forms: forms.compactMap { $0.count == 2 ? WordForm(form: $0[0], tags: $0[1]) : nil },
                        imageCandidate: r.int("image_ok") == 1)
        }
        phrases = db.query("SELECT * FROM phrases ORDER BY id").map { r in
            Phrase(id: r.int("id"), cs: r.string("cs"), en: r.string("en"), level: r.string("level"),
                   register: r.string("register"), field: r.string("field"), pair: r.optString("pair"),
                   source: r.string("source"), maxRank: r.int("max_rank"))
        }
        phraseIndex = Dictionary(uniqueKeysWithValues: phrases.enumerated().map { ($1.id, $0) })
        var byWord: [Int: [(Int, String)]] = [:]
        for r in db.query("SELECT word_id, phrase_id, form FROM word_phrases") {
            byWord[r.int("word_id"), default: []].append((r.int("phrase_id"), r.string("form")))
        }
        phrasesByWord = byWord
        let all = words
        wordsByPos = Dictionary(grouping: all.map(\.id), by: { all[$0 - 1].pos })
        var pr: [String: [Int]] = [:]
        for p in phrases { if let k = p.pair { pr[k, default: []].append(p.id) } }
        pairs = pr
        sourceNote = db.query("SELECT value FROM meta WHERE key='source'").first?.string("value") ?? ""
    }

    func word(_ id: Int) -> Word { words[id - 1] }
    func phrase(_ id: Int) -> Phrase? { phraseIndex[id].map { phrases[$0] } }

    /// Word ids that occur in a phrase.
    lazy var wordsByPhrase: [Int: [Int]] = {
        var m: [Int: [Int]] = [:]
        for (w, list) in phrasesByWord { for (p, _) in list { m[p, default: []].append(w) } }
        return m
    }()

    func examples(for word: Word, limit: Int = 3) -> [Phrase] {
        let ids = (phrasesByWord[word.id] ?? []).map(\.0)
        let ps = ids.compactMap(phrase).sorted { a, b in
            if (a.source == "curated") != (b.source == "curated") { return a.source == "curated" }
            return a.cs.count < b.cs.count
        }
        return Array(ps.prefix(limit))
    }
}
