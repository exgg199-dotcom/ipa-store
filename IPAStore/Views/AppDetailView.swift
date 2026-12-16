import SwiftUI

struct AppDetailView: View {
    @EnvironmentObject private var appState: AppState
    let app: AppStoreApp

    private var activeDownload: ActiveDownload? {
        appState.activeDownloads[app.trackId]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header
                HStack(alignment: .top, spacing: 14) {
                    AsyncImage(url: app.artworkURL) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            RoundedRectangle(cornerRadius: 20)
                                .fill(.secondary.opacity(0.2))
                        }
                    }
                    .frame(width: 68, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.trackName)
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(app.artistName)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if let genre = app.primaryGenreName {
                            Text(genre)
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.secondary.opacity(0.15))
                                .clipShape(Capsule())
                        }
                    }
                }

                // Download Action Card
                VStack(spacing: 12) {
                    if let dl = activeDownload {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(dl.statusText)
                                    .font(.caption.bold())
                                Spacer()
                                Text("\(Int(dl.progress * 100))%")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: dl.progress)
                                .tint(.blue)
                        }
                        .padding()
                        .background(.blue.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        Button {
                            Task { await appState.downloadApp(app) }
                        } label: {
                            HStack {
                                Image(systemName: "arrow.down.circle.fill")
                                Text("IPA Çıkar / İndir")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                    }

                    if appState.session == nil {
                        Label("İndirme için Hesap sekmesinden Apple Kimliğinizle giriş yapın.", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                // Metadata Grid
                VStack(spacing: 10) {
                    InfoRow(label: "Bundle ID", value: app.bundleId)
                    Divider()
                    InfoRow(label: "App Store ID", value: String(app.trackId))
                    Divider()
                    InfoRow(label: "Sürüm", value: app.version)
                    Divider()
                    InfoRow(label: "Boyut", value: app.formattedFileSize)
                    Divider()
                    InfoRow(label: "Fiyat", value: app.formattedPrice ?? "Ücretsiz")
                    if let minOS = app.minimumOsVersion {
                        Divider()
                        InfoRow(label: "Minimum iOS", value: minOS)
                    }
                }
                .padding()
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                if let notes = app.releaseNotes, !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Yenilikler")
                            .font(.headline)
                        Text(notes)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if let desc = app.description, !desc.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Açıklama")
                            .font(.headline)
                        Text(desc)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Uygulama Detayı")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.monospaced())
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
    }
}
