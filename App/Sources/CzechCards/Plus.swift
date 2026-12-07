import SwiftUI
import StoreKit

/// What the free version includes: the 2,000 most common words (every A1 and A2 word
/// and the start of B1), every word, phrase and drill in the free fields (Government and
/// Job search), and the phrases built only from free words. Everything else is shown
/// greyed out with a lock, and opens the Czech Cards Plus offer.
enum FreeTier {
    static let wordLimit = 2000
    static let freeFields: Set<String> = ["government", "jobs"]
    /// Words beyond the limit that are free because they belong to a free field.
    static let freeFieldWords: Set<Int> = Set(Content.shared.words
        .filter { $0.id > wordLimit && !freeFields.isDisjoint(with: $0.fields) }.map(\.id))

    @MainActor static var isPlus: Bool { Store.shared.isPlus }
    static func isFree(word id: Int) -> Bool { id <= wordLimit || freeFieldWords.contains(id) }
    @MainActor static func allows(word id: Int) -> Bool { isPlus || isFree(word: id) }
    @MainActor static func allows(phrase p: Phrase) -> Bool {
        isPlus || p.maxRank <= wordLimit || freeFields.contains(p.field)
    }
    /// Field drills are part of Plus, except the free fields.
    @MainActor static func allows(field: String) -> Bool { isPlus || freeFields.contains(field) }
}

/// Czech Cards Plus: one auto-renewing monthly subscription (StoreKit 2).
@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    static let productID = "czechcards.plus.monthly"
    static let privacyURL = URL(string: "https://www.eurodigitalpartners.com/privacy/")!
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let pageURL = URL(string: "https://www.eurodigitalpartners.com/apps/czechcards/")!

    @Published private(set) var product: Product?
    @Published private(set) var isPlus = false
    /// True once StoreKit has answered; false while loading or when this copy can't sell
    /// (the free Mac download from GitHub is not an App Store app).
    @Published private(set) var storeAvailable = false
    @Published private(set) var loaded = false

    private var updates: Task<Void, Never>?

    private init() {
        #if DEBUG
        // CZECH_PLUS=1 / 0 forces the state for testing and screenshots (debug builds only).
        switch ProcessInfo.processInfo.environment["CZECH_PLUS"] {
        case "1": isPlus = true; loaded = true; return
        case "0": loaded = true; return
        default: break
        }
        #endif
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
        Task { await load() }
    }

    func load() async {
        // A copy not installed from the App Store (the free GitHub download) may never get
        // an answer, so give up after 10 seconds and show the "App Store version" note.
        let found: Product? = await withTaskGroup(of: Product?.self) { group in
            group.addTask { try? await Product.products(for: [Self.productID]).first }
            group.addTask { try? await Task.sleep(for: .seconds(10)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        if let found {
            product = found
            storeAvailable = true
        }
        loaded = true
        await refresh()
    }

    func refresh() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil else { continue }
            if let exp = t.expirationDate, exp < .now { continue }
            active = true
        }
        if isPlus != active { isPlus = active }
    }

    func restore() async {
        try? await AppStore.sync()
        await refresh()
    }
}

// MARK: - Offer

/// The Czech Cards Plus offer. Uses Apple's subscription view, which shows the price,
/// renewal terms and Restore button; adds what Plus includes above it.
struct PaywallView: View {
    /// Shown in place of a locked screen rather than as a sheet.
    var inline = false
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if store.isPlus {
                VStack(spacing: 16) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 48)).foregroundStyle(.green)
                    Text("You have Czech Cards Plus").font(.title2.bold())
                    Text("All 10,000 words, every field drill and each month's new word list are unlocked.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
                }
                .padding(32)
            } else if store.storeAvailable {
                SubscriptionStoreView(productIDs: [Store.productID]) { marketing }
                    .storeButton(.visible, for: .restorePurchases)
                    .subscriptionStorePolicyDestination(url: Store.termsURL, for: .termsOfService)
                    .subscriptionStorePolicyDestination(url: Store.privacyURL, for: .privacyPolicy)
            } else {
                ScrollView {
                    VStack(spacing: 20) {
                        marketing
                        if store.loaded {
                            Text("Czech Cards Plus is sold in the App Store version of Czech Cards, for iPhone, iPad and Mac.")
                                .multilineTextAlignment(.center).foregroundStyle(.secondary)
                            Link("About Czech Cards", destination: Store.pageURL)
                        } else {
                            ProgressView()
                        }
                    }
                    .padding(28)
                }
            }
        }
        #if os(macOS)
        .frame(width: inline ? nil : 480, height: inline ? nil : 620)
        .frame(maxWidth: inline ? 560 : nil)
        .overlay(alignment: .topTrailing) {
            if !inline { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).padding(12) }
        }
        #endif
    }

    private var marketing: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Czech Cards Plus").font(.largeTitle.bold()).frame(maxWidth: .infinity)
            Text("Free: the 2,000 most common words, including every A1 and A2 word, plus the Government and Job search drills. Plus unlocks the rest.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center)
            feature("character.book.closed", "All 10,000 words", "Up to C2, with their phrases and example sentences.")
            feature("briefcase", "Every field drill", "Legal, Business, Technology, Medicine, Film and Tennis, on top of the free Government and Job search.")
            feature("calendar.badge.plus", "New word lists every month", "Downloaded into the app as they come out.")
            feature("laptopcomputer.and.iphone", "iPhone, iPad and Mac", "One subscription for all your devices.")
        }
        .padding(.horizontal, 8)
    }

    private func feature(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(.tint).frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Locked items

/// Small "Plus" lock shown beside greyed-out words, phrases and field drills.
struct PlusBadge: View {
    var body: some View {
        Label("Plus", systemImage: "lock.fill")
            .font(.caption2.bold())
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
            .foregroundStyle(Color.accentColor)
    }
}

/// Tap target for something locked: greys its content and opens the offer.
struct LockedRow<C: View>: View {
    @State private var showOffer = false
    @ViewBuilder let content: C
    var body: some View {
        Button { showOffer = true } label: {
            HStack {
                content.opacity(0.45)
                Spacer(minLength: 6)
                PlusBadge()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showOffer) { PaywallView() }
    }
}

/// Banner on a locked word or screen; opens the offer.
struct PlusBanner: View {
    let text: String
    @State private var showOffer = false
    var body: some View {
        Button { showOffer = true } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.fill").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(text).foregroundStyle(.primary).multilineTextAlignment(.leading)
                    Text("See Czech Cards Plus").font(.callout.bold()).foregroundStyle(.tint)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.1)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showOffer) { PaywallView() }
    }
}

/// Settings: subscription status, the offer, and Restore.
struct PlusSettingsRow: View {
    @ObservedObject private var store = Store.shared
    @State private var showOffer = false
    #if os(iOS)
    @State private var showManage = false
    #endif
    var body: some View {
        LabeledContent("Czech Cards Plus") {
            if store.isPlus {
                Button("Manage") {
                    #if os(iOS)
                    showManage = true
                    #else
                    NSWorkspace.shared.open(URL(string: "https://apps.apple.com/account/subscriptions")!)
                    #endif
                }
            } else {
                Button("See offer") { showOffer = true }
            }
        }
        .sheet(isPresented: $showOffer) { PaywallView() }
        #if os(iOS)
        .manageSubscriptionsSheet(isPresented: $showManage)
        #endif
        if !store.isPlus && store.storeAvailable {
            Button("Restore purchases") { Task { await store.restore() } }
        }
    }
}
