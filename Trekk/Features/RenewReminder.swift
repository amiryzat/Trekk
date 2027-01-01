import Foundation

/// A build signed with a free Apple account opens for 7 days. The Mac renews it by itself (`install-iphone.sh auto`, from 4 days
/// before the end); when it couldn't, this says so at 9:00 three days and one day before Trekk stops opening. Android says the same.
/// Planned each time Trekk starts, also in the background for a payment, so a renewed build moves it to the new date.
enum RenewReminder {
    static let prefix = "trekk.renew."

    @MainActor static func plan(_ repository: Repository) {
        // The simulator and App Store builds have no such file, and nothing to renew.
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }
        let ends = profile.flatMap(expiry)
        PlannedAlerts.set(ends.map { alerts(expiry: $0, now: .now) } ?? [], for: prefix)
        // Written only when it changed, or every start would be a change to upload.
        if let ends, (try? repository.items(Renewal.self))?.first?.expiry != ends { try? repository.save(Renewal(expiry: ends)) }
    }

    /// The profile is a signed envelope around a plain property list.
    static func expiry(in profile: Data) -> Date? {
        guard let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex) else { return nil }
        struct Profile: Decodable { let ExpirationDate: Date }
        return try? PropertyListDecoder().decode(Profile.self, from: profile[start.lowerBound..<end.upperBound]).ExpirationDate
    }

    static func alerts(expiry: Date, now: Date) -> [PlannedAlerts.Alert] {
        let time = expiry.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone))
        return [3, 1].compactMap { days in
            guard let day = Ledger.calendar.date(byAdding: .day, value: -days, to: expiry),
                  let fire = Ledger.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > now else { return nil }
            return .init(id: prefix + String(days), title: "Trekk stops opening \(days == 1 ? "tomorrow" : "in \(days) days")",
                         body: "It works until \(time). Open your Mac on the same Wi-Fi and unlock this iPhone, and it renews itself within an hour. If iOS asks, trust it in Settings → General → VPN & Device Management.",
                         sounds: true, fire: fire)
        }
    }
}
