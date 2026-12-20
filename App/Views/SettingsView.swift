import SwiftUI
import ViralCutCore

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var keyInputs: [CredentialKey: String] = [:]
    @State private var maskedPreviews: [CredentialKey: String] = [:]
    @State private var feedback = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("設定與 API 金鑰（macOS Keychain 安全儲存）")
                    .font(.title2.bold())
                Text("所有金鑰均透過 Security.framework 加密儲存於本機 Keychain，不會寫入明文設定檔或上傳至任何第三方伺服器。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(CredentialKey.allCases.filter(\.isUserEditable)) { key in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(key.displayName).font(.subheadline.bold())
                            Spacer()
                            Text("目前：\(maskedPreviews[key] ?? "讀取中…")")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            SecureField("輸入並按儲存…", text: Binding(
                                get: { keyInputs[key] ?? "" },
                                set: { keyInputs[key] = $0 }
                            ))
                            .textFieldStyle(.roundedBorder)

                            Button("儲存") {
                                Task { await saveKey(key) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ViralCutPalette.purple)

                            Button("清除", role: .destructive) {
                                Task { await deleteKey(key) }
                            }
                        }
                    }
                    .padding(12)
                    .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 10))
                }

                if !feedback.isEmpty {
                    Text(feedback).font(.caption).foregroundStyle(ViralCutPalette.orange)
                }

                CopyrightBannerView()
            }
            .padding(24)
        }
        .task { await reloadPreviews() }
    }

    private func reloadPreviews() async {
        for key in CredentialKey.allCases where key.isUserEditable {
            maskedPreviews[key] = await appState.keychain.maskedPreview(for: key)
        }
    }

    private func saveKey(_ key: CredentialKey) async {
        do {
            try await appState.keychain.save(keyInputs[key] ?? "", for: key)
            keyInputs[key] = ""
            await reloadPreviews()
            feedback = "已安全儲存「\(key.displayName)」至 Keychain。"
        } catch {
            feedback = error.localizedDescription
        }
    }

    private func deleteKey(_ key: CredentialKey) async {
        do {
            try await appState.keychain.delete(for: key)
            await reloadPreviews()
            feedback = "已移除「\(key.displayName)」。"
        } catch {
            feedback = error.localizedDescription
        }
    }
}
