import Foundation

// How an account's card looks: its logo, colours and icon. The ids are stored and synced, and are the same on Android
// (CardStyle.kt), so never rename one. The picture of a logo is `logo_<id>` in the asset catalog.

struct BankLogo: Identifiable, Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case bank, ewallet, saving

        var label: String {
            switch self {
            case .bank: "Bank"
            case .ewallet: "E-Wallet"
            case .saving: "Savings"
            }
        }
    }

    let id: String
    let name: String
    let kind: Kind
    /// The card's glow while the user hasn't chosen a design.
    let glow: Int

    var imageName: String { "logo_\(id)" }

    /// The provider whose alerts belong to this logo, for a new account.
    var provider: Provider? { Provider.allCases.first { $0.logoID == id } }

    static let all: [BankLogo] = [
        BankLogo(id: "maybank", name: "Maybank", kind: .bank, glow: 0xF2B632),
        BankLogo(id: "cimb", name: "CIMB", kind: .bank, glow: 0xD8232A),
        BankLogo(id: "publicbank", name: "Public Bank", kind: .bank, glow: 0xD7263D),
        BankLogo(id: "rhb", name: "RHB", kind: .bank, glow: 0x1B75BC),
        BankLogo(id: "hongleong", name: "Hong Leong Bank", kind: .bank, glow: 0x2563C9),
        BankLogo(id: "ambank", name: "AmBank", kind: .bank, glow: 0xE4343B),
        BankLogo(id: "bankislam", name: "Bank Islam", kind: .bank, glow: 0xF0205F),
        BankLogo(id: "bankrakyat", name: "Bank Rakyat", kind: .bank, glow: 0x2A78C8),
        BankLogo(id: "muamalat", name: "Bank Muamalat", kind: .bank, glow: 0xF28C28),
        BankLogo(id: "bsn", name: "BSN", kind: .bank, glow: 0x1FA3A0),
        BankLogo(id: "agrobank", name: "Agrobank", kind: .bank, glow: 0xE0262D),
        BankLogo(id: "affin", name: "Affin Bank", kind: .bank, glow: 0x2B7BD6),
        BankLogo(id: "alliance", name: "Alliance Bank", kind: .bank, glow: 0x2F6FC4),
        BankLogo(id: "mbsb", name: "MBSB Bank", kind: .bank, glow: 0x1E88D0),
        BankLogo(id: "alrajhi", name: "Al Rajhi Bank", kind: .bank, glow: 0x4B4BE0),
        BankLogo(id: "uob", name: "UOB", kind: .bank, glow: 0x2D5FC0),
        BankLogo(id: "ocbc", name: "OCBC", kind: .bank, glow: 0xE3322B),
        BankLogo(id: "hsbc", name: "HSBC", kind: .bank, glow: 0xDB2B2B),
        BankLogo(id: "stanchart", name: "Standard Chartered", kind: .bank, glow: 0x2FB457),
        BankLogo(id: "ryt", name: "Ryt Bank", kind: .bank, glow: 0x4AA3E8),
        BankLogo(id: "gxbank", name: "GXBank", kind: .bank, glow: 0x8A4DE8),
        BankLogo(id: "aeon", name: "AEON Bank", kind: .bank, glow: 0xF032B8),
        BankLogo(id: "boostbank", name: "Boost Bank", kind: .bank, glow: 0xF0243F),
        BankLogo(id: "kafdigital", name: "KAF Digital Bank", kind: .bank, glow: 0xE07A32),
        BankLogo(id: "tng", name: "Touch 'n Go", kind: .ewallet, glow: 0x2B7BE0),
        BankLogo(id: "mae", name: "MAE", kind: .ewallet, glow: 0xFFD91A),
        BankLogo(id: "boost", name: "Boost", kind: .ewallet, glow: 0xF0243F),
        BankLogo(id: "grab", name: "GrabPay", kind: .ewallet, glow: 0x1DB954),
        BankLogo(id: "shopeepay", name: "ShopeePay", kind: .ewallet, glow: 0xEE5A2D),
        BankLogo(id: "bigpay", name: "BigPay", kind: .ewallet, glow: 0x2FA8E0),
        BankLogo(id: "setel", name: "Setel", kind: .ewallet, glow: 0x1FA8FF),
        BankLogo(id: "spay", name: "S Pay Global", kind: .ewallet, glow: 0xFF7F1A),
        BankLogo(id: "merchantrade", name: "Merchantrade", kind: .ewallet, glow: 0xE0403A),
        BankLogo(id: "aeonwallet", name: "AEON Wallet", kind: .ewallet, glow: 0xB0308F),
        BankLogo(id: "wise", name: "Wise", kind: .ewallet, glow: 0x8FD66B),
        BankLogo(id: "tabunghaji", name: "Tabung Haji", kind: .saving, glow: 0x8BC540),
        BankLogo(id: "asnb", name: "ASNB", kind: .saving, glow: 0x3A5CF0),
        BankLogo(id: "epf", name: "EPF", kind: .saving, glow: 0xD83A3A),
        BankLogo(id: "stashaway", name: "StashAway", kind: .saving, glow: 0x2F7FE0),
        BankLogo(id: "versa", name: "Versa", kind: .saving, glow: 0x2A8CB0),
        BankLogo(id: "wahed", name: "Wahed", kind: .saving, glow: 0xF2C52E),
    ]

    static func find(_ id: String?) -> BankLogo? { all.first { $0.id == id } }
}

struct CardDesign: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    /// The colour in the bottom right corner. Nil has none.
    let glow: Int?
    /// A light card, with dark text.
    var isLight = false

    static let all: [CardDesign] = [
        CardDesign(id: "obsidian", name: "Obsidian", glow: nil),
        CardDesign(id: "midnight", name: "Midnight", glow: 0x2F6BFF),
        CardDesign(id: "sky", name: "Sky", glow: 0x4AA3E8),
        CardDesign(id: "emerald", name: "Emerald", glow: 0x18B07B),
        CardDesign(id: "amethyst", name: "Amethyst", glow: 0x8A4DE8),
        CardDesign(id: "orchid", name: "Orchid", glow: 0xF04A9A),
        CardDesign(id: "rosegold", name: "Rose Gold", glow: 0xE79AA6),
        CardDesign(id: "crimson", name: "Crimson", glow: 0xE0353F),
        CardDesign(id: "sunset", name: "Sunset", glow: 0xF9732E),
        CardDesign(id: "gold", name: "Gold", glow: 0xD9A833),
        CardDesign(id: "silver", name: "Silver", glow: 0xB8BEC8),
        CardDesign(id: "glacier", name: "Glacier", glow: nil, isLight: true),
    ]

    static func find(_ id: String?) -> CardDesign? { all.first { $0.id == id } }
}

struct CardIcon: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let symbolName: String

    static let all: [CardIcon] = [
        CardIcon(id: "card", name: "Card", symbolName: "creditcard.fill"),
        CardIcon(id: "bank", name: "Bank", symbolName: "building.columns"),
        CardIcon(id: "cash", name: "Cash", symbolName: "banknote"),
        CardIcon(id: "wallet", name: "Wallet", symbolName: "wallet.bifold"),
        CardIcon(id: "savings", name: "Savings", symbolName: "chart.line.uptrend.xyaxis"),
        CardIcon(id: "work", name: "Work", symbolName: "briefcase"),
        CardIcon(id: "family", name: "Family", symbolName: "person.2"),
        CardIcon(id: "phone", name: "Phone", symbolName: "iphone"),
        CardIcon(id: "paylater", name: "PayLater", symbolName: "calendar.badge.clock"),
    ]

    static func find(_ id: String?) -> CardIcon? { all.first { $0.id == id } }
}

extension AccountExtra {
    /// Stored in `logo` when the user wants the plain icon although the provider has a logo.
    static let noLogo = "none"
}

extension Provider {
    /// The logo a card gets by itself.
    var logoID: String? {
        switch self {
        case .maybank: "maybank"
        case .gxbank: "gxbank"
        case .ryt: "ryt"
        case .tng: "tng"
        case .bankIslam: "bankislam"
        case .aeon: "aeon"
        case .cash, .creditCard, .paylater, .other: nil
        }
    }

    var iconID: String {
        switch self {
        case .cash: "cash"
        case .creditCard: "card"
        case .paylater: "paylater"
        default: "bank"
        }
    }
}

/// What a card shows, from the user's choices or else from the provider.
struct CardStyle: Equatable, Sendable {
    let logo: BankLogo?
    let icon: CardIcon
    let design: CardDesign
    /// Under the account's name.
    let kind: String
    /// A linked PayLater profile can supply its provider image without changing stored card choices.
    let payLaterAccountID: UUID?

    init(provider: Provider, extra: AccountExtra, accountID: UUID? = nil) {
        // A logo from a newer version than this one falls back to the provider's.
        let logo = extra.logo == AccountExtra.noLogo ? nil : BankLogo.find(extra.logo) ?? BankLogo.find(provider.logoID)
        self.logo = logo
        payLaterAccountID = provider == .paylater && extra.logo == nil && extra.icon == nil ? accountID : nil
        icon = CardIcon.find(extra.icon) ?? CardIcon.find(provider.iconID)!
        design = CardDesign.find(extra.design) ?? logo.map { CardDesign(id: "", name: "Automatic", glow: $0.glow) } ?? CardDesign.all[0]
        kind = switch provider {
        case .cash, .creditCard, .paylater: provider.displayName
        default: (logo ?? BankLogo.find(provider.logoID))?.kind.label ?? "Account"
        }
    }
}

extension Account {
    var style: CardStyle { CardStyle(provider: provider, extra: extra, accountID: id) }
}
