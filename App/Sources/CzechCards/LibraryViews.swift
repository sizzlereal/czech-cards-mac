import SwiftUI

struct WordListView: View {
    @ObservedObject private var progress = ProgressStore.shared
    @State private var search = ""
    @State private var field = "all"
    @State private var status = "all"
    @State private var selected: Word.ID?
    private let content = Content.shared

    private var filtered: [Word] {
        let q = search.lowercased()
        return content.words.filter { w in
            (field == "all" || w.fields.contains(field)) &&
            (status == "all" || progress.status(w.id).rawValue == status) &&
            (q.isEmpty || w.lemma.lowercased().contains(q) || w.glosses.contains { $0.lowercased().contains(q) }
             || w.forms.contains { $0.form.lowercased() == q })
        }
    }

    var body: some View {
        let _ = progress.revision
        #if os(iOS)
        List {
            SwiftUI.Section {
                Picker("Field", selection: $field) {
                    Text("All fields").tag("all")
                    ForEach(Content.fields, id: \.self) { Text(Content.fieldNames[$0] ?? $0).tag($0) }
                }
                Picker("Status", selection: $status) {
                    Text("Any status").tag("all")
                    ForEach(WordStatus.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                }
            }
            SwiftUI.Section {
                ForEach(filtered.prefix(600)) { w in
                    NavigationLink(destination: WordDetail(word: w)) {
                        HStack {
                            Text("\(w.id)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(w.lemma).bold().lineLimit(1).minimumScaleFactor(0.6)
                                Text(w.gloss).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .opacity(FreeTier.allows(word: w.id) ? 1 : 0.45)
                            Spacer()
                            if !FreeTier.allows(word: w.id) { PlusBadge() } else {
                                let st = progress.status(w.id)
                                if st != .new { Text(st.rawValue).font(.caption).foregroundStyle(st.color) }
                            }
                        }
                    }
                }
            } footer: {
                if filtered.count > 600 { Text("Showing 600 of \(filtered.count). Search or filter to narrow it down.") }
            }
        }
        .searchable(text: $search, prompt: "Czech, English, or any form")
        .navigationTitle("Words (\(filtered.count))")
        #else
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Picker("Field", selection: $field) {
                        Text("All fields").tag("all")
                        ForEach(Content.fields, id: \.self) { Text(Content.fieldNames[$0] ?? $0).tag($0) }
                    }
                    Picker("Status", selection: $status) {
                        Text("Any status").tag("all")
                        ForEach(WordStatus.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                    }
                }
                .labelsHidden().padding(10)
                Table(filtered, selection: $selected) {
                    TableColumn("#") { Text("\($0.id)").monospacedDigit().foregroundStyle(.secondary) }.width(48)
                    TableColumn("Czech") { Text($0.lemma).bold().opacity(FreeTier.allows(word: $0.id) ? 1 : 0.45) }
                    TableColumn("English") { Text($0.gloss).opacity(FreeTier.allows(word: $0.id) ? 1 : 0.45) }
                    TableColumn("Level") { Text($0.level) }.width(40)
                    TableColumn("Status") { w in
                        if FreeTier.allows(word: w.id) {
                            let s = progress.status(w.id)
                            Text(s.rawValue).foregroundStyle(s.color)
                        } else {
                            Label("Plus", systemImage: "lock.fill").foregroundStyle(.secondary)
                        }
                    }.width(70)
                }
            }
            .frame(minWidth: 460)
            Group {
                if let id = selected { WordDetail(word: content.word(id)) }
                else { ContentUnavailableView("Select a word", systemImage: "character.book.closed") }
            }
            .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)
        }
        .searchable(text: $search, prompt: "Czech, English, or any inflected form")
        .onAppear {   // used for testing: open a given word
            if let l = ProcessInfo.processInfo.environment["CZECH_SELECT"] { selected = content.words.first { $0.lemma == l }?.id }
        }
        .navigationTitle("Words (\(filtered.count))")
        #endif
    }
}

struct WordDetail: View {
    let word: Word
    @ObservedObject private var progress = ProgressStore.shared

    var body: some View {
        let s = progress.state(word.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !FreeTier.allows(word: word.id) { PlusBanner(text: "This word is part of Czech Cards Plus. The free version teaches the 2,000 most common words and every Government and Job search word.") }
                HStack(alignment: .firstTextBaseline) {
                    Headword(word.lemma, size: 36)
                    SpeakButton(text: word.lemma)
                    Spacer(minLength: 0)
                }
                (Text(s.status.rawValue).foregroundColor(s.status.color).bold()
                 + Text(" · " + [word.posLabel, word.grammarNote, "#\(word.id)", word.level, word.category].filter { !$0.isEmpty }.joined(separator: " · ")))
                    .foregroundStyle(.secondary)
                FieldBadges(fields: word.fields)
                WordImageView(word: word, height: 180)
                ForEach(Array(word.glosses.enumerated()), id: \.offset) { i, g in Text("\(i + 1). \(g)") }
                if s.reps > 0 {
                    Text("Answered \(s.correct) right / \(s.wrong) wrong · cs→en \(s.correctCsEn) · en→cs \(s.correctEnCs) · correct on \(s.correctDays.count) day(s)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                let ex = Content.shared.examples(for: word, limit: 5)
                if !ex.isEmpty {
                    Text("Examples").font(.headline)
                    ForEach(ex) { PhraseLine(phrase: $0) }
                }
                if !word.forms.isEmpty {
                    Text("Forms").font(.headline)
                    FormsTable(word: word)
                }
            }
            .padding(20)
        }
    }
}

struct PhraseListView: View {
    @State private var field = "all"
    @State private var level = "all"
    @State private var search = ""
    private let content = Content.shared

    var body: some View {
        let q = search.lowercased()
        let list = content.phrases.filter { p in
            (field == "all" ? p.source == "curated" || !q.isEmpty : p.field == field) &&
            (level == "all" || p.level == level) &&
            (q.isEmpty || p.cs.lowercased().contains(q) || p.en.lowercased().contains(q))
        }.prefix(1500)
        VStack(spacing: 0) {
            HStack {
                Picker("Field", selection: $field) {
                    Text("Curated (all fields)").tag("all")
                    Text("Everyday (general)").tag("general")
                    ForEach(Content.fields, id: \.self) { Text(Content.fieldNames[$0] ?? $0).tag($0) }
                }
                Picker("Level", selection: $level) {
                    Text("All levels").tag("all")
                    ForEach(Content.levels, id: \.self) { Text($0).tag($0) }
                }
            }
            .labelsHidden().padding(10)
            List(Array(list)) { p in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.cs).font(.body.weight(.medium)).textSelection(.enabled)
                        Text(p.en).foregroundStyle(.secondary)
                    }
                    .opacity(FreeTier.allows(phrase: p) ? 1 : 0.45)
                    Spacer()
                    if !FreeTier.allows(phrase: p) { PlusBadge() }
                    Text([p.register == "neutral" ? nil : p.register, p.level].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    SpeakButton(text: p.cs, small: true)
                }
                .padding(.vertical, 3)
            }
        }
        .searchable(text: $search, prompt: "Search phrases")
        .navigationTitle("Phrase book")
    }
}

struct SettingsView: View {
    @AppStorage("autoplay") private var autoplay = true
    @AppStorage("imagesAlways") private var imagesAlways = false
    @AppStorage("maxInFlight") private var maxInFlight = 8
    @AppStorage("phraseShareMax") private var phraseShareMax = 0.45
    @State private var confirmReset = false

    var body: some View {
        Form {
            #if os(iOS)
            ListTitleRow(text: "Settings")
            #endif
            PlusSettingsRow()
            Toggle("Speak Czech automatically", isOn: $autoplay)
            Toggle("Show photos on review cards too (not just the first time)", isOn: $imagesAlways)
            Stepper("New words in progress at once: \(maxInFlight)", value: $maxInFlight, in: 3...20)
            VStack(alignment: .leading) {
                Text("Maximum share of phrases in Study: \(Int(phraseShareMax * 100)) %")
                Slider(value: $phraseShareMax, in: 0.1...0.8)
                Text("Phrases start at 10 % and grow toward this as your vocabulary grows.").font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("Voice", value: "Zuzana (Czech)")
            #if os(macOS)
            LabeledContent("Progress file", value: "~/Library/Application Support/CzechCards/progress.sqlite")
            #endif
            VStack(alignment: .leading, spacing: 4) {
                Text("Word data").font(.headline)
                Text("Word ranking: Czech National Corpus, SYN2015 frequency list (ČNK, CC BY-NC-SA). Meanings and forms: English Wiktionary (CC BY-SA). Example sentences: Tatoeba (CC BY 2.0 FR). Photos: Wikipedia.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Reset all progress…", role: .destructive) { confirmReset = true }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .confirmationDialog("Erase all progress, statistics and placement results?", isPresented: $confirmReset) {
            Button("Erase everything", role: .destructive) { ProgressStore.shared.resetAll() }
        }
    }
}
