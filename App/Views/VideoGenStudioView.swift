import SwiftUI
import UniformTypeIdentifiers
import ViralCutCore
import ViralCutVideoGen

struct VideoGenStudioView: View {
    @Environment(AppState.self) private var appState
    @State private var mode: VideoGenMode = .textToVideo
    @State private var prompt = "Cyberpunk night market in Taipei, neon purple and orange reflections on wet pavement, smooth cinematic gimbal shot, ambient rain audio."
    @State private var durationSeconds = 8
    @State private var ratio: VideoAspectRatio = .vertical9x16
    @State private var referenceImageURL: URL?
    @State private var previousVideoID = ""
    @State private var referenceVideoID = ""
    @State private var autoPollEnabled = true
    @State private var showImagePicker = false
    @State private var statusMessage = ""
    @State private var pollingTasks: [String: Task<Void, Never>] = [:]

    var body: some View {
        @Bindable var state = appState

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("AI 生成影片 · Muse Video 2")
                        .font(.largeTitle.bold())
                    Text("官方 Meta Model API（POST /v1/videos · muse-video-2.0 · 4–30 秒含同步音訊 · 支援自動輪詢與鏡頭續接）")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                CopyrightBannerView()

                VStack(alignment: .leading, spacing: 12) {
                    Picker("API 閘道", selection: $state.selectedGateway) {
                        ForEach(AlternateVideoGateway.allCases) { gw in
                            Text(gw.displayName).tag(gw)
                        }
                    }
                    Text(appState.selectedGateway.pricingSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Picker("生成模式", selection: $mode) {
                        ForEach(VideoGenMode.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextEditor(text: $prompt)
                        .font(.body)
                        .frame(minHeight: 110)
                        .padding(6)
                        .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))

                    HStack(spacing: 16) {
                        Stepper("長度：\(durationSeconds) 秒", value: $durationSeconds, in: 4...30)
                        Picker("比例", selection: $ratio) {
                            ForEach(VideoAspectRatio.allCases) { r in
                                Text("\(r.rawValue) (\(r.outputPixelSize720p))").tag(r)
                            }
                        }
                        .frame(width: 210)
                        if mode == .imageToVideo {
                            Button("選擇參考圖片") { showImagePicker = true }
                        }
                    }

                    if mode == .continueShot {
                        TextField("上一鏡頭 video_id（例如：video_abc123）", text: $previousVideoID)
                            .textFieldStyle(.roundedBorder)
                    } else if mode == .editVideo {
                        TextField("欲編輯的 video_id（Prompt 中以 @Video1 引用）", text: $referenceVideoID)
                            .textFieldStyle(.roundedBorder)
                    }

                    if let ref = referenceImageURL, mode == .imageToVideo {
                        Text("已附加參考圖：\(ref.lastPathComponent)（可在 Prompt 中使用 @Image1 引用）")
                            .font(.caption)
                            .foregroundStyle(ViralCutPalette.purple)
                    }

                    HStack(spacing: 8) {
                        Toggle("提交後自動背景輪詢進度", isOn: $autoPollEnabled)
                            .font(.caption)
                        Spacer()
                        ExternalLinkButton(title: "Meta AI 申請", urlString: "https://dev.meta.ai/", tint: ViralCutPalette.orange)
                        ExternalLinkButton(title: "fal.ai", urlString: "https://fal.ai/dashboard/keys", tint: ViralCutPalette.purple)
                        ExternalLinkButton(title: "OpenRouter", urlString: "https://openrouter.ai/keys", tint: ViralCutPalette.purple)
                        ExternalLinkButton(title: "官方文件", urlString: appState.selectedGateway.documentationURL.absoluteString, systemImage: "book", tint: .secondary)
                    }

                    HStack {
                        Button {
                            Task { await submitGeneration() }
                        } label: {
                            Label("提交 Muse Video 2 生成任務", systemImage: "wand.and.stars")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ViralCutPalette.purple)
                        .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        if !pollingTasks.isEmpty {
                            Button("停止自動輪詢") {
                                pollingTasks.values.forEach { $0.cancel() }
                                pollingTasks.removeAll()
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    if !statusMessage.isEmpty {
                        Text(statusMessage).font(.caption).foregroundStyle(ViralCutPalette.orange)
                    }
                }
                .padding(16)
                .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))

                // Job queue
                ForEach(appState.videoGenJobs) { job in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(job.id) · \(job.model)")
                                    .font(.headline.monospaced())
                                if job.status == .queued || job.status == .inProgress {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                            Text("狀態：\(job.status.rawValue) · 進度：\(job.progress)% · 尺寸：\(job.size ?? "-")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let err = job.errorMessage {
                                Text("失敗原因：\(err)\(job.retryable == true ? "（可重試）" : "")")
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }
                        Spacer()
                        Button("設為續接來源") {
                            previousVideoID = job.id
                            mode = .continueShot
                        }
                        .font(.caption)
                        .disabled(job.status != .completed)

                        Button("更新狀態") {
                            Task { await refreshJob(id: job.id) }
                        }
                        if job.status == .completed {
                            Button("下載並送入 AI 剪輯") {
                                Task { await downloadAndEdit(id: job.id) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ViralCutPalette.orange)
                        }
                    }
                    .padding(14)
                    .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(24)
        }
        .fileImporter(isPresented: $showImagePicker, allowedContentTypes: [.png, .jpeg]) { result in
            if case .success(let url) = result { referenceImageURL = url }
        }
        .onDisappear {
            pollingTasks.values.forEach { $0.cancel() }
            pollingTasks.removeAll()
        }
    }

    private func submitGeneration() async {
        do {
            var refs: [String] = []
            if let refURL = referenceImageURL, mode == .imageToVideo {
                refs = [try MuseVideo2Client.encodeImageFileAsDataURL(refURL)]
            }
            let prevID = mode == .continueShot ? previousVideoID.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            let refVideos = (mode == .editVideo && !referenceVideoID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                ? [referenceVideoID.trimmingCharacters(in: .whitespacesAndNewlines)]
                : []

            let job = try await appState.museVideoClient.createJob(
                VideoGenerationRequest(
                    mode: mode,
                    prompt: prompt,
                    durationSeconds: durationSeconds,
                    ratio: ratio,
                    referenceImageDataURLs: refs,
                    previousVideoID: prevID,
                    referenceVideoIDs: refVideos
                )
            )
            appState.videoGenJobs.insert(job, at: 0)
            statusMessage = "已送出任務 \(job.id)（通常需 1–4 分鐘完成渲染）。"

            if autoPollEnabled {
                startPolling(jobID: job.id)
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func startPolling(jobID: String) {
        pollingTasks[jobID]?.cancel()
        pollingTasks[jobID] = Task {
            do {
                let finalJob = try await appState.museVideoClient.waitForCompletion(
                    id: jobID,
                    pollIntervalSeconds: 12.0,
                    onUpdate: { updated in
                        await MainActor.run {
                            if let idx = appState.videoGenJobs.firstIndex(where: { $0.id == updated.id }) {
                                appState.videoGenJobs[idx] = updated
                            }
                        }
                    }
                )
                await MainActor.run {
                    if let idx = appState.videoGenJobs.firstIndex(where: { $0.id == finalJob.id }) {
                        appState.videoGenJobs[idx] = finalJob
                    }
                    statusMessage = finalJob.status == .completed
                        ? "任務 \(finalJob.id) 渲染完成！可立即下載並送入 AI 精華剪輯。"
                        : "任務 \(finalJob.id) 失敗：\(finalJob.errorMessage ?? "未知錯誤")"
                    pollingTasks.removeValue(forKey: jobID)
                }
            } catch {
                await MainActor.run {
                    if !(error is CancellationError) {
                        statusMessage = error.localizedDescription
                    }
                    pollingTasks.removeValue(forKey: jobID)
                }
            }
        }
    }

    private func refreshJob(id: String) async {
        do {
            let updated = try await appState.museVideoClient.pollJob(id: id)
            if let idx = appState.videoGenJobs.firstIndex(where: { $0.id == id }) {
                appState.videoGenJobs[idx] = updated
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func downloadAndEdit(id: String) async {
        do {
            let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first!
            let dest = movies.appendingPathComponent("MuseVideo-\(id).mp4")
            let saved = try await appState.museVideoClient.downloadVideo(id: id, to: dest)
            await appState.receiveGeneratedVideoForEditing(url: saved)
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
