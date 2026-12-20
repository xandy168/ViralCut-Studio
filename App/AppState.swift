import Foundation
import Observation
import SwiftUI
import ViralCutCore
import ViralCutYouTube
import ViralCutAIClip
import ViralCutVideoGen
import ViralCutEditsBridge
import ViralCutInsta360
import ViralCutPublishing

@Observable
@MainActor
public final class AppState {
    public var selectedSection: WorkspaceSection = .viralRadar
    public var globalBannerMessage: String?
    public var isBusy = false

    // Shared services
    public let keychain = KeychainStore.shared
    public let quotaTracker = QuotaTracker.shared
    public let scheduler = HourlyScheduler()
    public let youtubeAPI = YouTubeAPIClient()
    public let oauthManager = YouTubeOAuthManager()
    public let transcriptionService = TranscriptionService()
    public let subjectTracker = SubjectTracker()
    public let exportPipeline = ClipExportPipeline()
    public let museVideoClient = MuseVideo2Client()
    public let editsClient = EditsMCPClient()
    public let publishingCoordinator: PublishingCoordinator

    // Viral Radar state
    public var searchQuery = "AI 工具"
    public var regionCode = "TW"
    public var trendingCandidates: [ViralVideoCandidate] = []
    public var hourlyScheduleEnabled = false
    public var selectedSchedulingStrategy: SchedulingStrategy = .backgroundActivityScheduler
    public var quotaSnapshot = QuotaSnapshot(dayKey: QuotaTracker.pacificDayKey(for: Date()))

    // AI Clip state
    public var importedClipAsset: ImportedMediaAsset?
    public var clipExternalLinkInput = ""
    public var clipExternalLinkNotice: String?
    public var transcriptSegments: [TranscriptSegment] = []
    public var selectedTranscriptionEngine: TranscriptionEngine = .appleSpeechOnDevice
    public var highlightSuggestions: [HighlightClipSuggestion] = []
    public var selectedExportResolution: ClipExportResolution = .p1080
    public var copyrightConfirmedForClip = false

    // Video Gen state
    public var selectedGateway: AlternateVideoGateway = .metaDirect
    public var videoGenJobs: [VideoGenerationJob] = []

    // Edits Bridge state
    public var editsEndpoint = EditsMCPConnectionConfig.defaultEndpoint
    public var editsConnectionSnapshot: EditsConnectionSnapshot?
    public var editsTools: [EditsMCPTool] = []

    // 360 Studio state
    public var spatialAsset: Spatial360AssetInfo?
    public var reframeKeyframes: [ReframeKeyframe] = [
        ReframeKeyframe(timeSeconds: 0, yaw: 0, pitch: 0, roll: 0, fov: 90),
        ReframeKeyframe(timeSeconds: 5, yaw: 90, pitch: -5, roll: 0, fov: 85),
        ReframeKeyframe(timeSeconds: 10, yaw: 180, pitch: 0, roll: 0, fov: 90)
    ]

    // Publishing Center state
    public var connectedChannel: YouTubeChannelSummary?
    public var publishJobs: [PublishJob] = []

    public init() {
        self.publishingCoordinator = PublishingCoordinator(apiClient: youtubeAPI)
        Task {
            await refreshQuota()
            self.publishJobs = await publishingCoordinator.loadAllJobs()
        }
    }

    public func refreshQuota() async {
        quotaSnapshot = await quotaTracker.currentSnapshot()
    }

    public func runViralSearch(usePopularChart: Bool = false) async {
        isBusy = true
        defer { isBusy = false }
        do {
            if usePopularChart {
                trendingCandidates = try await youtubeAPI.fetchMostPopular(regionCode: regionCode)
            } else {
                trendingCandidates = try await youtubeAPI.searchRisingVideos(
                    query: searchQuery,
                    regionCode: regionCode
                )
            }
            scheduler.markCompleted()
            await refreshQuota()
            globalBannerMessage = "已更新 \(trendingCandidates.count) 支候選爆款影片（僅供選題分析參考）。"
        } catch {
            globalBannerMessage = error.localizedDescription
        }
    }

    public func toggleHourlyScheduler(_ enabled: Bool) {
        hourlyScheduleEnabled = enabled
        if enabled {
            scheduler.start(strategy: selectedSchedulingStrategy) { [weak self] in
                await self?.runViralSearch(usePopularChart: true)
            }
            globalBannerMessage = "已啟用每小時自動爆款偵測（策略：\(selectedSchedulingStrategy.displayName)）。"
        } else {
            scheduler.stop()
            globalBannerMessage = "已停用每小時自動偵測。"
        }
    }

    public func receiveGeneratedVideoForEditing(url: URL) async {
        do {
            let asset = try await VideoImportService.inspectLocalVideo(url: url)
            importedClipAsset = asset
            selectedSection = .aiClip
            globalBannerMessage = "已將 AI 生成影片「\(asset.filename)」送入 AI 精華剪輯工作區。"
        } catch {
            globalBannerMessage = error.localizedDescription
        }
    }
}
