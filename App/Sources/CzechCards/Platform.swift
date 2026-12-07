import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension Color {
    /// Background for cards, answer buttons and tiles.
    static var cardBackground: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(uiColor: .secondarySystemBackground)
        #endif
    }
}

enum Platform {
    #if os(macOS)
    static let isPhone = false
    static let isTouch = false
    #else
    static let isPhone = UIDevice.current.userInterfaceIdiom == .phone
    /// iPhone and iPad: tap wording, titles inside the content.
    static let isTouch = true
    #endif
}

/// Lays children out side by side when they fit, otherwise stacked (iPhone).
struct ResponsiveStack<C: View>: View {
    var spacing: CGFloat = 28
    @ViewBuilder let content: C
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: spacing) { content }
            VStack(alignment: .leading, spacing: spacing) { content }
        }
    }
}

/// Big serif headword that follows the Dynamic Type setting but never breaks a
/// word across lines: a single word shrinks to fit, a phrase wraps between words.
struct Headword: View {
    let text: String
    @ScaledMetric private var size: CGFloat
    var alignment: TextAlignment = .leading

    init(_ text: String, size: CGFloat = 44, alignment: TextAlignment = .leading) {
        self.text = text
        self._size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
        self.alignment = alignment
    }

    var body: some View {
        let single = !text.contains(" ")
        Text(text)
            .font(.system(size: size, weight: .semibold, design: .serif))
            .lineLimit(single ? 1 : 3)
            .minimumScaleFactor(single ? 0.3 : 0.6)
            .multilineTextAlignment(alignment)
            .allowsTightening(true)
    }
}

extension View {
    /// iPhone tab roots: no fixed navigation bar; the title scrolls away with the content.
    @ViewBuilder func scrollingTitle() -> some View {
        #if os(iOS)
        self.toolbar(.hidden, for: .navigationBar)
        #else
        self
        #endif
    }
}

/// Large title placed inside the scrolling content (iPhone tab roots).
struct ListTitleRow: View {
    let text: String
    var body: some View {
        Text(text).font(.largeTitle.bold())
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 0))
    }
}
