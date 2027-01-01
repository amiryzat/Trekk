import PhotosUI
import SwiftData
import SwiftUI

struct SubscriptionCards: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    /// Electricity, water, rent and so on, listed apart from subscriptions.
    var bills = false
    /// The page presents the form, never a row: iOS builds a sheet that hangs on a list row anew when Trekk comes back.
    @Binding var form: SubscriptionForm.Presentation?

    @Query(sort: \SubscriptionModel.nextBillingDate) private var models: [SubscriptionModel]

    var body: some View {
        let subscriptions = models.map(\.value).filter { ($0.extra.isBill == true) == bills }
        Section {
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
        } header: {
            Text(bills ? "Bills" : "Subscriptions").foregroundStyle(Theme.muted).cardAlignedHeader().accessibilityAddTraits(.isHeader)
        }
    }

    private func billingDate(_ subscription: Subscription) -> String {
        subscription.nextBillingDate.formatted(
            Date.FormatStyle(timeZone: Ledger.timeZone).day().month(.abbreviated).locale(Locale(identifier: "en_MY"))
        )
    }

    private func subscriptionRow(_ subscription: Subscription) -> some View {
        HStack(spacing: 12) {
            SubscriptionLogo(data: subscription.logo, empty: categories.first { $0.id == subscription.categoryID }?.symbol(of: subscription.extra) ?? "arrow.triangle.2.circlepath")
                .frame(width: 46, height: 46)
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
    var empty = "arrow.triangle.2.circlepath"

    var body: some View {
        // Stored crops fill the square. Older rectangular logos stay fully visible.
        Theme.badgeFill
            .overlay {
                if let data, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
                } else {
                    TrekkGlyph(empty, size: 23)
                        .foregroundStyle(Theme.accentIcon)
                }
            }
            .clipped()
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

    @State private var draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Kept private var subscription: Subscription
    @Kept private var amountText: String
    @State private var chooser = PictureChooser(.logo)
    @State private var issue: FormIssue?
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
        let draft = FormDraft(subscription.extra.isBill == true ? "bill" : "subscription", editing ? subscription.id.uuidString : nil, of: editing ? subscription : nil, in: repository.defaults)
        _draft = State(initialValue: draft)
        _subscription = Kept(subscription, "subscription", draft)
        _amountText = Kept(editing && subscription.amountSen > 0 ? Money.plain(subscription.amountSen) : "", "amountText", draft)
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                if !editing { KindSelector("Kind", selection: kind, options: [false, true]) { $0 ? "Bill" : "Subscription" } }

                Section {
                    HStack(spacing: 14) {
                        LogoButton(chooser: chooser, logo: $subscription.logo)
                        ClearableTextField(title: isBill ? "e.g. Electricity, Water, Rent" : "e.g. Netflix, Spotify, Gym", text: $subscription.name)
                            .font(Theme.font(.headline))
                    }
                    .padding(.vertical, 4)
                    .formField(.name, $issue, subscription.name)
                    MoneyField(title: varies ? "Usual amount (optional)" : "0.00", text: $amountText)
                        .formField(.amount, $issue, amountText)
                    Toggle("Amount changes every time", isOn: Binding(get: { varies }, set: { on in
                        subscription.extra.varies = on ? true : nil
                        if on, subscription.payment == .automatic { subscription.payment = .onCheck }
                    }))
                    .tint(Theme.controlAccent)
                    CategoryPicker(categories: categories, selection: .pick($subscription.categoryID, $subscription.extra))
                    if subscription.showsInBills {
                        AccountPicker(accounts: accounts, selection: $subscription.accountID, none: "None")
                            .formField(.account, $issue, subscription.accountID)
                        PaymentMethodPicker(title: "Paid with", selection: $subscription.paymentMethod)
                    }
                }
                .listRowBackground(Theme.card)

                Section("Billing") {
                    SegmentedSelector("Billing cycle", selection: $subscription.cycle, options: BillingCycle.allCases) { $0.title }
                    DatePicker("Next billing date", selection: $subscription.nextBillingDate, displayedComponents: .date)
                    Toggle("Has an end date", isOn: Binding(get: { subscription.extra.endsOn != nil }, set: { on in
                        subscription.extra.endsOn = on ? Ledger.calendar.date(byAdding: .year, value: 1, to: subscription.nextBillingDate) : nil
                    }))
                    .tint(Theme.controlAccent)
                    if let last = subscription.extra.endsOn {
                        DatePicker("Last day", selection: Binding(get: { last }, set: { subscription.extra.endsOn = $0 }), displayedComponents: .date)
                    }
                }
                .environment(\.calendar, Ledger.calendar)
                .environment(\.timeZone, Ledger.timeZone)
                .listRowBackground(Theme.card)

                Section("Payment") {
                    if !isBill { Toggle("Show in Bills", isOn: $subscription.showsInBills).tint(Theme.controlAccent) }
                    if subscription.showsInBills {
                        VStack(alignment: .leading, spacing: 10) {
                            SegmentedSelector("How is it paid?", selection: $subscription.payment, options: varies ? [.onCheck, .reminder] : SubscriptionPayment.allCases) { $0.title }
                            Text(subscription.payment.note(hasAccount: subscription.accountID != nil))
                                .font(Theme.font(.footnote))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
                .listRowBackground(Theme.card)

                Section {
                    if editing {
                        let layout = textSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: 12))
                            : AnyLayout(HStackLayout(spacing: 12))
                        layout {
                            Button(role: .destructive) { confirmingDelete = true } label: {
                                Text("Delete").besideButton(Theme.error)
                            }
                            Button(action: save) { Text("Save changes").besideButton(Theme.apricot, fill: Theme.amberWash) }
                                .disabled(chooser.isLoading)
                        }
                        .buttonStyle(.press)
                    } else {
                        Button(action: save) {
                            Text("Add \(noun)")
                                .font(Theme.font(.headline))
                                .foregroundStyle(Theme.onAction)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.actionFill)
                        .controlSize(.large)
                        .disabled(chooser.isLoading)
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
                    Button { dismiss.discarding(draft) } label: {
                        Label("Back", glyph: "chevron.left").labelStyle(.iconOnly)
                    }
                }
            }
            .crops(chooser) { subscription.logo = $0 }
            .alert("Delete \(noun)?", isPresented: $confirmingDelete) {
                Button("Delete \(noun)", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Previously recorded expenses stay in Transactions.")
            }
        }
        .ends(draft)
    }

    private var isBill: Bool { subscription.extra.isBill == true }
    private var varies: Bool { subscription.extra.varies == true }
    private var noun: String { isBill ? "Bill" : "Subscription" }

    /// Subscription or bill. The category follows unless the user picked another one.
    private var kind: Binding<Bool> {
        Binding(get: { isBill }, set: { bill in
            if subscription.categoryID == Self.usualCategory(in: categories, isBill: isBill) {
                subscription.categoryID = Self.usualCategory(in: categories, isBill: bill)
                subscription.extra.take(nil)
            }
            subscription.extra.isBill = bill ? true : nil
            if bill, !subscription.showsInBills { subscription.showsInBills = true; subscription.payment = .onCheck }
        })
    }

    private func save() {
        switch varies && amountText.isEmpty ? .success(0) : Money.parse(amountText) {
        case .failure(let error): issue = FormIssue(.amount, message(for: error))
        case .success(let sen):
            subscription.amountSen = sen
            do {
                try repository.saveSubscription(subscription, editing: editing, originalBillingDate: originalBillingDate)
                dismiss()
            } catch { issue = FormIssue(error, .name, .amount, .account) }
        }
    }

    private func delete() {
        do {
            try repository.deleteSubscription(id: subscription.id)
            dismiss()
        } catch { issue = FormIssue(error) }
    }
}
