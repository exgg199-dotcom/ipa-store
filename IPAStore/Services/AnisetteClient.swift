import Foundation

struct AnisetteServer: Identifiable, Hashable {
    let id: String
    let name: String
    let urlString: String

    static let presets: [AnisetteServer] = [
        AnisetteServer(id: "sidestore-new", name: "SideStore (New)", urlString: "https://new.ani.sidestore.io"),
        AnisetteServer(id: "sidestore", name: "SideStore", urlString: "https://ani.sidestore.io"),
        AnisetteServer(id: "sidestore-app", name: "SideStore (.app)", urlString: "https://ani.sidestore.app"),
        AnisetteServer(id: "sidestore-zip", name: "SideStore (.zip)", urlString: "https://ani.sidestore.zip"),
        AnisetteServer(id: "sidestore-xyz", name: "SideStore (.xyz)", urlString: "https://ani.846969.xyz"),
        AnisetteServer(id: "jkcoxson", name: "jkcoxson", urlString: "https://mac-ani.jkcoxson.com")
    ]

    static let defaultServer = presets[0]
}

final class AnisetteClient {
    static let shared = AnisetteClient()
    private init() {}

    func fetchHeaders(from serverURLString: String) async throws -> [String: String] {
        guard let url = URL(string: serverURLString) else {
            throw StoreError.invalidResponse("Geçersiz Anisette sunucu adresi: \(serverURLString)")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw StoreError.invalidResponse("Anisette sunucusuna ulaşılamadı (HTTP \(code)).")
        }

        guard let rawDict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw StoreError.invalidResponse("Anisette yanıtı çözümlenemedi.")
        }

        var headers: [String: String] = [:]
        for (key, value) in rawDict {
            if let str = value as? String {
                headers[key] = str
            } else {
                headers[key] = "\(value)"
            }
        }

        guard headers["X-Apple-I-MD"] != nil, headers["X-Apple-I-MD-M"] != nil else {
            throw StoreError.invalidResponse("Anisette başlıkları eksik.")
        }

        return headers
    }

    func applyStoreAuthHeaders(from anisette: [String: String], to request: inout URLRequest) {
        for (key, value) in anisette {
            if key.caseInsensitiveCompare("X-Apple-I-MD") == .orderedSame {
                request.setValue(value, forHTTPHeaderField: "X-Apple-AMD")
            } else if key.caseInsensitiveCompare("X-Apple-I-MD-M") == .orderedSame {
                request.setValue(value, forHTTPHeaderField: "X-Apple-AMD-M")
            } else {
                request.setValue(value, forHTTPHeaderField: key)
            }
        }
    }
}
