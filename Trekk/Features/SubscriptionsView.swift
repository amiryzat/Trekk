import ImageIO
import PhotosUI
import SwiftData
import SwiftUI

struct SubscriptionCards: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    /// Electricity, water, rent and so on, listed apart from subscriptions.
    var bills = false

    @Query(sort: \SubscriptionModel.nextBillingDate) private var models: [SubscriptionModel]
    @State private var form: SubscriptionForm.Presentation?

    var body: some View {
        let subscriptions = models.map(\.value).filter { ($0.extra.isBill == true) == bills }
        Section(bills ? "Bills" : "Subscriptions") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("\(Money.format(Subscription.monthlyTotal(for: subscriptions)))/mo")
                        .font(Theme.font(.headline, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    AddPill {
                        form = .add(SubscriptionForm.newSubscription(categories: categories, showsInBills: bills, isBill: bills))
                    }
                    .accessibilityLabel(bills ? "Add Bill" : "Add Subscription")
                }

                ForEach(subscriptions) { subscription in
                    if subscription.id != subscriptions.first?.id {
                        Divider().padding(.leading, 52)
                    }
                    Button {
                        form = .edit(subscription)
                    } label: {
                        subscriptionRow(subscription)
                    }
                    .buttonStyle(.press)
                }
                if subscriptions.isEmpty {
                    Text(bills ? "Add electricity, water, rent, internet and other bills." : "Add a subscription to track its monthly cost.")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(16)
            .card(radius: 18)
            .cardListRow()
            .sheet(item: $form) { presentation in
                SubscriptionForm(repository: repository, accounts: accounts, categories: categories,
                                 presentation: presentation)
            }
        }
    }

    private func billingDate(_ subscription: Subscription) -> String {
        subscription.nextBillingDate.formatted(
            Date.FormatStyle(timeZone: Ledger.timeZone).day().month(.abbreviated).locale(Locale(identifier: "en_MY"))
        )
    }

    private func subscriptionRow(_ subscription: Subscription) -> some View {
        HStack(spacing: 12) {
            SubscriptionLogo(data: subscription.logo)
                .frame(width: 40, height: 40)
                .clipShape(.rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                Text(subscription.name)
                    .font(Theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text("\(subscription.cycle.title) · \(subscription.hasEnded() ? "Ended" : billingDate(subscription))")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Text(subscription.amountText)
                .font(Theme.font(.subheadline, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

extension Subscription {
    /// The usual amount, when there is one.
    var amountText: String { extra.varies != true ? Money.format(amountSen) : amountSen > 0 ? "About \(Money.format(amountSen))" : "Changes" }
}

struct SubscriptionLogo: View {
    let data: Data?

    var body: some View {
        ZStack {
            Theme.badgeFill
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(Theme.accentIcon)
            }
        }
        .accessibilityHidden(true)
    }
}

struct SubscriptionForm: View {
    enum Presentation: Identifiable {
        case add(Subscription)
        case edit(Subscription)

        var id: UUID { subscription.id }

        var subscription: Subscription {
            switch self {
            case .add(let subscription), .edit(let subscription): subscription
            }
        }

        var editing: Bool {
            if case .edit = self { return true }
            return false
        }
    }

    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    let editing: Bool
    private let originalBillingDate: Date

    @Environment(\.dismiss) private var dismiss
    @State private var subscription: Subscription
    @State private var amountText: String
    @State private var photo: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var errorMessage: String?
    @State private var confirmingDelete = false

    static func newSubscription(categories: [Category], showsInBills: Bool = false, isBill: Bool = false) -> Subscription {
        var subscription = Subscription(showsInBills: showsInBills, categoryID: usualCategory(in: categories, isBill: isBill))
        if isBill { subscription.extra.isBill = true; subscription.payment = .onCheck }
        return subscription
    }

    private static func usualCategory(in categories: [Category], isBill: Bool) -> UUID? {
        let key = CategoryRules.categoryKey(isBill ? "Bills" : CategoryRules.subscriptions)
        return categories.first { CategoryRules.categoryKey($0.name) == key }?.id
    }

    init(repository: Repository, accounts: [Account], categories: [Category], presentation: Presentation) {
        let subscription = presentation.subscription
        self.repository = repository
        self.accounts = accounts
        self.categories = categories
        editing = presentation.editing
        originalBillingDate = subscription.nextBillingDate
        _subscription = State(initialValue: subscription)
        _amountText = State(initialValue: editing && subscription.amountSen > 0 ? Money.plain(subscription.amountSen) : "")
    }

    var body: some View {
        NavigationStack {
            Form {
                if !editing {
                    Picker("Kind", selection: kind) {
                        Text("Subscription").tag(false)
                        Text("Bill").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Theme.card)
                }

                Section(isBill ? "Bill name" : "Service name") {
                    ClearableTextField(title: isBill ? "e.g. Electricity, Water, Rent" : "e.g. Netflix, Spotify, Gym", text: $subscription.name)
                }
                .listRowBackground(Theme.card)

                Section(varies ? "Usual amount (optional)" : "Amount") {
                    Toggle(isOn: Binding(get: { varies }, set: { on in
                        subscription.extra.varies = on ? true : nil
                        if on, subscription.payment == .automatic { subscription.payment = .onCheck }
                    })) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Amount changes every time")
                            Text("Trekk asks for it when you tick the bill.")
                                .font(Theme.font(.caption))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .tint(Theme.controlAccent)
                    HStack {
                        MoneyField(text: $amountText)
                        Text("MYR")
                            .font(Theme.font(.caption, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.raised, in: .capsule)
                    }
                }
                .listRowBackground(Theme.card)

                Section("Cover logo (optional)") {
                    PhotosPicker(selection: $photo, matching: .images) { [logo = subscription.logo, loadingPhoto] in
                        HStack(spacing: 12) {
                            SubscriptionLogo(data: logo)
                                .frame(width: 52, height: 52)
                                .clipShape(.rect(cornerRadius: 12))
                            Text(logo == nil ? "Choose logo" : "Change logo")
                            Spacer()
                            if loadingPhoto { ProgressView() }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.press)
                    if subscription.logo != nil {
                        Button("Remove logo", role: .destructive) {
                            photo = nil
                            subscription.logo = nil
                        }
                    }
                }
                .listRowBackground(Theme.card)

                Section("Billing cycle") {
                    Picker("Billing cycle", selection: $subscription.cycle) {
                        ForEach(BillingCycle.allCases, id: \.self) { cycle in
                            Text(cycle.title).tag(cycle)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    DatePicker("Next billing date", selection: $subscription.nextBillingDate, displayedComponents: .date)
                        .environment(\.calendar, Ledger.calendar)
                        .environment(\.timeZone, Ledger.timeZone)
                    Toggle("Has an end date", isOn: Binding(get: { subscription.extra.endsOn != nil }, set: { on in
                        subscription.extra.endsOn = on ? Ledger.calendar.date(byAdding: .year, value: 1, to: subscription.nextBillingDate) : nil
                    }))
                    .tint(Theme.controlAccent)
                    if let last = subscription.extra.endsOn {
                        DatePicker("Last day", selection: Binding(get: { last }, set: { subscription.extra.endsOn = $0 }), displayedComponents: .date)
                            .environment(\.calendar, Ledger.calendar)
                            .environment(\.timeZone, Ledger.timeZone)
                    }
                }
                .listRowBackground(Theme.card)

                Section {
                    if !isBill {
                        Toggle(isOn: $subscription.showsInBills) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Show in Bills")
                                Text("Track it in the Bills checklist on Home.")
                                    .font(Theme.font(.caption))
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                        .tint(Theme.controlAccent)
                    }
                    if subscription.showsInBills {
                        Picker("How is it paid?", selection: $subscription.payment) {
                            ForEach(varies ? [.onCheck, .reminder] : SubscriptionPayment.allCases, id: \.self) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        Text(paymentDescription)
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.muted)

                        Text("Account")
                            .font(Theme.font(.caption, weight: .semibold))
                            .foregroundStyle(Theme.muted)
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(accounts) { account in
                                    accountChip(account.name, id: account.id)
                                }
                                accountChip("Unassigned", id: nil)
                            }
                        }
                        .scrollIndicators(.hidden)
                        if subscription.accountID == nil && subscription.payment != .reminder {
                            Text("Choose an account before this bill can record an expense.")
                                .font(Theme.font(.caption))
                                .foregroundStyle(Theme.muted)
                        }
                        Picker("Paid with", selection: $subscription.paymentMethod) {
                            Text("None").tag(PaymentMethod?.none)
                            ForEach(PaymentMethod.allCases, id: \.self) { method in
                                Text(method.displayName).tag(Optional(method))
                            }
                        }
                    }
                }
                .listRowBackground(Theme.card)

                Section("Category (optional)") {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 8) {
                            categoryChip("None", symbol: "xmark.circle", id: nil)
                            ForEach(categories) { category in
                                categoryChip(category.name, symbol: category.displaySymbol, id: category.id)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                .listRowBackground(Theme.card)

                if let errorMessage {
                    Text(errorMessage)
                        .font(Theme.font(.footnote))
                        .foregroundStyle(Theme.error)
                        .listRowBackground(Theme.card)
                }

                Section {
                    VStack(spacing: 8) {
                        Button(action: save) {
                            Text(editing ? "Save changes" : "Add \(noun)")
                                .font(Theme.font(.headline))
                                .foregroundStyle(Theme.onAction)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.actionFill)
                        .controlSize(.large)
                        .disabled(loadingPhoto)

                        if editing {
                            Button(role: .destructive) { confirmingDelete = true } label: {
                                Text("Delete \(noun)")
                                    .font(Theme.font(.body))
                                    .foregroundStyle(Theme.error)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 16)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Theme.card, in: .capsule)
                            }
                            .buttonStyle(.press)
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
            .themedForm()
            .font(Theme.font(.body))
            .tint(Theme.amber)
            .navigationTitle("\(editing ? "Edit" : "Add") \(noun)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label("Back", systemImage: "chevron.left").labelStyle(.iconOnly)
                    }
                }
            }
            .task(id: photo) { await loadLogo() }
            .confirmationDialog("Delete \(noun)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete \(noun)", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Previously recorded expenses stay in Transactions.")
            }
        }
    }

    private var isBill: Bool { subscription.extra.isBill == true }
    private var varies: Bool { subscription.extra.varies == true }
    private var noun: String { isBill ? "Bill" : "Subscription" }

    /// Subscription or bill. The category follows unless the user picked another one.
    private var kind: Binding<Bool> {
        Binding(get: { isBill }, set: { bill in
            if subscription.categoryID == Self.usualCategory(in: categories, isBill: isBill) {
                subscription.categoryID = Self.usualCategory(in: categories, isBill: bill)
            }
            subscription.extra.isBill = bill ? true : nil
            if bill, !subscription.showsInBills { subscription.showsInBills = true; subscription.payment = .onCheck }
        })
    }

    private var paymentDescription: String {
        switch subscription.payment {
        case .automatic: "Records an expense on its billing date when Trekk is active."
        case .onCheck: "Tick it in Bills when you pay to record the expense."
        case .reminder: "Tick it in Bills to track payment without recording an expense."
        }
    }

    private func accountChip(_ name: String, id: UUID?) -> some View {
        let selected = subscription.accountID == id
        return Button {
            subscription.accountID = id
        } label: {
            Text(name)
                .font(Theme.font(.subheadline))
                .foregroundStyle(selected ? Theme.onAction : Theme.text)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(selected ? Theme.actionFill : Theme.raised, in: .capsule)
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func categoryChip(_ name: String, symbol: String, id: UUID?) -> some View {
        let selected = subscription.categoryID == id
        return Button {
            subscription.categoryID = id
        } label: {
            VStack(spacing: 5) {
                IconBadge(symbol: symbol, highlighted: selected)
                Text(name)
                    .font(Theme.font(.caption2))
                    .foregroundStyle(selected ? Theme.apricot : Theme.muted)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.center)
            .frame(width: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func loadLogo() async {
        guard let photo else { loadingPhoto = false; return }
        loadingPhoto = true
        errorMessage = nil
        defer { if !Task.isCancelled { loadingPhoto = false } }
        do {
            guard let data = try await photo.loadTransferable(type: Data.self),
                  !Task.isCancelled,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 256,
                  ] as CFDictionary),
                  let logo = UIImage(cgImage: thumbnail).pngData() else {
                if !Task.isCancelled { errorMessage = "Couldn't load that logo. Try another photo." }
                return
            }
            subscription.logo = logo
        } catch {
            if !Task.isCancelled { errorMessage = "Couldn't load that logo. Try another photo." }
        }
    }

    private func save() {
        switch varies && amountText.isEmpty ? .success(0) : Money.parse(amountText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            subscription.amountSen = sen
            do {
                try repository.saveSubscription(subscription, editing: editing, originalBillingDate: originalBillingDate)
                dismiss()
            } catch { errorMessage = userMessage(for: error) }
        }
    }

    private func delete() {
        do {
            try repository.deleteSubscription(id: subscription.id)
            dismiss()
        } catch { errorMessage = userMessage(for: error) }
    }
}
