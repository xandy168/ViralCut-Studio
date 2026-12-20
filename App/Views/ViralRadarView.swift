import SwiftUI
import ViralCutCore

struct ViralRadarView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerSection
                CopyrightBannerView()
                searchToolbar
                scheduleCard
                candidatesList
            }
            .padding(24)
        }
    }

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("爆款雷達 · Viral Radar")
                    .font(.largeTitle.bold())
                Text("支援 Siri 語音「用 ViralCut Studio 找今天的爆款影片」與每小時背景分析排程")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if appState.isBusy {
                ProgressView().controlSize(.small)
            }
        }
    }

    private var searchToolbar: some View {
        @Bindable var state = appState
        return HStack(spacing: 12) {
            TextField("搜尋關鍵字（例如：AI 剪輯、360 旅遊）", text: $state.searchQuery)
                .textFieldStyle(.roundedBorder)

            Picker("地區", selection: $state.regionCode) {
                Text("TW 台灣").tag("TW")
                Text("US 美國").tag("US")
                Text("JP 日本").tag("JP")
                Text("HK 香港").tag("HK")
            }
            .frame(width: 120)

            Button {
                Task { await appState.runViralSearch(usePopularChart: false) }
            } label: {
                Label("搜尋上升影片", systemImage: "magnifyingglass")
            }
            .buttonStyle(.borderedProminent)
            .tint(ViralCutPalette.purple)

            Button {
                Task { await appState.runViralSearch(usePopularChart: true) }
            } label: {
                Label("熱門榜（省配額）", systemImage: "flame")
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    private var scheduleCard: some View {
        @Bindable var state = appState
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle("啟用每小時自動爆款偵測", isOn: Binding(
                    get: { appState.hourlyScheduleEnabled },
                    set: { appState.toggleHourlyScheduler($0) }
                ))
                .toggleStyle(.switch)

                Spacer()
                if let nextRun = appState.scheduler.nextRunDate {
                    Text("下次執行：\(nextRun.formatted(date: .omitted, time: .shortened))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Picker("背景排程方案", selection: $state.selectedSchedulingStrategy) {
                ForEach(SchedulingStrategy.allCases, id: \.self) { strat in
                    Text(strat.displayName).tag(strat)
                }
            }
            HStack(spacing: 8) {
                Text(appState.selectedSchedulingStrategy.limitationSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                ExternalLinkButton(
                    title: "申請 YouTube API Key",
                    urlString: "https://console.cloud.google.com/apis/credentials",
                    tint: ViralCutPalette.orange
                )
                ExternalLinkButton(
                    title: "API 配額控制台",
                    urlString: "https://console.cloud.google.com/apis/api/youtube.googleapis.com/quotas",
                    tint: ViralCutPalette.purple
                )
            }
        }
        .padding(14)
        .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var candidatesList: some View {
        if appState.trendingCandidates.isEmpty {
            VStack(spacing: 14) {
                ContentUnavailableView(
                    "尚未載入爆款分析資料",
                    systemImage: "dot.radiowaves.left.and.right",
                    description: Text("請先在「設定」填入 YouTube Data API v3 Key，再點擊「搜尋上升影片」或「熱門榜」。")
                )
                HStack(spacing: 10) {
                    Button("前往設定 API Key") {
                        appState.selectedSection = .settings
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ViralCutPalette.purple)

                    Button("載入離線示範資料（DEMO 評分預覽）") {
                        loadDemoCandidates()
                    }
                    .buttonStyle(.bordered)
                    .tint(ViralCutPalette.orange)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 260)
        } else {
            LazyVStack(spacing: 12) {
                ForEach(Array(appState.trendingCandidates.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 14) {
                        Text("#\(index + 1)")
                            .font(.title3.bold().monospacedDigit())
                            .foregroundStyle(ViralCutPalette.brandGradient)
                            .frame(width: 40)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                if item.id.hasPrefix("demo_") {
                                    Text("DEMO")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(ViralCutPalette.orange.opacity(0.25), in: Capsule())
                                        .foregroundStyle(ViralCutPalette.orange)
                                }
                                Text(item.title)
                                    .font(.headline)
                                    .lineLimit(2)
                            }
                            Text("\(item.channelTitle) · 觀看 \(item.viewCount.formatted()) · 按讚 \(item.likeCount.formatted()) · 留言 \(item.commentCount.formatted())")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("成長率 \(Int(item.breakdown.viewsPerHour)) 次/時 · 按讚率 \(String(format: "%.1f%%", item.breakdown.likeRate * 100)) · 留言率 \(String(format: "%.2f%%", item.breakdown.commentRate * 100))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 4) {
                            Text(String(format: "%.1f", item.breakdown.totalScore))
                                .font(.title2.bold().monospacedDigit())
                                .foregroundStyle(ViralCutPalette.brandGradient)
                            Text("爆款分數")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if let url = item.watchURL, !item.id.hasPrefix("demo_") {
                                ExternalLinkButton(title: "開啟參考", urlString: url.absoluteString, systemImage: "play.rectangle", tint: ViralCutPalette.purple)
                            }
                        }
                    }
                    .padding(14)
                    .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
    }

    private func loadDemoCandidates() {
        let now = Date()
        let samples: [(String, String, String, TimeInterval, Int, Int, Int, Int)] = [
            ("demo_1", "［示範］3 分鐘學會 AI 短影音自動上字幕與主體追蹤", "ViralCut Lab", -3600 * 3, 185_000, 14_800, 2_100, 58),
            ("demo_2", "［示範］Insta360 8K 全景夜景實拍｜正確注入 YouTube 360 Metadata", "360 Creator TW", -3600 * 8, 92_000, 6_400, 920, 185),
            ("demo_3", "［示範］Muse Video 2 鏡頭續接測試：一段 Prompt 拍出電影感", "AI Filmmaker", -3600 * 19, 64_000, 3_800, 410, 42)
        ]
        let candidates = samples.map { id, title, ch, offset, views, likes, comments, dur in
            let pub = now.addingTimeInterval(offset)
            let breakdown = ViralityScorer.score(
                ViralityMetricsInput(viewCount: views, likeCount: likes, commentCount: comments, publishedAt: pub),
                now: now
            )
            return ViralVideoCandidate(
                id: id,
                title: title,
                channelTitle: ch,
                thumbnailURL: nil,
                publishedAt: pub,
                viewCount: views,
                likeCount: likes,
                commentCount: comments,
                durationSeconds: dur,
                regionCode: appState.regionCode,
                breakdown: breakdown
            )
        }
        appState.trendingCandidates = ViralityScorer.rank(candidates)
        appState.globalBannerMessage = "已載入 DEMO 示範分析資料（非真實 YouTube API 回應）。"
    }
}
