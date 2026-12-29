// CSS Box, Flexbox & Grid Layout Engine (100% Pure Cluster)
import std.sysutil
import dom_arena
import css_engine

model LayoutBox:
    dom_id: int
    x: int
    y: int
    w: int
    h: int
    text: string
    st_idx: int

fn _ly_grid_col_count(spec_in: string) -> int:
    s := sys_str_trim(sys_str_lower(spec_in))
    if s == "": return 1
    if sys_str_starts(s, "repeat(") != 0:
        cm := sys_str_find_from(s, ",", 7)
        if cm > 7:
            c := to_int(sys_str_trim(substring(s, 7, cm - 7)))
            return c if c > 0 else 1
    parts := sys_str_split(s, " ")
    cnt := 0
    i := 0
    while i < list_size(parts):
        if sys_str_trim(parts[(i)]) != "": cnt = cnt + 1
        i = i + 1
    return cnt if cnt > 0 else 1

fn _ly_layout_node(&t: DomTree, &styles: vector[CssStyle], nid: int, x: int, y: int, avail_w: int, &boxes: vector[LayoutBox]) -> int:
    if nid < 0 or nid >= list_size(t.nodes): return 0
    nd := t.nodes[(nid)]
    st := styles[(nid)]
    if st.display == "none": return 0

    if nd.kind == "text":
        txt := sys_str_trim(nd.text)
        if txt == "": return 0
        scale := 2 if st.font_size >= 18 else 1
        cw := 6 * scale
        lh := 12 * scale + 4
        max_chars := avail_w / cw
        if max_chars < 10: max_chars = 10
        lines := (string_length(txt) + max_chars - 1) / max_chars
        if lines < 1: lines = 1
        h := lines * lh
        list_push(boxes, LayoutBox(dom_id: nid, x: x, y: y, w: avail_w, h: h, text: txt, st_idx: nid))
        return h

    if nd.kind == "document":
        cy := y
        i := 0
        while i < list_size(nd.children):
            cy = cy + _ly_layout_node(&t, &styles, nd.children[(i)], x, cy, avail_w, &boxes)
            i = i + 1
        return cy - y

    // Element box
    bx := x + st.margin_left
    by := y + st.margin_top
    bw := st.width if st.width > 0 else (avail_w - st.margin_left - st.margin_right)
    if st.width > 0 and st.box_sizing != "border-box":
        bw = bw + st.pad_left + st.pad_right
    if bw < 20: bw = 20
    if st.position == "relative" or st.position == "absolute":
        bx = bx + st.left
        by = by + st.top

    box_idx := list_size(boxes)
    list_push(boxes, LayoutBox(dom_id: nid, x: bx, y: by, w: bw, h: 0, text: "", st_idx: nid))

    inner_x := bx + st.pad_left
    inner_y := by + st.pad_top
    inner_w := bw - st.pad_left - st.pad_right
    if inner_w < 10: inner_w = 10

    content_h := 0
    if nd.tag == "tr":
        // Horizontal table cells
        vch := vector[int]()
        i := 0
        while i < list_size(nd.children):
            cid := nd.children[(i)]
            if styles[(cid)].display != "none" and t.nodes[(cid)].kind == "element":
                list_push(vch, cid)
            i = i + 1
        cnt := list_size(vch)
        if cnt > 0:
            cw := inner_w / cnt
            if cw < 20: cw = 20
            cx := inner_x
            max_h := 0
            i = 0
            while i < cnt:
                ch_h := _ly_layout_node(&t, &styles, vch[(i)], cx, inner_y, cw, &boxes)
                if ch_h > max_h: max_h = ch_h
                cx = cx + cw
                i = i + 1
            content_h = max_h
    elif st.display == "flex" and st.flex_dir != "column":
        // Count visible children
        vch := vector[int]()
        i := 0
        while i < list_size(nd.children):
            cid := nd.children[(i)]
            if styles[(cid)].display != "none":
                if t.nodes[(cid)].kind != "text" or sys_str_trim(t.nodes[(cid)].text) != "":
                    list_push(vch, cid)
            i = i + 1
        cnt := list_size(vch)
        if cnt > 0:
            gap_tot := st.gap * (cnt - 1)
            cw := (inner_w - gap_tot) / cnt
            if cw < 20: cw = 20
            cx := inner_x
            if st.justify == "center": cx = inner_x + (inner_w - (cw * cnt + gap_tot)) / 2
            elif st.justify == "flex-end": cx = inner_x + inner_w - (cw * cnt + gap_tot)
            max_h := 0
            i = 0
            while i < cnt:
                ch_h := _ly_layout_node(&t, &styles, vch[(i)], cx, inner_y, cw, &boxes)
                if ch_h > max_h: max_h = ch_h
                cx = cx + cw + st.gap
                i = i + 1
            content_h = max_h
    elif st.display == "grid":
        cols := _ly_grid_col_count(st.grid_cols)
        vch := vector[int]()
        i := 0
        while i < list_size(nd.children):
            cid := nd.children[(i)]
            if styles[(cid)].display != "none":
                if t.nodes[(cid)].kind != "text" or sys_str_trim(t.nodes[(cid)].text) != "":
                    list_push(vch, cid)
            i = i + 1
        cw := (inner_w - st.gap * (cols - 1)) / cols
        if cw < 20: cw = 20
        cy := inner_y
        row_h := 0
        col := 0
        i = 0
        while i < list_size(vch):
            cx := inner_x + col * (cw + st.gap)
            ch_h := _ly_layout_node(&t, &styles, vch[(i)], cx, cy, cw, &boxes)
            if ch_h > row_h: row_h = ch_h
            col = col + 1
            if col >= cols:
                col = 0
                cy = cy + row_h + st.gap
                row_h = 0
            i = i + 1
        if col > 0: cy = cy + row_h
        content_h = cy - inner_y
    else:
        // Block / Column / Mixed inline-block wrapping
        cy := inner_y
        cx := inner_x
        row_h := 0
        i := 0
        while i < list_size(nd.children):
            cid := nd.children[(i)]
            cst := styles[(cid)]
            if cst.display == "inline-block":
                iw := cst.width if cst.width > 0 else 120
                if cx > inner_x and cx + iw > inner_x + inner_w:
                    cy = cy + row_h
                    cx = inner_x
                    row_h = 0
                ch_h := _ly_layout_node(&t, &styles, cid, cx, cy, iw, &boxes)
                if ch_h > row_h: row_h = ch_h
                cx = cx + iw + 8
            else:
                if row_h > 0:
                    cy = cy + row_h
                    cx = inner_x
                    row_h = 0
                ch_h := _ly_layout_node(&t, &styles, cid, inner_x, cy, inner_w, &boxes)
                cy = cy + ch_h + (st.gap if st.display == "flex" else 0)
            i = i + 1
        if row_h > 0: cy = cy + row_h
        content_h = cy - inner_y

    total_h := content_h + st.pad_top + st.pad_bottom
    if st.height > 0 and st.height > total_h: total_h = st.height
    boxes[(box_idx)].h = total_h
    return st.margin_top + total_h + st.margin_bottom

fn layout_compute(&t: DomTree, &styles: vector[CssStyle], vp_w: int, vp_h: int) -> vector[LayoutBox]:
    boxes := vector[LayoutBox]()
    _ := _ly_layout_node(&t, &styles, 0, 16, 56, vp_w - 32, &boxes)
    return boxes

fn layout_get_rect(&boxes: vector[LayoutBox], dom_id: int) -> LayoutBox:
    i := 0
    while i < list_size(boxes):
        if boxes[(i)].dom_id == dom_id: return boxes[(i)]
        i = i + 1
    return LayoutBox(dom_id: dom_id, x: 0, y: 0, w: 0, h: 0, text: "", st_idx: 0)
