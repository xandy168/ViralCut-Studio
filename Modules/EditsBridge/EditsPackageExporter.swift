import Foundation
import AppKit
import ViralCutCore

/// Sandboxed fallback workflow: exports clips & captions into `~/Movies/ViralCut-Edits/<project>/`
/// using absolute paths (Edits for Mac is sandboxed and imports reliably from `~/Movies`, never `~`).
public enum EditsPackageExporter: Sendable {
    public static func defaultRootDirectory() -> URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        return movies.appendingPathComponent("ViralCut-Edits", isDirectory: true)
    }

    public static func exportPackage(
        projectName: String,
        clipURLs: [URL],
        srtContent: String?,
        notes: String = "Exported from ViralCut Studio for Instagram Edits."
    ) throws -> URL {
        let safeName = projectName
            .replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let folderName = safeName.isEmpty ? "Project-\(Int(Date().timeIntervalSince1970))" : safeName
        let destination = defaultRootDirectory().appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

        var copiedPaths: [String] = []
        for clipURL in clipURLs {
            let target = destination.appendingPathComponent(clipURL.lastPathComponent)
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            try FileManager.default.copyItem(at: clipURL, to: target)
            copiedPaths.append(target.path) // Always full absolute path for Edits MCP import!
        }

        var captionPath: String?
        if let srtContent, !srtContent.isEmpty {
            let srtURL = destination.appendingPathComponent("captions.srt")
            try srtContent.write(to: srtURL, atomically: true, encoding: .utf8)
            captionPath = srtURL.path
        }

        let manifest = EditsPackageManifest(
            projectName: folderName,
            createdAt: Date(),
            clips: copiedPaths,
            captionFile: captionPath,
            notes: notes
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let manifestData = try encoder.encode(manifest)
        try manifestData.write(to: destination.appendingPathComponent("manifest.json"), options: .atomic)

        return destination
    }

    @MainActor
    public static func revealInFinderAndOpenEdits(packageURL: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([packageURL])
        let candidatePaths = [
            "/Applications/Edits.app",
            "/Applications/Instagram Edits.app"
        ]
        if let appPath = candidatePaths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: appPath),
                configuration: NSWorkspace.OpenConfiguration()
            )
        } else if let downloadURL = URL(string: "https://edits.instagram.com/desktop/") {
            NSWorkspace.shared.open(downloadURL)
        }
    }
}
