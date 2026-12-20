import SwiftUI
import ViralCutCore
import ViralCutEditsBridge

struct EditsBridgeView: View {
    @Environment(AppState.self) private var appState
    @State private var projectName = "ViralCut-Reel"
    @State private var statusText = ""

    var body: some View {
        @Bindable var state = appState

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Instagram Edits MCP 橋接")
                        .font(.largeTitle.bold())
                    Text("已查證 Edits for Mac（2026/11/05 上線，Apple Silicon M1+）內建本機 HTTP MCP Automation Server")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                CopyrightBannerView()

                // Direct MCP Connection
                VStack(alignment: .leading, spacing: 12) {
                    Text("模式一：MCP 直連（推薦）")
                        .font(.headline)
                    Text("請在 Instagram Edits › Settings › Automation 開啟 Enable Automation Server，並將 Access Token 存入本 App「設定」頁的 Keychain。")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack {
                        TextField("MCP Endpoint", text: $state.editsEndpoint)
                            .textFieldStyle(.roundedBorder)
                        Button("連線並探索工具") {
                            Task { await connectEdits() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ViralCutPalette.purple)
                    }

                    if let snap = appState.editsConnectionSnapshot {
                        Text(snap.statusMessage)
                            .font(.caption)
                            .foregroundStyle(snap.isConnected ? .green : ViralCutPalette.orange)
                    }
                    if !appState.editsTools.isEmpty {
                        Text("已探索工具（前 12 項）：\(appState.editsTools.prefix(12).map(\.name).joined(separator: ", "))")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))

                // Fallback Asset Package Exporter
                VStack(alignment: .leading, spacing: 12) {
                    Text("模式二：備援素材包（~/Movies/ViralCut-Edits）")
                        .font(.headline)
                    Text("已知限制：Edits for Mac 受沙盒保護，僅可靠匯入 ~/Movies 目錄內的絕對路徑；且自動化介面僅支援剪輯與匯出，發佈至 Instagram 仍需在 Edits 視窗手動確認。")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack {
                        TextField("素材包專案名稱", text: $projectName)
                            .textFieldStyle(.roundedBorder)
                        Button("建立素材包並開啟 Edits") {
                            exportFallbackPackage()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ViralCutPalette.orange)
                    }
                    if !statusText.isEmpty {
                        Text(statusText).font(.caption).foregroundStyle(ViralCutPalette.purple)
                    }
                }
                .padding(16)
                .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
            }
            .padding(24)
        }
    }

    private func connectEdits() async {
        do {
            await appState.editsClient.updateConfig(
                EditsMCPConnectionConfig(endpointURLString: appState.editsEndpoint)
            )
            let snap = try await appState.editsClient.connectAndDiscover()
            appState.editsConnectionSnapshot = snap
            appState.editsTools = await appState.editsClient.availableTools
        } catch {
            appState.editsConnectionSnapshot = EditsConnectionSnapshot(
                isConnected: false,
                statusMessage: "連線失敗：\(error.localizedDescription)"
            )
        }
    }

    private func exportFallbackPackage() {
        do {
            var clips: [URL] = []
            if let asset = appState.importedClipAsset { clips.append(asset.url) }
            let pkg = try EditsPackageExporter.exportPackage(
                projectName: projectName,
                clipURLs: clips,
                srtContent: nil
            )
            EditsPackageExporter.revealInFinderAndOpenEdits(packageURL: pkg)
            statusText = "素材包已匯出至 \(pkg.path) 並嘗試啟動 Edits。"
        } catch {
            statusText = error.localizedDescription
        }
    }
}
