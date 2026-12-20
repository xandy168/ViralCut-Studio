import SwiftUI
import UniformTypeIdentifiers
import CoreMedia
import ViralCutCore
import ViralCutAIClip
import ViralCutEditsBridge

struct AIClipStudioView: View {
    @Environment(AppState.self) private var appState
    @State private var showFileImporter = false
    @State private var statusText = ""
    @State private var energySamples: [AudioEnergySample] = []
    @State private var showTranscriptEditor = false
    @State private var lastExportedURL: URL?

    var body: some View {
        @Bindable var state = appState

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("AI 精華剪輯 · AI Clip Studio")
                        .font(.largeTitle.bold())
                    Text("融合語音轉文字、AVAssetReader 音訊能量高峰與 Vision 動態主體追蹤，自動切出 9:16 精華短片")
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
                    HStack(spacing: 8) {
                        Text("自有影片下載入口：")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        ExternalLinkButton(title: "YouTube Studio", urlString: "https://studio.youtube.com/", tint: ViralCutPalette.purple)
                        ExternalLinkButton(title: "Twitch 創作者後台", urlString: "https://dashboard.twitch.tv/", tint: ViralCutPalette.purple)
                        Spacer()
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

                HStack(spacing: 8) {
                    Text(appState.selectedTranscriptionEngine.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if appState.selectedTranscriptionEngine != .appleSpeechOnDevice {
                        ExternalLinkButton(title: "申請 OpenAI API Key", urlString: "https://platform.openai.com/api-keys", tint: ViralCutPalette.orange)
                    }
                }

                // Audio Energy Waveform Strip
                if !energySamples.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("音訊能量波形（\(energySamples.count) 秒取樣，亮橘色為高能量候選點）")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                        HStack(alignment: .bottom, spacing: 2) {
                            ForEach(Array(energySamples.prefix(90).enumerated()), id: \.offset) { _, sample in
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(sample.normalizedEnergy >= 0.72 ? ViralCutPalette.orange : ViralCutPalette.purple.opacity(0.7))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: max(4, CGFloat(sample.normalizedEnergy) * 44))
                            }
                        }
                        .frame(height: 46)
                    }
                    .padding(12)
                    .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 10))
                }

                // Editable Transcript Drawer & Subtitle Export
                if !appState.transcriptSegments.isEmpty {
                    DisclosureGroup("編輯逐字稿與字幕（共 \(appState.transcriptSegments.count) 句）", isExpanded: $showTranscriptEditor) {
                        VStack(spacing: 8) {
                            HStack {
                                Button("匯出 SRT") { saveSubtitleFile(format: .srt) }
                                Button("匯出 WebVTT") { saveSubtitleFile(format: .vtt) }
                                Spacer()
                            }
                            ForEach($state.transcriptSegments) { $seg in
                                HStack(spacing: 8) {
                                    Text("\(String(format: "%.1f", seg.startTime))s")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 48, alignment: .trailing)
                                    TextField("字幕內容", text: $seg.text)
                                        .textFieldStyle(.roundedBorder)
                                }
                            }
                        }
                        .padding(.top, 8)
                    }
                    .padding(14)
                    .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                }

                if !statusText.isEmpty {
                    HStack {
                        Text(statusText).font(.caption).foregroundStyle(ViralCutPalette.purple)
                        Spacer()
                        if let exported = lastExportedURL {
                            Button("送至 Edits 素材包") {
                                sendToEdits(exported)
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                        }
                    }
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
                        Text("\(String(format: "%.1f", clip.startTime))s – \(String(format: "%.1f", clip.endTime))s（\(Int(clip.duration)) 秒） · 能量 \(Int(clip.audioEnergyScore))% · \(clip.hookReason)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Hashtags（以空格分隔）", text: Binding(
                            get: { clip.hashtagsLine },
                            set: { clip.hashtagsLine = $0 }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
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
                    energySamples = []
                    statusText = "已匯入：\(url.lastPathComponent)"
                } catch {
                    statusText = error.localizedDescription
                }
            }
        }
    }

    private func runAnalysis() async {
        guard let asset = appState.importedClipAsset else { return }
        statusText = "正在分析音訊能量波形、語音轉文字與爆紅精華區間⋯"
        do {
            async let energyTask = try? AudioEnergyAnalyzer.analyzeEnergyProfile(url: asset.url)
            async let segsTask = appState.transcriptionService.transcribe(
                videoURL: asset.url,
                engine: appState.selectedTranscriptionEngine
            )
            let (profileOpt, segs) = try await (energyTask, segsTask)
            let profile = profileOpt ?? []
            energySamples = profile
            appState.transcriptSegments = segs
            appState.highlightSuggestions = HighlightAnalyzer.detectHighlights(
                from: segs,
                totalDuration: asset.durationSeconds,
                energyProfile: profile
            )
            statusText = "分析完成！偵測 \(profile.count) 秒音訊能量、\(segs.count) 句字幕與 \(appState.highlightSuggestions.count) 支精華短片。"
        } catch {
            statusText = error.localizedDescription
        }
    }

    private func saveSubtitleFile(format: CaptionExportFormat) {
        do {
            let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first!
            let ext = format == .srt ? "srt" : "vtt"
            let url = movies.appendingPathComponent("ViralCut-Captions-\(Int(Date().timeIntervalSince1970)).\(ext)")
            let content = format == .srt
                ? CaptionExporter.exportSRT(segments: appState.transcriptSegments)
                : CaptionExporter.exportVTT(segments: appState.transcriptSegments)
            try content.write(to: url, atomically: true, encoding: .utf8)
            statusText = "已匯出字幕檔：\(url.path)"
        } catch {
            statusText = error.localizedDescription
        }
    }

    private func exportClip(_ clip: HighlightClipSuggestion) async {
        guard let asset = appState.importedClipAsset else { return }
        statusText = "正在進行 Vision 主體追蹤並以動態構圖匯出 \(appState.selectedExportResolution.rawValue) 短片⋯"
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
            lastExportedURL = exported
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

    private func sendToEdits(_ clipURL: URL) {
        do {
            let srt = CaptionExporter.exportSRT(segments: appState.transcriptSegments)
            let pkg = try EditsPackageExporter.exportPackage(
                projectName: "Clip-\(clipURL.deletingPathExtension().lastPathComponent)",
                clipURLs: [clipURL],
                srtContent: srt
            )
            EditsPackageExporter.revealInFinderAndOpenEdits(packageURL: pkg)
            statusText = "已建立 Edits 素材包：\(pkg.path)"
        } catch {
            statusText = error.localizedDescription
        }
    }
}
