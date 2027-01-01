import PDFKit
import PhotosUI
import SwiftData
import SwiftUI

struct StatementImportView: View {
    let repository: Repository
    @Query private var accountModels: [AccountModel]
    @State private var photos: [PhotosPickerItem] = []
    @State private var choosesFile = false
    @State private var isReading = false
    /// A PDF waiting for its password. Neither is kept after it is read.
    @State private var lockedPDF: Data?
    @State private var asksPassword = false
    @State private var password = ""
    @State private var triedPassword = false

    @State private var rows: [StatementRow] = []
    @State private var undated = 0
    @State private var accountID: UUID?
    @State private var asksAccount = false
    @State private var picked: Set<Int> = []
    @State private var known: Set<Int> = []
    @State private var notice: String?

    /// PayLater balances only change through plans.
    private var accounts: [Account] { accountModels.map(\.value).filter { $0.provider != .paylater }.inOrder }

    var body: some View {
        ScrollViewReader { scroll in
        List {
            Section {
                Text("Trekk looks for a date, a description and an amount on each line. It doesn't know any bank's own layout, so check every row before you save. The file is read on this phone and isn't kept.")
                    .foregroundStyle(Theme.muted)
                Button { choosesFile = true } label: { Label("Choose PDF", glyph: "doc") }.disabled(isReading)
                PhotosPicker(selection: $photos, matching: .images) { Label("Choose Photos or Screenshots", glyph: "photo.on.rectangle") }
                    .disabled(isReading)
                if isReading { LoadingLabel("Reading statement…") }
                if accounts.isEmpty { FormFooterNote(text: "Add an account before importing a statement.") }
            }
            .listRowBackground(Theme.card)

            if !rows.isEmpty {
                Section {
                    AccountPicker(accounts: accounts, selection: $accountID)
                        .id("account")
                    if asksAccount, accountID == nil { Text("Choose an account.").font(Theme.font(.caption)).foregroundStyle(Theme.error) }
                    if undated > 0 {
                        Text("\(undated) more line\(undated == 1 ? " has" : "s have") an amount but no date, so \(undated == 1 ? "it isn't" : "they aren't") listed.")
                            .foregroundStyle(Theme.warning)
                    }
                }
                .listRowBackground(Theme.card)

                Section {
                    ForEach($rows) { row($0) }
                } header: {
                    HStack {
                        Text("\(picked.count) of \(rows.count) ticked").foregroundStyle(Theme.muted)
                        Spacer()
                        Button(picked.isEmpty ? "Tick all" : "Untick all") { picked = picked.isEmpty ? Set(rows.map(\.id)) : [] }
                            .font(Theme.font(.subheadline)).foregroundStyle(Theme.amber)
                    }
                    .textCase(nil)
                } footer: {
                    FormFooterNote(text: "Tap an amount to switch between money in and money out.")
                }
                .listRowBackground(Theme.card)

                Section {
                    Button("Save \(picked.count) transaction\(picked.count == 1 ? "" : "s")") {
                        guard accountID == nil else { return save() }
                        asksAccount = true
                        withAnimation { scroll.scrollTo("account", anchor: .center) }
                    }
                    .disabled(picked.isEmpty)
                    Button("Start over", role: .cancel) { rows = [] }.foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
            }
        }
        }
        .font(Theme.font(.body))
        .tint(Theme.amber)
        .navigationTitle("Statement Import")
        .themedScroll()
        .fileImporter(isPresented: $choosesFile, allowedContentTypes: [.pdf]) { result in
            guard case .success(let url) = result else { return }
            read {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                return .pdf(try Data(contentsOf: url))
            }
        }
        .onChange(of: photos) { _, chosen in
            guard !chosen.isEmpty else { return }
            photos = []
            read {
                var images: [Data] = []
                for photo in chosen {
                    guard let data = try await photo.loadTransferable(type: Data.self) else { throw StatementFile.Failure.unreadable }
                    images.append(data)
                }
                return .images(images)
            }
        }
        .onChange(of: accountID) { mark() }
        .alert("This PDF has a password", isPresented: $asksPassword) {
            SecureField("Password", text: $password)
            Button("Open") {
                let typed = password
                password = ""
                if let pdf = lockedPDF { read(password: typed) { .pdf(pdf) } }
            }
            Button("Cancel", role: .cancel) { password = ""; lockedPDF = nil; triedPassword = false }
        } message: {
            Text(triedPassword ? "That password didn't work. Try again." : "Trekk uses it once and doesn't keep it.")
        }
        .alert("Statement Import", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(notice ?? "") }
    }

    private func row(_ row: Binding<StatementRow>) -> some View {
        let value = row.wrappedValue, isPicked = picked.contains(value.id)
        let day = value.date.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).day().month(.abbreviated).year())
        let hint = known.contains(value.id) ? "Already in Trekk?" : value.isGuess ? "In or out?" : nil
        return HStack(spacing: 12) {
            Button { if isPicked { picked.remove(value.id) } else { picked.insert(value.id) } } label: {
                HStack(spacing: 12) {
                    TrekkGlyph(isPicked ? "checkmark.circle.fill" : "circle")
                        .font(.title3).foregroundStyle(isPicked ? Theme.controlAccent : Theme.muted)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(value.text.isEmpty ? "No description" : value.text)
                            .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(isPicked ? Theme.text : Theme.muted).lineLimit(2)
                        HStack(spacing: 4) {
                            Text(day).foregroundStyle(Theme.muted)
                            if let hint { Text("· \(hint)").foregroundStyle(Theme.warning) }
                        }
                        .font(Theme.font(.caption))
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            Button {
                row.wrappedValue.isIncoming.toggle()
                row.wrappedValue.isGuess = false
            } label: {
                HStack(spacing: 4) {
                    Text((value.isIncoming ? "+" : "-") + Money.format(value.amountSen))
                        .font(Theme.font(.subheadline, weight: .semibold))
                    TrekkGlyph("arrow.up.arrow.down").font(.caption2)
                }
                .foregroundStyle(value.isIncoming ? Theme.income : Theme.text)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .accessibilityLabel("\(Money.format(value.amountSen)) \(value.isIncoming ? "in" : "out")")
            .accessibilityHint("Switches between money in and out")
        }
        .buttonStyle(.press)
    }

    private enum Source: Sendable { case pdf(Data), images([Data]) }

    private func read(password: String? = nil, _ load: @escaping @Sendable () async throws -> Source) {
        isReading = true
        rows = []
        Task {
            var pdf: Data?
            do {
                let source = try await Task.detached(priority: .userInitiated) { try await load() }.value
                if case .pdf(let data) = source { pdf = data }
                let result = try await Task.detached(priority: .userInitiated) {
                    let text = switch source {
                    case .pdf(let data): try StatementFile.text(inPDF: data, password: password)
                    case .images(let images): try images.map(ReceiptOCR.text(in:)).joined(separator: "\u{0C}")
                    }
                    return StatementParser.read(text)
                }.value
                lockedPDF = nil
                triedPassword = false
                rows = result.rows
                undated = result.undated
                if accounts.count == 1 { accountID = accounts[0].id }
                mark()
                if rows.isEmpty { notice = "No payments were found. Trekk needs lines with a date, a description and an amount." }
            } catch StatementFile.Failure.locked {
                lockedPDF = pdf
                triedPassword = password != nil
                asksPassword = true
            } catch { notice = "This file could not be read. Try another one, or a screenshot of it." }
            isReading = false
        }
    }

    /// Unticks what seems to be in the chosen account already.
    private func mark() {
        known = accountID.flatMap { id in try? StatementParser.known(rows, in: repository.transactions(), accountID: id) } ?? []
        picked = Set(rows.map(\.id)).subtracting(known)
    }

    private func save() {
        guard let accountID else { return }
        let chosen = rows.filter { picked.contains($0.id) }
        do {
            try repository.importStatement(chosen, accountID: accountID)
            rows = []
            notice = "Saved \(chosen.count) transaction\(chosen.count == 1 ? "" : "s")."
        } catch { notice = userMessage(for: error) }
    }
}

enum StatementFile {
    enum Failure: Error { case locked, unreadable }

    /// One line per row of the page, and a form feed between pages.
    static func text(inPDF data: Data, password: String?) throws -> String {
        guard let pdf = PDFDocument(data: data) else { throw Failure.unreadable }
        if pdf.isLocked, !pdf.unlock(withPassword: password ?? "") { throw Failure.locked }
        return try (0..<pdf.pageCount).compactMap(pdf.page(at:)).map { page in
            let box = page.bounds(for: .cropBox)
            let lines = page.rotation == 0 ? page.selection(for: box)?.selectionsByLine() ?? [] : []
            let text = TextPiece.rows(lines.compactMap { line in
                let place = line.bounds(for: page)
                return line.string.map { TextPiece(x: place.minX, y: -place.midY, height: place.height, text: $0) }
            })
            if text.contains(where: \.isNumber) { return text }
            // A scanned page is a picture.
            let size = CGSize(width: box.width * 3, height: box.height * 3)
            return try page.thumbnail(of: size, for: .cropBox).jpegData(compressionQuality: 0.95).map(ReceiptOCR.text(in:)) ?? ""
        }
        .joined(separator: "\u{0C}")
    }
}
