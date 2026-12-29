// Pure-Cluster WebSocket Client (RFC 6455 Handshake + Frame Encode/Decode)
import std.sysutil
import std.net

fn ws_build_handshake(host: string, path: string, key_b64: string) -> string:
    p := path if path != "" else "/"
    k := key_b64 if key_b64 != "" else "dGhlIHNhbXBsZSBub25jZQ=="
    return "GET " + p + " HTTP/1.1\r\nHost: " + host + "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: " + k + "\r\nSec-WebSocket-Version: 13\r\n\r\n"

fn ws_encode_text_frame(msg: string, masked: int) -> vector[int]:
    out := vector[int]()
    // FIN=1, opcode=1 (text) -> 0x81
    list_push(out, 129)
    n := string_length(msg)
    m_bit := 128 if masked != 0 else 0
    if n < 126:
        list_push(out, m_bit | n)
    elif n < 65536:
        list_push(out, m_bit | 126)
        list_push(out, (n >> 8) & 255)
        list_push(out, n & 255)
    else:
        list_push(out, m_bit | 127)
        i := 7
        while i >= 0:
            list_push(out, (n >> (i * 8)) & 255)
            i = i - 1
    mkey := [55, 19, 173, 92]
    if masked != 0:
        list_push(out, mkey[(0)])
        list_push(out, mkey[(1)])
        list_push(out, mkey[(2)])
        list_push(out, mkey[(3)])
    j := 0
    while j < n:
        b := byte_at(msg, j) & 255
        if masked != 0:
            b = b ^ mkey[(j % 4)]
        list_push(out, b)
        j = j + 1
    return out

fn ws_decode_text_frame(raw: vector[int]) -> string:
    n := list_size(raw)
    if n < 2: return ""
    b1 := raw[(1)] & 255
    is_masked := (b1 & 128) != 0
    plen := b1 & 127
    pos := 2
    if plen == 126:
        if n < 4: return ""
        plen = ((raw[(2)] & 255) << 8) | (raw[(3)] & 255)
        pos = 4
    elif plen == 127:
        if n < 10: return ""
        plen = ((raw[(6)] & 255) << 24) | ((raw[(7)] & 255) << 16) | ((raw[(8)] & 255) << 8) | (raw[(9)] & 255)
        pos = 10
    mkey := [0, 0, 0, 0]
    if is_masked:
        if pos + 4 > n: return ""
        mkey[(0)] = raw[(pos)] & 255
        mkey[(1)] = raw[(pos + 1)] & 255
        mkey[(2)] = raw[(pos + 2)] & 255
        mkey[(3)] = raw[(pos + 3)] & 255
        pos = pos + 4
    out := ""
    cb := mem_alloc(2)
    i := 0
    while i < plen and (pos + i) < n:
        b := raw[(pos + i)] & 255
        if is_masked:
            b = b ^ mkey[(i % 4)]
        ptr_write_u8(cb, b)
        out = out + str_from_parts(cb, 1)
        i = i + 1
    mem_free(cb)
    return out
