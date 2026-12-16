import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationStack {
            List {
                if !appState.activeDownloads.isEmpty {
                    Section("Devam Eden İndirmeler") {
                        ForEach(Array(appState.activeDownloads.values)) { dl in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(dl.appName)
                                        .font(.headline)
                                    Spacer()
                                    Text("\(Int(dl.progress * 100))%")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.blue)
                                }
                                ProgressView(value: dl.progress)
                                    .tint(.blue)
                                Text(dl.statusText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section("İndirilen IPA Dosyaları") {
                    if appState.downloadedIPAs.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "folder.badge.questionmark")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text("Henüz indirilmiş IPA dosyası yok.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text("İndirilen dosyalar iOS Dosyalar uygulamasında da görünür.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                    } else {
                        ForEach(appState.downloadedIPAs) { ipa in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(ipa.fileName)
                                        .font(.subheadline.bold())
                                        .lineLimit(2)
                                    HStack(spacing: 10) {
                                        Text(ipa.formattedSize)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(ipa.createdAt, style: .date)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                ShareLink(item: ipa.fileURL) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.title3)
                                }
                                .buttonStyle(.borderless)
                            }
                            .padding(.vertical, 4)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    appState.deleteIPA(ipa)
                                } label: {
                                    Label("Sil", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("İndirilenler")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                appState.refreshDownloadedIPAs()
            }
            .onAppear {
                appState.refreshDownloadedIPAs()
            }
        }
    }
}
