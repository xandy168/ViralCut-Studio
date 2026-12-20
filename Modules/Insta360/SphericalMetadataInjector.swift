import Foundation
import ViralCutCore

public enum SphericalStereoMode: UInt8, Codable, Sendable, CaseIterable {
    case mono = 0
    case topBottom = 1
    case leftRight = 2

    public var xmlValue: String {
        switch self {
        case .mono: return "mono"
        case .topBottom: return "top-bottom"
        case .leftRight: return "left-right"
        }
    }
}

public struct SphericalMetadataOptions: Sendable, Hashable {
    public var includeV1UUIDBox: Bool
    public var includeV2SV3DBox: Bool
    public var stereoMode: SphericalStereoMode
    public var initialYawDegrees: Double
    public var initialPitchDegrees: Double
    public var initialRollDegrees: Double
    public var stitchingSoftware: String

    public init(
        includeV1UUIDBox: Bool = true,
        includeV2SV3DBox: Bool = true,
        stereoMode: SphericalStereoMode = .mono,
        initialYawDegrees: Double = 0,
        initialPitchDegrees: Double = 0,
        initialRollDegrees: Double = 0,
        stitchingSoftware: String = "ViralCut Studio 1.0"
    ) {
        self.includeV1UUIDBox = includeV1UUIDBox
        self.includeV2SV3DBox = includeV2SV3DBox
        self.stereoMode = stereoMode
        self.initialYawDegrees = initialYawDegrees
        self.initialPitchDegrees = initialPitchDegrees
        self.initialRollDegrees = initialRollDegrees
        self.stitchingSoftware = stitchingSoftware
    }
}

public struct SphericalInspectionReport: Sendable, Hashable {
    public let hasV1UUIDBox: Bool
    public let hasV2SV3DBox: Bool
    public let hasST3DBox: Bool
    public let moovBeforeMdat: Bool
    public let videoTrackCount: Int
}

/// Pure-Swift ISO BMFF (MP4/MOV) injector supporting BOTH:
/// - Google Spatial Media V1 RDF/XML `uuid` box (`ffcc8263-f855-4a93-8814-587a02521fdd`) inside `moov.trak`
/// - Google Spatial Media V2 `st3d` + `sv3d` (`svhd` + `proj` -> `prhd` + `equi`) inside `moov.trak.mdia.minf.stbl.stsd.<sample>`
/// Rebuilds parent box sizes and shifts ALL `stco` / `co64` chunk offsets when `moov` precedes `mdat`.
public enum SphericalMetadataInjector: Sendable {
    /// RFC V1 Spherical Video UUID: ffcc8263-f855-4a93-8814-587a02521fdd
    public static let v1UUIDBytes: [UInt8] = [
        0xff, 0xcc, 0x82, 0x63, 0xf8, 0x55, 0x4a, 0x93,
        0x88, 0x14, 0x58, 0x7a, 0x02, 0x52, 0x1f, 0xdd
    ]

    private static let visualSampleTypes: Set<String> = ["avc1", "avc3", "hvc1", "hev1", "mp4v", "av01", "vp09"]

    // MARK: - Public API

    public static func inject(
        inputURL: URL,
        outputURL: URL,
        options: SphericalMetadataOptions = SphericalMetadataOptions()
    ) throws {
        let accessed = inputURL.startAccessingSecurityScopedResource()
        defer { if accessed { inputURL.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: inputURL)
        let patched = try inject(mp4Data: data, options: options)
        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try patched.write(to: outputURL, options: .atomic)
    }

    public static func inject(
        mp4Data: Data,
        options: SphericalMetadataOptions = SphericalMetadataOptions()
    ) throws -> Data {
        let topBoxes = parseBoxes(in: mp4Data, range: 0..<mp4Data.count)
        guard let moovIndex = topBoxes.firstIndex(where: { $0.type == "moov" }) else {
            throw ViralCutError.unsupportedFormat("MP4 檔案中找不到 moov atom。")
        }
        let mdatIndex = topBoxes.firstIndex(where: { $0.type == "mdat" })
        let moovBeforeMdat = mdatIndex.map { moovIndex < $0 } ?? false

        let oldMoov = topBoxes[moovIndex]
        let rebuiltMoovPayload = try rebuildMoovPayload(
            from: mp4Data,
            moovPayloadRange: oldMoov.payloadRange,
            options: options
        )
        var newMoov = makeBox(type: "moov", payload: rebuiltMoovPayload)

        let delta = Int64(newMoov.count) - Int64(oldMoov.range.count)
        if moovBeforeMdat && delta != 0 {
            shiftChunkOffsets(in: &newMoov, moovPayloadStart: 8, delta: delta)
        }

        var output = Data()
        output.reserveCapacity(mp4Data.count + max(0, Int(delta)))
        for (idx, box) in topBoxes.enumerated() {
            if idx == moovIndex {
                output.append(newMoov)
            } else {
                output.append(mp4Data[box.range])
            }
        }
        return output
    }

    public static func inspect(mp4Data: Data) -> SphericalInspectionReport {
        let topBoxes = parseBoxes(in: mp4Data, range: 0..<mp4Data.count)
        let moovIdx = topBoxes.firstIndex(where: { $0.type == "moov" })
        let mdatIdx = topBoxes.firstIndex(where: { $0.type == "mdat" })
        let moovBeforeMdat = (moovIdx != nil && mdatIdx != nil) ? (moovIdx! < mdatIdx!) : false

        guard let moovIdx else {
            return SphericalInspectionReport(
                hasV1UUIDBox: false,
                hasV2SV3DBox: false,
                hasST3DBox: false,
                moovBeforeMdat: false,
                videoTrackCount: 0
            )
        }

        let moovBox = topBoxes[moovIdx]
        let moovChildren = parseBoxes(in: mp4Data, range: moovBox.payloadRange)
        var videoCount = 0
        var hasV1 = false
        var hasV2 = false
        var hasST3D = false

        for trak in moovChildren where trak.type == "trak" {
            let trakChildren = parseBoxes(in: mp4Data, range: trak.payloadRange)
            if isVideoTrack(in: mp4Data, trakChildren: trakChildren) {
                videoCount += 1
            }
            for child in trakChildren where child.type == "uuid" && child.payloadRange.count >= 16 {
                let uuidSlice = Array(mp4Data[child.payloadRange.lowerBound..<(child.payloadRange.lowerBound + 16)])
                if uuidSlice == v1UUIDBytes {
                    hasV1 = true
                }
            }
            if let mdia = trakChildren.first(where: { $0.type == "mdia" }),
               let minf = parseBoxes(in: mp4Data, range: mdia.payloadRange).first(where: { $0.type == "minf" }),
               let stbl = parseBoxes(in: mp4Data, range: minf.payloadRange).first(where: { $0.type == "stbl" }),
               let stsd = parseBoxes(in: mp4Data, range: stbl.payloadRange).first(where: { $0.type == "stsd" }),
               stsd.payloadRange.count > 8 {
                let entriesStart = stsd.payloadRange.lowerBound + 8
                for entry in parseBoxes(in: mp4Data, range: entriesStart..<stsd.payloadRange.upperBound) {
                    if visualSampleTypes.contains(entry.type), entry.payloadRange.count > 78 {
                        let subStart = entry.payloadRange.lowerBound + 78
                        for sub in parseBoxes(in: mp4Data, range: subStart..<entry.payloadRange.upperBound) {
                            if sub.type == "sv3d" { hasV2 = true }
                            if sub.type == "st3d" { hasST3D = true }
                        }
                    }
                }
            }
        }

        return SphericalInspectionReport(
            hasV1UUIDBox: hasV1,
            hasV2SV3DBox: hasV2,
            hasST3DBox: hasST3D,
            moovBeforeMdat: moovBeforeMdat,
            videoTrackCount: videoCount
        )
    }

    // MARK: - Box Builders

    public static func makeV1UUIDBox(options: SphericalMetadataOptions) -> Data {
        let xml = """
        <?xml version="1.0"?>
        <rdf:SphericalVideo
            xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
            xmlns:GSpherical="http://ns.google.com/videos/1.0/spherical/">
          <GSpherical:Spherical>true</GSpherical:Spherical>
          <GSpherical:Stitched>true</GSpherical:Stitched>
          <GSpherical:StitchingSoftware>\(escapeXML(options.stitchingSoftware))</GSpherical:StitchingSoftware>
          <GSpherical:ProjectionType>equirectangular</GSpherical:ProjectionType>
          <GSpherical:StereoMode>\(options.stereoMode.xmlValue)</GSpherical:StereoMode>
        </rdf:SphericalVideo>
        """
        var payload = Data(v1UUIDBytes)
        payload.append(Data(xml.utf8))
        return makeBox(type: "uuid", payload: payload)
    }

    public static func makeST3DBox(mode: SphericalStereoMode) -> Data {
        var payload = Data()
        payload.append(contentsOf: [0, 0, 0, 0]) // version + flags
        payload.append(mode.rawValue)
        return makeBox(type: "st3d", payload: payload)
    }

    public static func makeSV3DBox(options: SphericalMetadataOptions) -> Data {
        // svhd: metadata source string
        var svhdPayload = Data([0, 0, 0, 0])
        svhdPayload.append(Data(options.stitchingSoftware.utf8))
        svhdPayload.append(0x00)
        let svhdBox = makeBox(type: "svhd", payload: svhdPayload)

        // prhd: pose heading/pitch/roll in fixed-point 16.16 degrees
        var prhdPayload = Data([0, 0, 0, 0])
        appendInt32BE(fixed16x16(options.initialYawDegrees), to: &prhdPayload)
        appendInt32BE(fixed16x16(options.initialPitchDegrees), to: &prhdPayload)
        appendInt32BE(fixed16x16(options.initialRollDegrees), to: &prhdPayload)
        let prhdBox = makeBox(type: "prhd", payload: prhdPayload)

        // equi: full-frame equirectangular bounds (top, bottom, left, right = 0)
        var equiPayload = Data([0, 0, 0, 0])
        appendUInt32BE(0, to: &equiPayload)
        appendUInt32BE(0, to: &equiPayload)
        appendUInt32BE(0, to: &equiPayload)
        appendUInt32BE(0, to: &equiPayload)
        let equiBox = makeBox(type: "equi", payload: equiPayload)

        var projPayload = Data()
        projPayload.append(prhdBox)
        projPayload.append(equiBox)
        let projBox = makeBox(type: "proj", payload: projPayload)

        var sv3dPayload = Data()
        sv3dPayload.append(svhdBox)
        sv3dPayload.append(projBox)
        return makeBox(type: "sv3d", payload: sv3dPayload)
    }

    // MARK: - Container Rebuilding

    private struct MP4Box {
        let type: String
        let range: Range<Int>
        let headerSize: Int
        var payloadRange: Range<Int> { (range.lowerBound + headerSize)..<range.upperBound }
    }

    private static func rebuildMoovPayload(
        from data: Data,
        moovPayloadRange: Range<Int>,
        options: SphericalMetadataOptions
    ) throws -> Data {
        let children = parseBoxes(in: data, range: moovPayloadRange)
        var result = Data()
        for child in children {
            if child.type == "trak" {
                let trakPayload = rebuildTrakPayload(from: data, trakRange: child.payloadRange, options: options)
                result.append(makeBox(type: "trak", payload: trakPayload))
            } else {
                result.append(data[child.range])
            }
        }
        return result
    }

    private static func rebuildTrakPayload(
        from data: Data,
        trakRange: Range<Int>,
        options: SphericalMetadataOptions
    ) -> Data {
        let children = parseBoxes(in: data, range: trakRange)
        let isVideo = isVideoTrack(in: data, trakChildren: children)
        var result = Data()

        for child in children {
            // Strip any previous V1 UUID box to prevent duplication
            if child.type == "uuid" && child.payloadRange.count >= 16 {
                let uuidSlice = Array(data[child.payloadRange.lowerBound..<(child.payloadRange.lowerBound + 16)])
                if uuidSlice == v1UUIDBytes {
                    continue
                }
            }
            if isVideo && child.type == "mdia" && options.includeV2SV3DBox {
                let mdiaPayload = rebuildMdiaPayload(from: data, mdiaRange: child.payloadRange, options: options)
                result.append(makeBox(type: "mdia", payload: mdiaPayload))
            } else {
                result.append(data[child.range])
            }
        }

        if isVideo && options.includeV1UUIDBox {
            result.append(makeV1UUIDBox(options: options))
        }
        return result
    }

    private static func rebuildMdiaPayload(from data: Data, mdiaRange: Range<Int>, options: SphericalMetadataOptions) -> Data {
        let children = parseBoxes(in: data, range: mdiaRange)
        var out = Data()
        for child in children {
            if child.type == "minf" {
                out.append(makeBox(type: "minf", payload: rebuildMinfPayload(from: data, minfRange: child.payloadRange, options: options)))
            } else {
                out.append(data[child.range])
            }
        }
        return out
    }

    private static func rebuildMinfPayload(from data: Data, minfRange: Range<Int>, options: SphericalMetadataOptions) -> Data {
        let children = parseBoxes(in: data, range: minfRange)
        var out = Data()
        for child in children {
            if child.type == "stbl" {
                out.append(makeBox(type: "stbl", payload: rebuildStblPayload(from: data, stblRange: child.payloadRange, options: options)))
            } else {
                out.append(data[child.range])
            }
        }
        return out
    }

    private static func rebuildStblPayload(from data: Data, stblRange: Range<Int>, options: SphericalMetadataOptions) -> Data {
        let children = parseBoxes(in: data, range: stblRange)
        var out = Data()
        for child in children {
            if child.type == "stsd" {
                out.append(makeBox(type: "stsd", payload: rebuildStsdPayload(from: data, stsdRange: child.payloadRange, options: options)))
            } else {
                out.append(data[child.range])
            }
        }
        return out
    }

    private static func rebuildStsdPayload(from data: Data, stsdRange: Range<Int>, options: SphericalMetadataOptions) -> Data {
        guard stsdRange.count >= 8 else { return Data(data[stsdRange]) }
        var out = Data(data[stsdRange.lowerBound..<(stsdRange.lowerBound + 8)]) // version/flags + entry_count
        let entries = parseBoxes(in: data, range: (stsdRange.lowerBound + 8)..<stsdRange.upperBound)

        for entry in entries {
            if visualSampleTypes.contains(entry.type), entry.payloadRange.count >= 78 {
                let fixedHeader = entry.payloadRange.lowerBound..<(entry.payloadRange.lowerBound + 78)
                var samplePayload = Data(data[fixedHeader])
                let subBoxes = parseBoxes(in: data, range: fixedHeader.upperBound..<entry.payloadRange.upperBound)
                for sub in subBoxes where sub.type != "st3d" && sub.type != "sv3d" {
                    samplePayload.append(data[sub.range])
                }
                samplePayload.append(makeST3DBox(mode: options.stereoMode))
                samplePayload.append(makeSV3DBox(options: options))
                out.append(makeBox(type: entry.type, payload: samplePayload))
            } else {
                out.append(data[entry.range])
            }
        }
        return out
    }

    private static func shiftChunkOffsets(in data: inout Data, moovPayloadStart: Int, delta: Int64) {
        let children = parseBoxes(in: data, range: moovPayloadStart..<data.count)
        for child in children {
            if child.type == "trak" || child.type == "mdia" || child.type == "minf" || child.type == "stbl" {
                shiftChunkOffsets(in: &data, moovPayloadStart: child.payloadRange.lowerBound, delta: delta)
            } else if child.type == "stco" && child.payloadRange.count >= 8 {
                let count = Int(readUInt32BE(from: data, at: child.payloadRange.lowerBound + 4))
                var cursor = child.payloadRange.lowerBound + 8
                for _ in 0..<count where cursor + 4 <= child.payloadRange.upperBound {
                    let oldVal = Int64(readUInt32BE(from: data, at: cursor))
                    let newVal = UInt32(max(0, oldVal + delta))
                    writeUInt32BE(newVal, into: &data, at: cursor)
                    cursor += 4
                }
            } else if child.type == "co64" && child.payloadRange.count >= 8 {
                let count = Int(readUInt32BE(from: data, at: child.payloadRange.lowerBound + 4))
                var cursor = child.payloadRange.lowerBound + 8
                for _ in 0..<count where cursor + 8 <= child.payloadRange.upperBound {
                    let oldVal = readUInt64BE(from: data, at: cursor)
                    let shifted = delta >= 0 ? oldVal &+ UInt64(delta) : oldVal &- UInt64(-delta)
                    writeUInt64BE(shifted, into: &data, at: cursor)
                    cursor += 8
                }
            }
        }
    }

    private static func isVideoTrack(in data: Data, trakChildren: [MP4Box]) -> Bool {
        guard let mdia = trakChildren.first(where: { $0.type == "mdia" }),
              let hdlr = parseBoxes(in: data, range: mdia.payloadRange).first(where: { $0.type == "hdlr" }),
              hdlr.payloadRange.count >= 12 else {
            return false
        }
        let typeStart = hdlr.payloadRange.lowerBound + 8
        let typeData = data[typeStart..<(typeStart + 4)]
        return String(data: typeData, encoding: .ascii) == "vide"
    }

    private static func parseBoxes(in data: Data, range: Range<Int>) -> [MP4Box] {
        var boxes: [MP4Box] = []
        var offset = range.lowerBound
        while offset + 8 <= range.upperBound {
            let size32 = readUInt32BE(from: data, at: offset)
            let typeBytes = data[(offset + 4)..<(offset + 8)]
            let type = String(data: typeBytes, encoding: .isoLatin1) ?? "????"
            var boxSize: Int
            var headerSize = 8

            if size32 == 1 {
                guard offset + 16 <= range.upperBound else { break }
                boxSize = Int(readUInt64BE(from: data, at: offset + 8))
                headerSize = 16
            } else if size32 == 0 {
                boxSize = range.upperBound - offset
            } else {
                boxSize = Int(size32)
            }

            guard boxSize >= headerSize && offset + boxSize <= range.upperBound else { break }
            boxes.append(MP4Box(type: type, range: offset..<(offset + boxSize), headerSize: headerSize))
            offset += boxSize
        }
        return boxes
    }

    private static func makeBox(type: String, payload: Data) -> Data {
        var box = Data()
        appendUInt32BE(UInt32(8 + payload.count), to: &box)
        box.append(Data(type.utf8.prefix(4)))
        box.append(payload)
        return box
    }

    private static func readUInt32BE(from data: Data, at offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 24) |
        (UInt32(data[offset + 1]) << 16) |
        (UInt32(data[offset + 2]) << 8) |
        UInt32(data[offset + 3])
    }

    private static func readUInt64BE(from data: Data, at offset: Int) -> UInt64 {
        (UInt64(readUInt32BE(from: data, at: offset)) << 32) |
        UInt64(readUInt32BE(from: data, at: offset + 4))
    }

    private static func appendUInt32BE(_ value: UInt32, to data: inout Data) {
        data.append(UInt8((value >> 24) & 0xff))
        data.append(UInt8((value >> 16) & 0xff))
        data.append(UInt8((value >> 8) & 0xff))
        data.append(UInt8(value & 0xff))
    }

    private static func appendInt32BE(_ value: Int32, to data: inout Data) {
        appendUInt32BE(UInt32(bitPattern: value), to: &data)
    }

    private static func writeUInt32BE(_ value: UInt32, into data: inout Data, at offset: Int) {
        data[offset] = UInt8((value >> 24) & 0xff)
        data[offset + 1] = UInt8((value >> 16) & 0xff)
        data[offset + 2] = UInt8((value >> 8) & 0xff)
        data[offset + 3] = UInt8(value & 0xff)
    }

    private static func writeUInt64BE(_ value: UInt64, into data: inout Data, at offset: Int) {
        writeUInt32BE(UInt32((value >> 32) & 0xffff_ffff), into: &data, at: offset)
        writeUInt32BE(UInt32(value & 0xffff_ffff), into: &data, at: offset + 4)
    }

    private static func fixed16x16(_ degrees: Double) -> Int32 {
        Int32((degrees * 65536.0).rounded())
    }

    private static func escapeXML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
