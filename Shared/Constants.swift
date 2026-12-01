import Foundation

/// Everything that names the app's places in Apple's services and on the web, in one spot.
enum Fridge {
    static let containerID = "iCloud.com.shimondeitel.fridge"
    static let appGroup = "group.com.shimondeitel.fridge"
    static let zoneName = "Fridge"
    static let maxFriends = 20
    static let urlScheme = "fridgeapp"
    static let site = URL(string: "https://shimondeitel.github.io/fridge-app")!
    static let appStoreURL = URL(string: "https://apps.apple.com/app/id6841226776")!
    static let privacyURL = URL(string: "https://shimondeitel.github.io/fridge-app/privacy.html")!
    static let termsURL = URL(string: "https://shimondeitel.github.io/fridge-app/terms.html")!
    static let supportURL = URL(string: "https://shimondeitel.github.io/fridge-app/support.html")!
    /// Photos older than this are removed from your own iCloud, so Fridge never fills it up.
    static let keepDays: Double = 30
}

/// The link a person sends to friends. It opens a small page that hands off to the app
/// (`fridgeapp://add?u=…&n=…`), or to the App Store when the app isn't installed yet.
enum InviteLink {
    static func make(userID: String, name: String) -> URL {
        var parts = URLComponents()
        parts.queryItems = [URLQueryItem(name: "u", value: userID), URLQueryItem(name: "n", value: name)]
        let fragment = parts.percentEncodedQuery ?? ""
        return URL(string: Fridge.site.absoluteString + "/add/#" + fragment)!
    }

    /// Reads a friend's id and name out of either form of the link.
    static func parse(_ url: URL) -> (userID: String, name: String)? {
        var query: String?
        if url.scheme == Fridge.urlScheme {
            query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery
        } else if url.absoluteString.hasPrefix(Fridge.site.absoluteString) {
            query = url.fragment(percentEncoded: true) ?? URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery
        }
        guard let query, !query.isEmpty else { return nil }
        var parts = URLComponents()
        parts.percentEncodedQuery = query
        let items = parts.queryItems ?? []
        guard let id = items.first(where: { $0.name == "u" })?.value, !id.isEmpty else { return nil }
        let name = items.first(where: { $0.name == "n" })?.value ?? "A friend"
        return (id, name.isEmpty ? "A friend" : name)
    }
}

enum FridgeError: LocalizedError {
    case noICloud
    case iCloudFull
    case offline
    case notReady
    case tooManyFriends
    case selfInvite
    case server(String)

    var errorDescription: String? {
        switch self {
        case .noICloud: return "Sign in to iCloud in Settings to use Fridge. Your photos travel through your own iCloud."
        case .iCloudFull: return "Your iCloud storage is full. Free up a little space and try again. Fridge photos are tiny."
        case .offline: return "You're offline. Try again when you're connected."
        case .notReady: return "Fridge is still getting ready. Try again in a moment."
        case .tooManyFriends: return "You can have up to \(Fridge.maxFriends) friends on your Fridge."
        case .selfInvite: return "That's your own invite link. Send it to a friend instead."
        case .server(let text): return text
        }
    }
}
