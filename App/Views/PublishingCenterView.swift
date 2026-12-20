import SwiftUI
import ViralCutCore
import ViralCutYouTube

struct PublishingCenterView: View {
    @Environment(AppState.self) private var appState
    @State private var copyrightConfirmed = false
    @State private var statusMessage = ""
    @State private var editingJob: PublishJob?

    private var totalViews: Int { appState.publishJobs.reduce(0) { $0 + $1.viewCount } }
    private var totalLikes: Int { appState.publishJobs.reduce(0) { $0 + $1.likeCount } }
    private var publishedCount: Int { appState.publishJobs.filter { $0.status == .published || $0.status == .scheduled }.count }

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

                // Analytics KPI Strip
                HStack(spacing: 14) {
                    kpiCard(title: "總任務數", value: "\(appState.publishJobs.count)")
                    kpiCard(title: "已發布／排程", value: "\(publishedCount)")
                    kpiCard(title: "累積觀看", value: totalViews.formatted())
                    kpiCard(title: "累積按讚", value: totalLikes.formatted())
                }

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
                            Text("請先在「設定」填入 Google OAuth Client ID 與 Client Secret（Desktop app），再點此授權。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    ExternalLinkButton(title: "OAuth 憑證設定", urlString: "https://console.cloud.google.com/apis/credentials", tint: ViralCutPalette.orange)
                    ExternalLinkButton(title: "YouTube Studio", urlString: "https://studio.youtube.com/", tint: ViralCutPalette.purple)
                    if appState.connectedChannel != nil {
                        Button("登出") { Task { await signOutYouTube() } }
                            .buttonStyle(.bordered)
                    } else {
                        Button("連接 YouTube") { Task { await signInYouTube() } }
                            .buttonStyle(.borderedProminent)
                            .tint(ViralCutPalette.purple)
                    }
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
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(job.title).font(.headline)
                                Text("\(job.format.displayName) · 隱私：\(job.privacy.displayName) · 狀態：\(job.status.rawValue)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let schedule = job.scheduledPublishAt {
                                    Text("排程時間：\(schedule.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption2)
                                        .foregroundStyle(ViralCutPalette.purple)
                                }
                                Text("觀看 \(job.viewCount.formatted()) · 按讚 \(job.likeCount.formatted())")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                if let vid = job.youtubeVideoID {
                                    ExternalLinkButton(title: "在 YouTube 開啟", urlString: "https://www.youtube.com/watch?v=\(vid)", systemImage: "play.rectangle", tint: ViralCutPalette.purple)
                                }
                                if let err = job.lastError {
                                    Text(err).font(.caption2).foregroundStyle(.red)
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 6) {
                                Button("編輯") { editingJob = job }
                                    .buttonStyle(.bordered)
                                    .font(.caption)
                                if job.status == .draft || job.status == .failed {
                                    Button(job.status == .failed ? "重試發布" : "立即發布") {
                                        Task { await publish(jobID: job.id) }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(ViralCutPalette.orange)
                                    .disabled(!copyrightConfirmed)
                                }
                                Button("移除", role: .destructive) {
                                    Task { await deleteJob(id: job.id) }
                                }
                                .buttonStyle(.borderless)
                                .font(.caption2)
                            }
                        }
                        .padding(14)
                        .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .padding(24)
        }
        .sheet(item: $editingJob) { job in
            PublishJobEditorSheet(job: job) { updated in
                Task {
                    appState.publishJobs = (try? await appState.publishingCoordinator.updateJob(updated)) ?? appState.publishJobs
                    statusMessage = "已更新任務設定：\(updated.title)"
                }
            }
        }
    }

    private func kpiCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold().monospacedDigit()).foregroundStyle(ViralCutPalette.brandGradient)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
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

    private func signOutYouTube() async {
        try? await appState.oauthManager.signOut()
        appState.connectedChannel = nil
        statusMessage = "已中斷連接 YouTube 帳號。"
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

    private func deleteJob(id: UUID) async {
        appState.publishJobs = (try? await appState.publishingCoordinator.deleteJob(id: id)) ?? appState.publishJobs
        statusMessage = "已移除佇列任務。"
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

private struct PublishJobEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var draft: PublishJob
    @State private var useSchedule: Bool
    let onSave: (PublishJob) -> Void

    init(job: PublishJob, onSave: @escaping (PublishJob) -> Void) {
        self._draft = State(initialValue: job)
        self._useSchedule = State(initialValue: job.scheduledPublishAt != nil)
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("編輯發布任務").font(.title3.bold())
            TextField("標題", text: $draft.title).textFieldStyle(.roundedBorder)
            TextEditor(text: $draft.description)
                .frame(height: 110)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.3)))
            Picker("隱私狀態", selection: $draft.privacy) {
                ForEach(PublishPrivacy.allCases, id: \.self) { p in
                    Text(p.displayName).tag(p)
                }
            }
            Toggle("指定排程發布時間", isOn: $useSchedule)
            if useSchedule {
                DatePicker("發布時間", selection: Binding(
                    get: { draft.scheduledPublishAt ?? Date().addingTimeInterval(3600) },
                    set: { draft.scheduledPublishAt = $0 }
                ), in: Date()...)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("儲存變更") {
                    if !useSchedule { draft.scheduledPublishAt = nil }
                    onSave(draft)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
