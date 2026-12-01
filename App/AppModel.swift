import SwiftUI
import UIKit
import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    enum Phase { case loading, noICloud, ready }

    @Published var state = AppState()
    @Published var phase: Phase = .loading
    @Published var message: String?
    @Published var pendingInvite: Person?
    @Published var sending = false

    private var cloud: CloudService { CloudService.shared }
    private let store = LocalStore.shared
    private var started = false
    private var refreshing = false

    var inviteURL: URL? {
        guard let me = state.meID else { return nil }
        return InviteLink.make(userID: me, name: state.meName)
    }

    var inviteText: String {
        "Put me on your Fridge. My photos land on your Home Screen and yours on mine."
    }

    /// True when the app is only hosting unit tests in the cloud: then it stays away from iCloud.
    private var isTesting: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    func start() async {
        state = store.load()
        if isTesting { return }
        do {
            try await cloud.bootstrap()
            started = true
            phase = .ready
            state = store.load()
            await refresh()
            await cloud.pruneOldPosts()
        } catch FridgeError.noICloud {
            phase = .noICloud
        } catch {
            // Offline or iCloud busy: show what's saved on the phone and try again later.
            phase = state.meID == nil ? .noICloud : .ready
            if phase == .ready { show(error) }
        }
    }

    func refresh() async {
        guard started, !refreshing else {
            if !started && phase != .loading { await start() }
            return
        }
        refreshing = true
        defer { refreshing = false }
        _ = try? await cloud.refreshAll()
        state = store.load()
    }

    func reload() {
        state = store.load()
    }

    func setName(_ name: String) async -> Bool {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        do {
            try await cloud.saveProfile(name: String(clean.prefix(24)))
            reload()
            return true
        } catch {
            show(error)
            return false
        }
    }

    func send(card: UIImage) async -> Bool {
        guard let data = ImageKit.jpeg(card) else { return false }
        sending = true
        defer { sending = false }
        do {
            _ = try await cloud.post(jpeg: data)
            reload()
            let count = state.friends.count
            show(count == 0 ? "On your Fridge. Invite friends so it lands on theirs too."
                            : "On \(count == 1 ? "1 friend's" : "\(count) friends'") Fridge.")
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return true
        } catch {
            show(error)
            return false
        }
    }

    func love(_ post: PostItem) async {
        do {
            try await cloud.love(post)
            reload()
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } catch {
            show(error)
        }
    }

    func accept(_ request: FriendRequestItem) async {
        do {
            try await cloud.accept(request)
            reload()
            show("You and \(request.fromName) are on each other's Fridge.")
        } catch {
            show(error)
        }
    }

    func ignore(_ request: FriendRequestItem) {
        cloud.ignore(request)
        reload()
    }

    func remove(_ friend: Person) async {
        do {
            try await cloud.removeFriend(friend.id)
            reload()
        } catch {
            show(error)
        }
    }

    func block(id: String, name: String) async {
        do {
            try await cloud.block(id)
            reload()
            show("\(name) is blocked.")
        } catch {
            show(error)
        }
    }

    func report(_ post: PostItem, reason: String) async {
        await cloud.report(post, reason: reason)
        reload()
        show("Thanks. We'll review it within 24 hours. It's hidden for you now.")
    }

    func delete(_ post: PostItem) async {
        do {
            try await cloud.deleteOwnPost(post)
            reload()
        } catch {
            show(error)
        }
    }

    func deleteEverything() async -> Bool {
        do {
            try await cloud.deleteEverything()
            state = AppState()
            started = false
            phase = .loading
            await start()
            return true
        } catch {
            show(error)
            return false
        }
    }

    func requestNotifications() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        UIApplication.shared.registerForRemoteNotifications()
    }

    // MARK: Invites

    func handle(url: URL) {
        guard let invite = InviteLink.parse(url) else { return }
        if invite.userID == state.meID {
            show(FridgeError.selfInvite)
            return
        }
        if state.friends.contains(where: { $0.id == invite.userID }) {
            show("\(invite.name) is already on your Fridge.")
            return
        }
        pendingInvite = Person(id: invite.userID, name: invite.name)
    }

    func handle(pasted text: String) {
        let found = text.split(whereSeparator: { $0.isWhitespace }).compactMap { URL(string: String($0)) }
            .first { InviteLink.parse($0) != nil }
        if let found { handle(url: found) } else { show("That isn't a Fridge invite link.") }
    }

    func confirmInvite() async {
        guard let person = pendingInvite else { return }
        pendingInvite = nil
        do {
            try await cloud.sendRequest(to: person.id, friendName: person.name)
            reload()
            show("Sent. When \(person.name) says yes, you're on each other's Fridge.")
        } catch {
            show(error)
        }
    }

    // MARK: Messages

    func show(_ error: Error) {
        show((error as? LocalizedError)?.errorDescription ?? "Something went wrong. Try again.")
    }

    func show(_ text: String) {
        message = text
        let shown = text
        Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if message == shown { message = nil }
        }
    }
}
