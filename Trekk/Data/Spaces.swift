import Foundation
import SwiftData

/// One store and its settings for each person who uses this phone, and one for what is recorded without an account.
/// Signing in, signing out and switching only choose which one is open. Nothing is moved, mixed or erased.
///
/// The first space has the id "": the store and settings Trekk has always used, so an update changes nothing.
@MainActor final class Spaces {
    static let shared = Spaces(device: .standard) { id in
        do {
            guard !id.isEmpty else { return try Store.container() }
            let folder = URL.applicationSupportDirectory.appending(path: "Spaces")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return try Store.container(url: folder.appending(path: "\(id).store"))
        } catch { fatalError("Could not open the on-device store: \(error)") }
    }

    private static let openKey = "trekk.space", idsKey = "trekk.spaces"

    /// Settings of the phone itself, such as who is signed out.
    let device: UserDefaults
    private let container: (String) -> ModelContainer
    private let now: () -> Date
    /// Kept for as long as Trekk runs: a file must not be open twice, and work that started in a space ends in it.
    private var opened: [String: Repository] = [:]
    /// A context doesn't keep its container.
    private var containers: [ModelContainer] = []

    init(device: UserDefaults, now: @escaping () -> Date = { Date() }, container: @escaping (String) -> ModelContainer) {
        self.device = device
        self.now = now
        self.container = container
    }

    /// Around a store that is open already, for tests. Other spaces are in memory.
    convenience init(_ first: Repository) {
        self.init(device: first.device, now: first.now) { _ in try! Store.container(inMemory: true) }
        opened[""] = first
        containers.append(first.context.container)
    }

    /// One value decides who is on screen, so Trekk can be stopped at any moment without mixing two people.
    var openID: String { device.string(forKey: Self.openKey) ?? "" }
    var current: Repository { repository(openID) }

    /// The last one used comes first.
    private var ids: [String] { device.stringArray(forKey: Self.idsKey) ?? [""] }

    func repository(_ id: String) -> Repository {
        if let repository = opened[id] { return repository }
        let container = container(id)
        containers.append(container)
        let repository = Repository(context: container.mainContext, now: now, defaults: settings(id), device: device)
        opened[id] = repository
        return repository
    }

    private func settings(_ id: String) -> UserDefaults { id.isEmpty ? device : UserDefaults(suiteName: "trekk.space.\(id)")! }

    @discardableResult func open(_ repository: Repository) -> Repository {
        guard let id = opened.first(where: { $0.value === repository })?.key else { return current }
        device.set([id] + ids.filter { $0 != id }, forKey: Self.idsKey)
        device.set(id, forKey: Self.openKey)
        return repository
    }

    func create() -> Repository {
        let id = UUID().uuidString
        device.set([id] + ids, forKey: Self.idsKey)
        return repository(id)
    }

    /// The space of this login. An address alone isn't enough: someone else can have it by now. Except for what is on
    /// screen anyway, when the account was deleted on another phone and the same person makes a new one.
    func space(of session: CloudSession) -> Repository? {
        if let id = ids.first(where: { settings($0).string(forKey: Repository.userKey) == session.userID }) { return repository(id) }
        let open = current
        let isSame = !session.email.isEmpty && !open.isSignedOut && open.linkedEmail?.lowercased() == session.email.lowercased()
        return isSame ? open : nil
    }

    /// What was recorded without an account.
    var guest: Repository? { ids.first { settings($0).string(forKey: Repository.userKey) == nil }.map(repository) }
    var guestWithData: Repository? {
        ids.lazy.filter { self.settings($0).string(forKey: Repository.userKey) == nil }.map(repository).first { $0.hasRecords }
    }
}
