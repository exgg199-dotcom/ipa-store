import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var session: AppleAccountSession?
    @Published var selectedRegion: StoreRegion = .tr
    @Published var anisetteServerURL: String {
        didSet {
            UserDefaults.standard.set(anisetteServerURL, forKey: "anisette_server_url")
        }
    }
    @Published var downloadedIPAs: [DownloadedIPA] = []
    @Published var activeDownloads: [Int: ActiveDownload] = [:]
    @Published var alertMessage: String?

    private let ipasDirectory: URL
    private var pendingGuid: String?

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.ipasDirectory = docs
        self.anisetteServerURL = UserDefaults.standard.string(forKey: "anisette_server_url") ?? AnisetteServer.defaultServer.urlString
        self.session = KeychainStore.shared.loadSession()
        refreshDownloadedIPAs()
    }

    func signIn(email: String, password: String, authCode: String? = nil) async throws {
        if pendingGuid == nil || authCode == nil {
            let hex = Array("0123456789ABCDEF")
            pendingGuid = String((0..<12).map { _ in hex.randomElement()! })
        }
        let newSession = try await StoreClient.shared.authenticate(
            email: email.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            authCode: authCode,
            existingGuid: pendingGuid,
            anisetteServerURL: anisetteServerURL,
            storeFront: selectedRegion.storeFrontCode
        )
        pendingGuid = nil
        try KeychainStore.shared.save(session: newSession)
        self.session = newSession
    }

    func signOut() {
        KeychainStore.shared.clearSession()
        self.session = nil
    }

    func refreshDownloadedIPAs() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: ipasDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .creationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            downloadedIPAs = []
            return
        }

        let items: [DownloadedIPA] = urls
            .filter { $0.pathExtension.lowercased() == "ipa" }
            .compactMap { url in
                let values = try? url.resourceValues(forKeys: [.fileSizeKey, .creationDateKey])
                let size = Int64(values?.fileSize ?? 0)
                let date = values?.creationDate ?? Date()
                return DownloadedIPA(
                    id: url.lastPathComponent,
                    fileName: url.lastPathComponent,
                    fileURL: url,
                    fileSize: size,
                    createdAt: date
                )
            }
            .sorted { $0.createdAt > $1.createdAt }

        downloadedIPAs = items
    }

    func deleteIPA(_ ipa: DownloadedIPA) {
        try? FileManager.default.removeItem(at: ipa.fileURL)
        refreshDownloadedIPAs()
    }

    func downloadApp(_ app: AppStoreApp) async {
        guard let currentSession = session else {
            alertMessage = "IPA indirmek için önce Hesap sekmesinden Apple Kimliğinizle giriş yapın."
            return
        }

        if activeDownloads[app.trackId] != nil {
            return
        }

        activeDownloads[app.trackId] = ActiveDownload(
            id: app.trackId,
            appName: app.trackName,
            bundleId: app.bundleId,
            version: app.version,
            artworkURL: app.artworkURL,
            progress: 0.0,
            statusText: "Apple Store'dan bilgi alınıyor...",
            bytesWritten: 0,
            totalBytes: 0
        )

        do {
            var packageInfo: DownloadPackageInfo
            do {
                packageInfo = try await StoreClient.shared.fetchDownloadInfo(
                    trackId: app.trackId,
                    session: currentSession
                )
            } catch StoreError.licenseRequired {
                guard app.isFree else {
                    throw StoreError.paidAppNotPurchased
                }
                activeDownloads[app.trackId]?.statusText = "Ücretsiz lisans alınıyor..."
                try await StoreClient.shared.purchaseFreeApp(
                    trackId: app.trackId,
                    session: currentSession
                )
                activeDownloads[app.trackId]?.statusText = "İndirme bağlantısı hazırlanıyor..."
                packageInfo = try await StoreClient.shared.fetchDownloadInfo(
                    trackId: app.trackId,
                    session: currentSession
                )
            }

            activeDownloads[app.trackId]?.statusText = "IPA indiriliyor..."

            let tempURL = try await downloadFileWithProgress(
                from: packageInfo.downloadURL,
                trackId: app.trackId
            )

            activeDownloads[app.trackId]?.statusText = "iTunesMetadata & SINF ekleniyor..."
            activeDownloads[app.trackId]?.progress = 0.96

            let safeName = sanitizeFilename("\(app.trackName)_\(packageInfo.versionString ?? app.version)")
            let destinationURL = ipasDirectory.appendingPathComponent("\(safeName).ipa")

            let fm = FileManager.default
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: tempURL, to: destinationURL)

            try await Task.detached(priority: .userInitiated) {
                try ZipAppender.injectMetadataAndSinf(
                    into: destinationURL,
                    metadata: packageInfo.metadata,
                    sinfs: packageInfo.sinfs
                )
            }.value

            activeDownloads.removeValue(forKey: app.trackId)
            refreshDownloadedIPAs()
        } catch {
            activeDownloads.removeValue(forKey: app.trackId)
            alertMessage = error.localizedDescription
        }
    }

    private func downloadFileWithProgress(from url: URL, trackId: Int) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let delegate = FileDownloadDelegate(
                onProgress: { [weak self] written, total in
                    Task { @MainActor in
                        guard let self = self, var dl = self.activeDownloads[trackId] else { return }
                        dl.bytesWritten = written
                        dl.totalBytes = total
                        if total > 0 {
                            dl.progress = min(0.95, Double(written) / Double(total) * 0.95)
                            let writtenStr = ByteCountFormatter.string(fromByteCount: written, countStyle: .file)
                            let totalStr = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                            dl.statusText = "\(writtenStr) / \(totalStr)"
                        } else {
                            let writtenStr = ByteCountFormatter.string(fromByteCount: written, countStyle: .file)
                            dl.statusText = "\(writtenStr) indirildi..."
                        }
                        self.activeDownloads[trackId] = dl
                    }
                },
                onComplete: { result in
                    continuation.resume(with: result)
                }
            )

            let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
            let task = session.downloadTask(with: url)
            task.resume()
        }
    }

    private func sanitizeFilename(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let cleaned = name.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        return String(cleaned)
    }
}

private final class FileDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let onProgress: (Int64, Int64) -> Void
    private let onComplete: (Result<URL, Error>) -> Void
    private var completed = false

    init(
        onProgress: @escaping (Int64, Int64) -> Void,
        onComplete: @escaping (Result<URL, Error>) -> Void
    ) {
        self.onProgress = onProgress
        self.onComplete = onComplete
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard !completed else { return }
        completed = true
        do {
            let tempCopy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + ".ipa")
            try FileManager.default.copyItem(at: location, to: tempCopy)
            onComplete(.success(tempCopy))
        } catch {
            onComplete(.failure(error))
        }
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !completed, let error = error else { return }
        completed = true
        onComplete(.failure(error))
        session.finishTasksAndInvalidate()
    }
}
