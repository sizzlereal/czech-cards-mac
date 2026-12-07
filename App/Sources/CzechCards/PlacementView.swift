import SwiftUI

/// Adaptive placement test: climbs through frequency bands with multiple-choice
/// questions (plus an "I don't know" option, so guessing isn't rewarded) and stops
/// at the first band you can't handle. Words below that point are marked familiar
/// and get verified later in normal study.
struct PlacementView: View {
    @ObservedObject private var progress = ProgressStore.shared
    private let content = Content.shared
    private static let bands = [100, 250, 500, 800, 1200, 1800, 2500, 3500, 5000, 7000, 10000]
    private static let perBand = 5

    @State private var bandIndex = 0
    @State private var asked = 0
    @State private var right = 0
    @State private var question: (Word, [Choice])?
    @State private var finished: Int?
    @State private var started = false
    @State private var usedIDs = Set<Int>()

    var body: some View {
        ScrollView {
        VStack(spacing: 24) {
            if let rank = finished {
                resultView(rank)
            } else if !started {
                intro
            } else if let (word, choices) = question {
                questionView(word, choices)
            }
        }
        .frame(maxWidth: 640)
        .padding(Platform.isPhone ? 20 : 40)
        .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle("Placement test")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var intro: some View {
        VStack(spacing: 18) {
            Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 54)).foregroundStyle(.tint)
            Text("Find your starting point").font(.title.bold()).multilineTextAlignment(.center)
            Text("About 5 minutes. Pick the meaning of each Czech word — choose “I don't know” rather than guessing. Words below your level will be marked familiar and checked later in normal study.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            if let r = progress.placementRank {
                Text("Last result: you knew roughly the top \(r) words.").font(.callout)
            }
            Button("Start test") { started = true; nextQuestion() }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.return, modifiers: [])
        }
    }

    private func questionView(_ w: Word, _ choices: [Choice]) -> some View {
        let lo = bandIndex == 0 ? 1 : Self.bands[bandIndex - 1]
        return VStack(spacing: 20) {
            ProgressView(value: Double(bandIndex), total: Double(Self.bands.count)) {
                Text("Words \(lo)–\(Self.bands[bandIndex])").font(.caption)
            }
            HStack(alignment: .firstTextBaseline) {
                Headword(w.lemma, size: 44)
                SpeakButton(text: w.lemma)
            }
            Text(w.posLabel).foregroundStyle(.secondary)
            ForEach(Array(choices.enumerated()), id: \.element.id) { i, c in
                Button { answer(c) } label: {
                    HStack {
                        Text("\(i + 1)").font(.caption.monospaced()).foregroundStyle(.secondary)
                        Text(c.text).font(.title3)
                        Spacer()
                    }
                    .padding(12).frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.cardBackground))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
            }
        }
    }

    private func resultView(_ rank: Int) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "flag.checkered").font(.system(size: 48)).foregroundStyle(.tint)
            Text(rank == 0 ? "Starting from the beginning" : "You know roughly the top \(rank) words")
                .font(.title.bold())
            Text(rank == 0 ? "Study will start with the most common words."
                 : "These are marked familiar. They'll come back now and then to be confirmed, and new study starts after them.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Text("Estimated level: \(progress.levelEstimate().level)").font(.title3)
            Button("Retake") { reset() }
        }
    }

    private func reset() {
        bandIndex = 0; asked = 0; right = 0; finished = nil; started = false; usedIDs = []
    }

    private func nextQuestion() {
        let lo = bandIndex == 0 ? 1 : Self.bands[bandIndex - 1] + 1
        let hi = Self.bands[bandIndex]
        let cands = (lo...hi).filter { id in
            let w = content.word(id)
            return !usedIDs.contains(id) && ["noun", "verb", "adj", "adv"].contains(w.pos)
        }
        guard let id = cands.randomElement() else { finish(); return }
        usedIDs.insert(id)
        let w = content.word(id)
        let distract = (content.wordsByPos[w.pos] ?? []).filter { abs($0 - id) < 600 && $0 != id }.shuffled()
            .map { content.word($0) }.filter { $0.gloss.lowercased() != w.gloss.lowercased() }
        var seen = Set([w.gloss.lowercased()]), ds: [Word] = []
        for d in distract where !seen.contains(d.gloss.lowercased()) { seen.insert(d.gloss.lowercased()); ds.append(d); if ds.count == 3 { break } }
        let choices = ([Choice(text: w.gloss, sub: nil, correct: true)] + ds.map { Choice(text: $0.gloss, sub: nil, correct: false) }).shuffled()
            + [Choice(text: "I don't know", sub: nil, correct: false)]
        question = (w, choices)
    }

    private func answer(_ c: Choice) {
        asked += 1
        if c.correct { right += 1 }
        if asked == Self.perBand {
            if right >= 4 {   // passed this band (≥ 80 %)
                bandIndex += 1; asked = 0; right = 0
                if bandIndex == Self.bands.count { finish(); return }
            } else { finish(); return }
        }
        nextQuestion()
    }

    private func finish() {
        let rank = bandIndex == 0 ? 0 : Self.bands[bandIndex - 1]
        progress.applyPlacement(knownUpTo: rank)
        finished = rank
    }
}
