import SwiftUI
import AppIntents
import ViralCutCore

@main
struct ViralCutStudioApp: App {
    @State private var appState = AppState()

    init() {
        ViralCutShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup("ViralCut Studio · 爆剪工坊") {
            ContentView()
                .environment(appState)
                .preferredColorScheme(.dark)
                .frame(minWidth: 1120, minHeight: 720)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands {
            CommandMenu("爆款雷達") {
                Button("立即搜尋爆款影片") {
                    Task { await appState.runViralSearch() }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("切換每小時自動排程") {
                    appState.toggleHourlyScheduler(!appState.hourlyScheduleEnabled)
                }
            }
        }

        // Menu Bar companion so NSBackgroundActivityScheduler stays active comfortably
        MenuBarExtra("ViralCut Studio", systemImage: "play.rectangle.on.rectangle") {
            Text("爆剪工坊 · 狀態：\(appState.hourlyScheduleEnabled ? "每小時排程中" : "待機")")
            Text("今日搜尋配額剩餘：\(appState.quotaSnapshot.remainingSearchCalls)/100")
            Divider()
            Button("立即更新爆款雷達") {
                Task { await appState.runViralSearch(usePopularChart: true) }
            }
            Divider()
            Button("結束 ViralCut Studio") {
                NSApplication.shared.terminate(nil)
            }
        }

        Settings {
            SettingsView()
                .environment(appState)
                .preferredColorScheme(.dark)
                .frame(width: 680, height: 580)
        }
    }
}
