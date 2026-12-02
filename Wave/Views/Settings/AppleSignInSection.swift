import SwiftUI
import AuthenticationServices

struct AppleSignInSection: View {
    let isSignedInWithApple: Bool
    let appleSignInError: String?
    @Binding var isAppleSigningIn: Bool
    let colorScheme: ColorScheme
    let onSignIn: (Result<ASAuthorization, Error>) -> Void
    let onSignOut: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            Text("Apple Account")
                .font(DesignTokens.Typography.label)

            if isSignedInWithApple {
                HStack(spacing: DesignTokens.Spacing.sm) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Mit Apple verknüpft")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    onSignOut()
                } label: {
                    HStack {
                        Spacer()
                        Image(systemName: "person.crop.circle.badge.xmark")
                        Text("Von Apple abmelden")
                        Spacer()
                    }
                    .font(DesignTokens.Typography.label)
                    .foregroundStyle(.red)
                    .padding(.vertical, DesignTokens.Spacing.sm)
                }
            } else {
                SignInWithAppleButton(.signIn) { request in
                    isAppleSigningIn = true
                    request.requestedScopes = [.fullName, .email]
                } onCompletion: { result in
                    onSignIn(result)
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(maxWidth: .infinity, minHeight: 50)
                .cornerRadius(DesignTokens.CornerRadius.lg)
                .disabled(isAppleSigningIn)

                if isAppleSigningIn {
                    HStack(spacing: DesignTokens.Spacing.sm) {
                        ProgressView()
                        Text("Melde an...")
                            .font(DesignTokens.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let appleSignInError {
                Text(appleSignInError)
                    .font(DesignTokens.Typography.smallCaption)
                    .foregroundStyle(.red)
            }
        }
        .padding(DesignTokens.Spacing.lg)
        .glassCard(padding: false)
    }
}
