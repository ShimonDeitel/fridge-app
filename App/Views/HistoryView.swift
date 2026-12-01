import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: PostItem?

    private let columns = [GridItem(.flexible(), spacing: 22), GridItem(.flexible(), spacing: 22)]

    var body: some View {
        NavigationStack {
            ScrollView {
                let posts = model.state.visiblePosts
                if posts.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 44, weight: .semibold))
                            .foregroundStyle(Theme.magnet)
                        Text("No photos yet")
                            .font(Theme.display(24))
                        Text("Photos you and your friends send show up here and on your Home Screen widget.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                    }
                    .padding(40)
                    .padding(.top, 60)
                } else {
                    LazyVGrid(columns: columns, spacing: 26) {
                        ForEach(Array(posts.enumerated()), id: \.element.key) { index, post in
                            Button { selected = post } label: {
                                VStack(spacing: 8) {
                                    StoredCard(post: post, maxPixel: 500)
                                        .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
                                        .rotationEffect(.degrees(index.isMultiple(of: 2) ? -2 : 2))
                                    Text(post.isMine ? "You · \(post.date.shortAgo)" : "\(post.ownerName) · \(post.date.shortAgo)")
                                        .font(.system(.caption, design: .rounded).weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(post.isMine ? "Your photo, \(post.date.shortAgo) ago" : "Photo from \(post.ownerName), \(post.date.shortAgo) ago")
                        }
                    }
                    .padding(22)
                }
            }
            .refreshable { await model.refresh() }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Your Fridge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $selected) { post in
                PostDetailView(post: post)
            }
        }
    }
}

struct PostDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let post: PostItem
    @State private var confirmBlock = false
    @State private var confirmDelete = false

    private var current: PostItem { model.state.posts.first { $0.key == post.key } ?? post }
    private var lovedNames: [String] { current.lovedBy.map { model.state.name(for: $0) } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer(minLength: 0)
                StoredCard(post: current, maxPixel: 1300)
                    .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
                    .padding(.horizontal, 28)
                VStack(spacing: 6) {
                    Text(current.isMine ? "You" : current.ownerName)
                        .font(Theme.display(24))
                    Text(current.date.formatted(date: .abbreviated, time: .shortened))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if !lovedNames.isEmpty {
                        Label("Loved by \(lovedNames.joined(separator: ", "))", systemImage: "heart.fill")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(Theme.magnet)
                            .padding(.top, 4)
                    }
                }
                if !current.isMine {
                    let loved = current.lovedBy.contains(model.state.meID ?? "")
                    Button {
                        Task { await model.love(current) }
                    } label: {
                        Label(loved ? "Loved" : "Love it", systemImage: loved ? "heart.fill" : "heart")
                    }
                    .buttonStyle(PillButtonStyle(filled: !loved))
                    .disabled(loved)
                    .padding(.horizontal, 40)
                }
                Spacer(minLength: 0)
            }
            .background(Theme.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        if current.isMine {
                            Button("Delete photo", systemImage: "trash", role: .destructive) { confirmDelete = true }
                        } else {
                            Menu("Report photo", systemImage: "exclamationmark.bubble") {
                                ForEach(["Nudity or sexual content", "Bullying or harassment", "Violence or threats", "Hate", "Something else"], id: \.self) { reason in
                                    Button(reason) {
                                        Task { await model.report(current, reason: reason) }
                                        dismiss()
                                    }
                                }
                            }
                            Button("Block \(current.ownerName)", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Block \(current.ownerName)?", isPresented: $confirmBlock, titleVisibility: .visible) {
                Button("Block", role: .destructive) {
                    Task { await model.block(id: current.ownerID, name: current.ownerName) }
                    dismiss()
                }
            } message: {
                Text("You'll stop seeing each other's photos, and they can't add you again.")
            }
            .confirmationDialog("Delete this photo?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task { await model.delete(current) }
                    dismiss()
                }
            } message: {
                Text("It disappears from your friends' Fridge too.")
            }
        }
    }
}
