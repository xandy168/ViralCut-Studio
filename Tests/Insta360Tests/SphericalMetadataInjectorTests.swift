import XCTest
@testable import ViralCutInsta360

final class SphericalMetadataInjectorTests: XCTestCase {
    func testInjectsV1AndV2AndShiftsFaststartSTCOOffsets() throws {
        let syntheticMP4 = Self.buildSyntheticFaststartMP4(initialOffset: 0x0000_0200)
        let before = SphericalMetadataInjector.inspect(mp4Data: syntheticMP4)
        XCTAssertFalse(before.hasV1UUIDBox)
        XCTAssertFalse(before.hasV2SV3DBox)
        XCTAssertTrue(before.moovBeforeMdat)
        XCTAssertEqual(before.videoTrackCount, 1)

        let injected = try SphericalMetadataInjector.inject(
            mp4Data: syntheticMP4,
            options: SphericalMetadataOptions(
                includeV1UUIDBox: true,
                includeV2SV3DBox: true,
                stereoMode: .mono,
                initialYawDegrees: 15
            )
        )

        let after = SphericalMetadataInjector.inspect(mp4Data: injected)
        XCTAssertTrue(after.hasV1UUIDBox)
        XCTAssertTrue(after.hasV2SV3DBox)
        XCTAssertTrue(after.hasST3DBox)
        XCTAssertEqual(after.videoTrackCount, 1)

        let delta = injected.count - syntheticMP4.count
        XCTAssertGreaterThan(delta, 100)

        let shiftedOffset = Self.readFirstSTCO(from: injected)
        XCTAssertEqual(shiftedOffset, 0x0000_0200 + UInt32(delta))

        // Idempotency: re-injecting replaces V1/V2 boxes instead of doubling them
        let reinjected = try SphericalMetadataInjector.inject(mp4Data: injected)
        XCTAssertEqual(reinjected.count, injected.count)
    }

    // MARK: - Minimal Valid ISOBMFF Fixture Builder

    private static func makeBox(_ type: String, payload: Data) -> Data {
        var d = Data()
        var be = UInt32(8 + payload.count).bigEndian
        d.append(Data(bytes: &be, count: 4))
        d.append(Data(type.utf8.prefix(4)))
        d.append(payload)
        return d
    }

    private static func buildSyntheticFaststartMP4(initialOffset: UInt32) -> Data {
        let ftyp = makeBox("ftyp", payload: Data("isom\0\0\u{02}\0isommp41".utf8))
        var hdlrPayload = Data(count: 24)
        hdlrPayload.replaceSubrange(8..<12, with: Data("vide".utf8))
        let hdlr = makeBox("hdlr", payload: hdlrPayload)

        var avc1Payload = Data(count: 78) // minimal visual sample entry header
        let avc1 = makeBox("avc1", payload: avc1Payload)

        var stsdPayload = Data([0, 0, 0, 0, 0, 0, 0, 1]) // version/flags + entry_count = 1
        stsdPayload.append(avc1)
        let stsd = makeBox("stsd", payload: stsdPayload)

        var stcoPayload = Data([0, 0, 0, 0, 0, 0, 0, 1])
        var offBE = initialOffset.bigEndian
        stcoPayload.append(Data(bytes: &offBE, count: 4))
        let stco = makeBox("stco", payload: stcoPayload)

        let stbl = makeBox("stbl", payload: stsd + stco)
        let minf = makeBox("minf", payload: stbl)
        let mdia = makeBox("mdia", payload: hdlr + minf)
        let trak = makeBox("trak", payload: mdia)
        let moov = makeBox("moov", payload: trak)
        let mdat = makeBox("mdat", payload: Data(repeating: 0xAA, count: 64))
        return ftyp + moov + mdat
    }

    private static func readFirstSTCO(from data: Data) -> UInt32 {
        let marker = Data("stco".utf8)
        guard let range = data.range(of: marker) else { return 0 }
        let valueStart = range.upperBound + 8
        return data[valueStart..<(valueStart + 4)].reduce(0) { ($0 << 8) | UInt32($1) }
    }
}
