import Foundation

enum StoreError: LocalizedError {
    case twoFactorRequired
    case invalidCredentials(String)
    case licenseRequired
    case paidAppNotPurchased
    case invalidResponse(String)
    case downloadFailed(String)

    var errorDescription: String? {
        switch self {
        case .twoFactorRequired:
            return "İki faktörlü doğrulama (2FA) kodu gerekli. Apple cihazınıza gelen 6 haneli kodu girin."
        case .invalidCredentials(let msg):
            return msg.isEmpty ? "Apple Kimliği veya parola hatalı." : msg
        case .licenseRequired:
            return "Bu uygulama için lisans gerekiyor."
        case .paidAppNotPurchased:
            return "Ücretli uygulamalar yalnızca Apple hesabınızla daha önce satın alındıysa indirilebilir."
        case .invalidResponse(let msg):
            return "Apple Store yanıt hatası: \(msg)"
        case .downloadFailed(let msg):
            return "İndirme hatası: \(msg)"
        }
    }
}

struct DownloadPackageInfo {
    let downloadURL: URL
    let metadata: [String: Any]?
    let sinfs: [(id: Int, data: Data)]
    let versionString: String?
}

final class StoreClient {
    static let shared = StoreClient()
    private let userAgent = "Configurator/2.21 (Macintosh; OS X 27.0.1; 26A434) AppleWebKit/0625.2.5.11.6"

    private lazy var noRedirectSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config, delegate: NoRedirectDelegate(), delegateQueue: nil)
    }()

    private init() {}

    // MARK: - Public iTunes Search API
    func searchApps(term: String, region: StoreRegion, limit: Int = 25) async throws -> [AppStoreApp] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "country", value: region.rawValue.lowercased()),
            URLQueryItem(name: "limit", value: String(limit))
        ]

        guard let url = components.url else {
            throw StoreError.invalidResponse("Geçersiz arama URL'si")
        }

        let (data, _) = try await URLSession.shared.data(from: url)
        let decoded = try JSONDecoder().decode(ITunesSearchResponse.self, from: data)
        return decoded.results
    }

    func lookupByBundleId(_ bundleId: String, region: StoreRegion) async throws -> AppStoreApp? {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")!
        components.queryItems = [
            URLQueryItem(name: "bundleId", value: bundleId),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "country", value: region.rawValue.lowercased())
        ]

        guard let url = components.url else { return nil }
        let (data, _) = try await URLSession.shared.data(from: url)
        let decoded = try JSONDecoder().decode(ITunesSearchResponse.self, from: data)
        return decoded.results.first
    }

    // MARK: - Apple Store Authentication
    func authenticate(
        email: String,
        password: String,
        authCode: String? = nil,
        existingGuid: String? = nil,
        anisetteServerURL: String = AnisetteServer.defaultServer.urlString,
        storeFront: String = StoreRegion.tr.storeFrontCode
    ) async throws -> AppleAccountSession {
        let guid = existingGuid ?? generateGUID()
        let cleanCode = authCode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fullPassword = password + cleanCode
        let attempt = cleanCode.isEmpty ? "1" : "2"

        let anisetteHeaders = try await AnisetteClient.shared.fetchHeaders(from: anisetteServerURL)

        let payload: [String: Any] = [
            "appleId": email,
            "attempt": attempt,
            "createSession": "true",
            "guid": guid,
            "password": fullPassword,
            "rmp": "0",
            "why": "signIn"
        ]

        var currentURL = await resolveAuthEndpoint(guid: guid)
        var pod = "25"
        var responseData = Data()
        var httpResponse: HTTPURLResponse?

        for _ in 0..<5 {
            var request = URLRequest(url: currentURL)
            request.httpMethod = "POST"
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.setValue(storeFront, forHTTPHeaderField: "X-Apple-Store-Front")
            AnisetteClient.shared.applyStoreAuthHeaders(from: anisetteHeaders, to: &request)
            request.httpBody = try PropertyListSerialization.data(
                fromPropertyList: payload,
                format: .xml,
                options: 0
            )

            let (data, resp) = try await noRedirectSession.data(for: request)
            guard let http = resp as? HTTPURLResponse else {
                throw StoreError.invalidResponse("HTTP yanıtı alınamadı.")
            }

            if let headerPod = http.value(forHTTPHeaderField: "pod"), !headerPod.isEmpty {
                pod = headerPod
            }

            if (300...399).contains(http.statusCode),
               let location = http.value(forHTTPHeaderField: "Location"),
               let nextURL = URL(string: location, relativeTo: currentURL)?.absoluteURL {
                currentURL = nextURL
                continue
            }

            responseData = data
            httpResponse = http
            break
        }

        let statusCode = httpResponse?.statusCode ?? 0
        if statusCode == 429 {
            throw StoreError.invalidResponse("Apple geçici hız sınırı uyguladı (HTTP 429). 10-15 saniye bekleyip tekrar deneyin.")
        }

        guard !responseData.isEmpty,
              let plist = try? PropertyListSerialization.propertyList(
                  from: responseData,
                  format: nil
              ) as? [String: Any] else {
            throw StoreError.invalidResponse("Plist ayrıştırılamadı (HTTP \(statusCode)).")
        }

        let customerMessage = plist["customerMessage"] as? String ?? ""
        let metricsMessage = (plist["metrics"] as? [String: Any])?["message"] as? String ?? ""
        let dialogMessage = (plist["dialog"] as? [String: Any])?["message"] as? String ?? ""
        let failureType = plist["failureType"] as? String ?? ""

        if customerMessage == "MZFinance.BadLogin.Configurator_message" ||
            customerMessage.localizedCaseInsensitiveContains("verification") ||
            customerMessage.localizedCaseInsensitiveContains("code") {
            throw StoreError.twoFactorRequired
        }

        if !failureType.isEmpty {
            if failureType == "-5000" && cleanCode.isEmpty {
                throw StoreError.twoFactorRequired
            }
            let msg = [customerMessage, dialogMessage, metricsMessage].first(where: { !$0.isEmpty })
                ?? "Giriş başarısız (Kod: \(failureType))"
            throw StoreError.invalidCredentials(msg)
        }

        if let passwordToken = plist["passwordToken"] as? String {
            let dsidString: String?
            if let dsidRaw = plist["dsPersonId"] {
                dsidString = "\(dsidRaw)"
            } else {
                dsidString = httpResponse?.value(forHTTPHeaderField: "X-Dsid")
            }
            if let dsid = dsidString, !dsid.isEmpty {
                let resolvedStoreFront = httpResponse?.value(forHTTPHeaderField: "X-Set-Apple-Store-Front") ?? storeFront
                let accountInfo = plist["accountInfo"] as? [String: Any]
                let address = accountInfo?["address"] as? [String: Any]
                let firstName = address?["firstName"] as? String ?? ""
                let lastName = address?["lastName"] as? String ?? ""
                let accountName = [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ")

                return AppleAccountSession(
                    email: email,
                    dsid: dsid,
                    passwordToken: passwordToken,
                    storeFront: resolvedStoreFront,
                    pod: pod,
                    accountName: accountName.isEmpty ? email : accountName,
                    guid: guid
                )
            }
        }

        if let msg = [customerMessage, dialogMessage, metricsMessage].first(where: { !$0.isEmpty }) {
            throw StoreError.invalidCredentials(msg)
        }

        throw StoreError.twoFactorRequired
    }

    private func resolveAuthEndpoint(guid: String) async -> URL {
        let fallback = URL(string: "https://auth.itunes.apple.com/auth/v1/native/fast?guid=\(guid)")!
        guard let bagURL = URL(string: "https://init.itunes.apple.com/bag.xml?guid=\(guid)") else {
            return fallback
        }
        var request = URLRequest(url: bagURL)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/xml", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10

        guard let (data, resp) = try? await URLSession.shared.data(for: request),
              let http = resp as? HTTPURLResponse,
              http.statusCode == 200,
              let bagPlist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let authStr = bagPlist["authenticateAccount"] as? String,
              var components = URLComponents(string: authStr) else {
            return fallback
        }

        if let host = components.host?.lowercased(), host.hasSuffix("buy.itunes.apple.com") {
            if !components.path.hasSuffix("/") {
                components.path += "/"
            }
        }

        var items = components.queryItems ?? []
        if !items.contains(where: { $0.name == "guid" }) {
            items.append(URLQueryItem(name: "guid", value: guid))
        }
        components.queryItems = items
        return components.url ?? fallback
    }

    // MARK: - Acquire Free App License
    func purchaseFreeApp(trackId: Int, session: AppleAccountSession) async throws {
        guard let url = URL(string: "https://buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/buyProduct") else {
            throw StoreError.invalidResponse("Geçersiz satın alma URL'si")
        }

        let payload: [String: Any] = [
            "appExtVrsId": "0",
            "hasAskedToFulfillPreorder": "true",
            "buyWithoutAuthorization": "true",
            "hasDoneAgeCheck": "true",
            "guid": session.guid,
            "needDiv": "0",
            "origPage": "Software-\(trackId)",
            "origPageLocation": "Buy",
            "price": "0",
            "pricingParameters": "STDQ",
            "productType": "C",
            "salableAdamId": String(trackId)
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
        request.setValue(session.dsid, forHTTPHeaderField: "iCloud-DSID")
        request.setValue(session.dsid, forHTTPHeaderField: "X-Dsid")
        request.setValue(session.passwordToken, forHTTPHeaderField: "X-Token")
        request.setValue(session.storeFront, forHTTPHeaderField: "X-Apple-Store-Front")
        request.httpBody = try PropertyListSerialization.data(
            fromPropertyList: payload,
            format: .xml,
            options: 0
        )

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw StoreError.invalidResponse("Lisans yanıtı okunamadı.")
        }

        if let failureType = plist["failureType"] as? String, !failureType.isEmpty {
            let msg = plist["customerMessage"] as? String ?? "Lisans alınamadı (Kod: \(failureType))"
            // 2059 / already purchased is acceptable
            if !msg.localizedCaseInsensitiveContains("already") {
                throw StoreError.invalidResponse(msg)
            }
        }
    }

    // MARK: - Fetch Encrypted IPA Download Info
    func fetchDownloadInfo(trackId: Int, session: AppleAccountSession) async throws -> DownloadPackageInfo {
        let podHost = session.pod.isEmpty ? "p25-buy.itunes.apple.com" : "p\(session.pod)-buy.itunes.apple.com"
        guard let url = URL(string: "https://\(podHost)/WebObjects/MZFinance.woa/wa/volumeStoreDownloadProduct?guid=\(session.guid)") else {
            throw StoreError.invalidResponse("Geçersiz indirme URL'si")
        }

        let payload: [String: Any] = [
            "creditDisplay": "",
            "guid": session.guid,
            "salableAdamId": String(trackId)
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
        request.setValue(session.dsid, forHTTPHeaderField: "iCloud-DSID")
        request.setValue(session.dsid, forHTTPHeaderField: "X-Dsid")
        request.setValue(session.passwordToken, forHTTPHeaderField: "X-Token")
        request.httpBody = try PropertyListSerialization.data(
            fromPropertyList: payload,
            format: .xml,
            options: 0
        )

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw StoreError.invalidResponse("İndirme bilgisi ayrıştırılamadı.")
        }

        if let failureType = plist["failureType"] as? String, !failureType.isEmpty {
            if failureType == "9610" {
                throw StoreError.licenseRequired
            }
            let msg = plist["customerMessage"] as? String ?? "Hata kodu: \(failureType)"
            throw StoreError.invalidResponse(msg)
        }

        guard let songList = plist["songList"] as? [[String: Any]],
              let item = songList.first,
              let urlString = item["URL"] as? String,
              let downloadURL = URL(string: urlString) else {
            throw StoreError.invalidResponse("İndirme bağlantısı bulunamadı.")
        }

        let metadata = item["metadata"] as? [String: Any]
        let versionString = metadata?["bundleShortVersionString"] as? String

        var sinfs: [(id: Int, data: Data)] = []
        if let rawSinfs = item["sinfs"] as? [[String: Any]] {
            for s in rawSinfs {
                if let id = s["id"] as? Int, let sinfData = s["sinf"] as? Data {
                    sinfs.append((id: id, data: sinfData))
                }
            }
        }

        return DownloadPackageInfo(
            downloadURL: downloadURL,
            metadata: metadata,
            sinfs: sinfs,
            versionString: versionString
        )
    }

    private func generateGUID() -> String {
        let hexChars = Array("0123456789ABCDEF")
        return String((0..<12).map { _ in hexChars.randomElement()! })
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
