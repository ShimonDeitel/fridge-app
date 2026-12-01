import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    var finish: () -> Void

    @State private var step = 0
    @State private var name = ""
    @State private var saving = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            switch step {
            case 0: welcome
            case 1: nameStep
            case 2: notificationsStep
            default: widgetStep
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 16)
        .animation(.snappy, value: step)
        .onAppear { name = model.state.meName }
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 12)
            SampleCards()
                .frame(height: 300)
            Text("Your friends,\non your Home Screen.")
                .font(Theme.display(34))
                .multilineTextAlignment(.center)
            Text("Snap a photo, scribble a line. It lands on your friends' Home Screen in seconds, and theirs on yours.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Button("Get started") { step = 1 }
                .buttonStyle(PillButtonStyle())
        }
    }

    private var nameStep: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 12)
            Text("What do friends call you?")
                .font(Theme.display(30))
                .multilineTextAlignment(.center)
            TextField("Your name", text: $name)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .textContentType(.givenName)
                .submitLabel(.continue)
                .focused($nameFocused)
                .padding(.vertical, 16)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .onSubmit(saveName)
            Text("Only people you add see your name and photos.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
            VStack(spacing: 6) {
                Text("By continuing you agree to the Terms of Use. Fridge has zero tolerance for objectionable content or abusive people: report a photo or block a person at any time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Link("Terms of Use", destination: Fridge.termsURL)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.magnet)
            }
            Button(action: saveName) {
                if saving { ProgressView().tint(.white) } else { Text("Continue") }
            }
            .buttonStyle(PillButtonStyle())
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || saving)
            .opacity(name.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
        }
        .onAppear { nameFocused = true }
    }

    private var notificationsStep: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(Theme.magnet)
            Text("Know when a photo lands")
                .font(Theme.display(30))
                .multilineTextAlignment(.center)
            Text("Fridge tells you when a friend sends a photo or adds you. Nothing else.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Turn on notifications") {
                Task {
                    await model.requestNotifications()
                    step = 3
                }
            }
            .buttonStyle(PillButtonStyle())
            Button("Not now") { step = 3 }
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }

    private var widgetStep: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 12)
            Text("Put Fridge on your Home Screen")
                .font(Theme.display(30))
                .multilineTextAlignment(.center)
            WidgetSteps()
            Spacer()
            Button("Done") { finish() }
                .buttonStyle(PillButtonStyle())
        }
    }

    private func saveName() {
        guard !saving else { return }
        saving = true
        Task {
            let ok = await model.setName(name)
            saving = false
            if ok { step = 2 }
        }
    }
}

/// How to add the widget, in four short steps.
struct WidgetSteps: View {
    private let steps: [(String, String)] = [
        ("hand.tap.fill", "Touch and hold an empty spot on your Home Screen."),
        ("plus.circle.fill", "Tap Edit, then Add Widget."),
        ("magnifyingglass", "Search for Fridge."),
        ("square.grid.2x2.fill", "Pick a size and tap Add Widget."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: step.0)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.magnet)
                        .frame(width: 30)
                    Text("\(index + 1). \(step.1)")
                        .font(.system(.body, design: .rounded))
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Three example cards for the first screen, drawn with symbols (no stock photos).
struct SampleCards: View {
    private struct Sample { let symbol: String; let color: Color; let note: String; let angle: Double; let offset: CGSize }
    private let samples = [
        Sample(symbol: "pawprint.fill", color: Color(red: 0.98, green: 0.80, blue: 0.80), note: "new roommate", angle: -9, offset: CGSize(width: -70, height: 18)),
        Sample(symbol: "cup.and.saucer.fill", color: Color(red: 0.78, green: 0.88, blue: 0.98), note: "coffee?", angle: 8, offset: CGSize(width: 72, height: 8)),
        Sample(symbol: "sun.max.fill", color: Color(red: 1.0, green: 0.88, blue: 0.55), note: "miss you!", angle: -1, offset: CGSize(width: 0, height: -10)),
    ]

    var body: some View {
        ZStack {
            ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                CardFrame(width: 170) {
                    ZStack {
                        sample.color
                        Image(systemName: sample.symbol)
                            .font(.system(size: 64, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                } strip: {
                    Text(sample.note)
                        .font(Theme.hand(17))
                        .foregroundStyle(Theme.ink)
                }
                .rotationEffect(.degrees(sample.angle))
                .offset(sample.offset)
            }
        }
        .accessibilityHidden(true)
    }
}
