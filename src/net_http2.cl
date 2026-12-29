// Pure-Cluster HTTP/2 Client (RFC 9113 Framing + RFC 7541 HPACK Static Table + Stream State)
import std.sysutil

model H2Frame:
    length: int
    ftype: int
    flags: int
    stream_id: int
    payload: vector[int]

fn h2_preface() -> string:
    return "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"

fn h2_encode_frame(ftype: int, flags: int, stream_id: int, payload: vector[int]) -> vector[int]:
    plen := list_size(payload)
    out := vector[int]()
    list_push(out, (plen >> 16) & 255)
    list_push(out, (plen >> 8) & 255)
    list_push(out, plen & 255)
    list_push(out, ftype & 255)
    list_push(out, flags & 255)
    sid := stream_id & 2147483647
    list_push(out, (sid >> 24) & 255)
    list_push(out, (sid >> 16) & 255)
    list_push(out, (sid >> 8) & 255)
    list_push(out, sid & 255)
    i := 0
    while i < plen:
        list_push(out, payload[(i)] & 255)
        i = i + 1
    return out

fn h2_settings_frame() -> vector[int]:
    // Empty client SETTINGS frame (type=4, flags=0, stream=0)
    return h2_encode_frame(4, 0, 0, vector[int]())

fn h2_settings_ack_frame() -> vector[int]:
    return h2_encode_frame(4, 1, 0, vector[int]())

fn h2_window_update_frame(stream_id: int, inc: int) -> vector[int]:
    p := vector[int]()
    v := inc & 2147483647
    list_push(p, (v >> 24) & 255)
    list_push(p, (v >> 16) & 255)
    list_push(p, (v >> 8) & 255)
    list_push(p, v & 255)
    return h2_encode_frame(8, 0, stream_id, p)

fn _h2_push_str(&buf: vector[int], s: string):
    n := string_length(s)
    // Length < 127 without Huffman (bit 7 = 0)
    list_push(buf, n & 127)
    i := 0
    while i < n:
        list_push(buf, byte_at(s, i) & 255)
        i = i + 1

fn h2_hpack_encode_get(scheme: string, authority: string, path: string) -> vector[int]:
    // RFC 7541 static table indexed/literal without indexing
    blk := vector[int]()
    // :method GET -> static index 2 (0x82)
    list_push(blk, 130)
    // :scheme http (index 6 = 0x86) or https (index 7 = 0x87)
    if scheme == "https":
        list_push(blk, 135)
    else:
        list_push(blk, 134)
    // :path / (index 4 = 0x84) or literal with index 4
    if path == "/":
        list_push(blk, 132)
    else:
        list_push(blk, 4)
        _h2_push_str(&blk, path)
    // :authority literal with static name index 1
    list_push(blk, 1)
    _h2_push_str(&blk, authority)
    // user-agent literal with static name index 58
    list_push(blk, 58)
    _h2_push_str(&blk, "cluster-browser/1.0")
    return blk

fn h2_decode_frames(raw: vector[int]) -> vector[H2Frame]:
    frames := vector[H2Frame]()
    pos := 0
    n := list_size(raw)
    while pos + 9 <= n:
        flen := ((raw[(pos)] & 255) << 16) | ((raw[(pos + 1)] & 255) << 8) | (raw[(pos + 2)] & 255)
        ft := raw[(pos + 3)] & 255
        fl := raw[(pos + 4)] & 255
        sid := ((raw[(pos + 5)] & 127) << 24) | ((raw[(pos + 6)] & 255) << 16) | ((raw[(pos + 7)] & 255) << 8) | (raw[(pos + 8)] & 255)
        pos = pos + 9
        if pos + flen > n: break
        pl := vector[int]()
        i := 0
        while i < flen:
            list_push(pl, raw[(pos + i)] & 255)
            i = i + 1
        list_push(frames, H2Frame(flen, ft, fl, sid, pl))
        pos = pos + flen
    return frames
