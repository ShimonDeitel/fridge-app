import SwiftUI
import UIKit

enum Theme {
    /// Warm paper in light mode, near black at night.
    static let background = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.075, green: 0.071, blue: 0.067, alpha: 1)
            : UIColor(red: 0.957, green: 0.937, blue: 0.902, alpha: 1)
    })
    static let raised = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.14, green: 0.135, blue: 0.13, alpha: 1)
            : UIColor(red: 1, green: 0.995, blue: 0.985, alpha: 1)
    })
    /// The card itself is always white paper, like a real instant photo.
    static let card = Color(ImageKit.paper)
    static let ink = Color(red: 0.11, green: 0.11, blue: 0.12)
    /// The one bright color: a fridge-magnet red.
    static let magnet = Color(red: 0.94, green: 0.31, blue: 0.22)

    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy, design: .rounded) }
    static func hand(_ size: CGFloat) -> Font { .custom("Noteworthy-Bold", size: size) }
}

/// A big pill button in the magnet color.
struct PillButtonStyle: ButtonStyle {
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.bold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .foregroundStyle(filled ? Color.white : Theme.magnet)
            .background(filled ? Theme.magnet : Theme.magnet.opacity(0.12), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// An instant-photo card: white paper, a square picture, and a deep bottom strip.
struct CardFrame<Photo: View, Strip: View>: View {
    var width: CGFloat
    @ViewBuilder var photo: Photo
    @ViewBuilder var strip: Strip

    private var unit: CGFloat { width / ImageKit.cardWidth }

    var body: some View {
        VStack(spacing: 0) {
            photo
                .frame(width: ImageKit.photoSide * unit, height: ImageKit.photoSide * unit)
                .clipped()
                .padding(.top, ImageKit.border * unit)
            strip
                .frame(width: width, height: ImageKit.strip * unit)
        }
        .frame(width: width, height: ImageKit.cardHeight * unit, alignment: .top)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 3 * max(unit * 3, 1), style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 14 * unit * 3, y: 6 * unit * 3)
    }
}

/// A finished card read from disk, shown small.
struct StoredCard: View {
    let post: PostItem
    var maxPixel: CGFloat = 700
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Rectangle().fill(Theme.card)
                    .aspectRatio(ImageKit.aspect, contentMode: .fit)
            }
        }
        .task(id: post.imageFile) {
            let url = LocalStore.shared.imageURL(post.imageFile)
            let size = maxPixel
            image = await Task.detached { ImageKit.thumbnail(at: url, maxPixel: size) }.value
        }
    }
}
