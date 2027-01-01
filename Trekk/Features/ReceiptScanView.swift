import PhotosUI
import SwiftData
import SwiftUI
import Vision
import VisionKit

private struct ReceiptSuggestion: Identifiable {
    let id = UUID()
    let draft: TransactionDraft
}

struct ReceiptScanView: View {
    let repository: Repository
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var photo: PhotosPickerItem?
    @State private var showingCamera = false
    @State private var isReading = false
    @State private var suggestion: ReceiptSuggestion?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Text("Scan one page per receipt or import a receipt image. Review the suggested details before saving an expense.")
                    .font(Theme.font(.body)).foregroundStyle(Theme.muted)
                Button { showingCamera = true } label: { Label("Scan Receipt", glyph: "doc.viewfinder") }
                    .disabled(!VNDocumentCameraViewController.isSupported || isReading)
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("Import Receipt Image", glyph: "photo")
                }.disabled(isReading)
                if isReading { LoadingLabel("Reading receipt…") }
                if accountModels.isEmpty { FormFooterNote(text: "Add an account before saving your scanned expense.") }
            }.listRowBackground(Theme.card)
        }
        .themedScroll().navigationTitle("Scan Receipt")
        .sheet(isPresented: $showingCamera) {
            ReceiptCamera { pages in
                showingCamera = false
                if let data = pages?.first?.jpegData(compressionQuality: 0.95) { read(data, source: .receipt) }
            } onFailure: {
                showingCamera = false
                errorMessage = "The camera could not scan this receipt. Try again or import an image."
            }
        }
        .sheet(item: $suggestion) { result in
            TransactionFormView(repository: repository, accounts: accountModels.map(\.value),
                                categories: categoryModels.map(\.value), editing: nil, captureDraft: result.draft)
        }
        .onChange(of: photo) { _, selected in
            guard let selected else { return }
            isReading = true
            Task {
                do {
                    guard let data = try await selected.loadTransferable(type: Data.self) else { throw ReceiptOCRError.unreadable }
                    await recognise(data, source: .screenshot)
                } catch {
                    errorMessage = "This image could not be opened. Try another receipt image."
                    isReading = false
                }
                photo = nil
            }
        }
        .alert("Couldn't read receipt", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func read(_ data: Data, source: TransactionSource) {
        isReading = true
        Task { await recognise(data, source: source) }
    }

    @MainActor private func recognise(_ data: Data, source: TransactionSource) async {
        defer { isReading = false }
        do {
            let text = try await Task.detached(priority: .userInitiated) { try ReceiptOCR.text(in: data) }.value
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ReceiptOCRError.unreadable }
            guard let draft = ReceiptParser.draft(from: text, source: source) else {
                errorMessage = "This image appears to contain a verification code and was discarded."
                return
            }
            suggestion = ReceiptSuggestion(draft: draft)
        } catch { errorMessage = "No readable receipt text was found. Try a clearer image with the full receipt visible." }
    }
}

enum ReceiptOCRError: Error { case unreadable }

enum ReceiptOCR {
    static func text(in data: Data) throws -> String {
        try text(using: VNImageRequestHandler(data: data, options: [:]))
    }

    static func text(using handler: VNImageRequestHandler) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let supported = try request.supportedRecognitionLanguages()
        let preferred = ["en-US", "ms-MY"].filter { supported.contains($0) }
        if !preferred.isEmpty { request.recognitionLanguages = preferred }
        try handler.perform([request])
        return TextPiece.rows((request.results ?? []).compactMap { found in
            // An i is now and then read as "¡", which no receipt or listing here means.
            guard let text = found.topCandidates(1).first?.string.replacing("¡", with: "i") else { return nil }
            let box = found.boundingBox  // measured from the bottom
            return TextPiece(x: box.minX, y: 1 - box.midY, height: box.height, text: text)
        })
    }
}

struct ReceiptCamera: UIViewControllerRepresentable {
    var multiple = false
    let onScan: ([UIImage]?) -> Void
    let onFailure: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    @MainActor final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        let parent: ReceiptCamera
        init(parent: ReceiptCamera) { self.parent = parent }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.onScan(nil) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { parent.onFailure() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            guard scan.pageCount > 0, parent.multiple || scan.pageCount == 1 else {
                parent.onFailure(); return
            }
            parent.onScan((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }
    }
}
