import CloudKit
import UserNotifications
import WidgetKit

/// Runs when iCloud says something changed: pulls the new photo in, puts it on the widget,
/// and turns the plain alert into "Dana sent you a photo" with the photo attached.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var fallback: UNNotificationContent?
    private let lock = NSLock()
    private var delivered = false

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        self.contentHandler = contentHandler
        fallback = request.content
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        let userInfo = request.content.userInfo
        Task {
            let updated = await Self.handle(userInfo: userInfo, content: content)
            WidgetCenter.shared.reloadAllTimelines()
            self.deliver(updated)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        if let fallback { deliver(fallback) }
    }

    private func deliver(_ content: UNNotificationContent) {
        lock.lock()
        let first = !delivered
        delivered = true
        lock.unlock()
        if first { contentHandler?(content) }
    }

    static func handle(userInfo: [AnyHashable: Any], content: UNMutableNotificationContent) async -> UNNotificationContent {
        let cloud = CloudService.shared
        guard let note = CKNotification(fromRemoteNotificationDictionary: userInfo) else { return content }
        var events: [FridgeEvent] = []
        if note.notificationType == .database {
            events = (try? await cloud.fetchSharedChanges()) ?? []
        } else if note.subscriptionID == "accepts" {
            events = (try? await cloud.fetchInbox()) ?? []
            events += (try? await cloud.fetchSharedChanges()) ?? []
            return content
        } else {
            return content
        }

        let photo = events.last { $0.kind == .photo }
        let loveForMe = events.last { $0.kind == .love && $0.aboutMe }
        let anyLove = events.last { $0.kind == .love }
        let joined = events.last { $0.kind == .joined }

        if let photo {
            content.title = photo.actorName
            content.body = "sent you a photo"
            if let file = photo.imageFile, let attachment = attachment(for: file) {
                content.attachments = [attachment]
            }
        } else if let love = loveForMe {
            content.title = love.actorName
            content.body = "loved your photo"
        } else if let joined {
            content.title = joined.actorName
            content.body = "is on your Fridge now"
        } else if let love = anyLove {
            content.title = love.actorName
            content.body = "loved a photo"
        }
        return content
    }

    /// Attachments are moved by the system, so hand it a copy.
    private static func attachment(for file: String) -> UNNotificationAttachment? {
        let source = LocalStore.shared.imageURL(file)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        do {
            try FileManager.default.copyItem(at: source, to: copy)
            return try UNNotificationAttachment(identifier: "photo", url: copy, options: nil)
        } catch {
            return nil
        }
    }
}
