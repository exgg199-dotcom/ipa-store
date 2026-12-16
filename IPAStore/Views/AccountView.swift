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
                    Section("Bağlı Apple Hesabı") {
                        LabeledContent("Ad", value: session.accountName)
                        LabeledContent("Apple ID", value: session.email)
                        LabeledContent("DSID", value: session.dsid)
                        LabeledContent("Storefront", value: session.storeFront)
                    }

                    Section {
                        Button(role: .destructive) {
                            appState.signOut()
                        } label: {
                            HStack {
                                Spacer()
                                Text("Çıkış Yap")
                                Spacer()
                            }
                        }
                    }
                } else {
                    Section {
                        TextField("Apple Kimliği (E-posta)", text: $email)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        SecureField("Parola", text: $password)

                        if needsTwoFactor {
                            TextField("6 Haneli 2FA Kodu", text: $authCode)
                                .keyboardType(.numberPad)
                        }
                    } header: {
                        Text("Apple Store Girişi")
                    } footer: {
                        Text("Giriş bilgileriniz yalnızca doğrudan Apple sunucularına bağlanmak için kullanılır ve cihazınızın Keychain alanında saklanır.")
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
                                } else {
                                    Text(needsTwoFactor ? "Doğrula ve Giriş Yap" : "Giriş Yap")
                                        .fontWeight(.semibold)
                                }
                                Spacer()
                            }
                        }
                        .disabled(isLoading || email.isEmpty || password.isEmpty)
                    }
                }

                Section("Hakkında") {
                    Text("IPA Store, kendi Apple Kimliğinizle App Store sunucularından resmi (FairPlay şifreli) .ipa paketlerini indirmenizi ve Dosyalar uygulamasında saklamanızı sağlar. DRM korumasını atlatmaz.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Hesap")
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
