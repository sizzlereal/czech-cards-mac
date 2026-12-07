import Foundation
import AVFoundation
import SwiftUI

/// Speaks Czech with the built-in macOS voice (Zuzana).
@MainActor
final class Speaker {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()
    private let voice = AVSpeechSynthesisVoice(language: "cs-CZ")

    init() {
        #if os(iOS)
        // speak even with the ringer switch on silent; don't stop the user's music
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        #endif
    }

    func say(_ text: String, slow: Bool = false) {
        synth.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text)
        u.voice = voice
        u.rate = slow ? 0.32 : 0.45
        synth.speak(u)
    }
}

/// Finds a photo for a word from Wikipedia, only when it is a safe match:
/// the Czech article for the lemma and the English article for its gloss must be
/// the same Wikidata item, the page must not be a disambiguation page, and it must have an image.
actor WikiImages {
    static let shared = WikiImages()
    private var inFlight: [Int: Task<URL?, Never>] = [:]

    func image(for word: Word) async -> URL? {
        guard word.imageCandidate else { return nil }
        let cached = await MainActor.run { ProgressStore.shared.cachedImage(word.id) }
        if cached.checked { return cached.url.flatMap(URL.init(string:)) }
        if let t = inFlight[word.id] { return await t.value }
        let t = Task<URL?, Never> {
            let result = await Self.lookup(word)
            // cache definite answers only; network errors and rate limits are retried next time
            if case .decided(let url) = result {
                await MainActor.run { ProgressStore.shared.cacheImage(word.id, url: url?.absoluteString) }
                return url
            }
            return nil
        }
        inFlight[word.id] = t
        let url = await t.value
        inFlight[word.id] = nil
        return url
    }

    private enum Lookup { case decided(URL?), retryLater }
    private enum Fetch: Equatable {
        case found(Summary), missing, failed
        static func == (a: Fetch, b: Fetch) -> Bool {
            switch (a, b) { case (.missing, .missing), (.failed, .failed): return true; default: return false }
        }
    }

    private struct Summary: Decodable {
        let type: String?
        let wikibase_item: String?
        let thumbnail: Thumb?
        let originalimage: Thumb?
        struct Thumb: Decodable { let source: String }
    }

    private static func summary(lang: String, title: String) async -> Fetch {
        let t = title.replacingOccurrences(of: " ", with: "_")
        guard let enc = t.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://\(lang).wikipedia.org/api/rest_v1/page/summary/\(enc)?redirect=true") else { return .missing }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("CzechCards/1.0 (personal language-learning app for macOS; one lookup per new word)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let code = (resp as? HTTPURLResponse)?.statusCode else { return .failed }
        if code == 404 { return .missing }
        guard code == 200, let sum = try? JSONDecoder().decode(Summary.self, from: data) else { return .failed }
        return .found(sum)
    }

    private static func lookup(_ word: Word) async -> Lookup {
        let csFetch = await summary(lang: "cs", title: word.lemma)
        guard case .found(let cs) = csFetch else { return csFetch == .failed ? .retryLater : .decided(nil) }
        guard cs.type == "standard", let item = cs.wikibase_item,
              let thumb = cs.thumbnail?.source else { return .decided(nil) }
        // the English gloss must point at the same concept
        let candidates = [word.gloss] + word.glosses.prefix(2).map {
            $0.replacingOccurrences(of: #"\s*\(.*\)"#, with: "", options: .regularExpression)
        }
        var failed = false
        for g in Set(candidates) where !g.isEmpty {
            switch await summary(lang: "en", title: g) {
            case .found(let en) where en.wikibase_item == item: return .decided(URL(string: thumb))
            case .failed: failed = true
            default: break
            }
        }
        return failed ? .retryLater : .decided(nil)
    }
}

/// Image area: loads lazily, shows nothing when there is no suitable photo.
struct WordImageView: View {
    let word: Word
    var height: CGFloat = 200
    @State private var url: URL?
    @State private var loaded = false

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .frame(maxHeight: height)
                    case .empty: ProgressView().frame(height: height)
                    default: EmptyView()
                    }
                }
            } else if !loaded && word.imageCandidate {
                ProgressView().controlSize(.small).frame(height: 24)
            }
        }
        .task(id: word.id) {
            loaded = false; url = nil
            url = await WikiImages.shared.image(for: word)
            loaded = true
        }
    }
}
