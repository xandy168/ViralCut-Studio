import SwiftUI
import ViralCutCore
import ViralCutYouTube

struct PublishingCenterView: View {
    @Environment(AppState.self) private var appState
    @State private var copyrightConfirmed = false
    @State private var statusMessage = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("發布中心 · Publishing Center")
                        .font(.largeTitle.bold())
                    Text("連接 YouTube 頻道（OAuth 2.0 + PKCE），統一排程上傳 Shorts 與 360° 影片並追蹤觀看與按讚成效")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                CopyrightBannerView()

                // Account card
                HStack(spacing: 14) {
                    Image(systemName: "person.crop.circle.badge.checkmark")
                        .font(.largeTitle)
                        .foregroundStyle(ViralCutPalette.brandGradient)
                    if let ch = appState.connectedChannel {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ch.title).font(.headline)
                            Text("訂閱 \(ch.subscriberCount.formatted()) · 影片 \(ch.videoCount.formatted()) 支")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("尚未連接 YouTube 頻道").font(.headline)
                            Text("請先在「設定」填入 Google OAuth Client ID（macOS Desktop），再點此授權。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("連接 YouTube") { Task { await signInYouTube() } }
                        .buttonStyle(.borderedProminent)
                        .tint(ViralCutPalette.purple)
                    Button("同步成效") { Task { await syncStats() } }
                        .buttonStyle(.bordered)
                        .disabled(appState.connectedChannel == nil)
                }
                .padding(16)
                .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))

                Toggle(CopyrightNotice.confirmationLabelZH, isOn: $copyrightConfirmed)
                    .font(.subheadline)
                    .padding(12)
                    .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 10))

                if !statusMessage.isEmpty {
                    Text(statusMessage).font(.caption).foregroundStyle(ViralCutPalette.orange)
                }

                if appState.publishJobs.isEmpty {
                    ContentUnavailableView(
                        "發布佇列為空",
                        systemImage: "paperplane",
                        description: Text("在「AI 精華剪輯」或「360 剪輯上架」匯出影片後會自動加入此處。")
                    )
                    .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    ForEach(appState.publishJobs) { job in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(job.title).font(.headline)
                                Text("\(job.format.displayName) · 狀態：\(job.status.rawValue) · 觀看 \(job.viewCount.formatted()) · 按讚 \(job.likeCount.formatted())")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let err = job.lastError {
                                    Text(err).font(.caption2).foregroundStyle(.red)
                                }
                            }
                            Spacer()
                            if job.status == .draft || job.status == .failed {
                                Button("立即發布") {
                                    Task { await publish(jobID: job.id) }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(ViralCutPalette.orange)
                                .disabled(!copyrightConfirmed)
                            }
                        }
                        .padding(14)
                        .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(24)
        }
    }

    private func signInYouTube() async {
        do {
            try await appState.oauthManager.signIn()
            let token = try await appState.oauthManager.validAccessToken()
            appState.connectedChannel = try await appState.youtubeAPI.fetchAuthenticatedChannel(accessToken: token)
            statusMessage = "已成功連接頻道：\(appState.connectedChannel?.title ?? "")"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func publish(jobID: UUID) async {
        do {
            let token = try await appState.oauthManager.validAccessToken()
            appState.publishJobs = try await appState.publishingCoordinator.publishJob(
                id: jobID,
                accessToken: token,
                copyrightConfirmed: copyrightConfirmed
            )
            await appState.refreshQuota()
            statusMessage = "上傳完成！（若 Google Cloud 專案尚未通過 YouTube 稽核，影片會先保持私人狀態）"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func syncStats() async {
        do {
            let token = try await appState.oauthManager.validAccessToken()
            appState.publishJobs = try await appState.publishingCoordinator.syncAnalytics(accessToken: token)
            await appState.refreshQuota()
            statusMessage = "已同步最新觀看數與按讚數。"
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
