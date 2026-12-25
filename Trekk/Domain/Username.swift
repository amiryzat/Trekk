import Foundation

/// A login's one name, which nobody else can have. The server has the last word: the same rule is in
/// supabase/migrations and supabase/functions/username. Ported to Kotlin.
enum Username {
    /// Accounts made with a username have no email, so the login server gets an address that can't exist. Never shown.
    static let noEmail = "@username.trekk.invalid"

    static func problem(_ name: String) -> String? {
        if !name.unicodeScalars.allSatisfy(isAllowed) { return "Use only letters A to Z, numbers, dots and underscores." }
        return (3...20).contains(name.unicodeScalars.count) ? nil : "Use 3 to 20 letters, numbers, dots or underscores."
    }

    /// Something to start from: "amir.test+shop@example.com" gives "amir.test". Empty when too little is left.
    static func suggestion(email: String?) -> String {
        let name = String(String.UnicodeScalarView((email ?? "").unicodeScalars.prefix { $0 != "@" && $0 != "+" }.filter(isAllowed).prefix(20)))
        return problem(name) == nil ? name : ""
    }

    private static func isAllowed(_ c: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(c) || ("A"..."Z").contains(c) || ("0"..."9").contains(c) || c == "." || c == "_"
    }
}
