import Foundation
import SwiftData
import Testing
@testable import Trekk

/// Made-up people. The shops are public brands and their registered companies. Android has the same cases.
@Suite("Smart names") struct SmartNameTests {
    @Test func people() {
        expect([
            "MOHAMAD HARIZ DANIAL BIN KAMARUL": "Hariz Danial", "PUTERI SOFEA ALYA BINTI HAMDAN": "Puteri Sofea Alya", "LIM JIA HAO": "Lim Jia Hao",
            "NG WEI HONG": "Ng Wei Hong", "KUMAR A/L RAMASAMY": "Kumar", "PRIYA D/O MANIAM": "Priya", "DEVI A P SAMY": "Devi", "LEE ANAK JUGAH": "Lee",
            "SITI NUR AISYAH BT RAZAK": "Siti Nur Aisyah", "ABDUL RAHMAN BIN OSMAN": "Abdul Rahman", "SYED AHMAD FAIZ BIN SYED OMAR": "Syed Ahmad Faiz",
            "Muhd. Irfan Hakim B. Zaki": "Irfan Hakim", "MUHAMMAD HARIZ DANIAL BIN": "Hariz Danial",
            // Only one name would be left.
            "MUHAMMAD ALI": "Muhammad Ali", "MOHD FARID BIN SALLEH": "Mohd Farid",
        ])
    }

    @Test func shops() {
        expect([
            "7E-MALAYSIAN SDN BHD": "7E", "7-ELEVEN MALAYSIA SDN BHD": "7E", "GERBANG ALAF RESTAURANTS SDN BHD": "McDonald's", "99 SPEED MART SDN BHD": "99 Speedmart",
            "KFC TAPAH": "KFC Tapah", "TOUCH N GO": "Touch 'n Go", "MR DIY": "MR.DIY", "MR DIY (M) SDN BHD - TAPAH": "MR.DIY Tapah", "AEON CO. (M) BHD": "AEON",
            "AEON BIG (M) SDN BHD": "AEON BiG", "WATSON'S PERSONAL CARE STORES SDN BHD": "Watsons", "KK SUPERMART & SUPERSTORE SDN BHD": "KK Mart",
            "SUBWAY LUMUT": "Subway Lumut", "MAD HAIR STUDIO": "Mad Hair Studio", "KEDAI KOPI MAJU SDN BHD TAPAH": "Kedai Kopi Maju Tapah", "ABC (M) SDN BHD": "ABC",
            "PAYPAL *SPOTIFY": "Spotify", "SHELL 123456 IPOH": "Shell Ipoh", "SS2 BAKERY": "SS2 Bakery", "UNIVERSITI UITM PERAK": "Universiti UITM Perak",
            "  petronas   KM 12  ": "PETRONAS KM 12", "restoran al-amin": "Restoran Al-Amin", "O'BRIENS CAFE": "O'Briens Cafe", "陈伟强": "陈伟强", "KEDAI ☕️ SDN BHD": "Kedai ☕️", "12345678": "12345678", "": "",
        ])
    }

    /// Looks like a person or a brand and isn't one, or can't be told.
    @Test func doubtfulNamesAreOnlyTidied() {
        expect([
            "MOHAMAD NASI KANDAR": "Mohamad Nasi Kandar", "MOHAMED YUSOF ENTERPRISE": "Mohamed Yusof Enterprise", "NG KIM HUAT TRADING": "Ng Kim Huat Trading",
            "TAMAN BT CAVES": "Taman Bt Caves", "RECYCLE BIN SDN BHD": "Recycle Bin", "KEDAI ANAK MAMI": "Kedai Anak Mami", "GRAB A BITE CAFE": "Grab A Bite Cafe",
            // One company behind two brands.
            "QSR STORES SDN BHD": "QSR Stores", "APPLE ORCHARD CAFE": "Apple Orchard Cafe", "Grabbers Test": "Grabbers Test",
        ])
    }

    @Test func aCompanyGetsItsBrandsCategory() {
        #expect(CategoryRules.categoryName(forMerchant: "GERBANG ALAF RESTAURANTS SDN BHD") == CategoryRules.categoryName(forMerchant: "McDonald's"))
        #expect(CategoryRules.categoryName(forMerchant: "McDonald's") == "Food")
        #expect(CategoryRules.categoryName(forMerchant: "QSR STORES SDN BHD") == nil)
    }

    private func expect(_ examples: [String: String]) {
        for (detected, name) in examples { #expect(SmartName.display(detected) == name, "\(detected)") }
    }

    @Test func whichTextsAreOneMerchant() {
        func same(_ a: String, _ b: String) -> Bool { LearnedName.id(for: a) == LearnedName.id(for: b) }
        #expect(same("7E-MALAYSIAN SDN BHD", "7-ELEVEN MALAYSIA SDN BHD"))
        #expect(same("SHELL 123456 IPOH", "Shell 654321 Ipoh"))
        #expect(same("DEVI A/P SAMY", "DEVI A P SAMY"))
        #expect(same("MOHAMAD HARIZ DANIAL BIN KAMARUL", "MUHD HARIZ DANIAL B KAMARUL"))
        #expect(!same("HARIZ DANIAL BIN KAMARUL", "HARIZ DANIAL BIN OSMAN"))
        #expect(!same("KFC TAPAH", "KFC IPOH"))
        #expect(!same("MAJU SDN BHD", "MAJU PLT"))
        #expect(!same("MAD HAIR STUDIO", "MAD HAIR"))
        // The same record on both phones: Android's test has this id too.
        #expect(LearnedName.id(for: "KEDAI SYNTHETIC SDN BHD").uuidString == "0A351161-0394-8575-994B-4D5CD3C51C89")
        #expect(same("KEDAI SYNTHETIC SDN.BHD.", "KEDAI SYNTHETIC SDN BHD"))
    }
}

@MainActor @Suite("Learned names") struct LearnedNameTests {
    let shop = "KEDAI SYNTHETIC SDN BHD"

    let clock = Clock()
    func phone() throws -> (Phone, Trekk.Account) {
        let phone = try Phone(FakeServer(), clock: clock)
        return (phone, try phone.repo.createAccount(name: "Ryt", provider: .ryt))
    }
    func log(_ phone: Phone, _ account: Trekk.Account, _ name: String, sen: Int = 500) throws -> Trekk.Transaction {
        try phone.bankAlert(account, sen: sen, merchant: name, at: clock.tick())
    }
    func call(_ t: Trekk.Transaction, _ name: String?, _ phone: Phone) throws {
        let now = try #require(try phone.repo.transactions().first { $0.id == t.id })
        var draft = now.duplicate(at: now.occurredAt!)
        draft.merchant = name
        try phone.repo.updateTransaction(id: t.id, draft)
    }
    func name(_ t: Trekk.Transaction, _ phone: Phone) throws -> String? { try phone.repo.transactions().first { $0.id == t.id }?.merchant }

    @Test func aRenameIsUsedForTheNextPayments() throws {
        let (phone, account) = try phone()
        let first = try log(phone, account, shop), second = try log(phone, account, shop), other = try log(phone, account, "KEDAI SYNTHETIC PLT")
        #expect(first.merchant == "Kedai Synthetic" && first.extra.detected == shop)
        try call(first, "Uncle", phone)
        #expect(try name(second, phone) == "Uncle")
        #expect(try name(other, phone) == "Kedai Synthetic")
        let third = try log(phone, account, "Kedai Synthetic (M) Sdn Bhd")
        #expect(third.merchant == "Uncle" && third.extra.detected == "Kedai Synthetic (M) Sdn Bhd")

        // Another name takes its place, also on the row that taught the first.
        try call(third, "Corner shop", phone)
        #expect(try [first, second, third].map { try name($0, phone) } == ["Corner shop", "Corner shop", "Corner shop"])
        #expect(try phone.repo.learnedNames().count == 1)

        // Reset: only rows the user named keep it.
        try phone.repo.forgetLearnedNames(Set(phone.repo.learnedNames().map(\.id)))
        #expect(try [first, second, third].map { try name($0, phone) } == ["Corner shop", "Kedai Synthetic", "Corner shop"])
        #expect(try log(phone, account, shop).merchant == "Kedai Synthetic")
    }

    @Test func theOriginalAndTheBuiltInNameCanBeChosen() throws {
        let (phone, account) = try phone()
        let row = try log(phone, account, shop)
        try call(row, shop, phone)
        #expect(try log(phone, account, shop).merchant == shop)
        try call(row, "Kedai Synthetic", phone)
        #expect(try phone.repo.learnedNames().isEmpty)
        #expect(try log(phone, account, shop).merchant == "Kedai Synthetic")
        // Without a name it stays without, and teaches nothing.
        try call(row, nil, phone)
        try phone.repo.tidyNames()
        #expect(try name(row, phone) == nil)
        #expect(try phone.repo.learnedNames().isEmpty)
    }

    @Test func typedNamesAreNeverTouched() throws {
        let (phone, account) = try phone()
        let typed = try phone.repo.addTransaction(TransactionDraft(type: .expense, amountSen: 500, occurredAt: clock.tick(), accountID: account.id, merchant: "KEDAI SYNTHETIC SDN BHD"))
        try phone.repo.tidyNames()
        #expect(try name(typed, phone) == shop && typed.extra.detected == nil)
        try call(typed, "KEDAI LAIN", phone)
        try phone.repo.tidyNames()
        #expect(try name(typed, phone) == "KEDAI LAIN")
        #expect(try phone.repo.learnedNames().isEmpty)
    }

    /// Rows from before Trekk kept the detected name.
    @Test func olderRowsAreTidiedAndNothingElseChanges() throws {
        let (phone, account) = try phone()
        let food = try phone.repo.createCategory(name: "Synthetic food")
        func old(_ merchant: String, edited: Bool, source: TransactionSource = .notification) -> Trekk.Transaction {
            let at = clock.tick()
            let t = Transaction(id: UUID(), type: .expense, amountSen: 1234, occurredAt: at, accountID: account.id, categoryID: food.id, merchant: merchant, note: "Note",
                                source: source, status: .confirmed, paymentMethod: .card, createdAt: at, updatedAt: edited ? at + 60 : at, loggedBy: "phone")
            phone.repo.context.insert(TransactionModel(t))
            return t
        }
        let rows = [old("Kedai synthetic", edited: false), old("RESTORAN UJIAN", edited: true), old("Lunch with K", edited: true), old("Kedai synthetic", edited: true), old("TYPED NAME", edited: true, source: .manual)]
        try phone.repo.context.save()
        let before = Dictionary(uniqueKeysWithValues: try phone.repo.transactions().map { ($0.id, $0) })
        let balance = try Ledger.balanceSen(for: account, transactions: phone.repo.transactions())
        try phone.repo.tidyNames()
        #expect(try rows.map { try name($0, phone) } == ["Kedai Synthetic", "Restoran Ujian", "Lunch with K", "Kedai Synthetic", "TYPED NAME"])
        for var t in try phone.repo.transactions() {
            t.merchant = before[t.id]?.merchant
            t.extra.detected = nil
            #expect(t == before[t.id])
        }
        #expect(try Ledger.balanceSen(for: account, transactions: phone.repo.transactions()) == balance)
        // Found under both names.
        for query in ["ujian", "RESTORAN UJIAN"] {
            #expect(try Ledger.filter(phone.repo.transactions(), query: query, dateRange: nil, accounts: [account], categories: [food]).count == 1)
        }
        // A capital name the user gives such a row stays.
        try call(rows[2], "LUNCH BOX", phone)
        try phone.repo.tidyNames()
        #expect(try name(rows[2], phone) == "LUNCH BOX")
    }

    @Test func anExportedFileIsNotImportedTwice() throws {
        let (phone, account) = try phone()
        let row = try log(phone, account, shop)
        let asBefore = try WalletCSV.parse(phone.repo.exportCSV().replacingOccurrences(of: "Kedai Synthetic", with: "KEDAI SYNTHETIC"))
        try call(row, "Uncle", phone)
        #expect(try phone.repo.previewCSV(WalletCSV.parse(phone.repo.exportCSV())).rows.isEmpty)
        #expect(try phone.repo.previewCSV(asBefore).rows.isEmpty)
        // Another payment, although only its missing payee says so.
        #expect(try phone.repo.previewCSV(WalletCSV.parse(phone.repo.exportCSV().replacingOccurrences(of: "Uncle", with: ""))).rows.count == 1)
    }

    @Test func peopleWithTheSameShortNameStayTwo() throws {
        let (phone, account) = try phone()
        let rows = [try log(phone, account, "HARIZ DANIAL BIN KAMARUL"), try log(phone, account, "HARIZ DANIAL BIN OSMAN")]
        #expect(rows.allSatisfy { $0.merchant == "Hariz Danial" })
        #expect(rows[0].shop?.key != rows[1].shop?.key)
        try call(rows[0], "Hariz (work)", phone)
        #expect(try name(rows[1], phone) == "Hariz Danial")
        // All branches of a chain are one shop.
        #expect(try log(phone, account, "KFC TAPAH").shop?.key == log(phone, account, "KFC IPOH").shop?.key)
    }

    @Test func namesTravelAndStayApart() async throws {
        let server = FakeServer()
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        let account = try a.repo.createAccount(name: "Ryt", provider: .ryt)
        try await a.logIn()
        try await b.logIn()
        let row = try log(a, account, shop)
        await a.engine.sync()
        await b.engine.sync()
        #expect(try name(row, b) == "Kedai Synthetic")
        let quiet = try a.repo.outgoing(skipping: []).isEmpty
        #expect(quiet)
        try a.repo.tidyNames()
        #expect(try a.repo.outgoing(skipping: []).isEmpty)  // nobody uploads what every phone works out

        try call(row, "Uncle", a)
        await a.engine.sync()
        await b.engine.sync()
        #expect(try log(b, try b.account("Ryt"), shop, sen: 700).merchant == "Uncle")
        // Forgotten on one, learned again on the other.
        try b.repo.forgetLearnedNames(Set(b.repo.learnedNames().map(\.id)))
        await b.engine.sync()
        await a.engine.sync()
        #expect(try a.repo.learnedNames().isEmpty)
        try call(row, "Uncle Two", a)
        await a.engine.sync()
        await b.engine.sync()
        #expect(try b.repo.learnedNames().map(\.name) == ["Uncle Two"])
        #expect(try Set(b.confirmed().map(\.merchant)) == ["Uncle Two"])
    }
}
