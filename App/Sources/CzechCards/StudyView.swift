import SwiftUI

/// Starts a fresh session when Czech Cards Plus is bought or ends, so the pool matches.
struct StudyView: View {
    let mode: StudyMode
    @ObservedObject private var store = Store.shared
    var body: some View {
        if case .field(let f) = mode, !FreeTier.allows(field: f) {
            PaywallView(inline: true).navigationTitle(mode.title)
        } else {
            StudySession(mode: mode).id(store.isPlus)
        }
    }
}

struct StudySession: View {
    @StateObject private var engine: StudyEngine
    @ObservedObject private var progress = ProgressStore.shared

    init(mode: StudyMode) {
        _engine = StateObject(wrappedValue: StudyEngine(mode: mode))
    }

    var body: some View {
        VStack(spacing: 0) {
            SessionBar(engine: engine)
            Divider()
            ScrollViewReader { proxy in
            ScrollView {
                Color.clear.frame(height: 0).id("top")
                Group {
                    switch engine.current {
                    case .intro(let w):
                        IntroCard(word: w) { engine.next() }
                    case .choice(let kind, let prompt, let sub, let speak, let audioOnly, let choices, let word, let phrase, let dir, let explain):
                        ChoiceCard(kind: kind, prompt: prompt, promptSub: sub, speak: speak, audioOnly: audioOnly,
                                   choices: choices, word: word, explain: explain) { correct in
                            engine.answer(word: word, phrase: phrase, correct: correct, direction: dir, exercise: kind)
                        } onNext: { engine.next() }
                    case .flip(let w, let csFirst):
                        FlipCard(word: w, csFirst: csFirst) { grade in
                            engine.answer(word: w, phrase: nil, correct: grade != .again,
                                          direction: csFirst ? .csEn : .enCs, exercise: "flip", grade: grade)
                            engine.next()
                        }
                    case .order(let p, let tiles):
                        OrderCard(phrase: p, tiles: tiles) { correct in
                            engine.answer(word: nil, phrase: p, correct: correct, direction: .enCs, exercise: "order")
                        } onNext: { engine.next() }
                    case nil:
                        ContentUnavailableView("Nothing to study here yet", systemImage: "checkmark.seal",
                                               description: Text("Try the main Study session to meet new words."))
                    }
                }
                .id(engine.cardID)
                .frame(maxWidth: 720)
                .padding(Platform.isPhone ? 16 : 32)
                .frame(maxWidth: .infinity)
            }
            // new card: back to the top; after answering: bring the feedback and Continue into view
            .onChange(of: engine.cardID) { proxy.scrollTo("top", anchor: .top) }
            .onChange(of: engine.sessionAnswered) {
                DispatchQueue.main.async { withAnimation { proxy.scrollTo("continue", anchor: .bottom) } }
            }
            }
        }
        .navigationTitle(engine.mode.title)
        #if os(iOS)
        // the Study tab already says where you are; pushed drills keep a slim bar for Back
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(engine.mode == .main ? .hidden : .automatic, for: .navigationBar)
        #endif
        .onAppear { if engine.current == nil { engine.start() } }
    }
}

struct SessionBar: View {
    @ObservedObject var engine: StudyEngine
    @ObservedObject private var progress = ProgressStore.shared

    var body: some View {
        if Platform.isPhone { phoneBody } else { macBody }
    }

    /// iPhone: one plain line of text (not icons that look like buttons), sized to fit.
    private var phoneBody: some View {
        let lv = progress.levelEstimate()
        let pct = engine.sessionAnswered > 0
            ? "\(Int(Double(engine.sessionCorrect) / Double(engine.sessionAnswered) * 100))% right · " : ""
        return HStack(alignment: .firstTextBaseline) {
            Text("This session: \(engine.sessionAnswered) answered · \(pct)\(engine.sessionNew) new")
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text("\(progress.learnedCount) learned").foregroundStyle(.green)
            Text(lv.level).bold()
        }
        .font(.footnote)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var macBody: some View {
        let lv = progress.levelEstimate()
        return HStack(spacing: 22) {
            Label("\(engine.sessionAnswered)\(Platform.isPhone ? "" : " answered")", systemImage: "checklist")
            if engine.sessionAnswered > 0 {
                Label("\(Int(Double(engine.sessionCorrect) / Double(engine.sessionAnswered) * 100))%\(Platform.isPhone ? "" : " right")", systemImage: "target")
            }
            Label("\(engine.sessionNew) new", systemImage: "sparkles")
            Spacer()
            Label("\(progress.learnedCount)\(Platform.isPhone ? "" : " learned")", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            Text(lv.level).font(.headline).padding(.horizontal, 10).padding(.vertical, 3)
                .background(Capsule().fill(Color.accentColor.opacity(0.15)))
        }
        .font(.callout)
        .lineLimit(1)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Platform.isPhone ? 14 : 20).padding(.vertical, 10)
    }
}

// MARK: - Intro card

struct IntroCard: View {
    let word: Word
    let onDone: () -> Void
    @AppStorage("autoplay") private var autoplay = true
    @State private var showForms = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("NEW WORD").font(.caption.bold()).foregroundStyle(.orange)
                Text("#\(word.id) · \(word.level)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                FieldBadges(fields: word.fields)
            }
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Headword(word.lemma, size: 46)
                SpeakButton(text: word.lemma)
            }
            Text([word.posLabel, word.grammarNote].filter { !$0.isEmpty }.joined(separator: " · "))
                .foregroundStyle(.secondary)
            WordImageView(word: word, height: 220)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(word.glosses.enumerated()), id: \.offset) { i, g in
                    Text("\(i + 1). \(g)").font(.title3)
                }
            }
            if Platform.isPhone { gotIt }
            let ex = Content.shared.examples(for: word, limit: 2)
            if !ex.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(ex) { p in PhraseLine(phrase: p, highlight: word) }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(.quaternary.opacity(0.5)))
            }
            if !word.forms.isEmpty {
                DisclosureGroup("Forms (\(word.distinctForms.count))", isExpanded: $showForms) {
                    FormsTable(word: word).padding(.top, 6)
                }
            }
            if !Platform.isPhone { gotIt }
        }
        .onAppear {
            if autoplay { Speaker.shared.say(word.lemma) }
        }
    }
}

extension IntroCard {
    var gotIt: some View {
        HStack {
            Spacer()
            Button("Got it — test me") { onDone() }
                .keyboardShortcut(.return, modifiers: [])
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
    }
}

struct PhraseLine: View {
    let phrase: Phrase
    var highlight: Word? = nil
    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(phrase.cs).font(.body.weight(.medium))
                Text(phrase.en).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            SpeakButton(text: phrase.cs, small: true)
        }
    }
}

struct SpeakButton: View {
    let text: String
    var small = false
    var body: some View {
        Button { Speaker.shared.say(text) } label: {
            Image(systemName: "speaker.wave.2.fill").font(small ? .callout : .title2)
        }
        .buttonStyle(.borderless)
        .help("Play pronunciation")
    }
}

struct FieldBadges: View {
    let fields: [String]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(fields.prefix(3), id: \.self) { f in
                Label(Content.fieldNames[f] ?? f, systemImage: Content.fieldIcons[f] ?? "tag")
                    .font(.caption).padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.accentColor.opacity(0.12)))
            }
        }
    }
}

struct FormsTable: View {
    let word: Word
    var body: some View {
        let rows = word.forms.filter { !$0.tags.isEmpty }.prefix(40)
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, f in
                GridRow {
                    Text(f.tags).foregroundStyle(.secondary).font(.callout)
                    Text(f.form).font(.body.weight(.medium)).lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                }
            }
        }
    }
}

// MARK: - Multiple choice

struct ChoiceCard: View {
    let kind: String
    let prompt: String
    let promptSub: String?
    let speak: String?
    let audioOnly: Bool
    let choices: [Choice]
    let word: Word?
    let explain: String?
    let onAnswer: (Bool) -> Void
    let onNext: () -> Void

    @AppStorage("autoplay") private var autoplay = true
    @AppStorage("imagesAlways") private var imagesAlways = false
    @State private var picked: Choice?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(kindLabel).font(.caption.bold()).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                if prompt.count > 40 {
                    Text(prompt).font(.title2.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                } else {
                    Headword(prompt, size: 38)
                }
                if let speak { SpeakButton(text: speak) }
            }
            if let promptSub { Text(promptSub).foregroundStyle(.secondary) }
            if imagesAlways, let word, kind == "cs→en" { WordImageView(word: word, height: 140) }
            VStack(spacing: 10) {
                ForEach(Array(choices.enumerated()), id: \.element.id) { i, c in
                    Button { pick(c) } label: {
                        HStack {
                            Text("\(i + 1)").font(.caption.monospaced()).foregroundStyle(.secondary).frame(width: 18)
                            Text(c.text).font(.title3).multilineTextAlignment(.leading)
                            Spacer()
                            if picked != nil && c.correct { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                            if picked == c && !c.correct { Image(systemName: "xmark.circle.fill").foregroundStyle(.red) }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 10).fill(fill(c)))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
                    .disabled(picked != nil)
                }
            }
            if let picked {
                VStack(alignment: .leading, spacing: 8) {
                    Text(picked.correct ? "Správně! ✓" : "Not quite").font(.headline)
                        .foregroundStyle(picked.correct ? .green : .red)
                    if let explain { Text(explain).foregroundStyle(.secondary).textSelection(.enabled) }
                    HStack {
                        Spacer()
                        Button("Continue") { onNext() }
                            .keyboardShortcut(.return, modifiers: [])
                            .buttonStyle(.borderedProminent).controlSize(.large)
                    }
                    .id("continue")
                }
            }
        }
        .onAppear {
            if let speak, autoplay || audioOnly { Speaker.shared.say(speak) }
        }
    }

    private var kindLabel: String {
        switch kind {
        case "cs→en": return "WHAT DOES IT MEAN?"
        case "en→cs": return "PICK THE CZECH WORD"
        case "listen": return "LISTENING"
        case "form": return "PICK THE RIGHT FORM"
        case "phrase cs→en": return "PHRASE · WHAT DOES IT MEAN?"
        case "phrase en→cs": return "PHRASE · HOW DO YOU SAY IT?"
        case "register": return "FORMAL OR INFORMAL"
        default: return kind.uppercased()
        }
    }

    private func fill(_ c: Choice) -> Color {
        guard let picked else { return Color.cardBackground }
        if c.correct { return .green.opacity(0.18) }
        if c == picked { return .red.opacity(0.18) }
        return Color.cardBackground
    }

    private func pick(_ c: Choice) {
        guard picked == nil else { return }
        picked = c
        onAnswer(c.correct)
        // after answering, say the correct Czech aloud (for form gaps, the whole sentence)
        if kind == "en→cs" || kind == "phrase en→cs" || kind == "register" || kind == "form",
           let right = choices.first(where: \.correct) {
            Speaker.shared.say(kind == "form" ? (explain?.components(separatedBy: "\n").last ?? right.text) : right.text)
        }
    }
}

// MARK: - Classic flashcard

struct FlipCard: View {
    let word: Word
    let csFirst: Bool
    let onGrade: (ProgressStore.Grade) -> Void
    @State private var revealed = false

    var body: some View {
        VStack(spacing: 24) {
            Text("FLASHCARD").font(.caption.bold()).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 14) {
                Headword(csFirst ? word.lemma : word.gloss, size: 40, alignment: .center)
                Text(word.posLabel).foregroundStyle(.secondary)
                if revealed {
                    Divider()
                    if csFirst {
                        Text(word.glosses.joined(separator: "; ")).font(.title2).multilineTextAlignment(.center)
                    } else {
                        Headword(word.lemma, size: 36, alignment: .center)
                    }
                    if !word.grammarNote.isEmpty { Text(word.grammarNote).foregroundStyle(.secondary) }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 220)
            .padding(24)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary))
            .onTapGesture { reveal() }

            if revealed {
                HStack(spacing: 12) {
                    gradeButton("Again", .again, "1", .red)
                    gradeButton("Hard", .hard, "2", .orange)
                    gradeButton("Good", .good, "3", .blue)
                    gradeButton("Easy", .easy, "4", .green)
                }
            } else {
                Button("Show answer") { reveal() }
                    .keyboardShortcut(.space, modifiers: [])
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
        }
        .onAppear { if csFirst { Speaker.shared.say(word.lemma) } }
    }

    private func reveal() {
        revealed = true
        if !csFirst { Speaker.shared.say(word.lemma) }
    }

    private func gradeButton(_ title: String, _ g: ProgressStore.Grade, _ key: String, _ color: Color) -> some View {
        Button { onGrade(g) } label: {
            VStack { Text(title).font(.headline); Text(key).font(.caption).foregroundStyle(.secondary) }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
        }
        .tint(color)
        .buttonStyle(.bordered)
        .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: [])
    }
}

// MARK: - Word order (tap tiles, no typing)

struct OrderCard: View {
    let phrase: Phrase
    let tiles: [String]
    let onAnswer: (Bool) -> Void
    let onNext: () -> Void
    @State private var built: [Int] = []        // tile indices in the order the learner placed them
    @State private var result: Bool?
    @State private var insertAt: Int?           // drop marker position in `built` while dragging
    @State private var bankTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("BUILD THE SENTENCE").font(.caption.bold()).foregroundStyle(.secondary)
            Text(phrase.en.replacingOccurrences(of: #"\s*\((formal|informal)\)"#, with: "", options: .regularExpression))
                .font(.title2.weight(.medium))
            Text(Platform.isTouch
                 ? "Tap words to add them, or press and hold to drag. Drag placed words to reorder them, or back down to remove them."
                 : "Click or drag words into the sentence. Drag placed words to reorder them, or back down to remove them.")
                .font(.caption).foregroundStyle(.secondary)

            // the sentence being built
            FlowRow {
                ForEach(Array(built.enumerated()), id: \.element) { pos, i in
                    tile(tiles[i], filled: true) { remove(i) }
                        .overlay(alignment: .leading) { marker(visible: insertAt == pos).offset(x: -6) }
                        .dropDestination(for: String.self) { items, _ in place(items, at: pos) } isTargeted: { on in
                            if on { insertAt = pos } else if insertAt == pos { insertAt = nil }
                        }
                }
                marker(visible: insertAt == built.count && !built.isEmpty)
            }
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10)
                .strokeBorder(style: StrokeStyle(lineWidth: insertAt != nil ? 2 : 1, dash: [5]))
                .foregroundStyle(insertAt != nil ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.tertiary)))
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { items, _ in place(items, at: built.count) } isTargeted: { on in
                if on { if insertAt == nil { insertAt = built.count } } else { insertAt = nil }
            }

            // word bank
            FlowRow {
                ForEach(tiles.indices.filter { !built.contains($0) }, id: \.self) { i in
                    tile(tiles[i], filled: false) { if result == nil { built.append(i) } }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 10).fill(bankTargeted ? Color.accentColor.opacity(0.08) : .clear))
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { items, _ in
                guard result == nil, let i = items.first.flatMap(Int.init) else { return false }
                remove(i); return true
            } isTargeted: { bankTargeted = $0 }

            if let result {
                VStack(alignment: .leading, spacing: 6) {
                    Text(result ? "Správně! ✓" : "Not quite").font(.headline).foregroundStyle(result ? .green : .red)
                    HStack { Text(phrase.cs).font(.title3); SpeakButton(text: phrase.cs, small: true) }
                    if !result { Text("Czech word order is flexible — other orders can be fine, but this is the most natural one.").font(.caption).foregroundStyle(.secondary) }
                }
                HStack { Spacer(); Button("Continue") { onNext() }.keyboardShortcut(.return, modifiers: []).buttonStyle(.borderedProminent).controlSize(.large) }
                    .id("continue")
            } else {
                HStack {
                    Button("Clear") { built = [] }
                    Spacer()
                    Button("Check") { check() }
                        .keyboardShortcut(.return, modifiers: [])
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .disabled(built.count != tiles.count)
                }
            }
        }
    }

    /// Insert (or move) the dragged tile so it lands before position `pos`.
    private func place(_ items: [String], at pos: Int) -> Bool {
        insertAt = nil
        guard result == nil, let i = items.first.flatMap(Int.init), tiles.indices.contains(i) else { return false }
        var b = built, p = pos
        if let old = b.firstIndex(of: i) {
            b.remove(at: old)
            if old < p { p -= 1 }
        }
        b.insert(i, at: min(max(p, 0), b.count))
        withAnimation(.easeOut(duration: 0.15)) { built = b }
        return true
    }

    private func remove(_ i: Int) {
        guard result == nil else { return }
        withAnimation(.easeOut(duration: 0.15)) { built.removeAll { $0 == i } }
    }

    private func check() {
        let norm = { (s: String) in s.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        let answer = built.map { norm(tiles[$0]) }
        let target = phrase.cs.split(separator: " ").map { norm(String($0)) }
        let ok = answer == target
        result = ok
        onAnswer(ok)
        Speaker.shared.say(phrase.cs)
    }

    private func marker(visible: Bool) -> some View {
        RoundedRectangle(cornerRadius: 1.5).fill(Color.accentColor)
            .frame(width: 3, height: 30)
            .opacity(visible ? 1 : 0)
    }

    private func tileFace(_ text: String, filled: Bool) -> some View {
        Text(text).font(.title3).padding(.horizontal, 12).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(filled ? Color.accentColor.opacity(0.18) : Color.cardBackground))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
    }

    /// A tile you can click (to move it between bank and sentence) or drag.
    private func tile(_ text: String, filled: Bool, onClick: @escaping () -> Void) -> some View {
        let index = tiles.firstIndex(of: text) ?? 0
        return tileFace(text, filled: filled)
            .contentShape(Rectangle())
            .onTapGesture { onClick() }
            .draggable(String(index)) { tileFace(text, filled: true) }
            .disabled(result != nil)
    }
}

/// Simple wrapping layout for word tiles.
struct FlowRow: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
        return CGSize(width: width, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}
