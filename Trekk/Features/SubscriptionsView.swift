import ImageIO
import PhotosUI
import SwiftData
import SwiftUI

struct SubscriptionCards: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]

    @Query(sort: \SubscriptionModel.nextBillingDate) private var models: [SubscriptionModel]
    @State private var form: Subscription?
    @State private var editing = false
    @State private var recentlyTicked: UUID?
    @State private var recentPayment: Transaction?
    @State private var errorMessage: String?

    var body: some View {
        let subscriptions = models.map(\.value)
        let hasPaymentControls = subscriptions.contains(where: \.showsInBills)
        let undoablePayment = recentPayment.flatMap { payment in
            subscriptions.contains { $0.latestPaymentID == payment.id } ? payment : nil
        }
        Section("Subscriptions") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("\(Money.format(Subscription.monthlyTotal(for: subscriptions)))/mo")
                        .font(Theme.font(.headline, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    AddPill {
                        editing = false
                        form = Subscription(categoryID: categories.first {
                            CategoryRules.categoryKey($0.name) == CategoryRules.categoryKey(CategoryRules.subscriptions)
                        }?.id)
                    }
                    .accessibilityLabel("Add Subscription")
                }

                if let payment = undoablePayment {
                    HStack {
                        Text("Logged \(payment.merchant ?? "subscription")")
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Button("Undo") { undo(payment) }
                            .font(Theme.font(.subheadline, weight: .semibold))
                            .foregroundStyle(Theme.apricot)
                            .buttonStyle(.plain)
                            .frame(minHeight: 44)
                    }
                    .padding(.horizontal, 12)
                    .background(Theme.raised, in: .rect(cornerRadius: 12))
                }

                ForEach(subscriptions) { subscription in
                    if subscription.id != subscriptions.first?.id {
                        Divider().padding(.leading, hasPaymentControls ? 102 : 52)
                    }
                    HStack(spacing: 6) {
                        if subscription.showsInBills {
                            let payment = undoablePayment.flatMap {
                                $0.subscriptionPayment?.subscriptionID == subscription.id ? $0 : nil
                            }
                            tickButton(for: subscription, undoablePayment: payment)
                        } else if hasPaymentControls {
                            Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                        }
                        Button {
                            editing = true
                            form = subscription
                        } label: {
                            subscriptionRow(subscription)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if subscriptions.isEmpty {
                    Text("Add a subscription to track its monthly cost.")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(16)
            .card(radius: 18)
            .cardListRow()
            .sheet(item: $form) { subscription in
                SubscriptionForm(repository: repository, accounts: accounts, categories: categories,
                                 subscription: subscription, editing: editing)
            }
        }
        .alert("Couldn't update subscription", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .task(id: recentPayment?.id ?? recentlyTicked) {
            guard let tick = recentPayment?.id ?? recentlyTicked else { return }
            do { try await Task.sleep(for: .seconds(recentPayment == nil ? 1.2 : 6)) } catch { return }
            guard !Task.isCancelled, (recentPayment?.id ?? recentlyTicked) == tick else { return }
            recentlyTicked = nil
            recentPayment = nil
        }
    }

    private func tickButton(for subscription: Subscription, undoablePayment: Transaction?) -> some View {
        let checked = undoablePayment != nil || (recentPayment == nil && recentlyTicked == subscription.id)
        return Button {
            if let undoablePayment {
                undo(undoablePayment)
                return
            }
            guard !checked else { return }
            do {
                recentPayment = try repository.tickSubscriptionBill(id: subscription.id, billingDate: subscription.nextBillingDate)
                recentlyTicked = subscription.id
            } catch {
                errorMessage = userMessage(for: error)
            }
        } label: {
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .font(Theme.font(.title3))
                .foregroundStyle(checked ? Theme.income : Theme.amber)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(checked && undoablePayment == nil)
        .accessibilityLabel(undoablePayment != nil ? "Undo payment for \(subscription.name)"
                            : checked ? "Completed" : "Tick \(subscription.name)")
        .accessibilityHint(undoablePayment != nil ? "Removes the expense and restores the previous billing date"
                           : subscription.payment == .onCheck ? "Records an expense and advances the billing date"
                           : "Advances the billing date")
    }

    private func undo(_ payment: Transaction) {
        do {
            try repository.deleteTransaction(id: payment.id)
            recentPayment = nil
            recentlyTicked = nil
        } catch RepositoryError.notFound {
            recentPayment = nil
            recentlyTicked = nil
        } catch {
            errorMessage = userMessage(for: error)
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
                Text("\(subscription.cycle.title) · \(billingDate(subscription))")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            Text(Money.format(subscription.amountSen))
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

private struct SubscriptionLogo: View {
    let data: Data?

    var body: some View {
        ZStack {
            Theme.raised
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(Theme.apricot)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct SubscriptionForm: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    let editing: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var subscription: Subscription
    @State private var amountText: String
    @State private var photo: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var errorMessage: String?
    @State private var confirmingDelete = false

    init(repository: Repository, accounts: [Account], categories: [Category], subscription: Subscription, editing: Bool) {
        self.repository = repository
        self.accounts = accounts
        self.categories = categories
        self.editing = editing
        _subscription = State(initialValue: subscription)
        _amountText = State(initialValue: editing ? Money.plain(subscription.amountSen) : "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Service name") {
                    ClearableTextField(title: "e.g. Netflix, Spotify, Gym", text: $subscription.name)
                }
                .listRowBackground(Theme.card)

                Section("Amount") {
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
                    .buttonStyle(.plain)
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
                }
                .listRowBackground(Theme.card)

                Section {
                    Toggle(isOn: $subscription.showsInBills) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Show payment checkbox")
                            Text("Tick each billing cycle in Subscriptions.")
                                .font(Theme.font(.caption))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    if subscription.showsInBills {
                        Picker("How is it paid?", selection: $subscription.payment) {
                            ForEach(SubscriptionPayment.allCases, id: \.self) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        Text(subscription.payment == .onCheck
                            ? "Ticking records an expense and advances the billing date."
                            : "Ticking advances the date. Use this if a bank alert already records the expense.")
                            .font(Theme.font(.caption))
                            .foregroundStyle(Theme.muted)

                        Text("Account")
                            .font(Theme.font(.caption, weight: .semibold))
                            .foregroundStyle(Theme.muted)
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                if subscription.payment == .reminder {
                                    accountChip("None", id: nil)
                                }
                                ForEach(accounts) { account in
                                    accountChip(account.name, id: account.id)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                        if accounts.isEmpty && subscription.payment == .onCheck {
                            Text("Add an account in More to record an expense when you tick this bill.")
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
                        .foregroundStyle(.red)
                        .listRowBackground(Theme.card)
                }
                if editing {
                    Button("Delete Subscription", role: .destructive) { confirmingDelete = true }
                        .listRowBackground(Theme.card)
                }
            }
            .themedForm()
            .font(Theme.font(.body))
            .tint(Theme.amber)
            .navigationTitle(editing ? "Edit Subscription" : "Add Subscription")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Label("Back", systemImage: "chevron.left").labelStyle(.iconOnly)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) {
                    Text(editing ? "Save Changes" : "Add Subscription")
                        .font(Theme.font(.headline))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(loadingPhoto)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(Theme.background)
            }
            .task(id: photo) { await loadLogo() }
            .confirmationDialog("Delete Subscription?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete Subscription", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Previously recorded expenses stay in Transactions.")
            }
        }
    }

    private func accountChip(_ name: String, id: UUID?) -> some View {
        let selected = subscription.accountID == id
        return Button {
            subscription.accountID = id
        } label: {
            Text(name)
                .font(Theme.font(.subheadline))
                .foregroundStyle(selected ? Theme.apricot : Theme.text)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(selected ? Theme.amberWash : Theme.raised, in: .capsule)
        }
        .buttonStyle(.plain)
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
        .buttonStyle(.plain)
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
        switch Money.parse(amountText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            subscription.amountSen = sen
            do {
                try repository.saveSubscription(subscription, editing: editing)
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
