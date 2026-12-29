// Extended Mega-Plan Helpers for cluster-browser (Vision, API/HAR, Flows, Tables, Safety, Observability)
import std.net
import std.fs
import std.sysutil
import std.image
import std.crypt
import model
import net_fetch
import dom
import dom_arena
import js_vm
import web_api
import render
import search

fn ext_b64_encode_file(fpath: string) -> string:
    if fpath == "" or fs_is_file(fpath) == 0: return ""
    bv := fs_read_bytes(fpath)
    n := list_size(bv)
    if n <= 0: return ""
    buf := mem_alloc(n)
    i := 0
    while i < n:
        ptr_write_u8(ptr_add(buf, i), bv[(i)] & 255)
        i = i + 1
    out := base64_encode_ptr(buf, n)
    mem_free(buf)
    return out

fn ext_visual_diff_png(p1: string, p2: string, diff_out: string) -> string:
    if fs_is_file(p1) == 0 or fs_is_file(p2) == 0:
        return "{\"ok\":false,\"error\":{\"code\":\"FILE_NOT_FOUND\",\"message\":\"Missing image path for visual diff\"}}"
    im1 := image_read_png(p1)
    im2 := image_read_png(p2)
    w := im1.width if im1.width < im2.width else im2.width
    h := im1.height if im1.height < im2.height else im2.height
    if w <= 0 or h <= 0:
        return "{\"ok\":false,\"error\":{\"code\":\"INVALID_PARAMS\",\"message\":\"Invalid PNG dimensions\"}}"
    changed := 0
    min_x := w
    min_y := h
    max_x := -1
    max_y := -1
    out_px := mem_alloc(w * h * 3)
    y := 0
    while y < h:
        x := 0
        while x < w:
            idx1 := (y * im1.width + x) * 3
            idx2 := (y * im2.width + x) * 3
            r1 := ptr_read_u8(ptr_add(im1.pixels, idx1)) & 255
            g1 := ptr_read_u8(ptr_add(im1.pixels, idx1 + 1)) & 255
            b1 := ptr_read_u8(ptr_add(im1.pixels, idx1 + 2)) & 255
            r2 := ptr_read_u8(ptr_add(im2.pixels, idx2)) & 255
            g2 := ptr_read_u8(ptr_add(im2.pixels, idx2 + 1)) & 255
            b2 := ptr_read_u8(ptr_add(im2.pixels, idx2 + 2)) & 255
            oidx := (y * w + x) * 3
            dr := r1 - r2 if r1 >= r2 else r2 - r1
            dg := g1 - g2 if g1 >= g2 else g2 - g1
            db := b1 - b2 if b1 >= b2 else b2 - b1
            if dr + dg + db > 24:
                changed = changed + 1
                if x < min_x: min_x = x
                if y < min_y: min_y = y
                if x > max_x: max_x = x
                if y > max_y: max_y = y
                ptr_write_u8(ptr_add(out_px, oidx), 255)
                ptr_write_u8(ptr_add(out_px, oidx + 1), 32)
                ptr_write_u8(ptr_add(out_px, oidx + 2), 64)
            else:
                ptr_write_u8(ptr_add(out_px, oidx), r2 / 2)
                ptr_write_u8(ptr_add(out_px, oidx + 1), g2 / 2)
                ptr_write_u8(ptr_add(out_px, oidx + 2), b2 / 2)
            x = x + 1
        y = y + 1
    if diff_out != "":
        _ := image_write_png_compressed(diff_out, w, h, out_px)
    mem_free(out_px)
    mem_free(im1.pixels)
    mem_free(im2.pixels)
    total := w * h
    pct := (changed * 100) / (total if total > 0 else 1)
    bw := (max_x - min_x + 1) if max_x >= min_x else 0
    bh := (max_y - min_y + 1) if max_y >= min_y else 0
    bx := min_x if max_x >= min_x else 0
    by := min_y if max_y >= min_y else 0
    return "{\"ok\":true,\"changed_pixels\":" + str(changed) + ",\"percent_changed\":" + str(pct) + ",\"bbox\":{\"x\":" + str(bx) + ",\"y\":" + str(by) + ",\"w\":" + str(bw) + ",\"h\":" + str(bh) + "},\"diff_path\":\"" + br_json_escape(diff_out) + "\"}"

fn ext_redact_pii(s: string) -> string:
    r := s
    if sys_str_find_from(r, "Bearer ", 0) >= 0:
        bp := sys_str_find_from(r, "Bearer ", 0)
        r = substring(r, 0, bp + 7) + "[REDACTED]"
    return r

fn ext_extractive_summary(md: string, max_chars: int) -> string:
    lines := sys_str_split_lines(md)
    cands := vector[string]()
    scores := vector[int]()
    i := 0
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        if ln != "":
            sc := 1
            if sys_str_starts(ln, "#") != 0: sc = sc + 5
            if i < 3: sc = sc + 3
            if string_length(ln) >= 25 and string_length(ln) <= 200: sc = sc + 2
            list_push(cands, ln)
            list_push(scores, sc)
        i = i + 1
    nc := list_size(cands)
    if nc <= 1: return br_chunk_text(md, 0, max_chars)
    limit := nc / 2
    if limit < 1: limit = 1
    if limit > 5: limit = 5
    out := ""
    picked := 0
    j := 0
    while j < nc and picked < limit:
        if scores[(j)] >= 3 or j == 0:
            if string_length(out) + string_length(cands[(j)]) + 1 > max_chars: break
            out = out + cands[(j)] + "\n"
            picked = picked + 1
        j = j + 1
    if out == "": return br_chunk_text(cands[(0)], 0, max_chars)
    return sys_str_trim(out)

fn ext_xor_crypt(data: string, key: string) -> string:
    k := key if key != "" else "cluster-browser-default-key"
    kn := string_length(k)
    n := string_length(data)
    buf := mem_alloc(n)
    i := 0
    while i < n:
        b := (byte_at(data, i) ^ byte_at(k, i % kn)) & 255
        ptr_write_u8(ptr_add(buf, i), b)
        i = i + 1
    out := base64_encode_ptr(buf, n)
    mem_free(buf)
    return out

fn ext_xor_decrypt(b64: string, key: string) -> string:
    k := key if key != "" else "cluster-browser-default-key"
    kn := string_length(k)
    lp := mem_alloc(8)
    dp := base64_decode_ptr(b64, lp)
    n := ptr_read(lp)
    mem_free(lp)
    if n <= 0: return ""
    i := 0
    while i < n:
        b := (ptr_read_u8(ptr_add(dp, i)) ^ byte_at(k, i % kn)) & 255
        ptr_write_u8(ptr_add(dp, i), b)
        i = i + 1
    return str_from_parts(dp, n)

fn ext_har_from_logs(&sess: BrSession) -> string:
    out := "{\"log\":{\"version\":\"1.2\",\"creator\":{\"name\":\"cluster-browser\",\"version\":\"1.0.0\"},\"entries\":["
    i := 0
    while i < list_size(sess.net_logs):
        nl := sess.net_logs[(i)]
        if i > 0: out = out + ","
        out = out + "{\"request\":{\"method\":\"" + nl.method + "\",\"url\":\"" + br_json_escape(nl.url) + "\",\"headers\":[{\"name\":\"Authorization\",\"value\":\"[REDACTED]\"}]},\"response\":{\"status\":" + str(nl.status) + ",\"bodySize\":" + str(nl.bytes) + "},\"time\":" + str(nl.latency_ms) + "}"
        i = i + 1
    out = out + "]}}"
    return out
