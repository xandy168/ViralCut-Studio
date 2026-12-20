import SwiftUI
import UniformTypeIdentifiers
import CoreMedia
import ViralCutCore
import ViralCutAIClip

struct AIClipStudioView: View {
    @Environment(AppState.self) private var appState
    @State private var showFileImporter = false
    @State private var statusText = ""

    var body: some View {
        @Bindable var state = appState

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("AI 精華剪輯 · AI Clip Studio")
                        .font(.largeTitle.bold())
                    Text("匯入您自有或已授權的影片，自動轉錄字幕、主體追蹤並切出 9:16 直式精華短片")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                CopyrightBannerView()

                Toggle(CopyrightNotice.confirmationLabelZH, isOn: $state.copyrightConfirmedForClip)
                    .font(.subheadline)
                    .padding(12)
                    .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 10))

                // Import panel
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("匯入本機影片（MP4 / MOV）", systemImage: "film.stack")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ViralCutPalette.purple)

                        Spacer()
                        if let asset = appState.importedClipAsset {
                            Text("\(asset.filename) · \(asset.naturalWidth)×\(asset.naturalHeight) · \(Int(asset.durationSeconds)) 秒")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 10) {
                        TextField("或貼上 YouTube / Twitch 連結（僅驗證與標記，不抓取他人影片）", text: $state.clipExternalLinkInput)
                            .textFieldStyle(.roundedBorder)
                        Button("驗證連結") {
                            do {
                                let res = try VideoImportService.validateExternalLink(appState.clipExternalLinkInput)
                                appState.clipExternalLinkNotice = res.notice
                            } catch {
                                appState.clipExternalLinkNotice = error.localizedDescription
                            }
                        }
                    }
                    if let notice = appState.clipExternalLinkNotice {
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(ViralCutPalette.orange)
                    }
                }
                .padding(16)
                .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))

                // Engine & Export options
                HStack(spacing: 14) {
                    Picker("語音轉文字引擎", selection: $state.selectedTranscriptionEngine) {
                        ForEach(TranscriptionEngine.allCases) { engine in
                            Text(engine.displayName).tag(engine)
                        }
                    }
                    Picker("匯出解析度", selection: $state.selectedExportResolution) {
                        ForEach(ClipExportResolution.allCases) { res in
                            Text("9:16 \(res.rawValue)").tag(res)
                        }
                    }
                    .frame(width: 150)

                    Button {
                        Task { await runAnalysis() }
                    } label: {
                        Label("分析精華與字幕", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ViralCutPalette.orange)
                    .disabled(appState.importedClipAsset == nil || !appState.copyrightConfirmedForClip)
                }
                .padding(16)
                .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))

                Text(appState.selectedTranscriptionEngine.note)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !statusText.isEmpty {
                    Text(statusText).font(.caption).foregroundStyle(ViralCutPalette.purple)
                }

                // Highlight clip cards
                ForEach($state.highlightSuggestions) { $clip in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("短片標題", text: $clip.title)
                                .textFieldStyle(.roundedBorder)
                                .font(.headline)
                            Text("爆紅分數 \(String(format: "%.1f", clip.viralScore))")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(ViralCutPalette.brandGradient)
                        }
                        Text("\(String(format: "%.1f", clip.startTime))s – \(String(format: "%.1f", clip.endTime))s（\(Int(clip.duration)) 秒） · \(clip.hookReason)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(clip.transcriptPreview)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)

                        HStack {
                            Picker("字幕樣式", selection: $clip.captionStyle) {
                                ForEach(CaptionStylePreset.allCases) { style in
                                    Text(style.displayName).tag(style)
                                }
                            }
                            .frame(width: 200)

                            Spacer()

                            Button("匯出 \(appState.selectedExportResolution.rawValue) 並加入發布佇列") {
                                Task { await exportClip(clip) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ViralCutPalette.purple)
                        }
                    }
                    .padding(14)
                    .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(24)
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            Task {
                do {
                    appState.importedClipAsset = try await VideoImportService.inspectLocalVideo(url: url)
                    statusText = "已匯入：\(url.lastPathComponent)"
                } catch {
                    statusText = error.localizedDescription
                }
            }
        }
    }

    private func runAnalysis() async {
        guard let asset = appState.importedClipAsset else { return }
        statusText = "正在執行語音轉文字與精華分數偵測⋯"
        do {
            let segs = try await appState.transcriptionService.transcribe(
                videoURL: asset.url,
                engine: appState.selectedTranscriptionEngine
            )
            appState.transcriptSegments = segs
            appState.highlightSuggestions = HighlightAnalyzer.detectHighlights(
                from: segs,
                totalDuration: asset.durationSeconds
            )
            statusText = "完成！共切出 \(appState.highlightSuggestions.count) 支候選 9:16 精華短片。"
        } catch {
            statusText = error.localizedDescription
        }
    }

    private func exportClip(_ clip: HighlightClipSuggestion) async {
        guard let asset = appState.importedClipAsset else { return }
        statusText = "正在進行主體追蹤並匯出 \(appState.selectedExportResolution.rawValue) 短片⋯"
        do {
            let range = CMTimeRange(
                start: CMTime(seconds: clip.startTime, preferredTimescale: 600),
                duration: CMTime(seconds: clip.duration, preferredTimescale: 600)
            )
            let keyframes = (try? await appState.subjectTracker.trackSubject(in: asset.url, timeRange: range)) ?? []
            let outputURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first!
                .appendingPathComponent("ViralCut-\(Int(Date().timeIntervalSince1970)).mp4")

            let exported = try await appState.exportPipeline.exportVerticalClip(
                ClipExportRequest(
                    sourceURL: asset.url,
                    outputURL: outputURL,
                    startTime: clip.startTime,
                    endTime: clip.endTime,
                    resolution: appState.selectedExportResolution,
                    captions: appState.transcriptSegments,
                    captionStyle: clip.captionStyle,
                    trackingKeyframes: keyframes
                )
            )
            let job = PublishJob(
                fileURL: exported,
                title: clip.title,
                description: "\(clip.transcriptPreview)\n\n\(clip.hashtags.joined(separator: " "))",
                tags: clip.hashtags.map { $0.replacingOccurrences(of: "#", with: "") },
                format: .shortVertical9x16
            )
            appState.publishJobs = try await appState.publishingCoordinator.enqueue(job)
            statusText = "匯出完成並已加入發布中心：\(exported.lastPathComponent)"
        } catch {
            statusText = error.localizedDescription
        }
    }
}
