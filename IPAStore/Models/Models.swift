import Foundation

struct AppStoreApp: Identifiable, Codable, Hashable {
    let trackId: Int
    let trackName: String
    let bundleId: String
    let version: String
    let artistName: String
    let artworkUrl100: String
    let artworkUrl512: String?
    let description: String?
    let releaseNotes: String?
    let fileSizeBytes: String?
    let formattedPrice: String?
    let price: Double?
    let averageUserRating: Double?
    let userRatingCount: Int?
    let primaryGenreName: String?
    let minimumOsVersion: String?
    let trackViewUrl: String?

    var id: Int { trackId }

    var artworkURL: URL? {
        URL(string: artworkUrl512 ?? artworkUrl100)
    }

    var formattedFileSize: String {
        guard let str = fileSizeBytes, let bytes = Int64(str) else {
            return "Bilinmiyor"
        }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var isFree: Bool {
        (price ?? 0.0) == 0.0
    }
}

struct ITunesSearchResponse: Codable {
    let resultCount: Int
    let results: [AppStoreApp]
}

struct AppleAccountSession: Codable, Equatable {
    let email: String
    let dsid: String
    let passwordToken: String
    let storeFront: String
    let pod: String
    let accountName: String
    let guid: String
}

struct DownloadedIPA: Identifiable, Hashable {
    let id: String
    let fileName: String
    let fileURL: URL
    let fileSize: Int64
    let createdAt: Date

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}

struct ActiveDownload: Identifiable {
    let id: Int
    let appName: String
    let bundleId: String
    let version: String
    let artworkURL: URL?
    var progress: Double
    var statusText: String
    var bytesWritten: Int64
    var totalBytes: Int64
}

enum StoreRegion: String, CaseIterable, Identifiable {
    case tr = "TR"
    case us = "US"
    case gb = "GB"
    case de = "DE"
    case jp = "JP"
    case fr = "FR"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tr: return "Türkiye (TR)"
        case .us: return "ABD (US)"
        case .gb: return "Birleşik Krallık (GB)"
        case .de: return "Almanya (DE)"
        case .jp: return "Japonya (JP)"
        case .fr: return "Fransa (FR)"
        }
    }

    var storeFrontCode: String {
        switch self {
        case .tr: return "143480-1,29"
        case .us: return "143441-1,29"
        case .gb: return "143444-1,29"
        case .de: return "143443-1,29"
        case .jp: return "143462-1,29"
        case .fr: return "143442-1,29"
        }
    }
}
