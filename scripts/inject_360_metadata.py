#!/usr/bin/env python3
"""Reference MP4 Spherical Video V1+V2 injector & verifier mirroring SphericalMetadataInjector.swift."""

from __future__ import annotations

import struct
import sys
from pathlib import Path

V1_UUID = bytes.fromhex("ffcc8263f8554a938814587a02521fdd")
VISUAL_TYPES = {b"avc1", b"avc3", b"hvc1", b"hev1", b"mp4v", b"av01", b"vp09"}


def make_box(box_type: bytes, payload: bytes) -> bytes:
    return struct.pack(">I", 8 + len(payload)) + box_type[:4] + payload


def parse_boxes(data: bytes, start: int, end: int) -> list[tuple[bytes, int, int, int]]:
    out = []
    pos = start
    while pos + 8 <= end:
        size32 = struct.unpack_from(">I", data, pos)[0]
        btype = data[pos + 4 : pos + 8]
        hdr = 8
        if size32 == 1:
            size = struct.unpack_from(">Q", data, pos + 8)[0]
            hdr = 16
        elif size32 == 0:
            size = end - pos
        else:
            size = size32
        if size < hdr or pos + size > end:
            break
        out.append((btype, pos, pos + size, hdr))
        pos += size
    return out


def make_v1_uuid(software: str = "ViralCut Studio 1.0", stereo: str = "mono") -> bytes:
    xml = (
        '<?xml version="1.0"?>'
        '<rdf:SphericalVideo '
        'xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" '
        'xmlns:GSpherical="http://ns.google.com/videos/1.0/spherical/">'
        "<GSpherical:Spherical>true</GSpherical:Spherical>"
        "<GSpherical:Stitched>true</GSpherical:Stitched>"
        f"<GSpherical:StitchingSoftware>{software}</GSpherical:StitchingSoftware>"
        "<GSpherical:ProjectionType>equirectangular</GSpherical:ProjectionType>"
        f"<GSpherical:StereoMode>{stereo}</GSpherical:StereoMode>"
        "</rdf:SphericalVideo>"
    )
    return make_box(b"uuid", V1_UUID + xml.encode("utf-8"))


def make_sv3d(software: str = "ViralCut Studio 1.0") -> bytes:
    svhd = make_box(b"svhd", b"\x00\x00\x00\x00" + software.encode("utf-8") + b"\x00")
    prhd = make_box(b"prhd", struct.pack(">4siii", b"\x00\x00\x00\x00", 0, 0, 0))
    equi = make_box(b"equi", struct.pack(">4sIIII", b"\x00\x00\x00\x00", 0, 0, 0, 0))
    proj = make_box(b"proj", prhd + equi)
    return make_box(b"sv3d", svhd + proj)


def make_st3d(mode: int = 0) -> bytes:
    return make_box(b"st3d", struct.pack(">4sB", b"\x00\x00\x00\x00", mode))


def is_video_trak(data: bytes, start: int, end: int) -> bool:
    for btype, s, e, hdr in parse_boxes(data, start, end):
        if btype == b"mdia":
            for mtype, ms, me, mhdr in parse_boxes(data, s + hdr, e):
                if mtype == b"hdlr" and me - (ms + mhdr) >= 12:
                    return data[ms + mhdr + 8 : ms + mhdr + 12] == b"vide"
    return False


def shift_offsets(buf: bytearray, start: int, end: int, delta: int) -> None:
    for btype, s, e, hdr in parse_boxes(buf, start, end):
        ps = s + hdr
        if btype in (b"trak", b"mdia", b"minf", b"stbl"):
            shift_offsets(buf, ps, e, delta)
        elif btype == b"stco" and e - ps >= 8:
            count = struct.unpack_from(">I", buf, ps + 4)[0]
            for i in range(count):
                off = ps + 8 + i * 4
                if off + 4 <= e:
                    old = struct.unpack_from(">I", buf, off)[0]
                    struct.pack_into(">I", buf, off, old + delta)
        elif btype == b"co64" and e - ps >= 8:
            count = struct.unpack_from(">I", buf, ps + 4)[0]
            for i in range(count):
                off = ps + 8 + i * 8
                if off + 8 <= e:
                    old = struct.unpack_from(">Q", buf, off)[0]
                    struct.pack_into(">Q", buf, off, old + delta)


def inject_mp4(data: bytes) -> bytes:
    top = parse_boxes(data, 0, len(data))
    moov_idx = next(i for i, b in enumerate(top) if b[0] == b"moov")
    mdat_idx = next((i for i, b in enumerate(top) if b[0] == b"mdat"), None)
    moov_before_mdat = mdat_idx is not None and moov_idx < mdat_idx

    _, ms, me, mhdr = top[moov_idx]
    moov_payload = bytearray()
    for btype, s, e, hdr in parse_boxes(data, ms + mhdr, me):
        if btype == b"trak":
            video = is_video_trak(data, s + hdr, e)
            trak_payload = bytearray()
            for ct, cs, ce, chdr in parse_boxes(data, s + hdr, e):
                if ct == b"uuid" and ce - (cs + chdr) >= 16 and data[cs + chdr : cs + chdr + 16] == V1_UUID:
                    continue
                if video and ct == b"mdia":
                    mdia_payload = bytearray()
                    for mt, mcs, mce, mchdr in parse_boxes(data, cs + chdr, ce):
                        if mt == b"minf":
                            minf_payload = bytearray()
                            for nt, ncs, nce, nchdr in parse_boxes(data, mcs + mchdr, mce):
                                if nt == b"stbl":
                                    stbl_payload = bytearray()
                                    for st, scs, sce, schdr in parse_boxes(data, ncs + nchdr, nce):
                                        if st == b"stsd":
                                            sps = scs + schdr
                                            stsd_payload = bytearray(data[sps : sps + 8])
                                            for et, ecs, ece, echdr in parse_boxes(data, sps + 8, sce):
                                                if et in VISUAL_TYPES and ece - (ecs + echdr) >= 78:
                                                    ep = ecs + echdr
                                                    sample = bytearray(data[ep : ep + 78])
                                                    for bt, bcs, bce, _ in parse_boxes(data, ep + 78, ece):
                                                        if bt not in (b"st3d", b"sv3d"):
                                                            sample += data[bcs:bce]
                                                    sample += make_st3d(0)
                                                    sample += make_sv3d()
                                                    stsd_payload += make_box(et, bytes(sample))
                                                else:
                                                    stsd_payload += data[ecs:ece]
                                            stbl_payload += make_box(b"stsd", bytes(stsd_payload))
                                        else:
                                            stbl_payload += data[scs:sce]
                                    minf_payload += make_box(b"stbl", bytes(stbl_payload))
                                else:
                                    minf_payload += data[ncs:nce]
                            mdia_payload += make_box(b"minf", bytes(minf_payload))
                        else:
                            mdia_payload += data[mcs:mce]
                    trak_payload += make_box(b"mdia", bytes(mdia_payload))
                else:
                    trak_payload += data[cs:ce]
            if video:
                trak_payload += make_v1_uuid()
            moov_payload += make_box(b"trak", bytes(trak_payload))
        else:
            moov_payload += data[s:e]

    new_moov = bytearray(make_box(b"moov", bytes(moov_payload)))
    delta = len(new_moov) - (me - ms)
    if moov_before_mdat and delta != 0:
        shift_offsets(new_moov, 8, len(new_moov), delta)

    out = bytearray()
    for i, (_, s, e, _) in enumerate(top):
        out += new_moov if i == moov_idx else data[s:e]
    return bytes(out)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print("Usage: inject_360_metadata.py <input.mp4> <output.mp4>")
        sys.exit(1)
    raw = Path(sys.argv[1]).read_bytes()
    Path(sys.argv[2]).write_bytes(inject_mp4(raw))
    print(f"Injected V1+V2 360 metadata into {sys.argv[2]}")
