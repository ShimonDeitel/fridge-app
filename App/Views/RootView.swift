import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("onboarded") private var onboarded = false

    private var inviteSheet: Binding<Person?> {
        Binding(
            get: { onboarded && model.phase == .ready ? model.pendingInvite : nil },
            set: { model.pendingInvite = $0 }
        )
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch model.phase {
            case .loading:
                VStack(spacing: 14) {
                    Text("Fridge").font(Theme.display(40)).foregroundStyle(Theme.magnet)
                    ProgressView()
                }
            case .noICloud:
                NoICloudView()
            case .ready:
                if onboarded {
                    MainView()
                } else {
                    OnboardingView { onboarded = true }
                }
            }
        }
        .sheet(item: inviteSheet) { person in
            InviteConfirmView(person: person)
                .presentationDetents([.medium])
        }
        .overlay(alignment: .top) {
            if let message = model.message {
                Text(message)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Color.black.opacity(0.82), in: Capsule())
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { model.message = nil }
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.snappy, value: model.message)
    }
}

struct NoICloudView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "icloud.slash")
                .font(.system(size: 56, weight: .semibold))
                .foregroundStyle(Theme.magnet)
            Text("Fridge needs iCloud")
                .font(Theme.display(28))
            Text("Your photos travel to friends through your own iCloud. Sign in to iCloud in Settings, then come back.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 32)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(PillButtonStyle())
            .padding(.horizontal, 40)
            Button("Try again") { Task { await model.start() } }
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Theme.magnet)
        }
    }
}

struct InviteConfirmView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let person: Person

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 52, weight: .semibold))
                .foregroundStyle(Theme.magnet)
                .padding(.top, 28)
            Text("Add \(person.name)?")
                .font(Theme.display(28))
                .multilineTextAlignment(.center)
            Text("Once \(person.name) says yes, your photos land on each other's Home Screen.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 28)
            Spacer(minLength: 0)
            Button("Add \(person.name)") {
                Task { await model.confirmInvite() }
                dismiss()
            }
            .buttonStyle(PillButtonStyle())
            Button("Not now") {
                model.pendingInvite = nil
                dismiss()
            }
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 28)
        .background(Theme.background.ignoresSafeArea())
    }
}
