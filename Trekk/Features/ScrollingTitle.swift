import SwiftUI

/// How much of the large and the compact title shows. Only the scroll position decides, so they can't be seen together or
/// stay behind, whichever way and however fast the page is scrolled.
enum TitleFade {
    /// The large one is gone when half of it has scrolled away.
    static func large(_ y: CGFloat, height: CGFloat) -> CGFloat { 1 - part(y, from: height * 0.15, to: height * 0.5) }
    /// The compact one starts after that, and is there when the large one's place has gone.
    static func compact(_ y: CGFloat, height: CGFloat) -> CGFloat { part(y, from: height * 0.5, to: height * 0.85) }
    /// A page let go in the middle of the large title moves on to one of its ends, as iOS does it.
    static func rest(_ y: CGFloat, height: CGFloat) -> CGFloat { y <= 0 || y >= height ? y : y < height / 2 ? 0 : height }

    private static func part(_ y: CGFloat, from: CGFloat, to: CGFloat) -> CGFloat {
        to > from ? min(max((y - from) / (to - from), 0), 1) : y > to ? 1 : 0
    }
}

/// Where the page is. Only the two titles read `y`, so scrolling builds nothing else again.
@Observable @MainActor final class TitleScroll {
    fileprivate(set) var y: CGFloat = 0
    fileprivate(set) var height: CGFloat = 52
}

/// The large title as the first thing in a page's scroll view. iOS's own changes the height of the bar and the inset of the page
/// in the middle of a swipe, and on the phone it sometimes stayed over a list that had moved on. This one is part of the page.
struct LargeTitle: View {
    let title: String
    let scroll: TitleScroll

    var body: some View {
        Text(title)
            .font(Theme.font(.largeTitle, weight: .bold))
            .foregroundStyle(Theme.text)
            .accessibilityAddTraits(.isHeader)
            .opacity(TitleFade.large(scroll.y, height: scroll.height))
            .padding(EdgeInsets(top: 3, leading: 16, bottom: 9, trailing: 16))  // where iOS puts it
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scroll.height = $0 }
    }
}

private struct CompactTitle: View {
    let title: String
    let scroll: TitleScroll

    var body: some View {
        let shown = TitleFade.compact(scroll.y, height: scroll.height)
        Text(title)
            .font(.headline)
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .opacity(shown)
            .offset(y: 8 * (1 - shown))
            .accessibilityHidden(shown == 0)
    }
}

private struct TitleRest: ScrollTargetBehavior {
    let height: CGFloat
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.y = TitleFade.rest(target.rect.minY, height: height)
    }
}

extension View {
    /// For a `ScrollView` that begins with a `LargeTitle`: the compact title in the bar, and what both follow.
    func scrollingTitle(_ title: String, _ scroll: TitleScroll) -> some View {
        onScrollGeometryChange(for: CGFloat.self) { min(max($0.contentOffset.y + $0.contentInsets.top, 0), 200) } action: { scroll.y = $1 }
            .scrollTargetBehavior(TitleRest(height: scroll.height))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { CompactTitle(title: title, scroll: scroll) } }
    }
}
