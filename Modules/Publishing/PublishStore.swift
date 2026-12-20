import Foundation
import ViralCutCore

/// Persists publish queue & analytics history inside the app sandbox Application Support container.
public actor PublishStore {
    private let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = support
                .appendingPathComponent("ViralCutStudio", isDirectory: true)
                .appendingPathComponent("publish_jobs.json")
        }
    }

    public func loadJobs() -> [PublishJob] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([PublishJob].self, from: data)) ?? []
    }

    public func saveJobs(_ jobs: [PublishJob]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(jobs)
        try data.write(to: fileURL, options: .atomic)
    }
}
