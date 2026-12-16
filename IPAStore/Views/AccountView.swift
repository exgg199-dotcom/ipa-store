import SwiftUI

struct AccountView: View {
    @EnvironmentObject private var appState: AppState
    @State private var email = ""
    @State private var password = ""
    @State private var authCode = ""
    @State private var needsTwoFactor = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if let session = appState.session {
                    Section {
                        LabeledContent("Ad", value: session.accountName)
                        LabeledContent("Apple ID", value: session.email)
                        LabeledContent("DSID", value: session.dsid)
                        LabeledContent("Storefront", value: session.storeFront)
                    } header: {
                        Text("Bağlı Apple Hesabı")
                            .font(.caption)
                    }
                    .font(.subheadline)

                    Section {
                        Button(role: .destructive) {
                            appState.signOut()
                        } label: {
                            HStack {
                                Spacer()
                                Text("Çıkış Yap")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                            }
                        }
                    }
                } else {
                    Section {
                        TextField("Apple Kimliği (E-posta)", text: $email)
                            .font(.subheadline)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.username)

                        SecureField("Parola", text: $password)
                            .font(.subheadline)
                            .textContentType(.password)

                        if needsTwoFactor {
                            TextField("6 Haneli 2FA Kodu", text: $authCode)
                                .font(.subheadline.monospacedDigit())
                                .keyboardType(.numberPad)
                                .textContentType(.oneTimeCode)
                        }
                    } header: {
                        Text("Apple Store Girişi")
                            .font(.caption)
                    } footer: {
                        Text("Bilgileriniz yalnızca Apple sunucularına bağlanmak için kullanılır ve cihazınızın Keychain alanında saklanır.")
                            .font(.caption2)
                    }

                    if let errorMessage = errorMessage {
                        Section {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }

                    Section {
                        Button {
                            Task { await submitLogin() }
                        } label: {
                            HStack {
                                Spacer()
                                if isLoading {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Text(needsTwoFactor ? "Doğrula ve Giriş Yap" : "Giriş Yap")
                                        .font(.subheadline.weight(.semibold))
                                }
                                Spacer()
                            }
                        }
                        .disabled(isLoading || email.isEmpty || password.isEmpty)
                    }
                }

                Section {
                    Picker("Anisette Sunucusu", selection: $appState.anisetteServerURL) {
                        ForEach(AnisetteServer.presets) { server in
                            Text(server.name).tag(server.urlString)
                        }
                    }
                    .font(.subheadline)

                    Text(appState.anisetteServerURL)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Anisette Sunucusu (SideStore)")
                        .font(.caption)
                }

                Section {
                    Text("IPA Store, kendi Apple Kimliğinizle App Store sunucularından resmi (FairPlay şifreli) .ipa paketlerini indirmenizi ve Dosyalar uygulamasında saklamanızı sağlar. DRM korumasını atlatmaz.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Hakkında")
                        .font(.caption)
                }
            }
            .navigationTitle("Hesap")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func submitLogin() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            try await appState.signIn(
                email: email,
                password: password,
                authCode: needsTwoFactor ? authCode : nil
            )
            password = ""
            authCode = ""
            needsTwoFactor = false
        } catch StoreError.twoFactorRequired {
            needsTwoFactor = true
            errorMessage = "Apple cihazınıza gelen 6 haneli doğrulama kodunu girin."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
