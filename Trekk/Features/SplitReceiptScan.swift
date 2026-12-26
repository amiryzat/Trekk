import SwiftUI
import PhotosUI
import Vision
import VisionKit

enum SplitPhoto {
    static func open(_ data: Data) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 3840
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw ReceiptOCRError.unreadable }
        return image
    }

    static func rotate(_ image: CGImage) throws -> CGImage {
        let rotated = CIImage(cgImage: image).oriented(.right)
        guard let result = CIContext().createCGImage(rotated, from: rotated.extent) else { throw ReceiptOCRError.unreadable }
        return result
    }

    /// Preserve original digits. Retry faint print once, preferring a reconciled result.
    static func recognize(_ image: CGImage) throws -> String {
        let text = try ReceiptOCR.text(using: VNImageRequestHandler(cgImage: image))
        try Task.checkCancellation()
        if NotificationFilter.isOTP(text) { throw ReceiptOCRError.unreadable }
        let first = SplitReceipt.read(text)
        if first?.reconciled == true { return text }
        let adjusted = CIImage(cgImage: image).applyingFilter("CIColorControls", parameters: [
            kCIInputContrastKey: 1.35, kCIInputSaturationKey: 0])
        if let retry = try? ReceiptOCR.text(using: VNImageRequestHandler(ciImage: adjusted)),
           let next = SplitReceipt.read(retry), next.reconciled || text.isEmpty || (first?.totalSen == nil && next.items.count > (first?.items.count ?? 0)) {
            return retry
        }
        return text
    }
}

struct SplitReceiptScan: View {
    let onRead: (SplitReceipt) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var camera = false
    @State private var photo: PhotosPickerItem?
    @State private var image: CGImage?
    @State private var crop = [0.0, 0, 0, 0]
    @State private var pages = [String]()
    @State private var raw = ""
    @State private var result: SplitReceipt?
    @State private var message = ""
    @State private var job: Task<Void, Never>?
    @State private var includeReference = false

    var body: some View {
        NavigationStack {
            Form {
                if let job {
                    Section {
                        ProgressView("Reading receipt…")
                        Button("Stop") { job.cancel() }
                    }.listRowBackground(Theme.card)
                } else {
                    if !message.isEmpty { Text(message).foregroundStyle(Theme.warning).listRowBackground(Theme.card) }
                    if let image { preview(image) }
                    else if let result { review(result) }
                    Section {
                        Button { camera = true } label: { Label("Scan with Camera", systemImage: "doc.viewfinder") }
                            .disabled(!VNDocumentCameraViewController.isSupported)
                        let pickTitle = image != nil ? "Replace Image" : pages.isEmpty ? "Import Receipt Image" : "Add Next Image"
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label(pickTitle, systemImage: "photo")
                        }
                        if !pages.isEmpty { Button("Start Over", role: .destructive) { pages = []; self.result = nil; self.image = nil; raw = ""; message = "" } }
                    } footer: {
                        Text("Add sections of one receipt in order. Images stay on this device and are discarded when you close the scan.").foregroundStyle(Theme.muted)
                    }.listRowBackground(Theme.card)
                }
            }
            .themedForm().scrollDismissesKeyboard(.interactively)
            .navigationTitle("Scan Receipt").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { job?.cancel(); dismiss() } }
                if image == nil, var read = result, job == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Use") {
                            if includeReference { read.receipt = [read.receipt, read.reference].filter { !$0.isEmpty }.joined(separator: " · ") }
                            onRead(read)
                            dismiss()
                        }.disabled(read.foreign || raw != SplitReceipt.joined(pages).text)
                    }
                }
            }
            .sheet(isPresented: $camera) {
                ReceiptCamera(multiple: true) { pictures in
                    camera = false
                    guard let pictures else { return }
                    work {
                        var results: [String] = []
                        for picture in pictures {
                            try Task.checkCancellation()
                            let text = try await Task.detached {
                                guard let data = picture.jpegData(compressionQuality: 0.96) else { throw ReceiptOCRError.unreadable }
                                return try SplitPhoto.recognize(SplitPhoto.open(data))
                            }.value
                            results.append(text)
                        }
                        try await add(results)
                    }
                } onFailure: { camera = false; message = "Couldn’t scan this page. Try another photo." }
            }
            .onChange(of: photo) { _, selected in
                guard let selected else { return }
                photo = nil
                work {
                    guard let data = try await selected.loadTransferable(type: Data.self) else { throw ReceiptOCRError.unreadable }
                    image = try await Task.detached { try SplitPhoto.open(data) }.value
                    crop = [0, 0, 0, 0]
                }
            }
        }
        .onDisappear { job?.cancel() }
    }

    private func preview(_ image: CGImage) -> some View {
        let w = Double(image.width), h = Double(image.height)
        let box = CGRect(x: w * crop[0], y: h * crop[1], width: w * (1 - crop[0] - crop[2]), height: h * (1 - crop[1] - crop[3]))
        return Section {
            Image(decorative: image, scale: 1).resizable().scaledToFit()
                .overlay { GeometryReader { view in
                    Rectangle().strokeBorder(Theme.amber, lineWidth: 2)
                        .frame(width: view.size.width * box.width / w, height: view.size.height * box.height / h)
                        .offset(x: view.size.width * crop[0], y: view.size.height * crop[1])
                } }.frame(maxWidth: .infinity, maxHeight: 300).accessibilityLabel("Receipt preview")
            DisclosureGroup("Crop") {
                ForEach(0..<4, id: \.self) { index in
                    let side = ["Left", "Top", "Right", "Bottom"][index]
                    LabeledContent(side) { Slider(value: $crop[index], in: 0...(0.96 - crop[(index + 2) % 4]), step: 0.01).accessibilityLabel(side) }
                }
            }
            Button("Rotate 90°") { work { self.image = try await Task.detached { try SplitPhoto.rotate(image) }.value; crop = [0, 0, 0, 0] } }
            Button("Read Image") {
                work {
                    let text = try await Task.detached {
                        guard let cut = image.cropping(to: box) else { throw ReceiptOCRError.unreadable }
                        return try SplitPhoto.recognize(cut)
                    }.value
                    try await add([text])
                }
            }
        }.listRowBackground(Theme.card)
    }

    @ViewBuilder private func review(_ read: SplitReceipt) -> some View {
        Section {
            TextField("Merchant", text: Binding(get: { result?.merchant ?? "" }, set: { result?.merchant = $0 }))
            TextField("Outlet or payment method", text: Binding(get: { result?.receipt ?? "" }, set: { result?.receipt = $0 }))
            if !read.reference.isEmpty {
                Toggle("Include receipt details", isOn: $includeReference)
                TextField("Reference or address", text: Binding(get: { result?.reference ?? "" }, set: { result?.reference = $0 }))
            }
            LabeledContent("Items", value: "\(read.items.count)")
            if let subtotal = read.subtotalSen { LabeledContent("Subtotal", value: Money.format(subtotal)) }
            ForEach(read.changes.indices, id: \.self) { i in
                let change = read.changes[i]
                LabeledContent(change.name + (change.included ? " · included" : ""), value: Money.format(change.amountSen))
            }
            LabeledContent("Total", value: read.totalSen.map(Money.format) ?? "Check")
            if read.reconciled { Label("Items and total match", systemImage: "checkmark.circle") }
            ForEach(read.warnings.indices, id: \.self) { Text(read.warnings[$0]).foregroundStyle(Theme.warning) }
        } footer: { Text("Tap Use to edit items, charges and the amount before saving.").foregroundStyle(Theme.muted) }
        .listRowBackground(Theme.card)
        Section {
            DisclosureGroup("Check scanned text") {
                TextField("Scanned lines", text: $raw, axis: .vertical).font(Theme.font(.subheadline)).autocorrectionDisabled()
                Button("Read Corrections") { work { try await add([raw], replace: true) } }
            }
        }.listRowBackground(Theme.card)
    }

    private func work(_ operation: @escaping @MainActor () async throws -> Void) {
        message = ""
        job = Task {
            defer { job = nil }
            do { try await operation() }
            catch { if !Task.isCancelled { message = "Couldn’t read the receipt. Use even lighting, avoid glare, hold still and keep all prices visible." } }
        }
    }

    private func add(_ new: [String], replace: Bool = false) async throws {
        let all = replace ? new : pages + new
        guard new.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw ReceiptOCRError.unreadable }
        let joined = SplitReceipt.joined(all)
        guard let read = await Task.detached(operation: { SplitReceipt.read(joined.text) }).value else { throw ReceiptOCRError.unreadable }
        try Task.checkCancellation()
        if joined.skipped > 0 { message = "Skipped \(joined.skipped) overlapping lines. Check the scanned text." }
        else if read.items.isEmpty { message = "No item prices found. Check for blur, glare or a missing section." }
        pages = all
        raw = joined.text
        result = read
        image = nil
        includeReference = false
    }
}

struct ReceiptAssignment: View {
    let people: [String]
    let items: [String]
    let quantities: [Int]
    let onApply: ([[Int]]) -> Void
    @State private var text = ""
    @State private var proposal: [[Int]]?

    var body: some View {
        DisclosureGroup("Describe who ordered what") {
            TextField("I had tea. Din had two coffees.", text: $text, axis: .vertical)
            Button("Suggest assignments") {
                proposal = SplitReceipt.propose(text, people: people, items: items, quantities: quantities)
            }.disabled(text.isEmpty)
            if let proposal, proposal.count == items.count, proposal.first?.count == people.count {
                ForEach(items.indices, id: \.self) { i in
                    let names = people.indices.compactMap { p in proposal[i][p] > 0 ? "\(people[p]) × \(proposal[i][p])" : nil }
                    LabeledContent(items[i], value: names.isEmpty ? "Unclear · unchanged" : names.joined(separator: ", "))
                }
                if proposal.joined().contains(where: { $0 > 0 }) {
                    Button("Apply suggested assignments") { onApply(proposal); self.proposal = nil }
                }
            }
        }
        .onChange(of: text) { proposal = nil }
        .onChange(of: people) { proposal = nil }
        .onChange(of: items) { proposal = nil }
        .onChange(of: quantities) { proposal = nil }
    }
}
