import Foundation

// MARK: - Navigation Sections

public enum WorkspaceSection: String, CaseIterable, Identifiable, Sendable {
    case viralRadar = "viral_radar"
    case aiClip = "ai_clip"
    case videoGen = "video_gen"
    case editsBridge = "edits_bridge"
    case spatial360 = "spatial_360"
    case publishing = "publishing"
    case settings = "settings"

    public var id: String { rawValue }

    public var titleZH: String {
        switch self {
        case .viralRadar: return "爆款雷達"
        case .aiClip: return "AI 精華剪輯"
        case .videoGen: return "AI 生成影片"
        case .editsBridge: return "Edits 串接"
        case .spatial360: return "360 剪輯上架"
        case .publishing: return "發布中心"
        case .settings: return "設定"
        }
    }

    public var subtitle: String {
        switch self {
        case .viralRadar: return "每小時分析上升趨勢與爆款分數"
        case .aiClip: return "9:16 精華切片、自動字幕與主體追蹤"
        case .videoGen: return "Muse Video 2 文字／圖片生影片"
        case .editsBridge: return "Instagram Edits MCP 橋接與素材包"
        case .spatial360: return "Insta360 預覽、Reframe 與球面 Metadata"
        case .publishing: return "YouTube OAuth 排程發布與成效追蹤"
        case .settings: return "Keychain 金鑰、排程與配額設定"
        }
    }

    public var systemImage: String {
        switch self {
        case .viralRadar: return "dot.radiowaves.left.and.right"
        case .aiClip: return "scissors.badge.ellipsis"
        case .videoGen: return "sparkles.tv"
        case .editsBridge: return "link.circle"
        case .spatial360: return "view.3d"
        case .publishing: return "paperplane.circle"
        case .settings: return "gearshape"
        }
    }
}

// MARK: - Viral Video Candidate & Scoring

public struct ViralVideoCandidate: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let channelTitle: String
    public let thumbnailURL: URL?
    public let publishedAt: Date
    public let viewCount: Int
    public let likeCount: Int
    public let commentCount: Int
    public let durationSeconds: Int
    public let regionCode: String
    public let breakdown: ViralityBreakdown

    public init(
        id: String,
        title: String,
        channelTitle: String,
        thumbnailURL: URL?,
        publishedAt: Date,
        viewCount: Int,
        likeCount: Int,
        commentCount: Int,
        durationSeconds: Int,
        regionCode: String,
        breakdown: ViralityBreakdown
    ) {
        self.id = id
        self.title = title
        self.channelTitle = channelTitle
        self.thumbnailURL = thumbnailURL
        self.publishedAt = publishedAt
        self.viewCount = viewCount
        self.likeCount = likeCount
        self.commentCount = commentCount
        self.durationSeconds = durationSeconds
        self.regionCode = regionCode
        self.breakdown = breakdown
    }

    public var watchURL: URL? {
        URL(string: "https://www.youtube.com/watch?v=\(id)")
    }
}

public struct ViralityMetricsInput: Sendable, Hashable {
    public let viewCount: Int
    public let likeCount: Int
    public let commentCount: Int
    public let publishedAt: Date
    public let baselineViewsPerHour: Double?

    public init(
        viewCount: Int,
        likeCount: Int,
        commentCount: Int,
        publishedAt: Date,
        baselineViewsPerHour: Double? = nil
    ) {
        self.viewCount = viewCount
        self.likeCount = likeCount
        self.commentCount = commentCount
        self.publishedAt = publishedAt
        self.baselineViewsPerHour = baselineViewsPerHour
    }
}

public struct ViralityBreakdown: Codable, Sendable, Hashable {
    public let totalScore: Double
    public let viewsPerHour: Double
    public let velocityScore: Double
    public let likeRate: Double
    public let likeScore: Double
    public let commentRate: Double
    public let commentScore: Double
    public let freshnessScore: Double

    public init(
        totalScore: Double,
        viewsPerHour: Double,
        velocityScore: Double,
        likeRate: Double,
        likeScore: Double,
        commentRate: Double,
        commentScore: Double,
        freshnessScore: Double
    ) {
        self.totalScore = totalScore
        self.viewsPerHour = viewsPerHour
        self.velocityScore = velocityScore
        self.likeRate = likeRate
        self.likeScore = likeScore
        self.commentRate = commentRate
        self.commentScore = commentScore
        self.freshnessScore = freshnessScore
    }
}

// MARK: - Copyright Compliance & Publishing Models

public struct CopyrightDeclaration: Codable, Sendable, Hashable {
    public var ownsOrHasLicense: Bool
    public var confirmedAt: Date?
    public var sourceNote: String

    public init(ownsOrHasLicense: Bool = false, confirmedAt: Date? = nil, sourceNote: String = "") {
        self.ownsOrHasLicense = ownsOrHasLicense
        self.confirmedAt = confirmedAt
        self.sourceNote = sourceNote
    }
}

public enum VideoFormatKind: String, Codable, Sendable, CaseIterable {
    case shortVertical9x16 = "shorts_9x16"
    case spherical360 = "spherical_360"
    case standardHorizontal = "standard_16x9"

    public var displayName: String {
        switch self {
        case .shortVertical9x16: return "Shorts 直式 9:16"
        case .spherical360: return "360° 全景影片"
        case .standardHorizontal: return "標準橫式 16:9"
        }
    }
}

public enum PublishPrivacy: String, Codable, Sendable, CaseIterable {
    case `private`
    case unlisted
    case `public`

    public var displayName: String {
        switch self {
        case .private: return "私人 (Private)"
        case .unlisted: return "不公開 (Unlisted)"
        case .public: return "公開 (Public)"
        }
    }
}

public enum PublishJobStatus: String, Codable, Sendable, CaseIterable {
    case draft
    case scheduled
    case uploading
    case published
    case failed
}

public struct PublishJob: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public var fileURL: URL
    public var title: String
    public var description: String
    public var tags: [String]
    public var format: VideoFormatKind
    public var privacy: PublishPrivacy
    public var scheduledPublishAt: Date?
    public var status: PublishJobStatus
    public var youtubeVideoID: String?
    public var viewCount: Int
    public var likeCount: Int
    public var lastSyncedAt: Date?
    public var lastError: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        fileURL: URL,
        title: String,
        description: String,
        tags: [String] = [],
        format: VideoFormatKind,
        privacy: PublishPrivacy = .private,
        scheduledPublishAt: Date? = nil,
        status: PublishJobStatus = .draft,
        youtubeVideoID: String? = nil,
        viewCount: Int = 0,
        likeCount: Int = 0,
        lastSyncedAt: Date? = nil,
        lastError: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.fileURL = fileURL
        self.title = title
        self.description = description
        self.tags = tags
        self.format = format
        self.privacy = privacy
        self.scheduledPublishAt = scheduledPublishAt
        self.status = status
        self.youtubeVideoID = youtubeVideoID
        self.viewCount = viewCount
        self.likeCount = likeCount
        self.lastSyncedAt = lastSyncedAt
        self.lastError = lastError
        self.createdAt = createdAt
    }
}

// MARK: - API Errors

public enum ViralCutError: LocalizedError, Sendable {
    case missingCredential(String)
    case copyrightNotConfirmed
    case quotaExceeded(String)
    case invalidInput(String)
    case httpError(statusCode: Int, message: String)
    case decodingError(String)
    case fileAccessDenied(URL)
    case unsupportedFormat(String)

    public var errorDescription: String? {
        switch self {
        case .missingCredential(let name):
            return "尚未設定 \(name)，請前往「設定」頁面填寫並安全儲存於 Keychain。"
        case .copyrightNotConfirmed:
            return "請先勾選確認此素材為您自有或已取得合法授權，方可執行剪輯或發布。"
        case .quotaExceeded(let detail):
            return "已達 API 配額保護上限：\(detail)"
        case .invalidInput(let detail):
            return "輸入資料無效：\(detail)"
        case .httpError(let code, let message):
            return "HTTP 錯誤 (\(code))：\(message)"
        case .decodingError(let detail):
            return "資料解析失敗：\(detail)"
        case .fileAccessDenied(let url):
            return "沙盒權限無法存取檔案：\(url.lastPathComponent)"
        case .unsupportedFormat(let detail):
            return "不支援的格式：\(detail)"
        }
    }
}
