import Foundation
import ViralCutCore

public struct YouTubeChannelSummary: Codable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let subscriberCount: Int
    public let videoCount: Int
    public let thumbnailURL: URL?

    public init(id: String, title: String, subscriberCount: Int, videoCount: Int, thumbnailURL: URL?) {
        self.id = id
        self.title = title
        self.subscriberCount = subscriberCount
        self.videoCount = videoCount
        self.thumbnailURL = thumbnailURL
    }
}

public struct YouTubeVideoStats: Codable, Sendable, Hashable {
    public let videoID: String
    public let viewCount: Int
    public let likeCount: Int
    public let commentCount: Int
    public let privacyStatus: String
}

public struct YouTubeUploadRequest: Sendable {
    public let fileURL: URL
    public let title: String
    public let description: String
    public let tags: [String]
    public let privacy: PublishPrivacy
    public let scheduledPublishAt: Date?
    public let categoryID: String
    public let isSpherical360: Bool

    public init(
        fileURL: URL,
        title: String,
        description: String,
        tags: [String] = [],
        privacy: PublishPrivacy = .private,
        scheduledPublishAt: Date? = nil,
        categoryID: String = "22",
        isSpherical360: Bool = false
    ) {
        self.fileURL = fileURL
        self.title = title
        self.description = description
        self.tags = tags
        self.privacy = privacy
        self.scheduledPublishAt = scheduledPublishAt
        self.categoryID = categoryID
        self.isSpherical360 = isSpherical360
    }
}

struct YouTubeSearchListResponse: Decodable {
    let items: [SearchItem]
    struct SearchItem: Decodable {
        let id: SearchID
        struct SearchID: Decodable {
            let videoId: String?
        }
    }
}

struct YouTubeVideosListResponse: Decodable {
    let items: [VideoItem]
    struct VideoItem: Decodable {
        let id: String
        let snippet: Snippet?
        let statistics: Statistics?
        let contentDetails: ContentDetails?
        let status: Status?
    }
    struct Snippet: Decodable {
        let title: String
        let channelTitle: String
        let publishedAt: String
        let thumbnails: Thumbnails?
    }
    struct Thumbnails: Decodable {
        let high: Thumbnail?
        let medium: Thumbnail?
        let `default`: Thumbnail?
        struct Thumbnail: Decodable {
            let url: String
        }
    }
    struct Statistics: Decodable {
        let viewCount: String?
        let likeCount: String?
        let commentCount: String?
    }
    struct ContentDetails: Decodable {
        let duration: String?
    }
    struct Status: Decodable {
        let privacyStatus: String?
    }
}

struct YouTubeChannelsListResponse: Decodable {
    let items: [ChannelItem]
    struct ChannelItem: Decodable {
        let id: String
        let snippet: Snippet
        let statistics: Statistics
        struct Snippet: Decodable {
            let title: String
            let thumbnails: YouTubeVideosListResponse.Thumbnails?
        }
        struct Statistics: Decodable {
            let subscriberCount: String?
            let videoCount: String?
        }
    }
}
