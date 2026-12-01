import PencilKit
import SwiftUI
import UIKit

struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var camera = CameraController()
    @State private var captured: UIImage?
    @State private var canvas = PKCanvasView()
    @State private var showFriends = false
    @State private var showHistory = false
    @State private var flash = false
    @State private var hasInk = false

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width - 56, 440)
            VStack(spacing: 0) {
                header
                Spacer(minLength: 8)
                card(width: width)
                    .rotationEffect(.degrees(captured == nil ? 0 : -1.5))
                    .animation(.snappy, value: captured == nil)
                Spacer(minLength: 8)
                controls(width: width)
                latestRow
                    .padding(.top, 14)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 8)
        }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
        .sheet(isPresented: $showFriends) { FriendsView() }
        .sheet(isPresented: $showHistory) { HistoryView() }
    }

    private var header: some View {
        HStack {
            Button { showFriends = true } label: {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(Theme.raised, in: Circle())
                    .overlay(alignment: .topTrailing) {
                        if !model.state.requests.isEmpty {
                            Text("\(model.state.requests.count)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Theme.magnet, in: Circle())
                                .offset(x: 4, y: -4)
                        }
                    }
            }
            .accessibilityLabel(model.state.requests.isEmpty ? "Friends" : "Friends, \(model.state.requests.count) new requests")
            Spacer()
            Text("Fridge")
                .font(Theme.display(28))
                .foregroundStyle(Theme.magnet)
            Spacer()
            Button { showHistory = true } label: {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(Theme.raised, in: Circle())
            }
            .accessibilityLabel("All photos")
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    @ViewBuilder
    private func card(width: CGFloat) -> some View {
        CardFrame(width: width) {
            ZStack {
                if let captured {
                    Image(uiImage: captured)
                        .resizable()
                        .scaledToFill()
                } else if camera.authorized == false {
                    cameraOff
                } else {
                    CameraPreview(session: camera.session)
                }
                if flash { Color.white }
            }
        } strip: {
            ZStack {
                if captured == nil {
                    Text("snap, then write here")
                        .font(Theme.hand(20))
                        .foregroundStyle(Theme.ink.opacity(0.28))
                } else {
                    if !hasInk {
                        Text("write something")
                            .font(Theme.hand(20))
                            .foregroundStyle(Theme.ink.opacity(0.22))
                            .allowsHitTesting(false)
                    }
                    HandwritingCanvas(canvas: canvas, hasInk: $hasInk)
                        .accessibilityLabel("Handwriting area")
                }
            }
        }
    }

    private var cameraOff: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.fill")
                .font(.system(size: 36, weight: .semibold))
            Text("Turn on the camera to snap photos for your friends.")
                .font(.system(.subheadline, design: .rounded))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .font(.system(.headline, design: .rounded))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    @ViewBuilder
    private func controls(width: CGFloat) -> some View {
        HStack {
            if captured == nil {
                roundButton("bolt.slash.fill", label: "Flip camera", hidden: true) {}
                Spacer()
                Button(action: shoot) {
                    ZStack {
                        Circle().stroke(Theme.magnet, lineWidth: 5).frame(width: 84, height: 84)
                        Circle().fill(Theme.magnet).frame(width: 68, height: 68)
                    }
                }
                .accessibilityLabel("Take photo")
                .disabled(camera.authorized != true)
                Spacer()
                roundButton("arrow.triangle.2.circlepath", label: "Flip camera") { camera.flip() }
            } else {
                roundButton("xmark", label: "Retake") { retake() }
                Spacer()
                Button(action: send) {
                    HStack(spacing: 8) {
                        if model.sending { ProgressView().tint(.white) } else { Image(systemName: "paperplane.fill") }
                        Text(model.sending ? "Sending" : "Send")
                    }
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 34)
                    .frame(height: 64)
                    .background(Theme.magnet, in: Capsule())
                }
                .disabled(model.sending)
                .accessibilityLabel("Send to your friends")
                Spacer()
                roundButton("eraser.fill", label: "Clear writing") { canvas.drawing = PKDrawing(); hasInk = false }
            }
        }
        .frame(width: width)
        .frame(height: 88)
    }

    private func roundButton(_ symbol: String, label: String, hidden: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 54, height: 54)
                .background(Theme.raised, in: Circle())
        }
        .accessibilityLabel(label)
        .opacity(hidden ? 0 : 1)
        .disabled(hidden)
        .accessibilityHidden(hidden)
    }

    @ViewBuilder
    private var latestRow: some View {
        let state = model.state
        if state.friends.isEmpty && state.outgoing.isEmpty {
            Button { showFriends = true } label: {
                Label("Invite friends to your Fridge", systemImage: "person.badge.plus")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Theme.magnet.opacity(0.12), in: Capsule())
                    .foregroundStyle(Theme.magnet)
            }
        } else if let latest = state.visiblePosts.first(where: { !$0.isMine }) {
            Button { showHistory = true } label: {
                Text("Latest from \(latest.ownerName) · \(latest.date.shortAgo)")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        } else {
            Text(state.friends.isEmpty ? "Waiting for friends to say yes" : "\(state.friends.count) on your Fridge")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func shoot() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeOut(duration: 0.08)) { flash = true }
        camera.capture { image in
            withAnimation(.easeIn(duration: 0.25)) { flash = false }
            guard let image else { return }
            captured = ImageKit.squarePhoto(image)
            canvas.drawing = PKDrawing()
            hasInk = false
            camera.stop()
        }
    }

    private func retake() {
        captured = nil
        canvas.drawing = PKDrawing()
        hasInk = false
        camera.start()
    }

    private func send() {
        guard let photo = captured, !model.sending else { return }
        let stripSize = canvas.bounds.size
        var ink: UIImage?
        if hasInk, stripSize.width > 0 {
            let scale = ImageKit.cardWidth / stripSize.width
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                ink = canvas.drawing.image(from: CGRect(origin: .zero, size: stripSize), scale: scale)
            }
        }
        let card = ImageKit.card(photo: photo, drawing: ink)
        Task {
            if await model.send(card: card) { retake() }
        }
    }
}
