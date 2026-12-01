import SwiftUI

struct FriendsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var blocking: Person?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Send your link to friends. When they open it, you're on each other's Fridge.")
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(.secondary)
                        if let url = model.inviteURL {
                            ShareLink(item: url, message: Text(model.inviteText)) {
                                Label("Send your invite link", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(PillButtonStyle())
                        }
                        PasteButton(payloadType: String.self) { strings in
                            if let text = strings.first {
                                Task { @MainActor in model.handle(pasted: text) }
                            }
                        }
                        .buttonBorderShape(.capsule)
                        .tint(Theme.magnet)
                        .labelStyle(.titleAndIcon)
                    }
                    .padding(.vertical, 6)
                } header: {
                    Text("Invite")
                } footer: {
                    Text("Got a friend's link? Tap it, or copy it and tap Paste.")
                }

                if !model.state.requests.isEmpty {
                    Section("Want to be on your Fridge") {
                        ForEach(model.state.requests) { request in
                            HStack {
                                Avatar(name: request.fromName)
                                Text(request.fromName).font(.system(.body, design: .rounded).weight(.semibold))
                                Spacer()
                                Button("Ignore") { model.ignore(request) }
                                    .buttonStyle(.bordered)
                                    .tint(.secondary)
                                Button("Accept") { Task { await model.accept(request) } }
                                    .buttonStyle(.borderedProminent)
                                    .tint(Theme.magnet)
                            }
                            .contextMenu {
                                Button("Block \(request.fromName)", systemImage: "hand.raised", role: .destructive) {
                                    Task { await model.block(id: request.fromID, name: request.fromName) }
                                }
                            }
                        }
                    }
                }

                if !model.state.outgoing.isEmpty {
                    Section("Waiting for them to say yes") {
                        ForEach(model.state.outgoing) { person in
                            HStack {
                                Avatar(name: person.name)
                                Text(person.name).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    if model.state.friends.isEmpty {
                        Text("No friends yet. Send your link to get started.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.state.friends) { friend in
                        HStack {
                            Avatar(name: friend.name)
                            Text(friend.name).font(.system(.body, design: .rounded).weight(.semibold))
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { Task { await model.remove(friend) } }
                            Button("Block") { blocking = friend }.tint(.orange)
                        }
                        .contextMenu {
                            Button("Remove \(friend.name)", systemImage: "person.badge.minus", role: .destructive) {
                                Task { await model.remove(friend) }
                            }
                            Button("Block \(friend.name)", systemImage: "hand.raised", role: .destructive) { blocking = friend }
                        }
                    }
                } header: {
                    Text("On your Fridge (\(model.state.friends.count)/\(Fridge.maxFriends))")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .refreshable { await model.refresh() }
            .navigationTitle("Friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { SettingsView() } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Block \(blocking?.name ?? "")?", isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible) {
                Button("Block", role: .destructive) {
                    if let person = blocking { Task { await model.block(id: person.id, name: person.name) } }
                    blocking = nil
                }
            } message: {
                Text("You'll stop seeing each other's photos, and they can't add you again.")
            }
        }
    }
}

struct Avatar: View {
    let name: String

    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(Theme.magnet, in: Circle())
            .accessibilityHidden(true)
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("onboarded") private var onboarded = false
    @State private var name = ""
    @State private var confirmDelete = false
    @State private var deleting = false

    var body: some View {
        Form {
            Section("Your name") {
                TextField("Your name", text: $name)
                    .submitLabel(.done)
                    .onSubmit { Task { _ = await model.setName(name) } }
                if name.trimmingCharacters(in: .whitespaces) != model.state.meName && !name.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Save name") { Task { _ = await model.setName(name) } }
                }
            }
            Section("Widget") {
                NavigationLink("How to add the widget") {
                    ScrollView { WidgetSteps().padding(24) }
                        .background(Theme.background.ignoresSafeArea())
                        .navigationTitle("Add the widget")
                }
            }
            Section("About") {
                Link("Privacy Policy", destination: Fridge.privacyURL)
                Link("Terms of Use", destination: Fridge.termsURL)
                Link("Help and contact", destination: Fridge.supportURL)
            }
            Section {
                Button(role: .destructive) { confirmDelete = true } label: {
                    if deleting { ProgressView() } else { Text("Delete my data") }
                }
                .disabled(deleting)
            } footer: {
                Text("Deletes your photos, your name and your friend list from iCloud, and takes you off every friend's Fridge.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Settings")
        .onAppear { name = model.state.meName }
        .confirmationDialog("Delete all your Fridge data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) {
                deleting = true
                Task {
                    if await model.deleteEverything() { onboarded = false }
                    deleting = false
                }
            }
        } message: {
            Text("This can't be undone.")
        }
    }
}
