import SwiftUI
import SwiftData
import PhotosUI
import UIKit

// MARK: - Profile View

@MainActor
struct ProfileView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var users: [User]
    @Query private var feeds: [RSSFeed]
    @Query private var articles: [Article]
    @Query private var folders: [Folder]

    @AppStorage(Constants.UserDefaultsKeys.readerFontFamily) private var fontFamily: ReaderFontFamily = .sfPro
    @State private var isEditing = false
    @State private var editName: String = ""
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var profileImage: Image?
    @State private var showRemovePhotoConfirm = false

    private var user: User? { AccountManager.primaryUser(from: users) }
    private var accountManager: AccountManager { AccountManager(modelContext: modelContext) }

    var body: some View {
        ZStack {
            WaveBackground()

            ScrollView {
                VStack(spacing: DesignTokens.Spacing.xxl) {
                    // Profile Header
                    VStack(spacing: DesignTokens.Spacing.lg) {
                        // Avatar
                        Button {
                            showPhotoPicker = true
                        } label: {
                            if let profileImage {
                                profileImage
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 100, height: 100)
                                    .clipShape(Circle())
                                    .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 2))
                                    .shadow(DesignTokens.Shadow.medium)
                                    .accessibilityLabel("Profile photo")
                            } else {
                                ZStack {
                                    Circle()
                                        .frame(width: 100, height: 100)
                                        .waveLiquidGlass(tier: .control, shape: Circle())
                                        .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 2))
                                        .shadow(DesignTokens.Shadow.medium)

                                    Image(systemName: "person.fill")
                                        .font(.system(size: DesignTokens.IconSize.xxl))
                                        .foregroundStyle(.secondary)
                                }
                                .accessibilityLabel("Add profile photo")
                            }
                        }
                        .buttonStyle(.plain)
                        .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhoto, matching: .images)
                        .accessibilityHint("Tap to change profile photo")

                        if profileImage != nil {
                            Button(role: .destructive) {
                                showRemovePhotoConfirm = true
                            } label: {
                                Text("Foto entfernen")
                                    .font(DesignTokens.Typography.caption)
                            }
                        }

                        // Name
                        if isEditing {
                            GlassTextField("Dein Name", text: $editName, icon: "person")
                                .padding(.horizontal, DesignTokens.Spacing.xxxxl)
                        } else {
                            Text(user?.displayName ?? "Leser")
                                .font(DesignTokens.Typography.headline)
                        }

                        // Member since
                        if let user {
                            Text("Mitglied seit \(user.createdAt.formatted(.dateTime.month(.wide).year()))")
                                .font(DesignTokens.Typography.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, DesignTokens.Spacing.xl)

                    // Stats Cards
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: DesignTokens.Spacing.md) {
                        StatCard(title: "Feeds", value: "\(feeds.count)", icon: "newspaper.fill", color: .blue)
                        StatCard(title: "Artikel", value: "\(articles.count)", icon: "doc.text.fill", color: .purple)
                        StatCard(title: "Favoriten", value: "\(articles.filter { $0.isStarred }.count)", icon: "star.fill", color: .yellow)
                        StatCard(title: "Später lesen", value: "\(articles.filter { $0.isReadLater }.count)", icon: "bookmark.fill", color: .orange)
                        StatCard(title: "Ordner", value: "\(folders.count)", icon: "folder.fill", color: .green)
                        StatCard(title: "Gelesen", value: "\(articles.filter { $0.isRead }.count)", icon: "checkmark.circle.fill", color: .teal)
                    }
                    .padding(.horizontal, DesignTokens.Spacing.lg)

                    Spacer(minLength: 100)
                }
            }
        }
        .navigationTitle("Profil")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(id: "profile.edit", placement: .topBarTrailing) {
                Button(isEditing ? String(localized: "Fertig") : String(localized: "Bearbeiten")) {
                    if isEditing {
                        withAnimation(DesignTokens.Animation.spring) {
                            saveProfile()
                            isEditing.toggle()
                        }
                    } else {
                        editName = user?.displayName ?? ""
                        withAnimation(DesignTokens.Animation.spring) {
                            isEditing.toggle()
                        }
                    }
                }
                .accessibilityLabel(isEditing ? "Save profile" : "Edit profile")
            }
        }
        .onChange(of: selectedPhoto) { _, newItem in
            Task { @MainActor in
                if let data = try? await newItem?.loadTransferable(type: Data.self) {
                    try? accountManager.updateProfile(name: nil, imageData: data)
                    if let uiImage = UIImage(data: data) {
                        profileImage = Image(uiImage: uiImage)
                    }
                }
            }
        }
        .onAppear {
            loadProfileImage()
        }
        .alert("Profilfoto entfernen?", isPresented: $showRemovePhotoConfirm) {
            Button("Abbrechen", role: .cancel) {}
            Button("Entfernen", role: .destructive) {
                removeProfilePhoto()
            }
        } message: {
            Text("Dein aktuelles Profilfoto wird gelöscht.")
        }
    }

    private func saveProfile() {
        try? accountManager.updateProfile(name: editName, imageData: nil)
    }

    private func loadProfileImage() {
        if let data = user?.profileImageData, let uiImage = UIImage(data: data) {
            profileImage = Image(uiImage: uiImage)
        } else {
            profileImage = nil
        }
    }

    private func removeProfilePhoto() {
        try? accountManager.removeProfileImage()
        profileImage = nil
    }
}

struct StatCard: View {
    let title: LocalizedStringKey
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.sm) {
            Image(systemName: icon)
                .font(.system(size: DesignTokens.IconSize.xl))
                .foregroundStyle(color)
                .accessibilityHidden(true)

            Text(value)
                .font(DesignTokens.Typography.headline)

            Text(title)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DesignTokens.Spacing.lg)
        .waveLiquidGlass(tier: .container, shape: RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.lg))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.lg)
                .stroke(.white.opacity(0.2), lineWidth: 0.5)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(value) ") + Text(title))
    }
}
