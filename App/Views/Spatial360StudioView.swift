import SwiftUI
import SceneKit
import AVFoundation
import UniformTypeIdentifiers
import ViralCutCore
import ViralCutInsta360

struct Spatial360StudioView: View {
    @Environment(AppState.self) private var appState
    @State private var showImporter = false
    @State private var stereoMode: SphericalStereoMode = .mono
    @State private var initialYaw: Double = 0
    @State private var previewTime: Double = 0
    @State private var previewFrameImage: NSImage?
    @State private var videoTitle = ""
    @State private var videoDescription = "使用 ViralCut Studio 注入 Google Spatial Media V1+V2 球面 Metadata。\n#360Video #Insta360 #ViralCut"
    @State private var tagsLine = "360, Insta360, VR, ViralCut"
    @State private var scheduleEnabled = false
    @State private var scheduledDate = Date().addingTimeInterval(3600 * 4)
    @State private var newYaw: Double = 0
    @State private var newPitch: Double = 0
    @State private var newFOV: Double = 90
    @State private var statusText = ""

    private var maxPreviewDuration: Double {
        max(10, appState.spatialAsset?.durationSeconds ?? 10)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Insta360 · 360 影片剪輯與上架")
                        .font(.largeTitle.bold())
                    Text("支援 .insv 與 equirectangular MP4、球面關鍵幀編輯與純 Swift V1+V2 Metadata 注入")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                CopyrightBannerView()

                HStack(spacing: 12) {
                    Button {
                        showImporter = true
                    } label: {
                        Label("匯入 360 影片 (.insv / .mp4)", systemImage: "view.3d")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ViralCutPalette.purple)

                    if let info = appState.spatialAsset {
                        Text("\(info.filename) · \(info.width)×\(info.height) · \(Int(info.durationSeconds))s · V1:\(info.hasV1Metadata ? "✓" : "✗") V2:\(info.hasV2Metadata ? "✓" : "✗")")
                            .font(.caption.monospacedDigit())
                    }
                    Spacer()
                    ExternalLinkButton(title: "Insta360 Studio", urlString: "https://www.insta360.com/download", tint: ViralCutPalette.purple)
                    ExternalLinkButton(title: "YouTube 360 規範", urlString: "https://support.google.com/youtube/answer/6178631", systemImage: "book", tint: ViralCutPalette.orange)
                }
                .padding(14)
                .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))

                if let warn = appState.spatialAsset?.warning {
                    Text(warn)
                        .font(.caption)
                        .foregroundStyle(ViralCutPalette.orange)
                        .padding(12)
                        .background(ViralCutPalette.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }

                // Interactive Reframe Preview & Keyframe Timeline
                let pose = ReframeTimeline.sample(keyframes: appState.reframeKeyframes, at: previewTime)
                VStack(alignment: .leading, spacing: 12) {
                    Text("360 球面預覽（Yaw \(Int(pose.yaw))° · Pitch \(Int(pose.pitch))° · FOV \(Int(pose.fov))°）")
                        .font(.headline)
                    SphericalPreviewCanvas(pose: pose, textureImage: previewFrameImage)
                        .frame(height: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    HStack {
                        Text("時間軸 \(String(format: "%.1f", previewTime))s / \(Int(maxPreviewDuration))s")
                            .font(.caption.monospacedDigit())
                        Slider(value: $previewTime, in: 0...maxPreviewDuration)
                    }

                    // Keyframe CRUD editor
                    HStack(spacing: 10) {
                        Text("Yaw \(Int(newYaw))°").font(.caption2.monospacedDigit()).frame(width: 62)
                        Slider(value: $newYaw, in: -180...180).frame(width: 110)
                        Text("Pitch \(Int(newPitch))°").font(.caption2.monospacedDigit()).frame(width: 66)
                        Slider(value: $newPitch, in: -90...90).frame(width: 100)
                        Text("FOV \(Int(newFOV))°").font(.caption2.monospacedDigit()).frame(width: 58)
                        Slider(value: $newFOV, in: 40...120).frame(width: 100)
                        Button("新增關鍵幀") {
                            let kf = ReframeKeyframe(timeSeconds: previewTime, yaw: newYaw, pitch: newPitch, roll: 0, fov: newFOV)
                            appState.reframeKeyframes.append(kf)
                            appState.reframeKeyframes.sort { $0.timeSeconds < $1.timeSeconds }
                        }
                        .buttonStyle(.bordered)
                    }

                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(appState.reframeKeyframes) { kf in
                                HStack(spacing: 6) {
                                    Button("\(String(format: "%.1f", kf.timeSeconds))s (Y:\(Int(kf.yaw))° P:\(Int(kf.pitch))°)") {
                                        previewTime = kf.timeSeconds
                                    }
                                    .buttonStyle(.plain)
                                    .font(.caption2.monospacedDigit())
                                    Button {
                                        appState.reframeKeyframes.removeAll { $0.id == kf.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.08), in: Capsule())
                            }
                        }
                    }
                }
                .padding(16)
                .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))

                // Spherical Metadata Injection & YouTube Publishing Fields
                VStack(alignment: .leading, spacing: 12) {
                    Text("YouTube 360 球面 Metadata 注入與排程")
                        .font(.headline)

                    TextField("YouTube 360 標題", text: $videoTitle)
                        .textFieldStyle(.roundedBorder)
                    TextEditor(text: $videoDescription)
                        .font(.caption)
                        .frame(minHeight: 60)
                        .padding(6)
                        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
                    TextField("標籤（以逗號分隔）", text: $tagsLine)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)

                    HStack {
                        Picker("立體模式", selection: $stereoMode) {
                            Text("單眼 Mono (標準)").tag(SphericalStereoMode.mono)
                            Text("上下 Top-Bottom").tag(SphericalStereoMode.topBottom)
                            Text("左右 Left-Right").tag(SphericalStereoMode.leftRight)
                        }
                        .frame(width: 210)

                        Text("初始 Yaw: \(Int(initialYaw))°")
                            .font(.caption.monospacedDigit())
                        Slider(value: $initialYaw, in: -180...180)
                            .frame(width: 140)

                        Spacer()
                        Toggle("排程發布", isOn: $scheduleEnabled)
                        if scheduleEnabled {
                            DatePicker("", selection: $scheduledDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                                .labelsHidden()
                        }
                    }

                    HStack {
                        Spacer()
                        Button("注入 V1+V2 Metadata 並送至發布中心") {
                            injectAndEnqueue()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ViralCutPalette.orange)
                        .disabled(appState.spatialAsset == nil)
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
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.movie, .mpeg4Movie, .data],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            Task {
                do {
                    let info = try await INSVImporter.inspect(url: url)
                    appState.spatialAsset = info
                    videoTitle = "360° 全景 — \(info.filename)"
                    previewFrameImage = await extractPreviewFrame(from: url)
                    statusText = "已載入 360 素材：\(url.lastPathComponent)"
                } catch {
                    statusText = error.localizedDescription
                }
            }
        }
    }

    private func extractPreviewFrame(from url: URL) async -> NSImage? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 1024, height: 512)
        guard let cg = try? gen.copyCGImage(at: CMTime(seconds: 0.5, preferredTimescale: 600), actualTime: nil) else {
            return nil
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    private func injectAndEnqueue() {
        guard let asset = appState.spatialAsset else { return }
        do {
            let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first!
            let outURL = movies.appendingPathComponent("ViralCut-360-\(Int(Date().timeIntervalSince1970)).mp4")
            try SphericalMetadataInjector.inject(
                inputURL: asset.url,
                outputURL: outURL,
                options: SphericalMetadataOptions(
                    includeV1UUIDBox: true,
                    includeV2SV3DBox: true,
                    stereoMode: stereoMode,
                    initialYawDegrees: initialYaw
                )
            )
            let tags = tagsLine
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let finalTitle = videoTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "360° 全景 — \(asset.filename)"
                : videoTitle
            let job = PublishJob(
                fileURL: outURL,
                title: finalTitle,
                description: videoDescription,
                tags: tags,
                format: .spherical360,
                scheduledPublishAt: scheduleEnabled ? scheduledDate : nil
            )
            Task {
                appState.publishJobs = try await appState.publishingCoordinator.enqueue(job)
            }
            statusText = "已完成 V1 (uuid) + V2 (st3d/sv3d) Metadata 注入並加入發布中心！"
        } catch {
            statusText = error.localizedDescription
        }
    }
}

/// Interactive SceneKit sphere preview rendering equirectangular frame texture (or wireframe fallback).
private struct SphericalPreviewCanvas: NSViewRepresentable {
    let pose: ReframeCameraPose
    let textureImage: NSImage?

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        let scene = SCNScene()
        let sphere = SCNSphere(radius: 10)
        sphere.name = "sphere"
        sphere.segmentCount = 48
        sphere.firstMaterial?.diffuse.contents = NSColor(red: 0.54, green: 0.36, blue: 0.96, alpha: 0.45)
        sphere.firstMaterial?.fillMode = .lines
        sphere.firstMaterial?.isDoubleSided = true
        let sphereNode = SCNNode(geometry: sphere)
        sphereNode.name = "sphereNode"
        scene.rootNode.addChildNode(sphereNode)

        let cameraNode = SCNNode()
        cameraNode.name = "camera"
        cameraNode.camera = SCNCamera()
        cameraNode.position = SCNVector3(0, 0, 0)
        scene.rootNode.addChildNode(cameraNode)

        view.scene = scene
        view.backgroundColor = NSColor(red: 0.05, green: 0.05, blue: 0.09, alpha: 1.0)
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        if let sphereNode = nsView.scene?.rootNode.childNode(withName: "sphereNode", recursively: false),
           let mat = sphereNode.geometry?.firstMaterial {
            if let img = textureImage {
                mat.diffuse.contents = img
                mat.fillMode = .fill
                mat.lightingModel = .constant
            } else {
                mat.diffuse.contents = NSColor(red: 0.54, green: 0.36, blue: 0.96, alpha: 0.45)
                mat.fillMode = .lines
            }
        }
        guard let cameraNode = nsView.scene?.rootNode.childNode(withName: "camera", recursively: false) else { return }
        cameraNode.camera?.fieldOfView = CGFloat(pose.fov)
        cameraNode.eulerAngles = SCNVector3(
            pose.pitch * .pi / 180.0,
            pose.yaw * .pi / 180.0,
            pose.roll * .pi / 180.0
        )
    }
}
