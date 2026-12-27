import SwiftData
import SwiftUI
import UserNotifications

/// Dates to remember. A repeating one moves to its next date when it is ticked.
struct RemindersView: View {
    let repository: Repository

    @Environment(\.scenePhase) private var scenePhase
    @Query private var items: [ItemModel]
    @State private var form: Reminder?
    @State private var alertsOff = false
    @State private var errorMessage: String?

    var body: some View {
        let reminders = items.values(Reminder.self).sorted { ($0.at, $0.title) < ($1.at, $1.title) }
        let open = reminders.filter { $0.done != true }, done = reminders.filter { $0.done == true }
        List {
            if alertsOff && !open.isEmpty {
                Button {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    CardRow(symbol: "bell.slash", title: "Notifications are off", subtitle: "Turn them on in Settings to be reminded")
                }
                .buttonStyle(.press)
                .cardListRow()
            }
            rows(open)
            if !done.isEmpty {
                Section { rows(done) } header: { Text("Done").foregroundStyle(Theme.muted).cardAlignedHeader() }
            }
        }
        .listStyle(.plain)
        .themedScroll()
        .emptyPage(reminders.isEmpty, "No reminders", systemImage: "bell")
        .navigationTitle("Reminders")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { form = Reminder(at: Self.nextHour()) } label: { Label("Add reminder", systemImage: "plus") }
            }
        }
        .sheet(item: $form) { reminder in
            ReminderForm(repository: repository, reminder: reminder, editing: reminders.contains { $0.id == reminder.id })
        }
        .task(id: scenePhase) {
            alertsOff = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func rows(_ reminders: [Reminder]) -> some View {
        ForEach(reminders) { reminder in
            let done = reminder.done == true
            HStack(spacing: 4) {
                Button { toggle(reminder) } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                        .font(Theme.font(.title2))
                        .foregroundStyle(done ? Theme.income : Theme.accentIcon)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .accessibilityLabel(done ? "Mark \(reminder.title) not done" : "Mark \(reminder.title) done")
                Button { form = reminder } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(reminder.title)
                            .font(Theme.font(.headline, weight: .semibold))
                            .strikethrough(done)
                            .foregroundStyle(done ? Theme.muted : Theme.text)
                        Text(detail(reminder))
                            .font(Theme.font(.caption))
                            .foregroundStyle(!done && reminder.at < .now ? Theme.warning : Theme.muted)
                        if let note = reminder.note {
                            Text(note).font(Theme.font(.caption)).foregroundStyle(Theme.muted).lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.press)
            }
            .padding(EdgeInsets(top: 10, leading: 6, bottom: 10, trailing: 14))
            .card()
            .cardListRow()
            .swipeActions {
                Button("Delete", role: .destructive) { attempt { try repository.deleteItem(reminder.id) } }
            }
        }
    }

    private func detail(_ reminder: Reminder) -> String {
        let time = reminder.at.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone))
        let late = reminder.done != true && reminder.at < .now
        return [late ? "Overdue" : nil, time, reminder.cycle.flatMap(RepeatCycle.init(rawValue:))?.title].compactMap { $0 }.joined(separator: " · ")
    }

    private func toggle(_ reminder: Reminder) {
        var changed = reminder.completed(now: .now)
        if reminder.done == true { changed = reminder; changed.done = nil }
        attempt { try repository.save(changed) }
    }

    private func attempt(_ change: () throws -> Void) {
        do { try change() } catch { errorMessage = userMessage(for: error) }
    }

    private static func nextHour() -> Date {
        Ledger.calendar.nextDate(after: .now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? .now
    }
}

private struct ReminderForm: View {
    let repository: Repository
    let editing: Bool
    private let start: Reminder

    private let draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var reminder: Reminder
    @Kept private var note: String
    @State private var errorMessage: String?

    init(repository: Repository, reminder: Reminder, editing: Bool) {
        self.repository = repository
        self.editing = editing
        start = reminder
        let draft = FormDraft("reminder", editing ? reminder.id.uuidString : nil, of: editing ? reminder : nil, in: repository.defaults)
        self.draft = draft
        _reminder = Kept(reminder, "reminder", draft)
        _note = Kept(reminder.note ?? "", "note", draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ClearableTextField(title: "What to remember", text: $reminder.title)
                    DatePicker("When", selection: $reminder.at)
                        .environment(\.calendar, Ledger.calendar)
                        .environment(\.timeZone, Ledger.timeZone)
                    Picker("Repeat", selection: $reminder.cycle) {
                        Text("Never").tag(String?.none)
                        ForEach(RepeatCycle.allCases, id: \.self) { Text($0.title).tag(Optional($0.rawValue)) }
                    }.tint(Theme.muted)
                }
                .listRowBackground(Theme.card)
                Section { ClearableTextField(title: "Note (optional)", text: $note, axis: .vertical) }.listRowBackground(Theme.card)
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card)
                }
            }
            .themedForm()
            .tint(Theme.amber)
            .navigationTitle(editing ? "Edit reminder" : "New reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .ends(draft)
    }

    private func save() {
        reminder.title = reminder.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reminder.title.isEmpty else { errorMessage = "Enter what to remember."; return }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        reminder.note = text.isEmpty ? nil : text
        if reminder.at != start.at || reminder.day == nil { reminder.day = Ledger.calendar.component(.day, from: reminder.at) }
        do {
            try repository.save(reminder)
            TrekkNotification.requestPermission()
            dismiss()
        } catch { errorMessage = userMessage(for: error) }
    }
}

/// Keeps the planned notifications in step with the reminders: when Trekk opens, after each change and after a sync.
struct ReminderScheduler: View {
    private struct Key: Equatable { let active: Bool, reminders: [Reminder] }
    nonisolated static let prefix = "trekk.reminder."

    @Environment(\.scenePhase) private var scenePhase
    @Query private var items: [ItemModel]

    init() {
        let kind = Reminder.kind
        _items = Query(filter: #Predicate { $0.kind == kind })
    }

    var body: some View {
        let reminders = items.values(Reminder.self)
        Color.clear.task(id: Key(active: scenePhase == .active, reminders: reminders)) {
            PlannedAlerts.set(Self.alerts(reminders, now: .now), for: Self.prefix)
        }
    }

    /// A repeating reminder also shows on its later dates while nobody has ticked it.
    static func alerts(_ reminders: [Reminder], now: Date) -> [PlannedAlerts.Alert] {
        reminders.flatMap { reminder -> [PlannedAlerts.Alert] in
            var alerts: [PlannedAlerts.Alert] = []
            var time = now
            while alerts.count < PlannedAlerts.limit, let next = reminder.next(after: time) {
                alerts.append(.init(id: "\(prefix)\(reminder.id).\(Int(next.timeIntervalSince1970))", title: reminder.title,
                                    body: reminder.note ?? "", sounds: true, fire: next))
                time = next
            }
            return alerts
        }
    }
}
