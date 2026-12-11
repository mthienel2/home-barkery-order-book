import SwiftUI
import AuthenticationServices
import CryptoKit

/// Sign in with Apple (to keep the order book when changing phones or using an iPad too)
/// and in-app account deletion (App Store requirement).
struct AccountView: View {
    @Environment(SyncService.self) private var sync
    @AppStorage("hasSeenPaywall") private var hasOnboarded = true

    @State private var rawNonce = ""
    @State private var working = false
    @State private var message: String?
    @State private var askExisting = false
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                if sync.isSignedInWithApple {
                    LabeledContent("Signed in with Apple", value: sync.accountEmail ?? "Private email")
                    Text("Your order book is backed up to this Apple ID. Sign in with it on another iPhone or iPad to use it there too.")
                        .font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                } else {
                    Text("Right now your order book is backed up to this device’s private account. Sign in with Apple so you keep it if you change phones, and to use it on an iPad too.")
                        .font(.crumbLabel).foregroundStyle(Sprinkles.muted)
                    SignInWithAppleButton(.signIn, onRequest: configure, onCompletion: complete)
                        .signInWithAppleButtonStyle(.black)
                        .frame(height: 50)
                        .disabled(working || !sync.isConfigured)
                }
                if working { ProgressView() }
                if let message { Text(message).font(.crumbLabelBold).foregroundStyle(Sprinkles.dueFG) }
            } header: { Text("Backup account") }

            Section {
                Button("Delete account", role: .destructive) { confirmDelete = true }
                    .disabled(working)
            } footer: {
                Text("Deletes your bakery, orders, customers, photos and backup for good. Your Apple subscription is separate: cancel it in Settings › Apple ID › Subscriptions.")
            }
        }
        .font(.crumbBody)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .clearsTabBar()
        .background(Sprinkles.background)
        .navigationTitle("Account")
        .task { await sync.refreshAccount() }
        .confirmationDialog("This Apple ID already has a Crumblebake bakery", isPresented: $askExisting, titleVisibility: .visible) {
            Button("Use that bakery on this device", role: .destructive) {
                Task { working = true; await sync.useExistingAccount(); working = false }
            }
            Button("Keep this device’s orders", role: .cancel) {
                Task { await sync.cancelLink() }
            }
        } message: {
            Text("Using it replaces the orders on this device with the ones saved to your Apple ID.")
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive, action: deleteAccount)
        } message: {
            Text("Your bakery, orders, customers and photos will be removed from this device and from Crumblebake’s servers. This can’t be undone. Export a CSV first if you want a copy.")
        }
    }

    // MARK: Sign in with Apple

    private func configure(_ request: ASAuthorizationAppleIDRequest) {
        rawNonce = Self.randomNonce()
        request.requestedScopes = [.email]
        request.nonce = Self.sha256(rawNonce)
    }

    private func complete(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled { message = error.localizedDescription }
        case .success(let auth):
            guard let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                message = "Apple didn’t return a sign-in token. Try again."
                return
            }
            working = true
            message = nil
            Task {
                do {
                    switch try await sync.signInWithApple(idToken: idToken, nonce: rawNonce) {
                    case .linked: break
                    case .existingAccount: askExisting = true
                    }
                } catch {
                    message = error.localizedDescription
                    await sync.cancelLink()
                }
                working = false
            }
        }
    }

    private func deleteAccount() {
        working = true
        message = nil
        Task {
            do {
                try await sync.deleteAccount()
                hasOnboarded = false // back to first-run onboarding
            } catch {
                message = "Couldn’t delete your account: \(error.localizedDescription)"
            }
            working = false
        }
    }

    static func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in charset.randomElement(using: &generator)! })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
