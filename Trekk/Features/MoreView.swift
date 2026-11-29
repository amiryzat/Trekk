import SwiftUI

/// Placeholder for the More tab. Its contents aren't specified yet.
struct MoreView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Nothing here yet", systemImage: "ellipsis.circle")
                .navigationTitle("More")
                .themedScroll()
        }
    }
}
