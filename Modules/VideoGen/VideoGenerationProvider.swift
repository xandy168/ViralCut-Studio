import Foundation

public enum VideoAspectRatio: String, Codable, Sendable, CaseIterable, Identifiable {
    case vertical9x16 = "9:16"
    case horizontal16x9 = "16:9"
    case square1x1 = "1:1"
    case portrait3x4 = "3:4"
    case landscape4x3 = "4:3"
    case ultrawide21x9 = "21:9"

    public var id: String { rawValue }

    public var outputPixelSize720p: String {
        switch self {
        case .horizontal16x9: return "1280x720"
        case .vertical9x16: return "720x1280"
        case .landscape4x3: return "960x720"
        case .portrait3x4: return "720x960"
        case .square1x1: return "720x720"
        case .ultrawide21x9: return "1680x720"
        }
    }
}

public enum VideoGenMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case textToVideo = "t2v"
    case imageToVideo = "i2v"
    case continueShot = "continue"
    case editVideo = "edit"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .textToVideo: return "文字生成影片"
        case .imageToVideo: return "參考圖片生成影片"
        case .continueShot: return "續接上一鏡頭"
        case .editVideo: return "編輯現有片段"
        }
    }
}

public struct VideoGenerationRequest: Sendable {
    public let mode: VideoGenMode
    public let prompt: String
    public let durationSeconds: Int
    public let ratio: VideoAspectRatio
    public let referenceImageDataURLs: [String]
    public let previousVideoID: String?
    public let referenceVideoIDs: [String]
    public let safetyIdentifier: String?

    public init(
        mode: VideoGenMode = .textToVideo,
        prompt: String,
        durationSeconds: Int = 8,
        ratio: VideoAspectRatio = .vertical9x16,
        referenceImageDataURLs: [String] = [],
        previousVideoID: String? = nil,
        referenceVideoIDs: [String] = [],
        safetyIdentifier: String? = nil
    ) {
        self.mode = mode
        self.prompt = prompt
        self.durationSeconds = max(4, min(30, durationSeconds))
        self.ratio = ratio
        self.referenceImageDataURLs = referenceImageDataURLs
        self.previousVideoID = previousVideoID
        self.referenceVideoIDs = referenceVideoIDs
        self.safetyIdentifier = safetyIdentifier
    }
}

public enum VideoGenerationStatus: String, Codable, Sendable {
    case queued
    case inProgress = "in_progress"
    case completed
    case failed
}

public struct VideoGenerationJob: Identifiable, Codable, Sendable, Hashable {
    public let id: String
    public let model: String
    public let status: VideoGenerationStatus
    public let progress: Int
    public let size: String?
    public let seconds: String?
    public let errorCode: String?
    public let errorMessage: String?
    public let retryable: Bool?

    public init(
        id: String,
        model: String,
        status: VideoGenerationStatus,
        progress: Int,
        size: String? = nil,
        seconds: String? = nil,
        errorCode: String? = nil,
        errorMessage: String? = nil,
        retryable: Bool? = nil
    ) {
        self.id = id
        self.model = model
        self.status = status
        self.progress = progress
        self.size = size
        self.seconds = seconds
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.retryable = retryable
    }
}

public protocol VideoGenerationProviding: Sendable {
    func createJob(_ request: VideoGenerationRequest) async throws -> VideoGenerationJob
    func pollJob(id: String) async throws -> VideoGenerationJob
    func downloadVideo(id: String, to destinationURL: URL) async throws -> URL
}
