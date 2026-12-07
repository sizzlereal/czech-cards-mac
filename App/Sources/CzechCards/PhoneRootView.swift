#if os(iOS)
import SwiftUI

/// iPhone layout: tabs instead of the Mac sidebar.
struct PhoneRootView: View {
    @State private var tab = 0
    @State private var showPlacement = false
    @ObservedObject private var progress = ProgressStore.shared
    @ObservedObject private var store = Store.shared

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                StudyView(mode: .main)
            }
            .tabItem { Label("Study", systemImage: "rectangle.on.rectangle.angled") }
            .tag(0)

            NavigationStack {
                List {
                    ListTitleRow(text: "Practice")
                    SwiftUI.Section("Learn") {
                        NavigationLink(destination: StudyView(mode: .phrases)) {
                            Label("Phrases", systemImage: "text.bubble")
                        }
                        NavigationLink(destination: StudyView(mode: .weak)) {
                            Label("Weak words", systemImage: "bandage")
                        }
                        NavigationLink(destination: PlacementView()) {
                            Label("Placement test", systemImage: "gauge.with.dots.needle.67percent")
                        }
                    }
                    SwiftUI.Section("Field drills") {
                        ForEach(Content.fields, id: \.self) { f in
                            NavigationLink(destination: StudyView(mode: .field(f))) {
                                HStack {
                                    Label(Content.fieldNames[f] ?? f, systemImage: Content.fieldIcons[f] ?? "tag")
                                        .opacity(FreeTier.allows(field: f) ? 1 : 0.45)
                                    if !FreeTier.allows(field: f) { Spacer(); PlusBadge() }
                                }
                            }
                        }
                    }
                }
                .navigationTitle("Practice")
                .scrollingTitle()
                .navigationDestination(isPresented: $showPlacement) { PlacementView() }
            }
            .tabItem { Label("Practice", systemImage: "list.bullet.rectangle") }
            .tag(1)

            NavigationStack {
                List {
                    ListTitleRow(text: "Library")
                    NavigationLink(destination: WordListView()) {
                        Label("Words", systemImage: "character.book.closed")
                    }
                    NavigationLink(destination: PhraseListView()) {
                        Label("Phrase book", systemImage: "book")
                    }
                }
                .navigationTitle("Library")
                .scrollingTitle()
            }
            .tabItem { Label("Library", systemImage: "character.book.closed") }
            .tag(2)

            NavigationStack {
                StatsView()
            }
            .tabItem { Label("Stats", systemImage: "chart.bar.xaxis") }
            .tag(3)

            NavigationStack {
                SettingsView().scrollingTitle()
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(4)
        }
        .onAppear {
            // first launch: open the placement test
            if progress.states.isEmpty && progress.placementRank == nil {
                tab = 1
                showPlacement = true
            }
            // used for testing
            let env = ProcessInfo.processInfo.environment
            if let n = env["CZECH_SELFTEST"].flatMap(Int.init) { StudyEngine(mode: .main).selfTest(n) }
            if let t = env["CZECH_TAB"].flatMap(Int.init) { tab = t; showPlacement = false }
        }
    }
}
#endif
