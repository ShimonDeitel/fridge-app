import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct FridgeEntry: TimelineEntry {
    let date: Date
    let post: PostItem?
    let image: UIImage?
    let hasFriends: Bool
    let lovedByMe: Bool
}

/// Lets one of two racing tasks finish a continuation.
final class OnceGate {
    private var done = false
    private let lock = NSLock()

    func open() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

struct FridgeProvider: TimelineProvider {
    func placeholder(in context: Context) -> FridgeEntry {
        FridgeEntry(date: .now, post: nil, image: nil, hasFriends: true, lovedByMe: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (FridgeEntry) -> Void) {
        completion(Self.current(family: context.family))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FridgeEntry>) -> Void) {
        let family = context.family
        Task {
            // Notifications normally bring photos in; this catches anything they missed.
            await Self.quickRefresh()
            let entry = Self.current(family: family)
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(20 * 60))))
        }
    }

    static func quickRefresh() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let gate = OnceGate()
            Task {
                _ = try? await CloudService.shared.fetchSharedChanges()
                if gate.open() { continuation.resume() }
            }
            Task {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if gate.open() { continuation.resume() }
            }
        }
    }

    static func current(family: WidgetFamily) -> FridgeEntry {
        let state = LocalStore.shared.load()
        let post = state.visiblePosts.first
        let pixel: CGFloat
        switch family {
        case .systemLarge: pixel = 900
        case .systemMedium: pixel = 560
        default: pixel = 420
        }
        let image = post.flatMap { ImageKit.thumbnail(at: LocalStore.shared.imageURL($0.imageFile), maxPixel: pixel) }
        let loved = post.map { $0.lovedBy.contains(state.meID ?? "-") } ?? false
        return FridgeEntry(date: .now, post: post, image: image, hasFriends: !state.friends.isEmpty, lovedByMe: loved)
    }
}

/// Sends a love from the widget without opening the app.
struct LoveIntent: AppIntent {
    static var title: LocalizedStringResource = "Love photo"
    static var isDiscoverable: Bool = false

    @Parameter(title: "Photo")
    var postKey: String

    init() {}

    init(postKey: String) {
        self.postKey = postKey
    }

    func perform() async throws -> some IntentResult {
        let state = LocalStore.shared.load()
        if let post = state.posts.first(where: { $0.key == postKey }) {
            try? await CloudService.shared.love(post)
        }
        return .result()
    }
}

private let widgetPaper = Color(UIColor { traits in
    traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.10, green: 0.095, blue: 0.09, alpha: 1)
        : UIColor(red: 0.957, green: 0.937, blue: 0.902, alpha: 1)
})
private let magnet = Color(red: 0.94, green: 0.31, blue: 0.22)

struct FridgeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FridgeEntry

    var body: some View {
        Group {
            if let post = entry.post, let image = entry.image {
                switch family {
                case .accessoryCircular:
                    Image(uiImage: image).resizable().scaledToFill()
                        .clipShape(Circle())
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 2) {
                        Text(post.isMine ? "You" : post.ownerName).font(.headline).widgetAccentable()
                        Text(post.isMine ? "sent a photo · \(post.date.shortAgo)" : "sent you a photo · \(post.date.shortAgo)")
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                case .systemMedium:
                    HStack(spacing: 14) {
                        card(image, angle: -3)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(post.isMine ? "You" : post.ownerName)
                                .font(.system(.title3, design: .rounded).weight(.heavy))
                                .lineLimit(1)
                            Text(post.date.shortAgo == "now" ? "just now" : "\(post.date.shortAgo) ago")
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            if !post.isMine { loveButton(post) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 2)
                case .systemLarge:
                    VStack(spacing: 10) {
                        card(image, angle: -2)
                        HStack {
                            Text(post.isMine ? "You · \(post.date.shortAgo)" : "\(post.ownerName) · \(post.date.shortAgo)")
                                .font(.system(.headline, design: .rounded).weight(.heavy))
                                .lineLimit(1)
                            Spacer()
                            if !post.isMine { loveButton(post) }
                        }
                    }
                default:
                    VStack(spacing: 4) {
                        Text(post.isMine ? "You · \(post.date.shortAgo)" : "\(post.ownerName) · \(post.date.shortAgo)")
                            .font(.system(.caption2, design: .rounded).weight(.bold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        card(image, angle: -3)
                    }
                }
            } else {
                empty
            }
        }
        .widgetURL(URL(string: "\(Fridge.urlScheme)://open"))
        .containerBackground(for: .widget) { widgetPaper }
    }

    private func card(_ image: UIImage, angle: Double) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
            .overlay(alignment: .top) {
                Circle().fill(magnet).frame(width: 12, height: 12)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                    .offset(y: -4)
            }
            .rotationEffect(.degrees(angle))
            .padding(4)
    }

    private func loveButton(_ post: PostItem) -> some View {
        Button(intent: LoveIntent(postKey: post.key)) {
            Image(systemName: entry.lovedByMe ? "heart.fill" : "heart")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(magnet, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.lovedByMe ? "Loved" : "Love this photo")
    }

    @ViewBuilder
    private var empty: some View {
        switch family {
        case .accessoryCircular:
            Image(systemName: "photo.on.rectangle.angled").font(.title2)
        case .accessoryRectangular:
            Text("No photos yet").font(.headline)
        default:
            VStack(spacing: 6) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(magnet)
                Text(entry.hasFriends ? "No photos yet" : "Your Fridge is empty")
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                Text(entry.hasFriends ? "Snap one in Fridge" : "Open Fridge to invite friends")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }
}

struct FridgeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FridgeWidget", provider: FridgeProvider()) { entry in
            FridgeWidgetView(entry: entry)
        }
        .configurationDisplayName("Fridge")
        .description("The newest photo from your friends, right on your Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct FridgeWidgets: WidgetBundle {
    var body: some Widget {
        FridgeWidget()
    }
}
