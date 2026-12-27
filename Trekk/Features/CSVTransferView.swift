import SwiftUI
import UniformTypeIdentifiers

private struct TransactionCSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        self.text = text
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct CSVTransferView: View {
    let repository: Repository
    @State private var showImporter = false
    @State private var showExporter = false
    @State private var document = TransactionCSVDocument(text: "")
    @State private var rows: [WalletCSVRow] = []
    @State private var preview: CSVImportPreview?
    @State private var notice: String?
    @State private var busy = false

    var body: some View {
        List {
            Section {
                Button("Choose Wallet CSV") { showImporter = true }
                    .disabled(busy)
                Text("Semicolon-delimited MYR files. Dates use Kuala Lumpur time. Nothing is saved until you confirm the preview.")
                    .foregroundStyle(Theme.muted)
                if busy { ProgressView("Reading CSV…") }
            }
            if let preview {
                Section("Import preview") {
                    LabeledContent("New transactions", value: "\(preview.rows.count)")
                    LabeledContent("Duplicates skipped", value: "\(preview.skipped)")
                    LabeledContent("Expenses", value: Money.format(-preview.expensesSen))
                    LabeledContent("Income", value: Money.format(preview.incomeSen))
                    LabeledContent("Net income − expenses", value: Money.format(preview.incomeSen - preview.expensesSen))
                    if !preview.newAccounts.isEmpty {
                        Text("New accounts: " + preview.newAccounts.joined(separator: ", "))
                    }
                    if !preview.matchedAccounts.isEmpty {
                        Text("Goes into: " + preview.matchedAccounts.joined(separator: ", "))
                    }
                    if !preview.newCategories.isEmpty {
                        Text("New categories: " + preview.newCategories.joined(separator: ", "))
                    }
                    Text("Existing account and category names are matched automatically, and a bank's name goes to your account at that bank. Missing accounts start at RM0.00. Wallet category names, notes and labels are preserved. Payments from before you last set an account's balance don't change that balance.")
                        .foregroundStyle(Theme.muted)
                    Text("Matching account, timestamp, type, amount, note and payee are treated as duplicates, including identical rows in this file. Review overlapping bank or manual records before importing.")
                        .foregroundStyle(Theme.muted)
                    Button("Import \(preview.rows.count) transactions") { confirmImport() }
                        .disabled(preview.rows.isEmpty || busy)
                    Button("Cancel preview", role: .cancel) { self.preview = nil; rows = [] }
                }
            }
            Section("Export") {
                Button("Export transactions CSV") {
                    do {
                        document = TransactionCSVDocument(text: try repository.exportCSV())
                        showExporter = true
                    } catch { notice = csvMessage(error) }
                }
                Text("Exports all confirmed transactions with Wallet columns, signed MYR amounts and exact timestamps to the second. Extra Trekk columns preserve refunds, balance adjustments and transfer destinations. Review inbox text is excluded.")
                    .foregroundStyle(Theme.muted)
            }
        }
        .font(Theme.font(.body))
        .navigationTitle("CSV Import & Export")
        .navigationBarTitleDisplayMode(.inline)
        .themedForm()
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls): if let url = urls.first { load(url) }
            case .failure: notice = "Could not open the file. Please try again."
            }
        }
        .fileExporter(isPresented: $showExporter, document: document, contentType: .commaSeparatedText,
                      defaultFilename: "Trekk-transactions") { result in
            if case .failure = result { notice = "Could not export the file. Please try again." }
        }
        .alert("CSV", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) { notice = nil }
        } message: { Text(notice ?? "") }
    }

    private func load(_ url: URL) {
        busy = true
        preview = nil
        rows = []
        Task {
            do {
                let parsed = try await Task.detached(priority: .userInitiated) {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url)
                    guard let text = String(data: data, encoding: .utf8) else {
                        throw CSVImportError(row: 1, reason: "Expected a UTF-8 file.")
                    }
                    return try WalletCSV.parse(text)
                }.value
                rows = parsed
                preview = try repository.previewCSV(parsed)
            } catch { notice = csvMessage(error) }
            busy = false
        }
    }

    private func confirmImport() {
        do {
            let result = try repository.importCSV(rows)
            preview = nil
            rows = []
            notice = "Imported \(result.rows.count) transactions. Skipped \(result.skipped) duplicates."
        } catch { notice = csvMessage(error) }
    }

    private func csvMessage(_ error: Error) -> String {
        (error as? CSVImportError)?.errorDescription ?? userMessage(for: error)
    }
}
