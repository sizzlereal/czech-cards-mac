import Foundation
import SwiftUI

enum WordStatus: String, CaseIterable {
    case new = "New", learning = "Learning", familiar = "Familiar", learned = "Learned"
    var color: Color {
        switch self {
        case .new: return .gray
        case .learning: return .orange
        case .familiar: return .blue
        case .learned: return .green
        }
    }
}

enum Direction: String { case csEn = "cs→en", enCs = "en→cs", none = "" }

struct WordState: Codable {
    var reps = 0
    var correct = 0
    var wrong = 0
    var lapses = 0
    var correctCsEn = 0
    var correctEnCs = 0
    var correctDays: [String] = []     // yyyy-MM-dd, unique, sorted
    var ease = 2.5
    var interval = 0.0                 // days
    var due: Date? = nil
    var firstSeen: Date? = nil
    var lastSeen: Date? = nil
    var placement = false              // marked known by the placement test, not yet proven
    var updatedAt: Date? = nil         // last change; newest wins when progress syncs between devices

    /// "Learned" = proven over time: right in both directions, 3+ correct answers spread over 7+ days.
    var isLearned: Bool {
        guard correctCsEn >= 1, correctEnCs >= 1, correct >= 3,
              let first = correctDays.first, let last = correctDays.last,
              let a = Self.day.date(from: first), let b = Self.day.date(from: last) else { return false }
        return b.timeIntervalSince(a) >= 7 * 86400 - 1
    }

    var status: WordStatus {
        if isLearned { return .learned }
        if correct >= 2 || placement { return .familiar }
        if firstSeen != nil { return .learning }
        return .new
    }

    static let day: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()
}

struct ReviewEntry {
    let ts: Date
    let kind: String       // "word" | "phrase"
    let itemID: Int
    let exercise: String
    let direction: String
    let correct: Bool
    let ms: Int
}

/// Persists the learner's progress in ~/Library/Application Support/CzechCards/progress.sqlite.
@MainActor
final class ProgressStore: ObservableObject {
    static let shared = ProgressStore()

    @Published private(set) var states: [Int: WordState] = [:]
    @Published private(set) var phraseStats: [Int: (correct: Int, wrong: Int)] = [:]
    @Published private(set) var revision = 0

    private let db: SQLiteDB
    private let enc = JSONEncoder(), dec = JSONDecoder()

    private init() {
        let dir = ProcessInfo.processInfo.environment["CZECH_PROGRESS_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("CzechCards", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        db = try! SQLiteDB(path: dir.appendingPathComponent("progress.sqlite").path)
        db.exec("""
        PRAGMA journal_mode=WAL;
        CREATE TABLE IF NOT EXISTS word_state(word_id INTEGER PRIMARY KEY, json TEXT);
        CREATE TABLE IF NOT EXISTS phrase_state(phrase_id INTEGER PRIMARY KEY, correct INTEGER, wrong INTEGER, last REAL);
        CREATE TABLE IF NOT EXISTS reviews(ts REAL, kind TEXT, item_id INTEGER, exercise TEXT,
            direction TEXT, correct INTEGER, ms INTEGER);
        CREATE TABLE IF NOT EXISTS images(word_id INTEGER PRIMARY KEY, url TEXT, checked REAL);
        CREATE TABLE IF NOT EXISTS kv(key TEXT PRIMARY KEY, value TEXT);
        """)
        for r in db.query("SELECT word_id, json FROM word_state") {
            if let s = try? dec.decode(WordState.self, from: Data(r.string("json").utf8)) { states[r.int("word_id")] = s }
        }
        for r in db.query("SELECT * FROM phrase_state") {
            phraseStats[r.int("phrase_id")] = (r.int("correct"), r.int("wrong"))
        }
    }

    func state(_ id: Int) -> WordState { states[id] ?? WordState() }
    func status(_ id: Int) -> WordStatus { states[id]?.status ?? .new }

    // MARK: - Recording answers

    enum Grade { case again, hard, good, easy }

    func markSeen(_ id: Int) {
        var s = state(id)
        if s.firstSeen == nil { s.firstSeen = Date(); s.due = Date().addingTimeInterval(60) }
        s.lastSeen = Date()
        save(id, s)
    }

    func record(word id: Int, grade: Grade, direction: Direction, exercise: String, ms: Int) {
        var s = state(id)
        let now = Date()
        let correct = grade != .again
        s.reps += 1
        s.lastSeen = now
        if s.firstSeen == nil { s.firstSeen = now }
        if correct {
            s.correct += 1
            if direction == .csEn { s.correctCsEn += 1 }
            if direction == .enCs { s.correctEnCs += 1 }
            let today = WordState.day.string(from: now)
            if !s.correctDays.contains(today) { s.correctDays.append(today); s.correctDays.sort() }
            // learning steps (10 min, 1 day, 3 days) then SM-2 style growth
            if s.interval < 0.006 { s.interval = 0.007 }
            else if s.interval < 1 { s.interval = 1 }
            else if s.interval < 3 { s.interval = 3 }
            else { s.interval *= s.ease }
            switch grade {
            case .hard: s.ease = max(1.3, s.ease - 0.15); s.interval = max(s.interval * 0.6, min(s.interval, 1))
            case .easy: s.ease += 0.15; s.interval *= 1.4
            default: break
            }
        } else {
            s.wrong += 1
            if s.interval >= 1 { s.lapses += 1 }
            s.placement = false
            s.ease = max(1.3, s.ease - 0.2)
            s.interval = 0.0035   // ~5 minutes
        }
        s.due = now.addingTimeInterval(s.interval * 86400)
        save(id, s)
        log(ReviewEntry(ts: now, kind: "word", itemID: id, exercise: exercise, direction: direction.rawValue, correct: correct, ms: ms))
    }

    func record(phrase id: Int, correct: Bool, exercise: String, ms: Int) {
        var p = phraseStats[id] ?? (0, 0)
        if correct { p.correct += 1 } else { p.wrong += 1 }
        phraseStats[id] = p
        db.run("INSERT OR REPLACE INTO phrase_state VALUES(?,?,?,?)", [id, p.correct, p.wrong, Date().timeIntervalSince1970])
        log(ReviewEntry(ts: Date(), kind: "phrase", itemID: id, exercise: exercise, direction: "", correct: correct, ms: ms))
        revision += 1
    }

    func applyPlacement(knownUpTo rank: Int) {
        let now = Date()
        for id in stride(from: 1, through: rank, by: 1) where states[id] == nil {
            var s = WordState()
            s.placement = true
            s.firstSeen = now
            s.interval = 4
            s.ease = 2.5
            // spread verification reviews over the next few weeks
            s.due = now.addingTimeInterval(Double.random(in: 1...30) * 86400)
            save(id, s, bump: false)
        }
        db.run("INSERT OR REPLACE INTO kv VALUES('placement', ?)", [String(rank)])
        revision += 1
    }

    var placementRank: Int? { db.query("SELECT value FROM kv WHERE key='placement'").first.flatMap { Int($0.string("value")) } }

    func resetAll() {
        db.exec("DELETE FROM word_state; DELETE FROM phrase_state; DELETE FROM reviews; DELETE FROM kv;")
        states = [:]; phraseStats = [:]; revision += 1
    }

    private func save(_ id: Int, _ s: WordState, bump: Bool = true) {
        var s = s
        s.updatedAt = Date()
        states[id] = s
        if let data = try? enc.encode(s) {
            db.run("INSERT OR REPLACE INTO word_state VALUES(?,?)", [id, String(decoding: data, as: UTF8.self)])
        }
        if bump { revision += 1 }
    }

    private func log(_ e: ReviewEntry) {
        db.run("INSERT INTO reviews VALUES(?,?,?,?,?,?,?)",
               [e.ts.timeIntervalSince1970, e.kind, e.itemID, e.exercise, e.direction, e.correct, e.ms])
    }

    func reviews(since: Date? = nil) -> [ReviewEntry] {
        db.query("SELECT * FROM reviews WHERE ts >= ? ORDER BY ts", [since?.timeIntervalSince1970 ?? 0]).map {
            ReviewEntry(ts: Date(timeIntervalSince1970: $0.double("ts")), kind: $0.string("kind"), itemID: $0.int("item_id"),
                        exercise: $0.string("exercise"), direction: $0.string("direction"), correct: $0.int("correct") == 1,
                        ms: $0.int("ms"))
        }
    }

    // MARK: - Image cache

    func cachedImage(_ wordID: Int) -> (checked: Bool, url: String?) {
        guard let r = db.query("SELECT url FROM images WHERE word_id=?", [wordID]).first else { return (false, nil) }
        let u = r.string("url")
        return (true, u.isEmpty ? nil : u)
    }

    func cacheImage(_ wordID: Int, url: String?) {
        db.run("INSERT OR REPLACE INTO images VALUES(?,?,?)", [wordID, url ?? "", Date().timeIntervalSince1970])
    }

    // MARK: - Aggregates

    func count(_ status: WordStatus, in ids: [Int]? = nil) -> Int {
        if let ids { return ids.filter { self.status($0) == status }.count }
        if status == .new { return Content.shared.words.count - states.count }
        return states.values.filter { $0.status == status }.count
    }

    var learnedCount: Int { count(.learned) }
    var familiarCount: Int { count(.familiar) }

    /// Effective vocabulary: proven words count fully, familiar half, learning a little.
    var effectiveVocabulary: Double {
        states.values.reduce(0) { acc, s in
            switch s.status {
            case .learned: return acc + 1
            case .familiar: return acc + 0.5
            case .learning: return acc + 0.15
            case .new: return acc
            }
        }
    }

    static let levelThresholds: [(String, Double)] = [("A1", 400), ("A2", 900), ("B1", 2000), ("B2", 4000), ("C1", 7500), ("C2", 10000)]

    /// CEFR estimate from vocabulary size, then capped by how well phrases at each level go.
    func levelEstimate() -> (level: String, vocabLevel: String, next: String?, progress: Double, phraseLevel: String) {
        let v = effectiveVocabulary
        var vocabLevel = "Pre-A1", next: String? = "A1", progress = v / 400, lower = 0.0
        for (i, (lv, th)) in Self.levelThresholds.enumerated() where v >= th {
            vocabLevel = lv
            lower = th
            if i + 1 < Self.levelThresholds.count {
                let (nlv, nth) = Self.levelThresholds[i + 1]
                next = nlv; progress = (v - lower) / (nth - lower)
            } else { next = nil; progress = 1 }
        }
        // phrase comprehension per CEFR band: need ≥ 15 attempts and ≥ 75 % accuracy to count
        var phraseLevel = "Pre-A1"
        for lv in Content.levels {
            let ids = Content.shared.phrases.filter { $0.level == lv }.map(\.id)
            let (c, w) = ids.reduce((0, 0)) { acc, id in
                let s = phraseStats[id] ?? (0, 0); return (acc.0 + s.correct, acc.1 + s.wrong)
            }
            if c + w >= 15 && Double(c) / Double(c + w) >= 0.75 { phraseLevel = lv } else { break }
        }
        let order = ["Pre-A1"] + Content.levels + ["C2"]
        let vi = order.firstIndex(of: vocabLevel) ?? 0, pi = order.firstIndex(of: phraseLevel) ?? 0
        // phrases may hold the overall level back by at most one band
        let overall = order[max(min(vi, pi + 1), 0)]
        return (overall, vocabLevel, next, min(max(progress, 0), 1), phraseLevel)
    }
}
