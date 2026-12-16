import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var appState: AppState
    @State private var query = ""
    @State private var results: [AppStoreApp] = []
    @State private var isSearching = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Group {
                if isSearching {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("App Store aranıyor...")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorText = errorText {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                        Text(errorText)
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(.blue.gradient)
                        Text("IPA Store")
                            .font(.headline)
                        Text("App Store'da uygulama adı veya Bundle ID (örn. com.burbn.instagram) arayın.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(results) { app in
                        NavigationLink(value: app) {
                            AppRowView(app: app)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("IPA Store")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: AppStoreApp.self) { app in
                AppDetailView(app: app)
            }
            .searchable(text: $query, prompt: "Uygulama adı veya Bundle ID")
            .onSubmit(of: .search) {
                Task { await performSearch() }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Mağaza Bölgesi", selection: $appState.selectedRegion) {
                            ForEach(StoreRegion.allCases) { region in
                                Text(region.displayName).tag(region)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "globe")
                            Text(appState.selectedRegion.rawValue)
                                .font(.caption.bold())
                        }
                    }
                }
            }
        }
    }

    private func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSearching = true
        errorText = nil
        defer { isSearching = false }

        do {
            if trimmed.contains(".") && !trimmed.contains(" ") {
                if let exact = try await StoreClient.shared.lookupByBundleId(trimmed, region: appState.selectedRegion) {
                    results = [exact]
                    return
                }
            }
            results = try await StoreClient.shared.searchApps(term: trimmed, region: appState.selectedRegion)
            if results.isEmpty {
                errorText = "'\(trimmed)' için sonuç bulunamadı."
            }
        } catch {
            errorText = "Arama başarısız: \(error.localizedDescription)"
        }
    }
}

private struct AppRowView: View {
    let app: AppStoreApp

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: app.artworkURL) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.secondary.opacity(0.2))
                        .overlay {
                            Image(systemName: "app.fill")
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(.primary.opacity(0.08), lineWidth: 0.5)
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(app.trackName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Text(app.artistName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text("v\(app.version)")
                        .font(.caption2.monospaced())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.blue.opacity(0.12))
                        .foregroundStyle(.blue)
                        .clipShape(Capsule())

                    Text(app.formattedPrice ?? "Ücretsiz")
                        .font(.caption2.bold())
                        .foregroundStyle(app.isFree ? .green : .orange)

                    Text(app.formattedFileSize)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
