import SwiftUI
import ViralCutCore
import ViralCutEditsBridge

struct EditsBridgeView: View {
    @Environment(AppState.self) private var appState
    @State private var projectName = "ViralCut-Reel"
    @State private var toolFilter = ""
    @State private var selectedToolName = ""
    @State private var toolArgumentsJSON = "{}"
    @State private var toolOutput = ""
    @State private var statusText = ""

    private var filteredTools: [EditsMCPTool] {
        let trimmed = toolFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return appState.editsTools }
        return appState.editsTools.filter {
            $0.name.lowercased().contains(trimmed) || ($0.description?.lowercased().contains(trimmed) ?? false)
        }
    }

    var body: some View {
        @Bindable var state = appState

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Instagram Edits MCP 橋接")
                        .font(.largeTitle.bold())
                    Text("Edits for Mac（Apple Silicon M1+）內建 HTTP MCP Automation Server（每次呼叫後自動刷新工具清單）")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                CopyrightBannerView()

                // Direct MCP Connection
                VStack(alignment: .leading, spacing: 12) {
                    Text("模式一：MCP 直連（推薦）")
                        .font(.headline)
                    HStack(spacing: 8) {
                        Text("請在 Instagram Edits › Settings › Automation 開啟 Enable Automation Server，並將 Access Token 存入本 App「設定」頁的 Keychain。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        ExternalLinkButton(title: "下載 Edits for Mac", urlString: "https://edits.instagram.com/desktop/", tint: ViralCutPalette.orange)
                        Button("填寫 Token") {
                            appState.selectedSection = .settings
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    HStack {
                        TextField("MCP Endpoint", text: $state.editsEndpoint)
                            .textFieldStyle(.roundedBorder)
                        Button("連線並探索工具") {
                            Task { await connectEdits() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ViralCutPalette.purple)
                        Button("重新整理工具") {
                            Task { await refreshToolsOnly() }
                        }
                        .disabled(appState.editsConnectionSnapshot?.isConnected != true)
                    }

                    if let snap = appState.editsConnectionSnapshot {
                        Text(snap.statusMessage)
                            .font(.caption)
                            .foregroundStyle(snap.isConnected ? .green : ViralCutPalette.orange)
                    }
                }
                .padding(16)
                .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))

                // Interactive MCP Tool Explorer & Runner
                if !appState.editsTools.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("MCP 工具探索與呼叫（\(filteredTools.count) / \(appState.editsTools.count)）")
                                .font(.headline)
                            Spacer()
                            TextField("篩選工具名稱…", text: $toolFilter)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 220)
                        }

                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(filteredTools.prefix(24)) { tool in
                                    Button(tool.name) {
                                        selectedToolName = tool.name
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(selectedToolName == tool.name ? ViralCutPalette.orange : ViralCutPalette.purple)
                                }
                            }
                        }

                        TextField("工具名稱（例如：list_projects / import_media）", text: $selectedToolName)
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospaced())
                        TextEditor(text: $toolArgumentsJSON)
                            .font(.caption.monospaced())
                            .frame(minHeight: 72)
                            .padding(6)
                            .background(Color.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                        Button("執行 MCP 工具") {
                            Task { await invokeSelectedTool() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ViralCutPalette.orange)
                        .disabled(selectedToolName.isEmpty)

                        if !toolOutput.isEmpty {
                            ScrollView {
                                Text(toolOutput)
                                    .font(.caption.monospaced())
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(10)
                            }
                            .frame(maxHeight: 160)
                            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .padding(16)
                    .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))
                }

                // Fallback Asset Package Exporter
                VStack(alignment: .leading, spacing: 12) {
                    Text("模式二：備援素材包（~/Movies/ViralCut-Edits）")
                        .font(.headline)
                    Text("已知限制：Edits for Mac 受沙盒保護僅可靠匯入 ~/Movies 絕對路徑；自動化匯出會略過 Instagram 音樂庫授權曲目，且發佈至 IG 仍須手動在 Edits 視窗確認。")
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
            if selectedToolName.isEmpty, let first = appState.editsTools.first {
                selectedToolName = first.name
            }
        } catch {
            appState.editsConnectionSnapshot = EditsConnectionSnapshot(
                isConnected: false,
                statusMessage: "連線失敗：\(error.localizedDescription)"
            )
        }
    }

    private func refreshToolsOnly() async {
        do {
            appState.editsTools = try await appState.editsClient.refreshTools()
            statusText = "已重新整理工具清單（共 \(appState.editsTools.count) 個工具）。"
        } catch {
            statusText = error.localizedDescription
        }
    }

    private func invokeSelectedTool() async {
        do {
            let data = Data(toolArgumentsJSON.utf8)
            let obj = try JSONSerialization.jsonObject(with: data)
            guard let args = obj as? [String: Any] else {
                toolOutput = "錯誤：參數必須為 JSON Object（例如 {}）"
                return
            }
            toolOutput = try await appState.editsClient.callTool(name: selectedToolName, arguments: args)
            appState.editsTools = await appState.editsClient.availableTools
        } catch {
            toolOutput = "呼叫失敗：\(error.localizedDescription)"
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
