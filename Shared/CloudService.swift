import CloudKit
import Foundation
import WidgetKit

/// Everything Fridge does with iCloud.
///
/// Each person keeps one record zone ("Fridge") in their own private iCloud database, shared as a whole
/// with their friends (read only). Photos ("Post"), loves ("Reaction") and the person's name ("Profile")
/// live there, so they count against that person's own iCloud and cost the app nothing to run.
/// Friends see each other's zones in their shared database. The only records in the public database are
/// tiny introductions: "FriendRequest" (B asks A, carrying B's share link) and "FriendAccept" (A answers,
/// carrying A's share link). A share link only works for people the owner added, so the links are safe there.
final class CloudService {
    static let shared = CloudService()

    /// Made on first use (and once), so code that never touches iCloud, like unit tests, never needs it.
    private static let sharedContainer = CKContainer(identifier: Fridge.containerID)
    var container: CKContainer { Self.sharedContainer }
    let store: LocalStore
    var privateDB: CKDatabase { container.privateCloudDatabase }
    var sharedDB: CKDatabase { container.sharedCloudDatabase }
    var publicDB: CKDatabase { container.publicCloudDatabase }
    let zoneID = CKRecordZone.ID(zoneName: Fridge.zoneName, ownerName: CKCurrentUserDefaultName)
    private var shareRecordID: CKRecord.ID { CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID) }

    init(store: LocalStore = .shared) {
        self.store = store
    }

    // MARK: Setup

    /// Checks iCloud, learns who this person is, and makes sure their zone, its share and the
    /// notifications exist. Safe to call on every launch.
    func bootstrap() async throws {
        let status: CKAccountStatus
        do { status = try await container.accountStatus() } catch { throw Self.map(error) }
        guard status == .available else { throw FridgeError.noICloud }
        do {
            let me = try await container.userRecordID().recordName
            store.update { $0.meID = me }
            _ = try await privateDB.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
            _ = try await ensureShare()
            await ensureSubscriptions(me: me)
        } catch {
            throw Self.map(error)
        }
    }

    func saveProfile(name: String) async throws {
        let record = CKRecord(recordType: "Profile", recordID: CKRecord.ID(recordName: "profile", zoneID: zoneID))
        record["name"] = name
        do {
            let result = try await privateDB.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            _ = try Self.records(result.saveResults)
        } catch {
            throw Self.map(error)
        }
        store.update { $0.meName = name }
    }

    /// The zone-wide share that lets friends read this person's Fridge. Nobody can join it by link:
    /// only people added as participants (friends) can open it.
    @discardableResult
    func ensureShare() async throws -> CKShare {
        do {
            if let share = try await privateDB.record(for: shareRecordID) as? CKShare { return share }
        } catch let error as CKError where error.code == .unknownItem {
            // Not made yet: make it below.
        }
        let share = CKShare(recordZoneID: zoneID)
        share[CKShare.SystemFieldKey.title] = "Fridge"
        share.publicPermission = .none
        let result = try await privateDB.modifyRecords(saving: [share], deleting: [])
        guard let saved = try Self.records(result.saveResults).first as? CKShare else { throw FridgeError.notReady }
        return saved
    }

    private func ensureSubscriptions(me: String) async {
        if store.load().subscriptionsReady { return }
        let shared = CKDatabaseSubscription(subscriptionID: "shared-changes")
        let sharedInfo = CKSubscription.NotificationInfo()
        sharedInfo.alertBody = "Something new on your Fridge"
        sharedInfo.soundName = "default"
        sharedInfo.shouldSendMutableContent = true
        shared.notificationInfo = sharedInfo

        let requests = CKQuerySubscription(recordType: "FriendRequest", predicate: NSPredicate(format: "to == %@", me),
                                           subscriptionID: "requests", options: [.firesOnRecordCreation, .firesOnRecordUpdate])
        let requestInfo = CKSubscription.NotificationInfo()
        requestInfo.alertLocalizationKey = "REQ_ALERT"
        requestInfo.alertLocalizationArgs = ["fromName"]
        requestInfo.desiredKeys = ["fromName"]
        requestInfo.soundName = "default"
        requests.notificationInfo = requestInfo

        let accepts = CKQuerySubscription(recordType: "FriendAccept", predicate: NSPredicate(format: "to == %@", me),
                                          subscriptionID: "accepts", options: [.firesOnRecordCreation, .firesOnRecordUpdate])
        let acceptInfo = CKSubscription.NotificationInfo()
        acceptInfo.alertLocalizationKey = "ACC_ALERT"
        acceptInfo.alertLocalizationArgs = ["fromName"]
        acceptInfo.desiredKeys = ["fromName"]
        acceptInfo.soundName = "default"
        acceptInfo.shouldSendMutableContent = true
        accepts.notificationInfo = acceptInfo

        do {
            let first = try await sharedDB.modifySubscriptions(saving: [shared], deleting: [])
            let second = try await publicDB.modifySubscriptions(saving: [requests, accepts], deleting: [])
            let failed = (Array(first.saveResults.values) + Array(second.saveResults.values)).contains {
                if case .failure = $0 { return true } else { return false }
            }
            if !failed { store.update { $0.subscriptionsReady = true } }
        } catch {
            // Tried again on the next launch.
        }
    }

    // MARK: Friends

    /// Someone opened a friend's invite link: let the friend see this person's Fridge, and ask to see theirs.
    func sendRequest(to friendID: String, friendName: String) async throws {
        let state = store.load()
        guard let me = state.meID else { throw FridgeError.notReady }
        guard friendID != me else { throw FridgeError.selfInvite }
        guard state.friends.count < Fridge.maxFriends else { throw FridgeError.tooManyFriends }
        do {
            let share = try await addParticipant(friendID)
            guard let url = share.url else { throw FridgeError.notReady }
            let record = CKRecord(recordType: "FriendRequest", recordID: CKRecord.ID(recordName: "req_\(friendID)_\(me)"))
            record["to"] = friendID
            record["from"] = me
            record["fromName"] = state.meName
            record["shareURL"] = url.absoluteString
            let result = try await publicDB.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            _ = try Self.records(result.saveResults)
        } catch {
            throw Self.map(error)
        }
        store.update { state in
            if !state.outgoing.contains(where: { $0.id == friendID }) && !state.friends.contains(where: { $0.id == friendID }) {
                state.outgoing.append(Person(id: friendID, name: friendName))
            }
        }
    }

    /// Says yes to a friend request: both people now see each other's Fridge.
    func accept(_ request: FriendRequestItem) async throws {
        let state = store.load()
        guard let me = state.meID else { throw FridgeError.notReady }
        guard state.friends.count < Fridge.maxFriends else { throw FridgeError.tooManyFriends }
        do {
            let share = try await addParticipant(request.fromID)
            try await joinShare(request.shareURL)
            guard let url = share.url else { throw FridgeError.notReady }
            let record = CKRecord(recordType: "FriendAccept", recordID: CKRecord.ID(recordName: "acc_\(request.fromID)_\(me)"))
            record["to"] = request.fromID
            record["from"] = me
            record["fromName"] = state.meName
            record["shareURL"] = url.absoluteString
            let result = try await publicDB.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            _ = try Self.records(result.saveResults)
        } catch {
            throw Self.map(error)
        }
        store.update { state in
            state.handled.append(request.recordName)
            state.requests.removeAll { $0.recordName == request.recordName }
            state.addFriend(Person(id: request.fromID, name: request.fromName))
        }
        _ = try? await fetchSharedChanges()
    }

    func ignore(_ request: FriendRequestItem) {
        store.update { state in
            state.handled.append(request.recordName)
            state.requests.removeAll { $0.recordName == request.recordName }
        }
    }

    /// Lets this person see the friend's Fridge no more, and the friend see theirs no more.
    func removeFriend(_ id: String) async throws {
        do {
            let share = try await ensureShare()
            if let participant = share.participants.first(where: { $0.userIdentity.userRecordID?.recordName == id }) {
                share.removeParticipant(participant)
                let result = try await privateDB.modifyRecords(saving: [share], deleting: [])
                _ = try Self.records(result.saveResults)
            }
        } catch {
            throw Self.map(error)
        }
        let theirs = CKRecordZone.ID(zoneName: Fridge.zoneName, ownerName: id)
        _ = try? await sharedDB.modifyRecordZones(saving: [], deleting: [theirs])
        var files: [String] = []
        store.update { files = $0.removeFriend(id) }
        store.deleteImages(files)
        reloadWidgets()
    }

    func block(_ id: String) async throws {
        store.update { state in
            if !state.blocked.contains(id) { state.blocked.append(id) }
            state.requests.removeAll { $0.fromID == id }
        }
        try? await removeFriend(id)
        reloadWidgets()
    }

    private func addParticipant(_ userID: String) async throws -> CKShare {
        let share = try await ensureShare()
        if share.participants.contains(where: { $0.userIdentity.userRecordID?.recordName == userID }) { return share }
        let participant = try await container.shareParticipant(forUserRecordID: CKRecord.ID(recordName: userID))
        participant.permission = .readOnly
        share.addParticipant(participant)
        let result = try await privateDB.modifyRecords(saving: [share], deleting: [])
        guard let saved = try Self.records(result.saveResults).first as? CKShare else { throw FridgeError.notReady }
        return saved
    }

    private func joinShare(_ link: String) async throws {
        guard let url = URL(string: link) else { return }
        let metadata = try await container.shareMetadata(for: url)
        if metadata.participantStatus == .accepted { return }
        _ = try await container.accept(metadata)
    }

    // MARK: Inbox (requests and answers)

    /// Reads friend requests sent to this person, and joins the Fridge of anyone who said yes.
    @discardableResult
    func fetchInbox() async throws -> [FridgeEvent] {
        let state = store.load()
        guard let me = state.meID else { return [] }
        var events: [FridgeEvent] = []
        do {
            let incoming = try await publicDB.records(matching: CKQuery(recordType: "FriendRequest", predicate: NSPredicate(format: "to == %@", me)), resultsLimit: 50)
            var requests: [FriendRequestItem] = []
            for (_, result) in incoming.matchResults {
                guard case .success(let record) = result,
                      let from = record["from"] as? String,
                      let link = record["shareURL"] as? String else { continue }
                requests.append(FriendRequestItem(recordName: record.recordID.recordName, fromID: from,
                                                  fromName: (record["fromName"] as? String) ?? "A friend",
                                                  shareURL: link, date: record.creationDate ?? Date()))
            }
            let answers = try await publicDB.records(matching: CKQuery(recordType: "FriendAccept", predicate: NSPredicate(format: "to == %@", me)), resultsLimit: 50)
            for (_, result) in answers.matchResults {
                guard case .success(let record) = result,
                      let from = record["from"] as? String,
                      let link = record["shareURL"] as? String else { continue }
                let current = store.load()
                if current.handled.contains(record.recordID.recordName) || current.blocked.contains(from) { continue }
                try await joinShare(link)
                let name = (record["fromName"] as? String) ?? "A friend"
                store.update { state in
                    state.handled.append(record.recordID.recordName)
                    state.addFriend(Person(id: from, name: name))
                }
                events.append(FridgeEvent(kind: .joined, actorName: name, postKey: nil, aboutMe: true, imageFile: nil, date: Date()))
                // The request this answers is no longer needed.
                _ = try? await publicDB.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: "req_\(from)_\(me)")])
            }
            store.update { state in
                let friendIDs = Set(state.friends.map(\.id))
                state.requests = requests.filter {
                    !state.handled.contains($0.recordName) && !state.blocked.contains($0.fromID) && !friendIDs.contains($0.fromID)
                }.sorted { $0.date > $1.date }
            }
        } catch {
            throw Self.map(error)
        }
        return events
    }

    // MARK: Photos from friends

    /// Pulls everything new from friends' Fridges and returns what happened, newest last.
    @discardableResult
    func fetchSharedChanges() async throws -> [FridgeEvent] {
        let state = store.load()
        guard let me = state.meID else { return [] }
        var token = state.sharedToken.flatMap(Self.decodeToken)
        var changed: [CKRecordZone.ID] = []
        var deleted: [CKRecordZone.ID] = []
        var more = true
        do {
            while more {
                do {
                    let result = try await sharedDB.databaseChanges(since: token)
                    changed += result.modifications.map(\.zoneID)
                    deleted += result.deletions.map(\.zoneID)
                    token = result.changeToken
                    more = result.moreComing
                } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
                    token = nil
                    changed = []
                    deleted = []
                }
            }
            var events: [FridgeEvent] = []
            for zone in deleted {
                var files: [String] = []
                store.update { files = $0.removeFriend(zone.ownerName) }
                store.deleteImages(files)
            }
            var seen = Set<String>()
            for zone in changed where zone.zoneName == Fridge.zoneName && !seen.contains(zone.ownerName) {
                seen.insert(zone.ownerName)
                if store.load().blocked.contains(zone.ownerName) { continue }
                events += try await fetchFriendZone(zone, me: me)
            }
            let finalToken = token
            store.update { $0.sharedToken = finalToken.flatMap(Self.encodeToken) }
            reloadWidgets()
            return events.sorted { $0.date < $1.date }
        } catch {
            throw Self.map(error)
        }
    }

    private func fetchFriendZone(_ zone: CKRecordZone.ID, me: String) async throws -> [FridgeEvent] {
        let owner = zone.ownerName
        let before = store.load()
        let wasFriend = before.friends.contains { $0.id == owner }
        let knownKeys = Set(before.posts.map(\.key))
        var token = before.zoneTokens[owner].flatMap(Self.decodeToken)
        var profileName: String?
        var newPosts: [PostItem] = []
        var removedKeys: [String] = []
        var loves: [(postKey: String, date: Date)] = []
        var more = true
        while more {
            do {
                let result = try await sharedDB.recordZoneChanges(inZoneWith: zone, since: token)
                for (_, modification) in result.modificationResultsByID {
                    guard case .success(let change) = modification else { continue }
                    let record = change.record
                    switch record.recordType {
                    case "Profile":
                        profileName = record["name"] as? String
                    case "Post":
                        if let post = savePost(record, owner: owner, isMine: false) { newPosts.append(post) }
                    case "Reaction":
                        if let postOwner = record["postOwner"] as? String, let postRecord = record["postRecord"] as? String {
                            loves.append((PostItem.key(owner: postOwner, record: postRecord), record.creationDate ?? Date()))
                        }
                    default:
                        break
                    }
                }
                for deletion in result.deletions where deletion.recordType == "Post" {
                    removedKeys.append(PostItem.key(owner: owner, record: deletion.recordID.recordName))
                }
                token = result.changeToken
                more = result.moreComing
            } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
                token = nil
            }
        }

        let finalToken = token
        var removedFiles: [String] = []
        var friendName = "A friend"
        store.update { state in
            friendName = (profileName?.isEmpty == false ? profileName : nil) ?? state.name(for: owner)
            state.addFriend(Person(id: owner, name: friendName))
            for var post in newPosts {
                post.ownerName = friendName
                state.upsert(post)
            }
            for index in state.posts.indices where state.posts[index].ownerID == owner {
                state.posts[index].ownerName = friendName
            }
            for key in removedKeys {
                removedFiles += state.posts.filter { $0.key == key }.map(\.imageFile)
                state.posts.removeAll { $0.key == key }
            }
            for love in loves {
                if let index = state.posts.firstIndex(where: { $0.key == love.postKey }), !state.posts[index].lovedBy.contains(owner) {
                    state.posts[index].lovedBy.append(owner)
                }
            }
            removedFiles += state.trim()
            state.zoneTokens[owner] = finalToken.flatMap(Self.encodeToken)
        }
        store.deleteImages(removedFiles)

        var events: [FridgeEvent] = []
        if !wasFriend {
            events.append(FridgeEvent(kind: .joined, actorName: friendName, postKey: nil, aboutMe: true, imageFile: nil, date: Date.distantPast))
        }
        for post in newPosts where !knownKeys.contains(post.key) {
            events.append(FridgeEvent(kind: .photo, actorName: friendName, postKey: post.key, aboutMe: false, imageFile: post.imageFile, date: post.date))
        }
        for love in loves {
            events.append(FridgeEvent(kind: .love, actorName: friendName, postKey: love.postKey,
                                      aboutMe: love.postKey.hasPrefix(me + "/"), imageFile: nil, date: love.date))
        }
        return events
    }

    /// Brings back this person's own photos (for example after reinstalling the app).
    func fetchOwnPosts() async throws {
        let state = store.load()
        guard let me = state.meID else { return }
        var token = state.ownToken.flatMap(Self.decodeToken)
        var posts: [PostItem] = []
        var removed: [String] = []
        var name: String?
        var more = true
        do {
            while more {
                do {
                    let result = try await privateDB.recordZoneChanges(inZoneWith: zoneID, since: token)
                    for (_, modification) in result.modificationResultsByID {
                        guard case .success(let change) = modification else { continue }
                        if change.record.recordType == "Post", let post = savePost(change.record, owner: me, isMine: true) { posts.append(post) }
                        if change.record.recordType == "Profile" { name = change.record["name"] as? String }
                    }
                    for deletion in result.deletions where deletion.recordType == "Post" {
                        removed.append(PostItem.key(owner: me, record: deletion.recordID.recordName))
                    }
                    token = result.changeToken
                    more = result.moreComing
                } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
                    token = nil
                }
            }
        } catch {
            throw Self.map(error)
        }
        let finalToken = token
        var files: [String] = []
        store.update { state in
            if let name, state.meName.isEmpty { state.meName = name }
            for var post in posts {
                post.ownerName = state.meName
                state.upsert(post)
            }
            for key in removed {
                files += state.posts.filter { $0.key == key }.map(\.imageFile)
                state.posts.removeAll { $0.key == key }
            }
            files += state.trim()
            state.ownToken = finalToken.flatMap(Self.encodeToken)
        }
        store.deleteImages(files)
    }

    /// Everything at once: requests, friends' photos, and this person's own photos.
    @discardableResult
    func refreshAll() async throws -> [FridgeEvent] {
        var events = try await fetchInbox()
        events += try await fetchSharedChanges()
        try? await fetchOwnPosts()
        reloadWidgets()
        return events
    }

    private func savePost(_ record: CKRecord, owner: String, isMine: Bool) -> PostItem? {
        guard let asset = record["image"] as? CKAsset, let source = asset.fileURL else { return nil }
        let file = isMine ? "me_\(Self.safe(record.recordID.recordName)).jpg"
                          : "\(Self.safe(owner))_\(Self.safe(record.recordID.recordName)).jpg"
        let destination = store.imageURL(file)
        if !FileManager.default.fileExists(atPath: destination.path) {
            do { try FileManager.default.copyItem(at: source, to: destination) } catch { return nil }
        }
        let date = (record["createdAt"] as? Date) ?? record.creationDate ?? Date()
        return PostItem(recordName: record.recordID.recordName, ownerID: owner, ownerName: "", date: date,
                        imageFile: file, lovedBy: [], isMine: isMine)
    }

    // MARK: Sending

    /// Sends a finished card to every friend's Fridge (and this person's own).
    @discardableResult
    func post(jpeg: Data) async throws -> PostItem {
        let state = store.load()
        guard let me = state.meID else { throw FridgeError.notReady }
        let recordName = UUID().uuidString
        let file = "me_\(recordName).jpg"
        let url = store.imageURL(file)
        try jpeg.write(to: url, options: .atomic)
        let record = CKRecord(recordType: "Post", recordID: CKRecord.ID(recordName: recordName, zoneID: zoneID))
        record["image"] = CKAsset(fileURL: url)
        record["createdAt"] = Date()
        do {
            let result = try await privateDB.modifyRecords(saving: [record], deleting: [])
            _ = try Self.records(result.saveResults)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw Self.map(error)
        }
        let item = PostItem(recordName: recordName, ownerID: me, ownerName: state.meName, date: Date(), imageFile: file, isMine: true)
        var files: [String] = []
        store.update { state in
            state.upsert(item)
            files = state.trim()
        }
        store.deleteImages(files)
        reloadWidgets()
        return item
    }

    func love(_ post: PostItem) async throws {
        let state = store.load()
        guard let me = state.meID else { throw FridgeError.notReady }
        if post.lovedBy.contains(me) || post.ownerID == me { return }
        let recordName = "love_\(Self.safe(post.ownerID))_\(Self.safe(post.recordName))"
        let record = CKRecord(recordType: "Reaction", recordID: CKRecord.ID(recordName: recordName, zoneID: zoneID))
        record["postOwner"] = post.ownerID
        record["postRecord"] = post.recordName
        record["kind"] = "love"
        do {
            let result = try await privateDB.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            _ = try Self.records(result.saveResults)
        } catch {
            throw Self.map(error)
        }
        store.update { state in
            if let index = state.posts.firstIndex(where: { $0.key == post.key }), !state.posts[index].lovedBy.contains(me) {
                state.posts[index].lovedBy.append(me)
            }
        }
        reloadWidgets()
    }

    func deleteOwnPost(_ post: PostItem) async throws {
        guard post.isMine else { return }
        do {
            _ = try await privateDB.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: post.recordName, zoneID: zoneID)])
        } catch {
            throw Self.map(error)
        }
        store.update { $0.posts.removeAll { $0.key == post.key } }
        store.deleteImages([post.imageFile])
        reloadWidgets()
    }

    /// Removes this person's photos older than `Fridge.keepDays` from their iCloud.
    func pruneOldPosts() async {
        let cutoff = Date().addingTimeInterval(-Fridge.keepDays * 86400)
        let old = store.load().posts.filter { $0.isMine && $0.date < cutoff }
        guard !old.isEmpty else { return }
        let ids = old.map { CKRecord.ID(recordName: $0.recordName, zoneID: zoneID) }
        _ = try? await privateDB.modifyRecords(saving: [], deleting: ids)
    }

    /// Hides a post here and sends a report the developer reviews.
    func report(_ post: PostItem, reason: String) async {
        let state = store.load()
        store.update { state in
            if !state.hidden.contains(post.key) { state.hidden.append(post.key) }
        }
        reloadWidgets()
        let record = CKRecord(recordType: "Report")
        record["reporter"] = state.meID ?? ""
        record["postOwner"] = post.ownerID
        record["postRecord"] = post.recordName
        record["reason"] = reason
        _ = try? await publicDB.modifyRecords(saving: [record], deleting: [])
    }

    // MARK: Leaving

    /// Deletes everything this person put in iCloud and leaves every friend's Fridge.
    func deleteEverything() async throws {
        let state = store.load()
        do {
            if let me = state.meID {
                for type in ["FriendRequest", "FriendAccept"] {
                    let mine = try? await publicDB.records(matching: CKQuery(recordType: type, predicate: NSPredicate(format: "from == %@", me)), resultsLimit: 100)
                    let ids = mine?.matchResults.map { $0.0 } ?? []
                    if !ids.isEmpty { _ = try? await publicDB.modifyRecords(saving: [], deleting: ids) }
                }
            }
            let theirs = state.friends.map { CKRecordZone.ID(zoneName: Fridge.zoneName, ownerName: $0.id) }
            if !theirs.isEmpty { _ = try? await sharedDB.modifyRecordZones(saving: [], deleting: theirs) }
            _ = try await privateDB.modifyRecordZones(saving: [], deleting: [zoneID])
            _ = try? await sharedDB.modifySubscriptions(saving: [], deleting: ["shared-changes"])
            _ = try? await publicDB.modifySubscriptions(saving: [], deleting: ["requests", "accepts"])
        } catch {
            throw Self.map(error)
        }
        store.wipe()
        reloadWidgets()
    }

    // MARK: Helpers

    func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func records<Key>(_ results: [Key: Result<CKRecord, Error>]) throws -> [CKRecord] {
        var records: [CKRecord] = []
        for (_, result) in results {
            switch result {
            case .success(let record): records.append(record)
            case .failure(let error): throw map(error)
            }
        }
        return records
    }

    static func map(_ error: Error) -> Error {
        guard let error = error as? CKError else { return error }
        switch error.code {
        case .notAuthenticated: return FridgeError.noICloud
        case .quotaExceeded: return FridgeError.iCloudFull
        case .networkUnavailable, .networkFailure: return FridgeError.offline
        case .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return FridgeError.server("iCloud is busy right now. Try again in a minute.")
        case .partialFailure:
            if let first = error.partialErrorsByItemID?.values.first { return map(first) }
            return error
        default:
            return error
        }
    }

    static func safe(_ text: String) -> String {
        String(text.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "-" })
    }

    static func encodeToken(_ token: CKServerChangeToken) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
    }

    static func decodeToken(_ data: Data) -> CKServerChangeToken? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
    }
}
