import SwiftUI
import SceneKit
import UniformTypeIdentifiers
import ViralCutCore
import ViralCutInsta360

struct Spatial360StudioView: View {
    @Environment(AppState.self) private var appState
    @State private var showImporter = false
    @State private var stereoMode: SphericalStereoMode = .mono
    @State private var initialYaw: Double = 0
    @State private var previewTime: Double = 0
    @State private var statusText = ""

    var body: some View {
        @Bindable var state = appState

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Insta360 · 360 影片剪輯與上架")
                        .font(.largeTitle.bold())
                    Text("支援 .insv 與 equirectangular MP4、Reframe 關鍵幀預覽與純 Swift 球面 Metadata（V1 + V2 sv3d）注入")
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
                        Text("\(info.filename) · \(info.width)×\(info.height) · V1:\(info.hasV1Metadata ? "✓" : "✗") V2:\(info.hasV2Metadata ? "✓" : "✗")")
                            .font(.caption.monospacedDigit())
                    }
                    Spacer()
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

                // Interactive Reframe Preview & Keyframe Slider
                let pose = ReframeTimeline.sample(keyframes: appState.reframeKeyframes, at: previewTime)
                VStack(alignment: .leading, spacing: 10) {
                    Text("360 視角關鍵幀預覽（目前 Yaw \(Int(pose.yaw))° · Pitch \(Int(pose.pitch))° · FOV \(Int(pose.fov))°）")
                        .font(.headline)
                    SphericalPreviewCanvas(pose: pose)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    HStack {
                        Text("時間軸 \(String(format: "%.1f", previewTime))s")
                            .font(.caption.monospacedDigit())
                        Slider(value: $previewTime, in: 0...10)
                    }
                }
                .padding(16)
                .background(ViralCutPalette.surface, in: RoundedRectangle(cornerRadius: 12))

                // Spherical Metadata Injection & Queue
                VStack(alignment: .leading, spacing: 12) {
                    Text("YouTube 360 球面 Metadata 注入與排程")
                        .font(.headline)
                    HStack {
                        Picker("立體模式", selection: $stereoMode) {
                            Text("單眼 Mono (標準)").tag(SphericalStereoMode.mono)
                            Text("上下 Top-Bottom").tag(SphericalStereoMode.topBottom)
                            Text("左右 Left-Right").tag(SphericalStereoMode.leftRight)
                        }
                        .frame(width: 220)

                        Text("初始 Yaw: \(Int(initialYaw))°")
                            .font(.caption.monospacedDigit())
                        Slider(value: $initialYaw, in: -180...180)
                            .frame(width: 180)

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
                    appState.spatialAsset = try await INSVImporter.inspect(url: url)
                    statusText = "已載入 360 素材：\(url.lastPathComponent)"
                } catch {
                    statusText = error.localizedDescription
                }
            }
        }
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
            let job = PublishJob(
                fileURL: outURL,
                title: "360° 全景 — \(asset.filename)",
                description: "使用 ViralCut Studio 注入 Google Spatial Media V1+V2 球面 Metadata。\n#360Video #Insta360 #ViralCut",
                tags: ["360", "Insta360", "VR", "ViralCut"],
                format: .spherical360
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

/// Lightweight SceneKit spherical wireframe preview representing the active Reframe camera pose.
private struct SphericalPreviewCanvas: NSViewRepresentable {
    let pose: ReframeCameraPose

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        let scene = SCNScene()
        let sphere = SCNSphere(radius: 10)
        sphere.segmentCount = 32
        sphere.firstMaterial?.diffuse.contents = NSColor(red: 0.54, green: 0.36, blue: 0.96, alpha: 0.45)
        sphere.firstMaterial?.fillMode = .lines
        sphere.firstMaterial?.isDoubleSided = true
        let sphereNode = SCNNode(geometry: sphere)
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
        guard let cameraNode = nsView.scene?.rootNode.childNode(withName: "camera", recursively: false) else { return }
        cameraNode.camera?.fieldOfView = CGFloat(pose.fov)
        cameraNode.eulerAngles = SCNVector3(
            pose.pitch * .pi / 180.0,
            pose.yaw * .pi / 180.0,
            pose.roll * .pi / 180.0
        )
    }
}
