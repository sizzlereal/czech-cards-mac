import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct CzechCardsApp: App {
    #if os(macOS)
    init() {
        // started from a bare executable (swift run), become a regular foreground app
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Czech Cards") {
            RootView()
                .frame(minWidth: 980, minHeight: 680)
                .onAppear { NSApplication.shared.activate(ignoringOtherApps: true) }
        }
        .windowToolbarStyle(.unified)
        Settings { SettingsView().frame(width: 460) }
    }
    #else
    var body: some Scene {
        WindowGroup { PhoneRootView() }
    }
    #endif
}

enum Screen: Hashable {
    case study, weak, phrases, field(String), placement, words, phraseList, stats, settings
}

struct RootView: View {
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var store = Store.shared
    @State private var screen: Screen?

    var body: some View {
        NavigationSplitView {
            List(selection: $screen) {
                SwiftUI.Section("Learn") {
                    Label("Study", systemImage: "rectangle.on.rectangle.angled").tag(Screen.study)
                    Label("Phrases", systemImage: "text.bubble").tag(Screen.phrases)
                    Label("Weak words", systemImage: "bandage").tag(Screen.weak)
                    Label("Placement test", systemImage: "gauge.with.dots.needle.67percent").tag(Screen.placement)
                }
                SwiftUI.Section("Field drills") {
                    ForEach(Content.fields, id: \.self) { f in
                        HStack {
                            Label(Content.fieldNames[f] ?? f, systemImage: Content.fieldIcons[f] ?? "tag")
                                .opacity(FreeTier.allows(field: f) ? 1 : 0.45)
                            if !FreeTier.allows(field: f) { Spacer(); Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary) }
                        }
                        .tag(Screen.field(f))
                    }
                }
                SwiftUI.Section("Library") {
                    Label("Words", systemImage: "character.book.closed").tag(Screen.words)
                    Label("Phrase book", systemImage: "book").tag(Screen.phraseList)
                    Label("Statistics", systemImage: "chart.bar.xaxis").tag(Screen.stats)
                    Label("Settings", systemImage: "gearshape").tag(Screen.settings)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
            .safeAreaInset(edge: .bottom) { sidebarFooter }
        } detail: {
            switch screen {
            case nil: Color.clear
            case .study: StudyView(mode: .main).id("main")
            case .phrases: StudyView(mode: .phrases).id("phrases")
            case .weak: StudyView(mode: .weak).id("weak-\(progress.states.count)")
            case .field(let f): StudyView(mode: .field(f)).id("field-\(f)")
            case .placement: PlacementView()
            case .words: WordListView()
            case .phraseList: PhraseListView()
            case .stats: StatsView()
            case .settings: SettingsView()
            }
        }
        .onAppear {
            // first launch: suggest the placement test
            screen = progress.states.isEmpty && progress.placementRank == nil ? .placement : .study
            if let n = ProcessInfo.processInfo.environment["CZECH_SELFTEST"].flatMap(Int.init) {
                StudyEngine(mode: .main).selfTest(n)
                if let f = ProcessInfo.processInfo.environment["CZECH_SELFTEST_FIELD"] { StudyEngine(mode: .field(f)).selfTest(n / 2) }
                exit(0)
            }
            switch ProcessInfo.processInfo.environment["CZECH_SCREEN"] {   // used for testing
            case "study": screen = .study
            case "stats": screen = .stats
            case "words": screen = .words
            case "phrases": screen = .phraseList
            case "legal": screen = .field("legal")
            default: break
            }
        }
    }

    private var sidebarFooter: some View {
        let lv = progress.levelEstimate()
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(lv.level).font(.title2.bold())
                Spacer()
                Text("\(progress.learnedCount) learned").font(.caption).foregroundStyle(.green)
            }
            if let next = lv.next { ProgressView(value: lv.progress) { Text("to \(next)").font(.caption2) } }
        }
        .padding(14)
    }
}
