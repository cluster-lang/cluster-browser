// Pure-Cluster SFNT / TrueType (.ttf) Font Parser & Outline Rasterizer
import std.fs
import std.sysutil

model TtfFont:
    loaded: int
    data: vector[int]
    units_per_em: int
    loc_fmt: int
    num_glyphs: int
    cmap_off: int
    loca_off: int
    glyf_off: int
    hmtx_off: int

fn _ttf_u16(&d: vector[int], off: int) -> int:
    if off < 0 or off + 1 >= list_size(d): return 0
    return ((d[(off)] & 255) << 8) | (d[(off + 1)] & 255)

fn _ttf_i16(&d: vector[int], off: int) -> int:
    v := _ttf_u16(&d, off)
    if v >= 32768: return v - 65536
    return v

fn _ttf_u32(&d: vector[int], off: int) -> int:
    if off < 0 or off + 3 >= list_size(d): return 0
    return ((d[(off)] & 255) << 24) | ((d[(off + 1)] & 255) << 16) | ((d[(off + 2)] & 255) << 8) | (d[(off + 3)] & 255)

fn _ttf_tag(&d: vector[int], off: int) -> string:
    if off < 0 or off + 3 >= list_size(d): return ""
    b := mem_alloc(5)
    ptr_write_u8(b, d[(off)] & 255)
    ptr_write_u8(ptr_add(b, 1), d[(off + 1)] & 255)
    ptr_write_u8(ptr_add(b, 2), d[(off + 2)] & 255)
    ptr_write_u8(ptr_add(b, 3), d[(off + 3)] & 255)
    ptr_write_u8(ptr_add(b, 4), 0)
    s := str_from_parts(b, 4)
    mem_free(b)
    return s

fn ttf_load(path: string) -> TtfFont:
    f := TtfFont(loaded: 0, data: vector[int](), units_per_em: 1000, loc_fmt: 0, num_glyphs: 0, cmap_off: -1, loca_off: -1, glyf_off: -1, hmtx_off: -1)
    if path == "" or path_exists(path) == 0: return f
    f.data = fs_read_bytes(path)
    if list_size(f.data) < 64: return f
    nt := _ttf_u16(&f.data, 4)
    head_off := -1
    maxp_off := -1
    i := 0
    while i < nt:
        toff := 12 + i * 16
        tg := _ttf_tag(&f.data, toff)
        off := _ttf_u32(&f.data, toff + 8)
        if tg == "head": head_off = off
        elif tg == "maxp": maxp_off = off
        elif tg == "cmap": f.cmap_off = off
        elif tg == "loca": f.loca_off = off
        elif tg == "glyf": f.glyf_off = off
        elif tg == "hmtx": f.hmtx_off = off
        i = i + 1
    if head_off >= 0:
        f.units_per_em = _ttf_u16(&f.data, head_off + 18)
        if f.units_per_em <= 0: f.units_per_em = 1000
        f.loc_fmt = _ttf_u16(&f.data, head_off + 50)
    if maxp_off >= 0:
        f.num_glyphs = _ttf_u16(&f.data, maxp_off + 4)
    if f.cmap_off >= 0 and f.loca_off >= 0 and f.glyf_off >= 0:
        f.loaded = 1
    return f

fn ttf_glyph_id(&f: TtfFont, cp: int) -> int:
    if f.loaded == 0 or f.cmap_off < 0: return 0
    nt := _ttf_u16(&f.data, f.cmap_off + 2)
    i := 0
    while i < nt:
        sub := f.cmap_off + _ttf_u32(&f.data, f.cmap_off + 4 + i * 8 + 4)
        fmt := _ttf_u16(&f.data, sub)
        if fmt == 4:
            seg_cnt := _ttf_u16(&f.data, sub + 6) / 2
            end_arr := sub + 14
            start_arr := end_arr + seg_cnt * 2 + 2
            delta_arr := start_arr + seg_cnt * 2
            range_arr := delta_arr + seg_cnt * 2
            s := 0
            while s < seg_cnt:
                ec := _ttf_u16(&f.data, end_arr + s * 2)
                sc := _ttf_u16(&f.data, start_arr + s * 2)
                if cp >= sc and cp <= ec:
                    ro := _ttf_u16(&f.data, range_arr + s * 2)
                    if ro == 0:
                        return (cp + _ttf_i16(&f.data, delta_arr + s * 2)) & 65535
                    gidx_off := range_arr + s * 2 + ro + (cp - sc) * 2
                    return _ttf_u16(&f.data, gidx_off)
                s = s + 1
        i = i + 1
    return 0

fn ttf_glyph_advance(&f: TtfFont, gid: int, px_size: int) -> int:
    if f.loaded == 0 or f.hmtx_off < 0: return (px_size * 6) / 10
    adv := _ttf_u16(&f.data, f.hmtx_off + gid * 4)
    w := (adv * px_size) / f.units_per_em
    return w if w > 2 else (px_size / 2)

fn _ttf_glyf_offset(&f: TtfFont, gid: int) -> int:
    if f.loaded == 0 or gid < 0 or gid >= f.num_glyphs: return -1
    if f.loc_fmt == 0:
        o0 := _ttf_u16(&f.data, f.loca_off + gid * 2) * 2
        o1 := _ttf_u16(&f.data, f.loca_off + (gid + 1) * 2) * 2
        return -1 if o0 == o1 else (f.glyf_off + o0)
    o0 := _ttf_u32(&f.data, f.loca_off + gid * 4)
    o1 := _ttf_u32(&f.data, f.loca_off + (gid + 1) * 4)
    return -1 if o0 == o1 else (f.glyf_off + o0)

fn ttf_draw_glyph(&f: TtfFont, gid: int, buf: ptr, bw: int, bh: int, gx: int, gy: int, px_size: int, r: int, g: int, b: int) -> int:
    adv := ttf_glyph_advance(&f, gid, px_size)
    goff := _ttf_glyf_offset(&f, gid)
    if goff < 0: return adv
    nc := _ttf_i16(&f.data, goff)
    if nc <= 0 or nc > 32: return adv
    ends := vector[int]()
    ci := 0
    while ci < nc:
        list_push(ends, _ttf_u16(&f.data, goff + 10 + ci * 2))
        ci = ci + 1
    npts := ends[(nc - 1)] + 1
    if npts <= 0 or npts > 512: return adv
    inst_len := _ttf_u16(&f.data, goff + 10 + nc * 2)
    p := goff + 12 + nc * 2 + inst_len
    flags := vector[int]()
    while list_size(flags) < npts and p < list_size(f.data):
        fl := f.data[(p)] & 255
        p = p + 1
        list_push(flags, fl)
        if (fl & 8) != 0 and p < list_size(f.data):
            rep := f.data[(p)] & 255
            p = p + 1
            ri := 0
            while ri < rep and list_size(flags) < npts:
                list_push(flags, fl)
                ri = ri + 1
    xs := vector[int]()
    cx := 0
    i := 0
    while i < npts:
        fl := flags[(i)]
        dx := 0
        if (fl & 2) != 0:
            v := f.data[(p)] & 255
            p = p + 1
            dx = v if (fl & 16) != 0 else -v
        elif (fl & 16) == 0:
            dx = _ttf_i16(&f.data, p)
            p = p + 2
        cx = cx + dx
        list_push(xs, gx + (cx * px_size) / f.units_per_em)
        i = i + 1
    ys := vector[int]()
    cy := 0
    i = 0
    while i < npts:
        fl := flags[(i)]
        dy := 0
        if (fl & 4) != 0:
            v := f.data[(p)] & 255
            p = p + 1
            dy = v if (fl & 32) != 0 else -v
        elif (fl & 32) == 0:
            dy = _ttf_i16(&f.data, p)
            p = p + 2
        cy = cy + dy
        list_push(ys, gy + px_size - (cy * px_size) / f.units_per_em)
        i = i + 1
    // Scanline even-odd polygon fill across glyph bounding box
    sy := gy - 2
    ey := gy + px_size + 4
    if sy < 0: sy = 0
    if ey > bh: ey = bh
    y := sy
    while y < ey:
        xs_hit := vector[int]()
        c_start := 0
        ci = 0
        while ci < nc:
            c_end := ends[(ci)]
            k := c_start
            while k <= c_end:
                nxt := c_start if k == c_end else (k + 1)
                y0 := ys[(k)]
                y1 := ys[(nxt)]
                if (y0 <= y and y1 > y) or (y1 <= y and y0 > y):
                    ix := xs[(k)] + ((y - y0) * (xs[(nxt)] - xs[(k)])) / (y1 - y0)
                    list_push(xs_hit, ix)
                k = k + 1
            c_start = c_end + 1
            ci = ci + 1
        // Sort x intersections
        si := 1
        while si < list_size(xs_hit):
            xv := xs_hit[(si)]
            sk := si - 1
            while sk >= 0 and xs_hit[(sk)] > xv:
                xs_hit[(sk + 1)] = xs_hit[(sk)]
                sk = sk - 1
            xs_hit[(sk + 1)] = xv
            si = si + 1
        hi := 0
        while hi + 1 < list_size(xs_hit):
            x0 := xs_hit[(hi)]
            x1 := xs_hit[(hi + 1)]
            if x0 < 0: x0 = 0
            if x1 >= bw: x1 = bw - 1
            xx := x0
            while xx <= x1:
                off := (y * bw + xx) * 3
                ptr_write_u8(ptr_add(buf, off), r & 255)
                ptr_write_u8(ptr_add(buf, off + 1), g & 255)
                ptr_write_u8(ptr_add(buf, off + 2), b & 255)
                xx = xx + 1
            hi = hi + 2
        y = y + 1
    return adv

fn ttf_draw_text(&f: TtfFont, buf: ptr, bw: int, bh: int, x0: int, y0: int, txt: string, px_size: int, r: int, g: int, b: int):
    cx := x0
    i := 0
    while i < string_length(txt):
        ch := byte_at(txt, i)
        if cx + px_size >= bw: break
        gid := ttf_glyph_id(&f, ch)
        adv := ttf_draw_glyph(&f, gid, buf, bw, bh, cx, y0, px_size, r, g, b)
        cx = cx + adv
        i = i + 1
