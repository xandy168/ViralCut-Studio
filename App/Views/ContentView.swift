import SwiftUI
import ViralCutCore

struct ViralCutPalette {
    static let background = Color(red: 0.043, green: 0.043, blue: 0.078)
    static let surface = Color(red: 0.086, green: 0.078, blue: 0.137)
    static let purple = Color(red: 0.545, green: 0.361, blue: 0.965)
    static let magenta = Color(red: 0.851, green: 0.275, blue: 0.937)
    static let orange = Color(red: 0.976, green: 0.451, blue: 0.086)
    static let brandGradient = LinearGradient(
        colors: [purple, magenta, orange],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

struct CopyrightBannerView: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.shield.fill")
                .foregroundStyle(ViralCutPalette.orange)
            Text(CopyrightNotice.shortBannerZH)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(ViralCutPalette.surface.opacity(0.95), in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(ViralCutPalette.orange.opacity(0.35), lineWidth: 1)
        )
    }
}

struct ExternalLinkButton: View {
    let title: String
    let urlString: String
    var systemImage: String = "arrow.up.right.square"
    var tint: Color = ViralCutPalette.orange

    var body: some View {
        if let url = URL(string: urlString) {
            Link(destination: url) {
                Label(title, systemImage: systemImage)
                    .font(.caption2.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(tint)
        }
    }
}

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var state = appState

        NavigationSplitView {
            List(WorkspaceSection.allCases, selection: $state.selectedSection) { section in
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.titleZH)
                            .font(.headline)
                        Text(section.subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } icon: {
                    Image(systemName: section.systemImage)
                        .foregroundStyle(
                            appState.selectedSection == section
                                ? AnyShapeStyle(ViralCutPalette.brandGradient)
                                : AnyShapeStyle(.secondary)
                        )
                }
                .tag(section)
                .padding(.vertical, 4)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 220, ideal: 245, max: 290)
            .safeAreaInset(edge: .top) {
                HStack(spacing: 10) {
                    Image(systemName: "play.circle.fill")
                        .font(.title)
                        .foregroundStyle(ViralCutPalette.brandGradient)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("ViralCut Studio")
                            .font(.headline)
                        Text("爆剪工坊 · AI 工作站")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("YouTube API 今日配額")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        Text("搜尋 \(appState.quotaSnapshot.remainingSearchCalls)/100 · 上傳 \(appState.quotaSnapshot.remainingUploadCalls)/100")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        Button {
                            appState.selectedSection = .settings
                        } label: {
                            Label("金鑰設定", systemImage: "key.fill")
                                .font(.caption2.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(ViralCutPalette.purple)

                        Spacer()

                        ExternalLinkButton(title: "官網", urlString: "https://viralcut.ymlego.com")
                    }
                    HStack(spacing: 6) {
                        ExternalLinkButton(title: "GitHub", urlString: "https://github.com/xandy168/ViralCut-Studio", tint: ViralCutPalette.purple)
                        ExternalLinkButton(title: "隱私權", urlString: "https://viralcut.ymlego.com/privacy.html", tint: .secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.ultraThinMaterial)
            }
        } detail: {
            VStack(spacing: 0) {
                if let banner = appState.globalBannerMessage {
                    HStack {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(ViralCutPalette.purple)
                        Text(banner)
                            .font(.caption)
                        Spacer()
                        Button("關閉") { appState.globalBannerMessage = nil }
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(ViralCutPalette.purple.opacity(0.18))
                }

                Group {
                    switch appState.selectedSection {
                    case .viralRadar: ViralRadarView()
                    case .aiClip: AIClipStudioView()
                    case .videoGen: VideoGenStudioView()
                    case .editsBridge: EditsBridgeView()
                    case .spatial360: Spatial360StudioView()
                    case .publishing: PublishingCenterView()
                    case .settings: SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(ViralCutPalette.background)
        }
    }
}
