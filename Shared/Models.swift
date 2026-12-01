import Foundation

struct Person: Codable, Hashable, Identifiable {
    var id: String
    var name: String
}

/// One photo on someone's Fridge, kept on this phone so the app and the widget can show it offline.
struct PostItem: Codable, Hashable, Identifiable {
    var id: String { key }
    var recordName: String
    var ownerID: String
    var ownerName: String
    var date: Date
    var imageFile: String
    var lovedBy: [String] = []
    var isMine: Bool

    var key: String { PostItem.key(owner: ownerID, record: recordName) }
    static func key(owner: String, record: String) -> String { owner + "/" + record }
}

struct FriendRequestItem: Codable, Hashable, Identifiable {
    var id: String { recordName }
    var recordName: String
    var fromID: String
    var fromName: String
    var shareURL: String
    var date: Date
}

/// Something new that came in, used to write the notification text.
struct FridgeEvent: Hashable {
    enum Kind: Hashable { case photo, love, joined }
    var kind: Kind
    var actorName: String
    var postKey: String?
    var aboutMe: Bool
    var imageFile: String?
    var date: Date
}

struct AppState: Codable {
    var meID: String?
    var meName: String = ""
    var friends: [Person] = []
    var outgoing: [Person] = []
    var posts: [PostItem] = []
    var requests: [FriendRequestItem] = []
    var handled: [String] = []
    var blocked: [String] = []
    var hidden: [String] = []
    var sharedToken: Data?
    var ownToken: Data?
    var zoneTokens: [String: Data] = [:]
    var subscriptionsReady = false

    /// What the app and the widget show: newest first, without hidden posts or blocked people.
    var visiblePosts: [PostItem] {
        posts.filter { !hidden.contains($0.key) && !blocked.contains($0.ownerID) }
            .sorted { $0.date > $1.date }
    }

    func name(for id: String) -> String {
        if id == meID { return meName.isEmpty ? "You" : meName }
        return friends.first(where: { $0.id == id })?.name
            ?? outgoing.first(where: { $0.id == id })?.name
            ?? "A friend"
    }

    /// Adds or updates a post, keeping its loves, and keeps the list to a sensible size.
    mutating func upsert(_ post: PostItem) {
        if let index = posts.firstIndex(where: { $0.key == post.key }) {
            var merged = post
            merged.lovedBy = Array(Set(posts[index].lovedBy).union(post.lovedBy)).sorted()
            posts[index] = merged
        } else {
            posts.append(post)
        }
    }

    /// Keeps the newest posts and returns the image files of the ones dropped, so they can be deleted.
    mutating func trim(keep: Int = 80) -> [String] {
        guard posts.count > keep else { return [] }
        let sorted = posts.sorted { $0.date > $1.date }
        let dropped = sorted.dropFirst(keep)
        posts = Array(sorted.prefix(keep))
        return dropped.map(\.imageFile)
    }

    mutating func addFriend(_ person: Person) {
        if let index = friends.firstIndex(where: { $0.id == person.id }) {
            if person.name != "A friend" { friends[index].name = person.name }
        } else {
            friends.append(person)
        }
        outgoing.removeAll { $0.id == person.id }
    }

    mutating func removeFriend(_ id: String) -> [String] {
        friends.removeAll { $0.id == id }
        outgoing.removeAll { $0.id == id }
        let files = posts.filter { $0.ownerID == id }.map(\.imageFile)
        posts.removeAll { $0.ownerID == id }
        zoneTokens[id] = nil
        return files
    }
}

extension Date {
    /// "now", "5m", "3h", "2d": short enough for a widget.
    var shortAgo: String {
        let seconds = max(0, Date().timeIntervalSince(self))
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h" }
        return "\(Int(seconds / 86400))d"
    }
}
