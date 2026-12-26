import SwiftData
import SwiftUI

/// The names the user gave shops and people. New payments get them by themselves.
struct LearnedNamesView: View {
    let repository: Repository
    @Query(filter: #Predicate<ItemModel> { $0.kind == "name" }) private var models: [ItemModel]
    @State private var editing: LearnedName?
    @State private var text = ""
    @State private var asksReset = false
    @State private var errorMessage: String?

    var body: some View {
        let names = models.values(LearnedName.self).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        List {
            ForEach(names) { learned in
                Button { text = learned.name; editing = learned } label: {
                    CardRow(symbol: "character.cursor.ibeam", title: learned.name, subtitle: learned.original)
                }
                .buttonStyle(.press)
                .cardListRow()
                .accessibilityHint("Changes the name")
                .swipeActions(allowsFullSwipe: false) {
                    Button("Delete", systemImage: "trash", role: .destructive) { change { try repository.forgetLearnedNames([learned.id]) } }
                }
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) { change { try repository.forgetLearnedNames([learned.id]) } }
                }
            }
        }
        .listStyle(.plain)
        .themedScroll()
        .emptyPage(names.isEmpty, "No learned names", systemImage: "character.cursor.ibeam")
        .navigationTitle("Learned Names")
        .toolbar {
            if !names.isEmpty {
                ToolbarItem(placement: .primaryAction) { Button("Reset") { asksReset = true } }
            }
        }
        .alert("Name", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { learned in
            TextField("Name", text: $text)
            Button("Save") { change { try repository.changeLearnedName(learned, to: text) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.original) }
        .alert("Reset all learned names?", isPresented: $asksReset) {
            Button("Reset", role: .destructive) { change { try repository.forgetLearnedNames(Set(names.map(\.id))) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Payments you renamed yourself keep their names.") }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func change(_ action: () throws -> Void) {
        do { try action() } catch { errorMessage = userMessage(for: error) }
    }
}
