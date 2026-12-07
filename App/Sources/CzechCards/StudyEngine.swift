import Foundation
import SwiftUI

enum StudyMode: Hashable {
    case main
    case field(String)
    case phrases
    case weak
    var title: String {
        switch self {
        case .main: return "Study"
        case .field(let f): return "\(Content.fieldNames[f] ?? f) drill"
        case .phrases: return "Phrases"
        case .weak: return "Weak words"
        }
    }
}

struct Choice: Identifiable, Hashable {
    let id = UUID()
    let text: String
    let sub: String?
    let correct: Bool
}

enum Exercise {
    /// First encounter: full card with photo, forms and example, then a quick check follows.
    case intro(Word)
    case choice(kind: String, prompt: String, promptSub: String?, speak: String?, audioOnly: Bool,
                choices: [Choice], word: Word?, phrase: Phrase?, direction: Direction, explain: String?)
    case flip(Word, csFirst: Bool)
    case order(Phrase, tiles: [String])

    var kind: String {
        switch self {
        case .intro: return "intro"
        case .choice(let k, _, _, _, _, _, _, _, _, _): return k
        case .flip: return "flip"
        case .order: return "order"
        }
    }
}

/// Picks what to show next. There is no daily quota: due reviews come first,
/// new words are fed in while only a few are "in flight", and phrases take a
/// growing share as the learner's vocabulary grows.
@MainActor
final class StudyEngine: ObservableObject {
    @Published var current: Exercise?
    @Published var sessionAnswered = 0
    @Published var sessionCorrect = 0
    @Published var sessionNew = 0
    /// Changes only when a new card is shown, so answering never resets the current card.
    @Published private(set) var cardID = 0
    let mode: StudyMode

    private let content = Content.shared
    private let progress = ProgressStore.shared
    private var recent: [Int] = []          // recently shown word ids, to avoid repeats
    private var recentPhrases: [Int] = []
    private var pendingCheck: Word?         // after an intro, test it immediately
    private var started = Date()

    @AppStorage("maxInFlight") var maxInFlight = 8
    @AppStorage("phraseShareMax") var phraseShareMax = 0.45

    init(mode: StudyMode) {
        self.mode = mode
    }

    func start() { next() }

    // MARK: - Pool for this mode

    private lazy var pool: [Int] = allPool.filter { FreeTier.allows(word: $0) }

    private lazy var allPool: [Int] = {
        switch mode {
        case .main, .phrases: return content.words.map(\.id)
        case .field(let f): return content.words.filter { $0.fields.contains(f) }.map(\.id)
        case .weak:
            return progress.states.filter { $0.value.lapses > 0 || $0.value.ease < 2.2 || $0.value.wrong > $0.value.correct / 2 }
                .sorted { $0.value.ease < $1.value.ease }.map(\.key)
        }
    }()

    private lazy var phrasePool: [Phrase] = {
        switch mode {
        case .field(let f): return content.phrases.filter { $0.field == f }
        default: return content.phrases
        }
    }().filter { FreeTier.allows(phrase: $0) }

    // MARK: - Choosing the next item

    func next() {
        cardID &+= 1
        started = Date()
        if let w = pendingCheck {
            pendingCheck = nil
            current = wordExercise(w, fresh: true)
            return
        }
        let now = Date()
        let seen = pool.filter { progress.states[$0] != nil }
        let due = seen.filter { (progress.states[$0]?.due ?? .distantFuture) <= now && !recent.suffix(4).contains($0) }
        let inFlight = seen.filter { (progress.states[$0]?.interval ?? 0) < 1 && progress.states[$0]?.placement == false }.count

        // phrase share grows with vocabulary: 10 % at the start, up to ~45 % by 2,000 words
        let vocab = progress.effectiveVocabulary
        var phraseShare = min(phraseShareMax, 0.10 + vocab / 2000 * 0.35)
        if mode == .phrases { phraseShare = 0.85 }
        if case .field = mode { phraseShare = max(phraseShare, 0.3) }
        if mode != .weak, Double.random(in: 0..<1) < phraseShare, let ex = phraseExercise() {
            current = ex; return
        }

        // overdue short-term learning steps first, then other due reviews
        let urgent = due.sorted { (progress.states[$0]?.interval ?? 0) < (progress.states[$1]?.interval ?? 0) }
        if let id = urgent.first(where: { (progress.states[$0]?.interval ?? 9) < 1 }) {
            current = wordExercise(content.word(id), fresh: false); return
        }
        if inFlight < maxInFlight, mode != .weak, let id = pool.first(where: { progress.states[$0] == nil }) {
            introduce(content.word(id)); return
        }
        if let id = urgent.first {
            current = wordExercise(content.word(id), fresh: false); return
        }
        // nothing due: practise the shakiest seen words, or keep introducing
        let shaky = seen.filter { !recent.suffix(6).contains($0) }
            .sorted { scoreForPractice($0) < scoreForPractice($1) }
        if let id = shaky.first, Double.random(in: 0..<1) < 0.5 || mode == .weak {
            current = wordExercise(content.word(id), fresh: false); return
        }
        if let id = pool.first(where: { progress.states[$0] == nil }) {
            introduce(content.word(id)); return
        }
        if let id = shaky.first { current = wordExercise(content.word(id), fresh: false); return }
        current = nil
    }

    private func scoreForPractice(_ id: Int) -> Double {
        let s = progress.state(id)
        return s.ease * 10 + Double(s.correct) - Double(s.wrong * 3) + (s.due?.timeIntervalSinceNow ?? 0) / 86400
    }

    private func introduce(_ w: Word) {
        progress.markSeen(w.id)
        sessionNew += 1
        remember(w.id)
        pendingCheck = w
        current = .intro(w)
    }

    private func remember(_ id: Int) {
        recent.append(id); if recent.count > 30 { recent.removeFirst() }
    }

    // MARK: - Word exercises

    private func wordExercise(_ w: Word, fresh: Bool) -> Exercise {
        remember(w.id)
        let s = progress.state(w.id)
        if fresh { return csEnChoice(w) }
        if s.reps == 1 { return enCsChoice(w) }
        // steer toward the direction still missing for "learned"
        if s.correctEnCs == 0 && s.correct > 0 { return enCsChoice(w) }
        if s.correctCsEn == 0 { return csEnChoice(w) }
        var options: [(Double, () -> Exercise?)] = [
            (25, { self.csEnChoice(w) }), (25, { self.enCsChoice(w) }),
            (12, { self.listenChoice(w) }), (13, { .flip(w, csFirst: Bool.random()) }),
        ]
        if s.correct >= 2 { options.append((25, { self.formChoice(w) })) }
        let total = options.reduce(0) { $0 + $1.0 }
        var r = Double.random(in: 0..<total)
        for (weight, make) in options {
            if r < weight, let ex = make() { return ex }
            r -= weight
        }
        return csEnChoice(w)
    }

    /// Distractors: same part of speech, nearby in frequency, different meaning.
    private func distractors(for w: Word, count: Int = 3) -> [Word] {
        let same = content.wordsByPos[w.pos] ?? []
        let spread = max(150, w.id / 3)
        var near = same.filter { abs($0 - w.id) <= spread && $0 != w.id }
        if near.count < 12 { near = same.filter { $0 != w.id } }
        let glossKey = w.gloss.lowercased()
        var out: [Word] = [], used = Set([glossKey]), usedLemma = Set([w.lemma])
        for id in near.shuffled() {
            let d = content.word(id)
            let g = d.gloss.lowercased()
            if used.contains(g) || usedLemma.contains(d.lemma) || w.glosses.contains(where: { $0.lowercased() == g }) { continue }
            used.insert(g); usedLemma.insert(d.lemma); out.append(d)
            if out.count == count { break }
        }
        return out
    }

    private func csEnChoice(_ w: Word) -> Exercise {
        let ds = distractors(for: w)
        let choices = ([Choice(text: w.gloss, sub: nil, correct: true)] + ds.map { Choice(text: $0.gloss, sub: nil, correct: false) }).shuffled()
        return .choice(kind: "cs→en", prompt: w.lemma, promptSub: w.posLabel, speak: w.lemma, audioOnly: false,
                       choices: choices, word: w, phrase: nil, direction: .csEn, explain: w.glosses.joined(separator: "; "))
    }

    private func enCsChoice(_ w: Word) -> Exercise {
        let ds = distractors(for: w)
        let choices = ([Choice(text: w.lemma, sub: nil, correct: true)] + ds.map { Choice(text: $0.lemma, sub: nil, correct: false) }).shuffled()
        return .choice(kind: "en→cs", prompt: w.gloss, promptSub: w.posLabel, speak: nil, audioOnly: false,
                       choices: choices, word: w, phrase: nil, direction: .enCs, explain: "\(w.lemma) — \(w.glosses.joined(separator: "; "))")
    }

    private func listenChoice(_ w: Word) -> Exercise {
        let ds = distractors(for: w)
        let choices = ([Choice(text: w.gloss, sub: nil, correct: true)] + ds.map { Choice(text: $0.gloss, sub: nil, correct: false) }).shuffled()
        return .choice(kind: "listen", prompt: "🔊  Listen", promptSub: "What did you hear?", speak: w.lemma, audioOnly: true,
                       choices: choices, word: w, phrase: nil, direction: .csEn, explain: "\(w.lemma) — \(w.gloss)")
    }

    /// Fill the gap in a real sentence with the right inflected form of the word.
    private func formChoice(_ w: Word) -> Exercise? {
        let forms = w.distinctForms
        guard forms.count >= 4, let uses = content.phrasesByWord[w.id] else { return nil }
        for (pid, surface) in uses.shuffled().prefix(8) {
            guard let p = content.phrase(pid), p.cs.contains(surface) else { continue }
            let wrong = forms.filter { $0.lowercased() != surface.lowercased() }.shuffled().prefix(3)
            guard wrong.count == 3 else { continue }
            let gapped = p.cs.replacingOccurrences(of: surface, with: "_____", options: [], range: p.cs.range(of: surface))
            let tag = w.forms.first { $0.form.lowercased() == surface.lowercased() }?.tags
            let choices = ([Choice(text: surface, sub: nil, correct: true)]
                           + wrong.map { Choice(text: matchCase($0, surface), sub: nil, correct: false) }).shuffled()
            return .choice(kind: "form", prompt: gapped, promptSub: "\(p.en)   ·   form of “\(w.lemma)”", speak: nil,
                           audioOnly: false, choices: choices, word: w, phrase: p, direction: .none,
                           explain: "\(surface)\(tag.map { " — \($0)" } ?? "")\n\(p.cs)")
        }
        return nil
    }

    private func matchCase(_ s: String, _ like: String) -> String {
        guard let f = like.first, f.isUppercase else { return s }
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    // MARK: - Phrase exercises

    /// A phrase is ready when the learner has met nearly all of its words.
    private func readyPhrases() -> [Phrase] {
        let known = progress.states
        let wbp = content.wordsByPhrase
        let lv = progress.levelEstimate().vocabLevel
        let allowed = Set(Content.levels.prefix((Content.levels.firstIndex(of: lv) ?? 0) + 2))
        return phrasePool.filter { p in
            if recentPhrases.contains(p.id) { return false }
            let ws = wbp[p.id] ?? []
            if ws.isEmpty { return false }
            let seenFrac = Double(ws.filter { known[$0] != nil }.count) / Double(ws.count)
            if case .field = mode, p.source == "curated" { return seenFrac >= 0.3 }   // field drills: field phrases at any level
            if p.source == "curated" { return allowed.contains(p.level) && seenFrac >= 0.5 }
            return seenFrac >= 0.85
        }
    }

    private func phraseExercise() -> Exercise? {
        let ready = readyPhrases()
        guard !ready.isEmpty else { return nil }
        // prefer phrases not yet mastered, curated ones (the learner's fields) a bit more often
        let stats = progress.phraseStats
        let scored = ready.shuffled().prefix(400).map { p -> (Phrase, Double) in
            let s = stats[p.id] ?? (0, 0)
            return (p, Double(s.correct) - Double(s.wrong) * 2 - (p.source == "curated" ? 1.5 : 0) + Double.random(in: 0...2))
        }
        guard let p = scored.min(by: { $0.1 < $1.1 })?.0 else { return nil }
        recentPhrases.append(p.id); if recentPhrases.count > 40 { recentPhrases.removeFirst() }

        var makers: [() -> Exercise?] = [{ self.phraseCsEn(p) }, { self.phraseEnCs(p) }]
        let tokens = p.cs.split(separator: " ")
        if (3...8).contains(tokens.count) { makers.append { self.phraseOrder(p) } }
        if p.pair != nil { makers += [{ self.registerChoice(p) }, { self.registerChoice(p) }] }
        for make in makers.shuffled() { if let ex = make() { return ex } }
        return nil
    }

    private func similarPhrases(to p: Phrase, count: Int = 3) -> [Phrase] {
        let len = p.cs.split(separator: " ").count
        let cands = phrasePool.count > 50 ? phrasePool : content.phrases
        var out: [Phrase] = [], seen: Set<String> = [cleanEn(p.en).lowercased(), p.cs.lowercased()]
        for q in cands.shuffled() where q.id != p.id && (p.pair == nil || q.pair != p.pair) {
            if abs(q.cs.split(separator: " ").count - len) > 3 { continue }
            let en = cleanEn(q.en).lowercased()
            if seen.contains(en) || seen.contains(q.cs.lowercased()) { continue }
            seen.insert(en); seen.insert(q.cs.lowercased())
            out.append(q)
            if out.count == count { break }
        }
        return out
    }

    private func cleanEn(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*\((formal|informal)\)"#, with: "", options: .regularExpression)
    }

    private func phraseCsEn(_ p: Phrase) -> Exercise? {
        let ds = similarPhrases(to: p)
        guard ds.count == 3 else { return nil }
        let choices = ([Choice(text: cleanEn(p.en), sub: nil, correct: true)] + ds.map { Choice(text: cleanEn($0.en), sub: nil, correct: false) }).shuffled()
        return .choice(kind: "phrase cs→en", prompt: p.cs, promptSub: registerLabel(p), speak: p.cs, audioOnly: false,
                       choices: choices, word: nil, phrase: p, direction: .csEn, explain: nil)
    }

    private func phraseEnCs(_ p: Phrase) -> Exercise? {
        let ds = similarPhrases(to: p)
        guard ds.count == 3 else { return nil }
        let choices = ([Choice(text: p.cs, sub: nil, correct: true)] + ds.map { Choice(text: $0.cs, sub: nil, correct: false) }).shuffled()
        return .choice(kind: "phrase en→cs", prompt: cleanEn(p.en), promptSub: registerLabel(p), speak: nil, audioOnly: false,
                       choices: choices, word: nil, phrase: p, direction: .enCs, explain: nil)
    }

    /// "Say it formally / informally": the other half of the pair is the trap answer.
    private func registerChoice(_ p: Phrase) -> Exercise? {
        guard let key = p.pair, let ids = content.pairs[key], ids.count == 2,
              let other = ids.first(where: { $0 != p.id }).flatMap(content.phrase) else { return nil }
        let ds = similarPhrases(to: p, count: 2).filter { $0.id != other.id }
        guard ds.count == 2 else { return nil }
        let want = p.register == "formal" ? "formally (vy)" : "informally (ty)"
        let choices = ([Choice(text: p.cs, sub: nil, correct: true), Choice(text: other.cs, sub: nil, correct: false)]
                       + ds.map { Choice(text: $0.cs, sub: nil, correct: false) }).shuffled()
        return .choice(kind: "register", prompt: cleanEn(p.en), promptSub: "Say it \(want)", speak: nil, audioOnly: false,
                       choices: choices, word: nil, phrase: p, direction: .enCs,
                       explain: "\(p.register.capitalized): \(p.cs)\n\(other.register.capitalized): \(other.cs)")
    }

    private func phraseOrder(_ p: Phrase) -> Exercise? {
        // lower-case the first word and drop end punctuation so the tiles don't give the order away
        var tiles = p.cs.split(separator: " ").map(String.init)
        guard Set(tiles).count == tiles.count, tiles.count >= 3 else { return nil }
        if let f = tiles.first, f.count > 1, f.dropFirst().lowercased() == f.dropFirst() { tiles[0] = f.lowercased() }
        tiles[tiles.count - 1] = tiles[tiles.count - 1].trimmingCharacters(in: CharacterSet(charactersIn: ".?!…"))
        var shuffled = tiles.shuffled()
        while shuffled == tiles { shuffled.shuffle() }
        return .order(p, tiles: shuffled)
    }

    private func registerLabel(_ p: Phrase) -> String? {
        var parts: [String] = []
        if p.field != "general" { parts.append(Content.fieldNames[p.field] ?? p.field) }
        if p.register == "formal" { parts.append("formal") } else if p.register == "informal" { parts.append("informal") }
        parts.append(p.level)
        return parts.joined(separator: " · ")
    }

    // MARK: - Answers

    var elapsedMS: Int { Int(Date().timeIntervalSince(started) * 1000) }

    func answer(word: Word?, phrase: Phrase?, correct: Bool, direction: Direction, exercise: String,
                grade: ProgressStore.Grade? = nil) {
        sessionAnswered += 1
        if correct { sessionCorrect += 1 }
        if let word {
            progress.record(word: word.id, grade: grade ?? (correct ? .good : .again), direction: direction,
                            exercise: exercise, ms: elapsedMS)
        }
        if let phrase {
            progress.record(phrase: phrase.id, correct: correct, exercise: exercise, ms: elapsedMS)
        }
    }
}

// MARK: - Self-test (CZECH_SELFTEST=<n>): plays n cards with ~80 % right answers, prints a summary.
extension StudyEngine {
    func selfTest(_ n: Int) {
        var kinds: [String: Int] = [:], problems: [String] = []
        start()
        for i in 0..<n {
            guard let ex = current else { problems.append("no exercise at \(i)"); break }
            kinds[ex.kind, default: 0] += 1
            let right = Double.random(in: 0..<1) < 0.8
            switch ex {
            case .intro: break
            case .choice(let kind, let prompt, _, _, _, let choices, let word, let phrase, let dir, _):
                if choices.filter(\.correct).count != 1 { problems.append("\(kind) '\(prompt)' has \(choices.filter(\.correct).count) correct") }
                if Set(choices.map(\.text)).count != choices.count { problems.append("\(kind) '\(prompt)' duplicate options: \(choices.map(\.text))") }
                if choices.count < 4 { problems.append("\(kind) '\(prompt)' only \(choices.count) options") }
                answer(word: word, phrase: phrase, correct: right, direction: dir, exercise: kind)
            case .flip(let w, let cs):
                answer(word: w, phrase: nil, correct: right, direction: cs ? .csEn : .enCs, exercise: "flip", grade: right ? .good : .again)
            case .order(let p, _):
                answer(word: nil, phrase: p, correct: right, direction: .enCs, exercise: "order")
            }
            if i < 12 || i % 250 == 0 { print("card \(i): \(ex.kind) \(Self.describe(ex))") }
            next()
        }
        print("kinds:", kinds.sorted { $0.value > $1.value })
        print("problems (\(problems.count)):", problems.prefix(15))
        let lv = ProgressStore.shared.levelEstimate()
        print("seen words:", ProgressStore.shared.states.count, "level:", lv.level, "vocab:", lv.vocabLevel, "phrases:", lv.phraseLevel)
    }

    static func describe(_ ex: Exercise) -> String {
        switch ex {
        case .intro(let w): return w.lemma
        case .choice(_, let prompt, _, _, _, let choices, _, _, _, _):
            return "\(prompt) → " + choices.map { ($0.correct ? "*" : "") + $0.text }.joined(separator: " | ")
        case .flip(let w, _): return w.lemma
        case .order(let p, let t): return "\(p.en) :: \(t.joined(separator: " "))"
        }
    }
}
