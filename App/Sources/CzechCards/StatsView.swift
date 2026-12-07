import SwiftUI
import Charts

struct StatsView: View {
    @ObservedObject private var progress = ProgressStore.shared
    private let content = Content.shared

    var body: some View {
        let _ = progress.revision
        let reviews = progress.reviews()
        let lv = progress.levelEstimate()
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if Platform.isTouch { Text("Statistics").font(.largeTitle.bold()) }
                levelCard(lv)
                statusTiles
                Section(title: "Your fields") { fieldTable }
                Section(title: "Activity — last 30 days") { activityChart(reviews) }
                ResponsiveStack {
                    Section(title: "By level band") { breakdown(groups: Content.levels.map { lv in (lv, content.words.filter { $0.level == lv }.map(\.id)) }) }
                    Section(title: "By part of speech") {
                        breakdown(groups: ["noun", "verb", "adj", "adv", "pron", "prep", "conj", "num"].map { p in
                            (Content.posNames[p] ?? p, content.wordsByPos[p] ?? [])
                        })
                    }
                }
                Section(title: "By topic") {
                    let cats = Dictionary(grouping: content.words, by: \.category)
                        .map { ($0.key, $0.value.map(\.id)) }.sorted { $0.1.count > $1.1.count }
                    breakdown(groups: cats)
                }
                ResponsiveStack {
                    Section(title: "Accuracy by exercise") { accuracyTable(reviews) }
                    Section(title: "Phrases by level") { phraseTable }
                }
                Section(title: "Hardest words") { hardest }
                Text("Word ranking: \(content.sourceNote).").font(.caption).foregroundStyle(.secondary)
            }
            .padding(Platform.isPhone ? 16 : 28)
        }
        .navigationTitle("Statistics")
        .scrollingTitle()
    }

    // MARK: pieces

    private func levelCard(_ lv: (level: String, vocabLevel: String, next: String?, progress: Double, phraseLevel: String)) -> some View {
        ResponsiveStack(spacing: 20) {
            VStack {
                Text(lv.level).font(.system(size: 56, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                Text("estimated level").font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: Platform.isPhone ? nil : 150)
            .frame(maxWidth: Platform.isPhone ? .infinity : nil)
            VStack(alignment: .leading, spacing: 10) {
                Text("Vocabulary: **\(lv.vocabLevel)** · Phrases: **\(lv.phraseLevel)**")
                if let next = lv.next {
                    ProgressView(value: lv.progress) { Text("Progress to \(next)") }
                }
                Text("Effective vocabulary: \(Int(progress.effectiveVocabulary)) words (learned count fully, familiar ½, learning ⅙). Phrases at a level count once you've answered 15+ of them with 75 %+ accuracy.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.accentColor.opacity(0.08)))
    }

    private var statusTiles: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Platform.isPhone ? 150 : 180), spacing: 14)], spacing: 14) {
            ForEach(WordStatus.allCases.reversed(), id: \.self) { s in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(progress.count(s))").font(.system(size: 30, weight: .semibold, design: .rounded))
                    Text(s.rawValue).foregroundStyle(s.color)
                    Text(statusHelp(s)).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.cardBackground))
            }
        }
    }

    private func statusHelp(_ s: WordStatus) -> String {
        switch s {
        case .learned: return "both directions, 3+ right, over 7+ days"
        case .familiar: return "2+ right, or known from placement"
        case .learning: return "seen, still shaky"
        case .new: return "not met yet"
        }
    }

    @ViewBuilder private var fieldTable: some View {
        if Platform.isPhone {
            VStack(alignment: .leading, spacing: 14) {
                (Text("learned").foregroundColor(.green) + Text(" + ") + Text("familiar").foregroundColor(.blue) + Text(" / words in field"))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(Content.fields, id: \.self) { f in
                    let ids = content.words.filter { $0.fields.contains(f) }.map(\.id)
                    let learned = progress.count(.learned, in: ids), fam = progress.count(.familiar, in: ids)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Label(Content.fieldNames[f] ?? f, systemImage: Content.fieldIcons[f] ?? "tag")
                                .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                            Spacer(minLength: 8)
                            Text("\(learned) + \(fam) / \(ids.count)")
                                .font(.callout.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                        }
                        StackedBar(learned: learned, familiar: fam, total: max(ids.count, 1)).frame(height: 10)
                    }
                }
            }
        } else {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            ForEach(Content.fields, id: \.self) { f in
                let ids = content.words.filter { $0.fields.contains(f) }.map(\.id)
                let learned = progress.count(.learned, in: ids), fam = progress.count(.familiar, in: ids)
                GridRow {
                    Label(Content.fieldNames[f] ?? f, systemImage: Content.fieldIcons[f] ?? "tag").frame(width: Platform.isPhone ? 118 : 140, alignment: .leading)
                    StackedBar(learned: learned, familiar: fam, total: max(ids.count, 1)).frame(height: 12)
                    Text("\(learned) learned · \(fam) familiar / \(ids.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        }
    }

    @ViewBuilder private func breakdown(groups: [(String, [Int])]) -> some View {
        if Platform.isPhone {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(groups, id: \.0) { name, ids in
                    let learned = progress.count(.learned, in: ids), fam = progress.count(.familiar, in: ids)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(name)
                            Spacer()
                            Text("\(learned)/\(ids.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        StackedBar(learned: learned, familiar: fam, total: max(ids.count, 1)).frame(height: 8)
                    }
                }
            }
        } else {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            ForEach(groups, id: \.0) { name, ids in
                let learned = progress.count(.learned, in: ids), fam = progress.count(.familiar, in: ids)
                GridRow {
                    Text(name).frame(minWidth: 110, alignment: .leading)
                    StackedBar(learned: learned, familiar: fam, total: max(ids.count, 1)).frame(height: 10)
                    Text("\(learned)/\(ids.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        }
    }

    private func activityChart(_ reviews: [ReviewEntry]) -> some View {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -29, to: cal.startOfDay(for: Date()))!
        let byDay = Dictionary(grouping: reviews.filter { $0.ts >= start }) { cal.startOfDay(for: $0.ts) }
        let days = (0..<30).map { cal.date(byAdding: .day, value: $0, to: start)! }
        let streak: Int = {
            var n = 0, d = cal.startOfDay(for: Date())
            if byDay[d] == nil { d = cal.date(byAdding: .day, value: -1, to: d)! }
            while byDay[d] != nil { n += 1; d = cal.date(byAdding: .day, value: -1, to: d)! }
            return n
        }()
        let minutes = reviews.reduce(0) { $0 + min($1.ms, 60_000) } / 60_000
        return VStack(alignment: .leading, spacing: 8) {
            Text("Streak: **\(streak) day\(streak == 1 ? "" : "s")** · Total answers: **\(reviews.count)** · Study time: **\(minutes) min**")
            Chart {
                ForEach(days, id: \.self) { d in
                    let rs = byDay[d] ?? []
                    BarMark(x: .value("Day", d, unit: .day), y: .value("Answers", rs.filter(\.correct).count))
                        .foregroundStyle(by: .value("Result", "Right"))
                    BarMark(x: .value("Day", d, unit: .day), y: .value("Answers", rs.filter { !$0.correct }.count))
                        .foregroundStyle(by: .value("Result", "Wrong"))
                }
            }
            .chartForegroundStyleScale(["Right": Color.green.opacity(0.7), "Wrong": Color.red.opacity(0.6)])
            .frame(height: 160)
        }
    }

    private func accuracyTable(_ reviews: [ReviewEntry]) -> some View {
        let groups = Dictionary(grouping: reviews.filter { $0.exercise != "intro" }, by: \.exercise)
            .map { ($0.key, $0.value.count, $0.value.filter(\.correct).count) }.sorted { $0.1 > $1.1 }
        return Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
            if groups.isEmpty { Text("No answers yet").foregroundStyle(.secondary) }
            ForEach(groups, id: \.0) { name, n, c in
                GridRow {
                    Text(name)
                    Text("\(Int(Double(c) / Double(max(n, 1)) * 100))%").monospacedDigit()
                    Text("\(n) answers").foregroundStyle(.secondary).font(.caption)
                }
            }
        }
    }

    private var phraseTable: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
            ForEach(Content.levels, id: \.self) { lv in
                let ids = content.phrases.filter { $0.level == lv }.map(\.id)
                let tried = ids.compactMap { progress.phraseStats[$0] }
                let c = tried.reduce(0) { $0 + $1.correct }, w = tried.reduce(0) { $0 + $1.wrong }
                GridRow {
                    Text(lv).bold()
                    Text("\(tried.count) practised").monospacedDigit()
                    Text(c + w > 0 ? "\(Int(Double(c) / Double(c + w) * 100))% right" : "—").foregroundStyle(.secondary)
                }
            }
        }
    }

    private var hardest: some View {
        let worst = progress.states.filter { $0.value.wrong > 0 }
            .sorted { ($0.value.wrong - $0.value.correct / 2) > ($1.value.wrong - $1.value.correct / 2) }.prefix(12)
        return FlowRow {
            if worst.isEmpty { Text("Nothing yet").foregroundStyle(.secondary) }
            ForEach(Array(worst), id: \.key) { id, s in
                let w = content.word(id)
                Text("\(w.lemma) · \(w.gloss)  ✗\(s.wrong)")
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(.red.opacity(0.1)))
            }
        }
    }
}

struct Section<C: View>: View {
    let title: String
    @ViewBuilder let content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold())
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct StackedBar: View {
    let learned: Int, familiar: Int, total: Int
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                Rectangle().fill(.green).frame(width: g.size.width * CGFloat(learned) / CGFloat(total))
                Rectangle().fill(.blue.opacity(0.6)).frame(width: g.size.width * CGFloat(familiar) / CGFloat(total))
                Rectangle().fill(.quaternary)
            }
            .clipShape(Capsule())
        }
        .frame(minWidth: Platform.isPhone ? 40 : 120)
    }
}
