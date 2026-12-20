import Foundation
import ViralCutCore
import ViralCutYouTube
import ViralCutInsta360

/// Coordinates uploading Shorts and 360° spherical videos to YouTube and syncing video analytics.
public actor PublishingCoordinator {
    private let apiClient: YouTubeAPIClient
    private let store: PublishStore

    public init(apiClient: YouTubeAPIClient, store: PublishStore = PublishStore()) {
        self.apiClient = apiClient
        self.store = store
    }

    public func loadAllJobs() async -> [PublishJob] {
        await store.loadJobs().sorted { $0.createdAt > $1.createdAt }
    }

    public func enqueue(_ job: PublishJob) async throws -> [PublishJob] {
        var jobs = await store.loadJobs()
        jobs.insert(job, at: 0)
        try await store.saveJobs(jobs)
        return jobs
    }

    public func updateJob(_ updated: PublishJob) async throws -> [PublishJob] {
        var jobs = await store.loadJobs()
        guard let idx = jobs.firstIndex(where: { $0.id == updated.id }) else {
            return jobs
        }
        jobs[idx] = updated
        try await store.saveJobs(jobs)
        return jobs.sorted { $0.createdAt > $1.createdAt }
    }

    public func deleteJob(id: UUID) async throws -> [PublishJob] {
        var jobs = await store.loadJobs()
        jobs.removeAll { $0.id == id }
        try await store.saveJobs(jobs)
        return jobs.sorted { $0.createdAt > $1.createdAt }
    }

    public func publishJob(
        id: UUID,
        accessToken: String,
        copyrightConfirmed: Bool
    ) async throws -> [PublishJob] {
        guard copyrightConfirmed else {
            throw ViralCutError.copyrightNotConfirmed
        }

        var jobs = await store.loadJobs()
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else {
            throw ViralCutError.invalidInput("找不到指定的發布任務。")
        }

        jobs[idx].status = .uploading
        jobs[idx].lastError = nil
        try await store.saveJobs(jobs)

        do {
            var uploadURL = jobs[idx].fileURL
            if jobs[idx].format == .spherical360 {
                // Ensure YouTube 360 V1+V2 spherical metadata is present before upload
                let raw = try Data(contentsOf: uploadURL)
                let report = SphericalMetadataInjector.inspect(mp4Data: raw)
                if !report.hasV1UUIDBox || !report.hasV2SV3DBox {
                    let temp360 = FileManager.default.temporaryDirectory
                        .appendingPathComponent("viralcut_360_\(UUID().uuidString).mp4")
                    try SphericalMetadataInjector.inject(inputURL: uploadURL, outputURL: temp360)
                    uploadURL = temp360
                }
            }

            let videoID = try await apiClient.uploadVideoResumable(
                YouTubeUploadRequest(
                    fileURL: uploadURL,
                    title: jobs[idx].title,
                    description: jobs[idx].description,
                    tags: jobs[idx].tags,
                    privacy: jobs[idx].privacy,
                    scheduledPublishAt: jobs[idx].scheduledPublishAt,
                    isSpherical360: jobs[idx].format == .spherical360
                ),
                accessToken: accessToken
            )

            jobs[idx].youtubeVideoID = videoID
            jobs[idx].status = jobs[idx].scheduledPublishAt.map({ $0 > Date() }) == true ? .scheduled : .published
            jobs[idx].lastSyncedAt = Date()
            try await store.saveJobs(jobs)
            return jobs
        } catch {
            jobs[idx].status = .failed
            jobs[idx].lastError = error.localizedDescription
            try await store.saveJobs(jobs)
            throw error
        }
    }

    public func syncAnalytics(accessToken: String) async throws -> [PublishJob] {
        var jobs = await store.loadJobs()
        let videoIDs = jobs.compactMap(\.youtubeVideoID)
        guard !videoIDs.isEmpty else { return jobs }

        let stats = try await apiClient.fetchVideoStats(videoIDs: videoIDs, accessToken: accessToken)
        let byID = Dictionary(uniqueKeysWithValues: stats.map { ($0.videoID, $0) })
        let now = Date()

        for i in jobs.indices {
            if let vid = jobs[i].youtubeVideoID, let st = byID[vid] {
                jobs[i].viewCount = st.viewCount
                jobs[i].likeCount = st.likeCount
                jobs[i].lastSyncedAt = now
                if st.privacyStatus == "public" || st.privacyStatus == "unlisted" {
                    jobs[i].status = .published
                }
            }
        }
        try await store.saveJobs(jobs)
        return jobs
    }
}
