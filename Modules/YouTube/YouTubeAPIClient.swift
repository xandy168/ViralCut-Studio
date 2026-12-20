import Foundation
import ViralCutCore

/// Actor-isolated client for YouTube Data API v3 (search, trending stats, resumable upload, channel analytics).
/// Uses QuotaTracker to enforce the Dec 2025 / 2026 daily quota buckets.
public actor YouTubeAPIClient {
    private let baseURL = URL(string: "https://www.googleapis.com/youtube/v3")!
    private let uploadBaseURL = URL(string: "https://www.googleapis.com/upload/youtube/v3/videos")!
    private let keychain: KeychainStore
    private let quotaTracker: QuotaTracker
    private let session: URLSession

    public init(
        keychain: KeychainStore = .shared,
        quotaTracker: QuotaTracker = .shared,
        session: URLSession = .shared
    ) {
        self.keychain = keychain
        self.quotaTracker = quotaTracker
        self.session = session
    }

    /// Searches recent rising videos by keyword (analysis reference only; no downloading).
    public func searchRisingVideos(
        query: String,
        regionCode: String = "TW",
        maxResults: Int = 20,
        publishedAfter: Date = Date().addingTimeInterval(-86_400 * 3)
    ) async throws -> [ViralVideoCandidate] {
        guard let apiKey = try await keychain.load(for: .youtubeAPIKey), !apiKey.isEmpty else {
            throw ViralCutError.missingCredential("YouTube Data API v3 Key")
        }

        try await quotaTracker.consumeSearchCall()

        let iso = ISO8601DateFormatter()
        var comps = URLComponents(url: baseURL.appendingPathComponent("search"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "part", value: "id"),
            URLQueryItem(name: "type", value: "video"),
            URLQueryItem(name: "order", value: "viewCount"),
            URLQueryItem(name: "regionCode", value: regionCode),
            URLQueryItem(name: "maxResults", value: String(min(max(maxResults, 1), 50))),
            URLQueryItem(name: "publishedAfter", value: iso.string(from: publishedAfter)),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "key", value: apiKey)
        ]

        let (data, http) = try await get(comps.url!)
        try ensureOK(http, data: data)
        let searchResp = try JSONDecoder().decode(YouTubeSearchListResponse.self, from: data)
        let ids = searchResp.items.compactMap(\.id.videoId)
        guard !ids.isEmpty else { return [] }

        return try await fetchVideoDetails(ids: ids, regionCode: regionCode, apiKey: apiKey)
    }

    /// Fetches regional trending videos (`chart=mostPopular`) — costs only 1 general unit!
    public func fetchMostPopular(
        regionCode: String = "TW",
        maxResults: Int = 25
    ) async throws -> [ViralVideoCandidate] {
        guard let apiKey = try await keychain.load(for: .youtubeAPIKey), !apiKey.isEmpty else {
            throw ViralCutError.missingCredential("YouTube Data API v3 Key")
        }

        try await quotaTracker.consumeGeneralUnits(1)

        var comps = URLComponents(url: baseURL.appendingPathComponent("videos"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "part", value: "snippet,statistics,contentDetails"),
            URLQueryItem(name: "chart", value: "mostPopular"),
            URLQueryItem(name: "regionCode", value: regionCode),
            URLQueryItem(name: "maxResults", value: String(min(max(maxResults, 1), 50))),
            URLQueryItem(name: "key", value: apiKey)
        ]

        let (data, http) = try await get(comps.url!)
        try ensureOK(http, data: data)
        return mapVideosResponse(data, regionCode: regionCode)
    }

    public func fetchAuthenticatedChannel(accessToken: String) async throws -> YouTubeChannelSummary {
        try await quotaTracker.consumeGeneralUnits(1)

        var comps = URLComponents(url: baseURL.appendingPathComponent("channels"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "part", value: "snippet,statistics"),
            URLQueryItem(name: "mine", value: "true")
        ]
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: req)
        try ensureOK(response as? HTTPURLResponse, data: data)
        let decoded = try JSONDecoder().decode(YouTubeChannelsListResponse.self, from: data)
        guard let first = decoded.items.first else {
            throw ViralCutError.invalidInput("找不到與此 Google 帳號關聯的 YouTube 頻道。")
        }
        return YouTubeChannelSummary(
            id: first.id,
            title: first.snippet.title,
            subscriberCount: Int(first.statistics.subscriberCount ?? "0") ?? 0,
            videoCount: Int(first.statistics.videoCount ?? "0") ?? 0,
            thumbnailURL: first.snippet.thumbnails?.default.flatMap { URL(string: $0.url) }
        )
    }

    public func fetchVideoStats(videoIDs: [String], accessToken: String) async throws -> [YouTubeVideoStats] {
        guard !videoIDs.isEmpty else { return [] }
        try await quotaTracker.consumeGeneralUnits(1)

        var comps = URLComponents(url: baseURL.appendingPathComponent("videos"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "part", value: "statistics,status"),
            URLQueryItem(name: "id", value: videoIDs.prefix(50).joined(separator: ","))
        ]
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: req)
        try ensureOK(response as? HTTPURLResponse, data: data)
        let decoded = try JSONDecoder().decode(YouTubeVideosListResponse.self, from: data)
        return decoded.items.map { item in
            YouTubeVideoStats(
                videoID: item.id,
                viewCount: Int(item.statistics?.viewCount ?? "0") ?? 0,
                likeCount: Int(item.statistics?.likeCount ?? "0") ?? 0,
                commentCount: Int(item.statistics?.commentCount ?? "0") ?? 0,
                privacyStatus: item.status?.privacyStatus ?? "unknown"
            )
        }
    }

    /// Performs a YouTube resumable upload (`videos.insert`).
    /// Note: Unaudited Google Cloud API projects force uploaded videos to `private` until YouTube audit passes.
    public func uploadVideoResumable(
        _ requestModel: YouTubeUploadRequest,
        accessToken: String
    ) async throws -> String {
        try await quotaTracker.consumeUploadCall()

        let fileData = try Data(contentsOf: requestModel.fileURL, options: .mappedIfSafe)
        let iso = ISO8601DateFormatter()

        var statusDict: [String: Any] = [
            "selfDeclaredMadeForKids": false
        ]
        if let publishAt = requestModel.scheduledPublishAt, publishAt > Date() {
            statusDict["privacyStatus"] = "private"
            statusDict["publishAt"] = iso.string(from: publishAt)
        } else {
            statusDict["privacyStatus"] = requestModel.privacy.rawValue
        }

        let descriptionText = requestModel.isSpherical360 && !requestModel.description.contains("360")
            ? "\(requestModel.description)\n\n[Uploaded with 360° spherical metadata via ViralCut Studio]"
            : requestModel.description

        let metadata: [String: Any] = [
            "snippet": [
                "title": String(requestModel.title.prefix(100)),
                "description": descriptionText,
                "tags": requestModel.tags,
                "categoryId": requestModel.categoryID
            ],
            "status": statusDict
        ]

        var initComps = URLComponents(url: uploadBaseURL, resolvingAgainstBaseURL: false)!
        initComps.queryItems = [
            URLQueryItem(name: "uploadType", value: "resumable"),
            URLQueryItem(name: "part", value: "snippet,status")
        ]

        var initReq = URLRequest(url: initComps.url!)
        initReq.httpMethod = "POST"
        initReq.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        initReq.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        initReq.setValue(String(fileData.count), forHTTPHeaderField: "X-Upload-Content-Length")
        initReq.setValue("video/mp4", forHTTPHeaderField: "X-Upload-Content-Type")
        initReq.httpBody = try JSONSerialization.data(withJSONObject: metadata)

        let (initData, initResp) = try await session.data(for: initReq)
        guard let initHTTP = initResp as? HTTPURLResponse,
              (200...299).contains(initHTTP.statusCode),
              let location = initHTTP.value(forHTTPHeaderField: "Location"),
              let uploadURL = URL(string: location) else {
            let msg = String(data: initData, encoding: .utf8) ?? "初始化可續傳上傳失敗"
            throw ViralCutError.httpError(statusCode: (initResp as? HTTPURLResponse)?.statusCode ?? 0, message: msg)
        }

        var putReq = URLRequest(url: uploadURL)
        putReq.httpMethod = "PUT"
        putReq.setValue("video/mp4", forHTTPHeaderField: "Content-Type")
        putReq.setValue(String(fileData.count), forHTTPHeaderField: "Content-Length")

        let (uploadData, uploadResp) = try await session.upload(for: putReq, from: fileData)
        try ensureOK(uploadResp as? HTTPURLResponse, data: uploadData)

        struct UploadResult: Decodable { let id: String }
        let result = try JSONDecoder().decode(UploadResult.self, from: uploadData)
        return result.id
    }

    // MARK: - Helpers

    private func fetchVideoDetails(ids: [String], regionCode: String, apiKey: String) async throws -> [ViralVideoCandidate] {
        try await quotaTracker.consumeGeneralUnits(1)
        var comps = URLComponents(url: baseURL.appendingPathComponent("videos"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "part", value: "snippet,statistics,contentDetails"),
            URLQueryItem(name: "id", value: ids.prefix(50).joined(separator: ",")),
            URLQueryItem(name: "key", value: apiKey)
        ]
        let (data, http) = try await get(comps.url!)
        try ensureOK(http, data: data)
        return mapVideosResponse(data, regionCode: regionCode)
    }

    private func mapVideosResponse(_ data: Data, regionCode: String) -> [ViralVideoCandidate] {
        guard let decoded = try? JSONDecoder().decode(YouTubeVideosListResponse.self, from: data) else {
            return []
        }
        let iso = ISO8601DateFormatter()
        let now = Date()
        let candidates: [ViralVideoCandidate] = decoded.items.compactMap { item in
            guard let snippet = item.snippet else { return nil }
            let publishedAt = iso.date(from: snippet.publishedAt) ?? now.addingTimeInterval(-3600)
            let views = Int(item.statistics?.viewCount ?? "0") ?? 0
            let likes = Int(item.statistics?.likeCount ?? "0") ?? 0
            let comments = Int(item.statistics?.commentCount ?? "0") ?? 0
            let thumb = snippet.thumbnails?.high?.url
                ?? snippet.thumbnails?.medium?.url
                ?? snippet.thumbnails?.default?.url
            let duration = Self.parseISO8601Duration(item.contentDetails?.duration ?? "PT0S")
            let breakdown = ViralityScorer.score(
                ViralityMetricsInput(
                    viewCount: views,
                    likeCount: likes,
                    commentCount: comments,
                    publishedAt: publishedAt
                ),
                now: now
            )
            return ViralVideoCandidate(
                id: item.id,
                title: snippet.title,
                channelTitle: snippet.channelTitle,
                thumbnailURL: thumb.flatMap { URL(string: $0) },
                publishedAt: publishedAt,
                viewCount: views,
                likeCount: likes,
                commentCount: comments,
                durationSeconds: duration,
                regionCode: regionCode,
                breakdown: breakdown
            )
        }
        return ViralityScorer.rank(candidates)
    }

    private func get(_ url: URL) async throws -> (Data, HTTPURLResponse?) {
        let (data, response) = try await session.data(from: url)
        return (data, response as? HTTPURLResponse)
    }

    private func ensureOK(_ response: HTTPURLResponse?, data: Data) throws {
        guard let code = response?.statusCode, (200...299).contains(code) else {
            let msg = String(data: data, encoding: .utf8) ?? "未知伺服器回應"
            throw ViralCutError.httpError(statusCode: response?.statusCode ?? 0, message: msg)
        }
    }

    /// Parses YouTube ISO-8601 duration strings such as "PT1M25S" or "PT2H4M".
    public static func parseISO8601Duration(_ raw: String) -> Int {
        var total = 0
        var number = ""
        for ch in raw {
            if ch.isNumber {
                number.append(ch)
            } else if let value = Int(number) {
                switch ch {
                case "H": total += value * 3600
                case "M": total += value * 60
                case "S": total += value
                default: break
                }
                number = ""
            }
        }
        return total
    }
}
