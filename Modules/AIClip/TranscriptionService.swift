import Foundation
import AVFoundation
import Speech
import ViralCutCore

public struct TranscriptSegment: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public var startTime: Double
    public var endTime: Double
    public var text: String
    public var confidence: Float

    public init(id: UUID = UUID(), startTime: Double, endTime: Double, text: String, confidence: Float = 1.0) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
        self.confidence = confidence
    }
}

public enum TranscriptionEngine: String, Codable, Sendable, CaseIterable, Identifiable {
    case appleSpeechOnDevice = "apple_speech"
    case openAIGPTTranscribe = "openai_gpt_transcribe"
    case openAIWhisperLegacy = "openai_whisper_1"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .appleSpeechOnDevice:
            return "Apple Speech 裝置端（免費 / macOS 15+）"
        case .openAIGPTTranscribe:
            return "OpenAI gpt-transcribe（建議新專案使用）"
        case .openAIWhisperLegacy:
            return "OpenAI whisper-1（舊版，2027/02/26 停用）"
        }
    }

    public var note: String {
        switch self {
        case .appleSpeechOnDevice:
            return "資料不離開本機，支援中文/英文並提供詞級時間軸；macOS 26+ 可再升級 SpeechAnalyzer。"
        case .openAIGPTTranscribe:
            return "POST /v1/audio/transcriptions，單檔上限 25 MB，費率約 $0.0045/分鐘。若需精準詞級時間軸建議搭配 Apple Speech 對齊。"
        case .openAIWhisperLegacy:
            return "OpenAI 官方已公告 whisper-1 將於 2027-02-26 下線；目前保留僅供遷移過渡。"
        }
    }
}

public actor TranscriptionService {
    private let keychain: KeychainStore
    private let session: URLSession

    public init(keychain: KeychainStore = .shared, session: URLSession = .shared) {
        self.keychain = keychain
        self.session = session
    }

    public func transcribe(
        videoURL: URL,
        localeIdentifier: String = "zh-Hant",
        engine: TranscriptionEngine = .appleSpeechOnDevice
    ) async throws -> [TranscriptSegment] {
        switch engine {
        case .appleSpeechOnDevice:
            return try await transcribeWithAppleSpeech(videoURL: videoURL, localeIdentifier: localeIdentifier)
        case .openAIGPTTranscribe:
            return try await transcribeWithOpenAI(videoURL: videoURL, model: "gpt-transcribe", language: localeIdentifier, verboseTimestamps: false)
        case .openAIWhisperLegacy:
            return try await transcribeWithOpenAI(videoURL: videoURL, model: "whisper-1", language: localeIdentifier, verboseTimestamps: true)
        }
    }

    public func extractAudioM4A(from videoURL: URL) async throws -> URL {
        let asset = AVURLAsset(url: videoURL)
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("viralcut_audio_\(UUID().uuidString).m4a")

        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw ViralCutError.unsupportedFormat("無法建立音訊抽取工作階段")
        }

        try await exportSession.export(to: outputURL, as: .m4a)
        return outputURL
    }

    private func transcribeWithAppleSpeech(videoURL: URL, localeIdentifier: String) async throws -> [TranscriptSegment] {
        let authorized = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard authorized else {
            throw ViralCutError.invalidInput("請於「系統設定 → 隱私權與安全性 → 語音辨識」允許 ViralCut Studio 存取權限。")
        }

        let audioURL = try await extractAudioM4A(from: videoURL)
        defer { try? FileManager.default.removeItem(at: audioURL) }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)) else {
            throw ViralCutError.unsupportedFormat("不支援的語音辨識語系：\(localeIdentifier)")
        }

        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = false
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        return try await withCheckedThrowingContinuation { continuation in
            var didResume = false
            recognizer.recognitionTask(with: request) { result, error in
                if let error, !didResume {
                    didResume = true
                    continuation.resume(throwing: error)
                    return
                }
                guard let result, result.isFinal, !didResume else { return }
                didResume = true

                // Group word segments into ~3.5-second caption cues
                var cues: [TranscriptSegment] = []
                var currentWords: [String] = []
                var cueStart: Double = 0
                var cueEnd: Double = 0

                for seg in result.bestTranscription.segments {
                    if currentWords.isEmpty {
                        cueStart = seg.timestamp
                    }
                    currentWords.append(seg.substring)
                    cueEnd = seg.timestamp + seg.duration

                    let elapsed = cueEnd - cueStart
                    if elapsed >= 3.2 || currentWords.count >= 14 {
                        cues.append(
                            TranscriptSegment(
                                startTime: cueStart,
                                endTime: cueEnd,
                                text: currentWords.joined(separator: localeIdentifier.hasPrefix("zh") ? "" : " "),
                                confidence: seg.confidence
                            )
                        )
                        currentWords.removeAll()
                    }
                }
                if !currentWords.isEmpty {
                    cues.append(
                        TranscriptSegment(
                            startTime: cueStart,
                            endTime: max(cueEnd, cueStart + 0.8),
                            text: currentWords.joined(separator: localeIdentifier.hasPrefix("zh") ? "" : " "),
                            confidence: 1.0
                        )
                    )
                }
                continuation.resume(returning: cues)
            }
        }
    }

    private func transcribeWithOpenAI(
        videoURL: URL,
        model: String,
        language: String,
        verboseTimestamps: Bool
    ) async throws -> [TranscriptSegment] {
        guard let apiKey = try await keychain.load(for: .openAIAPIKey), !apiKey.isEmpty else {
            throw ViralCutError.missingCredential("OpenAI API Key")
        }

        let audioURL = try await extractAudioM4A(from: videoURL)
        defer { try? FileManager.default.removeItem(at: audioURL) }
        let audioData = try Data(contentsOf: audioURL)

        let maxBytes = 25 * 1024 * 1024
        guard audioData.count <= maxBytes else {
            throw ViralCutError.invalidInput("抽取音訊超過 OpenAI API 25 MB 單檔上限，請先分段或改用 Apple Speech 裝置端轉錄。")
        }

        let boundary = "ViralCutBoundary-\(UUID().uuidString)"
        var body = Data()

        func appendField(name: String, value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        appendField(name: "model", value: model)
        appendField(name: "language", value: language.hasPrefix("zh") ? "zh" : "en")
        appendField(name: "response_format", value: verboseTimestamps ? "verbose_json" : "json")

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"audio.m4a\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/mp4\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var req = URLRequest(url: URL(string: "https://api.openai.com/v1/audio/transcriptions")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = body

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let msg = String(data: data, encoding: .utf8) ?? "OpenAI 轉錄失敗"
            throw ViralCutError.httpError(statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0, message: msg)
        }

        if verboseTimestamps {
            struct VerboseResp: Decodable {
                struct Seg: Decodable {
                    let start: Double
                    let end: Double
                    let text: String
                }
                let segments: [Seg]?
                let text: String
            }
            let decoded = try JSONDecoder().decode(VerboseResp.self, from: data)
            if let segs = decoded.segments, !segs.isEmpty {
                return segs.map {
                    TranscriptSegment(startTime: $0.start, endTime: $0.end, text: $0.text.trimmingCharacters(in: .whitespaces))
                }
            }
            return [TranscriptSegment(startTime: 0, endTime: 10, text: decoded.text)]
        } else {
            struct SimpleResp: Decodable { let text: String }
            let decoded = try JSONDecoder().decode(SimpleResp.self, from: data)
            let sentences = decoded.text
                .components(separatedBy: CharacterSet(charactersIn: "。！？.!?"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return sentences.enumerated().map { idx, sentence in
                let start = Double(idx) * 3.5
                return TranscriptSegment(startTime: start, endTime: start + 3.2, text: sentence)
            }
        }
    }
}
