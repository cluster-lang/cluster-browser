// Pure-Cluster Software Framebuffer Renderer (PPM P6) with built-in 5x7 bitmap glyphs
import std.fs
import std.image
import std.sysutil
import model
import dom_arena
import css_engine
import layout_engine
import font_engine

fn _br_put_px(buf: ptr, w: int, h: int, x: int, y: int, r: int, g: int, b: int):
    if x < 0 or y < 0 or x >= w or y >= h: return
    off := (y * w + x) * 3
    ptr_write_u8(ptr_add(buf, off), r & 255)
    ptr_write_u8(ptr_add(buf, off + 1), g & 255)
    ptr_write_u8(ptr_add(buf, off + 2), b & 255)

fn _br_fill_rect(buf: ptr, w: int, h: int, rx: int, ry: int, rw: int, rh: int, r: int, g: int, b: int):
    y := ry
    while y < ry + rh:
        x := rx
        while x < rx + rw:
            _br_put_px(buf, w, h, x, y, r, g, b)
            x = x + 1
        y = y + 1

fn _br_blend_px(buf: ptr, w: int, h: int, x: int, y: int, r: int, g: int, b: int, alpha_100: int):
    if x < 0 or y < 0 or x >= w or y >= h: return
    if alpha_100 >= 100:
        _br_put_px(buf, w, h, x, y, r, g, b)
        return
    if alpha_100 <= 0: return
    off := (y * w + x) * 3
    or0 := ptr_read_u8(ptr_add(buf, off)) & 255
    og0 := ptr_read_u8(ptr_add(buf, off + 1)) & 255
    ob0 := ptr_read_u8(ptr_add(buf, off + 2)) & 255
    inv := 100 - alpha_100
    ptr_write_u8(ptr_add(buf, off), (r * alpha_100 + or0 * inv) / 100)
    ptr_write_u8(ptr_add(buf, off + 1), (g * alpha_100 + og0 * inv) / 100)
    ptr_write_u8(ptr_add(buf, off + 2), (b * alpha_100 + ob0 * inv) / 100)

fn _br_fill_round_rect(buf: ptr, w: int, h: int, rx: int, ry: int, rw: int, rh: int, rad_in: int, r: int, g: int, b: int, alpha_100: int):
    rad := rad_in
    if rad > rw / 2: rad = rw / 2
    if rad > rh / 2: rad = rh / 2
    if rad <= 0 and alpha_100 >= 100:
        _br_fill_rect(buf, w, h, rx, ry, rw, rh, r, g, b)
        return
    yy := 0
    while yy < rh:
        xx := 0
        while xx < rw:
            inside := 1
            if rad > 0:
                dx := 0
                dy := 0
                if xx < rad and yy < rad: dx = rad - xx; dy = rad - yy
                elif xx >= rw - rad and yy < rad: dx = xx - (rw - rad - 1); dy = rad - yy
                elif xx < rad and yy >= rh - rad: dx = rad - xx; dy = yy - (rh - rad - 1)
                elif xx >= rw - rad and yy >= rh - rad: dx = xx - (rw - rad - 1); dy = yy - (rh - rad - 1)
                if dx * dx + dy * dy > rad * rad: inside = 0
            if inside != 0:
                _br_blend_px(buf, w, h, rx + xx, ry + yy, r, g, b, alpha_100)
            xx = xx + 1
        yy = yy + 1

fn _br_put_bgra(buf: ptr, w: int, h: int, x: int, y: int, r: int, g: int, b: int):
    if x < 0 or y < 0 or x >= w or y >= h: return
    off := (y * w + x) * 4
    ptr_write_u8(ptr_add(buf, off), b & 255)
    ptr_write_u8(ptr_add(buf, off + 1), g & 255)
    ptr_write_u8(ptr_add(buf, off + 2), r & 255)
    ptr_write_u8(ptr_add(buf, off + 3), 255)

fn _br_fill_bgra(buf: ptr, w: int, h: int, rx: int, ry: int, rw: int, rh: int, r: int, g: int, b: int):
    y := ry
    while y < ry + rh:
        x := rx
        while x < rx + rw:
            _br_put_bgra(buf, w, h, x, y, r, g, b)
            x = x + 1
        y = y + 1

fn _br_glyph_col(ch: int, col: int) -> int:
    // Compact 5-column 7-row bitmap glyphs for printable ASCII (fallback block for others)
    c := ch
    if c >= 97 and c <= 122: c = c - 32
    if c == 32: return 0
    if c == 65: return [0x7e, 0x09, 0x09, 0x09, 0x7e][(col)]
    if c == 66: return [0x7f, 0x49, 0x49, 0x49, 0x36][(col)]
    if c == 67: return [0x3e, 0x41, 0x41, 0x41, 0x22][(col)]
    if c == 68: return [0x7f, 0x41, 0x41, 0x22, 0x1c][(col)]
    if c == 69: return [0x7f, 0x49, 0x49, 0x49, 0x41][(col)]
    if c == 70: return [0x7f, 0x09, 0x09, 0x09, 0x01][(col)]
    if c == 71: return [0x3e, 0x41, 0x49, 0x49, 0x7a][(col)]
    if c == 72: return [0x7f, 0x08, 0x08, 0x08, 0x7f][(col)]
    if c == 73: return [0x00, 0x41, 0x7f, 0x41, 0x00][(col)]
    if c == 74: return [0x20, 0x40, 0x41, 0x3f, 0x01][(col)]
    if c == 75: return [0x7f, 0x08, 0x14, 0x22, 0x41][(col)]
    if c == 76: return [0x7f, 0x40, 0x40, 0x40, 0x40][(col)]
    if c == 77: return [0x7f, 0x02, 0x0c, 0x02, 0x7f][(col)]
    if c == 78: return [0x7f, 0x04, 0x08, 0x10, 0x7f][(col)]
    if c == 79: return [0x3e, 0x41, 0x41, 0x41, 0x3e][(col)]
    if c == 80: return [0x7f, 0x09, 0x09, 0x09, 0x06][(col)]
    if c == 81: return [0x3e, 0x41, 0x51, 0x21, 0x5e][(col)]
    if c == 82: return [0x7f, 0x09, 0x19, 0x29, 0x46][(col)]
    if c == 83: return [0x46, 0x49, 0x49, 0x49, 0x31][(col)]
    if c == 84: return [0x01, 0x01, 0x7f, 0x01, 0x01][(col)]
    if c == 85: return [0x3f, 0x40, 0x40, 0x40, 0x3f][(col)]
    if c == 86: return [0x1f, 0x20, 0x40, 0x20, 0x1f][(col)]
    if c == 87: return [0x3f, 0x40, 0x38, 0x40, 0x3f][(col)]
    if c == 88: return [0x63, 0x14, 0x08, 0x14, 0x63][(col)]
    if c == 89: return [0x07, 0x08, 0x70, 0x08, 0x07][(col)]
    if c == 90: return [0x61, 0x51, 0x49, 0x45, 0x43][(col)]
    if c >= 48 and c <= 57:
        if c == 48: return [0x3e, 0x51, 0x49, 0x45, 0x3e][(col)]
        if c == 49: return [0x00, 0x42, 0x7f, 0x40, 0x00][(col)]
        if c == 50: return [0x42, 0x61, 0x51, 0x49, 0x46][(col)]
        if c == 51: return [0x21, 0x41, 0x45, 0x4b, 0x31][(col)]
        if c == 52: return [0x18, 0x14, 0x12, 0x7f, 0x10][(col)]
        if c == 53: return [0x27, 0x45, 0x45, 0x45, 0x39][(col)]
        if c == 54: return [0x3c, 0x4a, 0x49, 0x49, 0x30][(col)]
        if c == 55: return [0x01, 0x71, 0x09, 0x05, 0x03][(col)]
        if c == 56: return [0x36, 0x49, 0x49, 0x49, 0x36][(col)]
        return [0x06, 0x49, 0x49, 0x29, 0x1e][(col)]
    if c == 47: return [0x20, 0x10, 0x08, 0x04, 0x02][(col)]
    if c == 58: return [0x00, 0x36, 0x36, 0x00, 0x00][(col)]
    if c == 46: return [0x00, 0x60, 0x60, 0x00, 0x00][(col)]
    if c == 45: return [0x08, 0x08, 0x08, 0x08, 0x08][(col)]
    if c == 91: return [0x00, 0x7f, 0x41, 0x41, 0x00][(col)]
    if c == 93: return [0x00, 0x41, 0x41, 0x7f, 0x00][(col)]
    if c == 61: return [0x14, 0x14, 0x14, 0x14, 0x14][(col)]
    if c == 63: return [0x02, 0x01, 0x51, 0x09, 0x06][(col)]
    return [0x3e, 0x22, 0x22, 0x22, 0x3e][(col)]

fn _br_draw_text_bgra(buf: ptr, w: int, h: int, x0: int, y0: int, txt: string, r: int, g: int, b: int, scale: int):
    n := string_length(txt)
    i := 0
    cx := x0
    while i < n and cx + 6 * scale < w:
        ch := byte_at(txt, i)
        col := 0
        while col < 5:
            bits := _br_glyph_col(ch, col)
            row := 0
            while row < 7:
                if ((bits >> row) & 1) != 0:
                    _br_fill_bgra(buf, w, h, cx + col * scale, y0 + row * scale, scale, scale, r, g, b)
                row = row + 1
            col = col + 1
        cx = cx + 6 * scale
        i = i + 1

fn _br_draw_text(buf: ptr, w: int, h: int, x0: int, y0: int, txt: string, r: int, g: int, b: int, scale: int):
    n := string_length(txt)
    i := 0
    cx := x0
    while i < n and cx + 6 * scale < w:
        ch := byte_at(txt, i)
        col := 0
        while col < 5:
            bits := _br_glyph_col(ch, col)
            row := 0
            while row < 7:
                if ((bits >> row) & 1) != 0:
                    _br_fill_rect(buf, w, h, cx + col * scale, y0 + row * scale, scale, scale, r, g, b)
                row = row + 1
            col = col + 1
        cx = cx + 6 * scale
        i = i + 1

fn br_render_ppm_wh(&page: BrPage, out_path: string, w_in: int, h_in: int) -> int:
    w := 800 if w_in <= 0 else w_in
    h := 600 if h_in <= 0 else h_in
    if w > 2560: w = 2560
    if h > 4096: h = 4096
    px_bytes := w * h * 3
    buf := mem_alloc(px_bytes)
    // Background white
    _br_fill_rect(buf, w, h, 0, 0, w, h, 248, 250, 252)
    // Top browser chrome bar
    _br_fill_rect(buf, w, h, 0, 0, w, 46, 30, 41, 59)
    // URL box
    _br_fill_rect(buf, w, h, 16, 10, w - 32, 26, 255, 255, 255)
    _br_draw_text(buf, w, h, 24, 16, page.url, 15, 23, 42, 2)
    // Page title
    _br_draw_text(buf, w, h, 24, 64, page.title, 15, 23, 42, 2)
    _br_fill_rect(buf, w, h, 24, 86, w - 48, 2, 203, 213, 225)
    // Render first lines of markdown + Set-of-Mark interactive element badges
    lines := sys_str_split_lines(page.markdown)
    y := 104
    li := 0
    while li < list_size(lines) and y < h - 140:
        ln := sys_str_trim(lines[(li)])
        if ln != "":
            if sys_str_starts(ln, "#") != 0:
                _br_draw_text(buf, w, h, 24, y, ln, 30, 64, 175, 2)
                y = y + 24
            else:
                _br_draw_text(buf, w, h, 24, y, ln, 51, 65, 85, 1)
                y = y + 14
        li = li + 1
    // Set-of-Mark (SoM) numbered bounding boxes for vision LLMs
    ei := 0
    bx := 24
    by := y + 10
    while ei < list_size(page.elems) and by < h - 28:
        e := page.elems[(ei)]
        lbl := "[" + str(e.id) + "] " + e.text
        bw := string_length(lbl) * 6 + 10
        if bw > 220: bw = 220
        if bx + bw > w - 24:
            bx = 24
            by = by + 22
        if by >= h - 28: break
        _br_fill_rect(buf, w, h, bx, by, bw, 16, 219, 234, 254)
        _br_draw_text(buf, w, h, bx + 4, by + 4, lbl, 29, 78, 216, 1)
        bx = bx + bw + 8
        ei = ei + 1

    if sys_str_ends(sys_str_lower(out_path), ".png") != 0:
        rc := image_write_png_compressed(out_path, w, h, buf)
        mem_free(buf)
        return rc

    hdr := f"P6\n{w} {h}\n255\n"
    hlen := string_length(hdr)
    out_v := vector[int]()
    hi := 0
    while hi < hlen:
        list_push(out_v, byte_at(hdr, hi))
        hi = hi + 1
    pi := 0
    while pi < px_bytes:
        list_push(out_v, ptr_read_u8(ptr_add(buf, pi)) & 255)
        pi = pi + 1
    mem_free(buf)
    return fs_write_bytes(out_path, &out_v)

fn br_render_ppm(&page: BrPage, out_path: string) -> int:
    return br_render_ppm_wh(&page, out_path, 800, 600)

fn _br_paint_svg(&t: DomTree, svg_id: int, buf: ptr, w: int, h: int, ox: int, oy: int):
    ch := t.nodes[(svg_id)].children
    i := 0
    while i < list_size(ch):
        cid := ch[(i)]
        nd := t.nodes[(cid)]
        if nd.kind == "element":
            if nd.tag == "rect":
                rx := ox + to_int(dom_get_attr(&t, cid, "x"))
                ry := oy + to_int(dom_get_attr(&t, cid, "y"))
                rw := to_int(dom_get_attr(&t, cid, "width"))
                rh := to_int(dom_get_attr(&t, cid, "height"))
                if rw > 0 and rh > 0: _br_fill_rect(buf, w, h, rx, ry, rw, rh, 220, 31, 58)
            elif nd.tag == "circle":
                cx := ox + to_int(dom_get_attr(&t, cid, "cx"))
                cy := oy + to_int(dom_get_attr(&t, cid, "cy"))
                cr := to_int(dom_get_attr(&t, cid, "r"))
                if cr > 0: _br_fill_round_rect(buf, w, h, cx - cr, cy - cr, cr * 2, cr * 2, cr, 37, 99, 235, 100)
        i = i + 1

fn _br_blit_rgb_image(buf: ptr, w: int, h: int, dx: int, dy: int, &img: RgbImage):
    if img.width <= 0 or img.height <= 0: return
    yy := 0
    while yy < img.height and dy + yy < h:
        if dy + yy >= 0:
            xx := 0
            while xx < img.width and dx + xx < w:
                if dx + xx >= 0:
                    so := (yy * img.width + xx) * 3
                    r := ptr_read_u8(ptr_add(img.pixels, so)) & 255
                    g := ptr_read_u8(ptr_add(img.pixels, so + 1)) & 255
                    b := ptr_read_u8(ptr_add(img.pixels, so + 2)) & 255
                    _br_put_px(buf, w, h, dx + xx, dy + yy, r, g, b)
                xx = xx + 1
        yy = yy + 1

fn br_render_layout_png(&t: DomTree, &styles: vector[CssStyle], &boxes: vector[LayoutBox], url: string, out_path: string, w_in: int, h_in: int) -> int:
    w := 800 if w_in <= 0 else w_in
    h := 600 if h_in <= 0 else h_in
    buf := mem_alloc(w * h * 3)
    _br_fill_rect(buf, w, h, 0, 0, w, h, 248, 250, 252)
    _br_fill_rect(buf, w, h, 0, 0, w, 46, 30, 41, 59)
    _br_fill_rect(buf, w, h, 16, 10, w - 32, 26, 255, 255, 255)
    _br_draw_text(buf, w, h, 24, 16, url, 15, 23, 42, 2)
    body_nid := dom_query_one(&t, 0, "body")
    if body_nid >= 0 and body_nid < list_size(styles):
        b_st := styles[(body_nid)]
        if b_st.bg_set != 0:
            _br_fill_rect(buf, w, h, 0, 46, w, h - 46, b_st.bg_r, b_st.bg_g, b_st.bg_b)
    // Sort box indices by z-index (stable insertion sort)
    order := vector[int]()
    oi := 0
    while oi < list_size(boxes):
        list_push(order, oi)
        oi = oi + 1
    oi = 1
    while oi < list_size(order):
        cur_idx := order[(oi)]
        cz := styles[(boxes[(cur_idx)].st_idx)].z_index
        k := oi - 1
        while k >= 0 and styles[(boxes[(order[(k)])].st_idx)].z_index > cz:
            order[(k + 1)] = order[(k)]
            k = k - 1
        order[(k + 1)] = cur_idx
        oi = oi + 1
    ttf := ttf_load("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
    i := 0
    while i < list_size(order):
        bx := boxes[(order[(i)])]
        st := styles[(bx.st_idx)]
        // Respect ancestor overflow:hidden clip bounds
        clip_x0 := 0
        clip_y0 := 46
        clip_x1 := w
        clip_y1 := h
        pid := t.nodes[(bx.dom_id)].parent
        while pid >= 0:
            if styles[(pid)].overflow == "hidden":
                pb := layout_get_rect(&boxes, pid)
                if pb.w > 0 and pb.h > 0:
                    if pb.x > clip_x0: clip_x0 = pb.x
                    if pb.y > clip_y0: clip_y0 = pb.y
                    if pb.x + pb.w < clip_x1: clip_x1 = pb.x + pb.w
                    if pb.y + pb.h < clip_y1: clip_y1 = pb.y + pb.h
            pid = t.nodes[(pid)].parent
        if bx.y < clip_y1 and bx.y + bx.h > clip_y0 and bx.x < clip_x1 and bx.x + bx.w > clip_x0 and bx.w > 0 and bx.h > 0:
            pw := bx.w
            ph := bx.h
            if bx.x + pw > clip_x1: pw = clip_x1 - bx.x
            if bx.y + ph > clip_y1: ph = clip_y1 - bx.y
            if st.bg_set != 0 and pw > 0 and ph > 0:
                _br_fill_round_rect(buf, w, h, bx.x, bx.y, pw, ph, st.border_radius, st.bg_r, st.bg_g, st.bg_b, st.opacity)
            if st.border_w > 0 and pw > 0 and ph > 0:
                _br_fill_rect(buf, w, h, bx.x, bx.y, pw, 1, st.bd_r, st.bd_g, st.bd_b)
                _br_fill_rect(buf, w, h, bx.x, bx.y + ph - 1, pw, 1, st.bd_r, st.bd_g, st.bd_b)
            if t.nodes[(bx.dom_id)].tag == "svg":
                _br_paint_svg(&t, bx.dom_id, buf, w, h, bx.x, bx.y)
            if t.nodes[(bx.dom_id)].tag == "img":
                isrc := dom_get_attr(&t, bx.dom_id, "src")
                if sys_str_starts(isrc, "file://") != 0: isrc = substring(isrc, 7, string_length(isrc) - 7)
                if isrc != "" and path_exists(isrc) != 0 and sys_str_ends(sys_str_lower(isrc), ".png") != 0:
                    img := image_read_png(isrc)
                    _br_blit_rgb_image(buf, w, h, bx.x, bx.y, &img)
                    image_free(&img)
            if bx.text != "":
                if ttf.loaded != 0:
                    ttf_draw_text(&ttf, buf, w, h, bx.x, bx.y, bx.text, st.font_size, st.fg_r, st.fg_g, st.fg_b)
                else:
                    sc := 2 if st.font_size >= 18 else 1
                    _br_draw_text(buf, w, h, bx.x, bx.y, bx.text, st.fg_r, st.fg_g, st.fg_b, sc)
        i = i + 1
    rc := image_write_png_compressed(out_path, w, h, buf)
    mem_free(buf)
    return rc

fn _pdf_escape(s: string) -> string:
    out := ""
    i := 0
    while i < string_length(s):
        b := byte_at(s, i)
        if b == 40 or b == 41 or b == 92:
            out = out + "\\" + substring(s, i, 1)
        elif b >= 32 and b <= 126:
            out = out + substring(s, i, 1)
        i = i + 1
    return out

fn _pdf_pad10(n: int) -> string:
    s := str(n)
    while string_length(s) < 10:
        s = "0" + s
    return s

fn br_render_pdf(&page: BrPage, out_path: string) -> int:
    stream := "BT\n/F1 14 Tf\n50 760 Td\n(" + _pdf_escape(page.title) + ") Tj\n"
    stream = stream + "/F1 10 Tf\n0 -18 Td\n(" + _pdf_escape(page.url) + ") Tj\n"
    lines := sys_str_split_lines(page.markdown)
    li := 0
    cy := 720
    while li < list_size(lines) and cy > 50:
        ln := sys_str_trim(lines[(li)])
        if ln != "":
            if string_length(ln) > 95: ln = substring(ln, 0, 95)
            stream = stream + "0 -14 Td\n(" + _pdf_escape(ln) + ") Tj\n"
            cy = cy - 14
        li = li + 1
    stream = stream + "ET\n"
    o1 := "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n"
    o2 := "2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n"
    o3 := "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>\nendobj\n"
    o4 := f"4 0 obj\n<< /Length {string_length(stream)} >>\nstream\n{stream}endstream\nendobj\n"
    o5 := "5 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n"
    hdr := "%PDF-1.4\n"
    p1 := string_length(hdr)
    p2 := p1 + string_length(o1)
    p3 := p2 + string_length(o2)
    p4 := p3 + string_length(o3)
    p5 := p4 + string_length(o4)
    xref_pos := p5 + string_length(o5)
    xref := "xref\n0 6\n0000000000 65535 f \n"
    xref = xref + _pdf_pad10(p1) + " 00000 n \n" + _pdf_pad10(p2) + " 00000 n \n" + _pdf_pad10(p3) + " 00000 n \n" + _pdf_pad10(p4) + " 00000 n \n" + _pdf_pad10(p5) + " 00000 n \n"
    trl := f"trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n"
    full := hdr + o1 + o2 + o3 + o4 + o5 + xref + trl
    out_v := vector[int]()
    i := 0
    while i < string_length(full):
        list_push(out_v, byte_at(full, i))
        i = i + 1
    return fs_write_bytes(out_path, &out_v)

fn br_render_bgra(&page: BrPage, buf: ptr, w: int, h: int, scroll_y: int, url_bar: string, url_focus: int, &hit_x: vector[int], &hit_y: vector[int], &hit_w: vector[int], &hit_h: vector[int], &hit_id: vector[int]):
    // Background
    _br_fill_bgra(buf, w, h, 0, 0, w, h, 248, 250, 252)
    // Chrome bar
    _br_fill_bgra(buf, w, h, 0, 0, w, 54, 15, 23, 42)
    // Back button (12, 11, 56, 32)
    _br_fill_bgra(buf, w, h, 12, 11, 56, 32, 51, 65, 85)
    _br_draw_text_bgra(buf, w, h, 20, 20, "BACK", 248, 250, 252, 2)
    // URL box (78, 11, w - 164, 32)
    if url_focus != 0:
        _br_fill_bgra(buf, w, h, 76, 9, w - 160, 36, 56, 189, 248)
    _br_fill_bgra(buf, w, h, 78, 11, w - 164, 32, 255, 255, 255)
    _br_draw_text_bgra(buf, w, h, 88, 20, url_bar, 15, 23, 42, 2)
    // GO button (w - 76, 11, 64, 32)
    _br_fill_bgra(buf, w, h, w - 76, 11, 64, 32, 37, 99, 235)
    _br_draw_text_bgra(buf, w, h, w - 58, 20, "GO", 255, 255, 255, 2)

    // Page title & divider
    _br_draw_text_bgra(buf, w, h, 24, 68 - scroll_y, page.title, 15, 23, 42, 2)
    _br_fill_bgra(buf, w, h, 24, 92 - scroll_y, w - 48, 2, 203, 213, 225)

    // Content lines
    lines := sys_str_split_lines(page.markdown)
    y := 108 - scroll_y
    li := 0
    while li < list_size(lines) and y < h - 60:
        ln := sys_str_trim(lines[(li)])
        if ln != "":
            if y >= 56:
                if sys_str_starts(ln, "#") != 0:
                    _br_draw_text_bgra(buf, w, h, 24, y, ln, 30, 64, 175, 2)
                    y = y + 26
                else:
                    _br_draw_text_bgra(buf, w, h, 24, y, ln, 51, 65, 85, 2)
                    y = y + 20
            else:
                y = y + (26 if sys_str_starts(ln, "#") != 0 else 20)
        li = li + 1

    // Interactive links/buttons bar at bottom or below content
    y = y + 14
    if y >= 56 and y < h - 24 and list_size(page.elems) > 0:
        _br_draw_text_bgra(buf, w, h, 24, y, "LINKS:", 100, 116, 139, 2)
        y = y + 22
        ei := 0
        while ei < list_size(page.elems) and y < h - 20:
            e := page.elems[(ei)]
            if e.kind == "link":
                lbl := f"[{e.id}] {e.text}"
                bw := string_length(lbl) * 12 + 16
                if bw > w - 48: bw = w - 48
                _br_fill_bgra(buf, w, h, 24, y, bw, 22, 219, 234, 254)
                _br_draw_text_bgra(buf, w, h, 30, y + 4, lbl, 29, 78, 216, 2)
                list_push(hit_x, 24)
                list_push(hit_y, y)
                list_push(hit_w, bw)
                list_push(hit_h, 22)
                list_push(hit_id, e.id)
                y = y + 28
            ei = ei + 1
