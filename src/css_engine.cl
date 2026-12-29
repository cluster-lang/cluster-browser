// CSS Cascade, Specificity, Custom Properties & Computed Style Engine (100% Pure Cluster)
import std.sysutil
import dom_arena

model CssStyle:
    display: string         // "block", "inline", "flex", "grid", "none"
    position: string        // "static", "relative", "absolute", "fixed"
    flex_dir: string        // "row", "column"
    justify: string         // "flex-start", "center", "flex-end", "space-between"
    align: string           // "stretch", "flex-start", "center", "flex-end"
    grid_cols: string       // e.g. "1fr 1fr", "repeat(3, 1fr)", "200px 1fr"
    width: int              // -1 = auto
    height: int             // -1 = auto
    gap: int
    margin_top: int
    margin_right: int
    margin_bottom: int
    margin_left: int
    pad_top: int
    pad_right: int
    pad_bottom: int
    pad_left: int
    font_size: int
    bold: int
    fg_r: int
    fg_g: int
    fg_b: int
    bg_set: int
    bg_r: int
    bg_g: int
    bg_b: int
    border_w: int
    bd_r: int
    bd_g: int
    bd_b: int
    border_radius: int
    opacity: int
    z_index: int
    overflow: string
    box_sizing: string
    top: int
    left: int

model CssDecl:
    prop: string
    val: string

model CssRule:
    sel: string
    spec: int               // id*10000 + cls*100 + tag
    order: int
    decls: vector[CssDecl]

fn css_default_style() -> CssStyle:
    return CssStyle(
        display: "inline", position: "static", flex_dir: "row", justify: "flex-start", align: "stretch",
        grid_cols: "", width: -1, height: -1, gap: 0,
        margin_top: 0, margin_right: 0, margin_bottom: 0, margin_left: 0,
        pad_top: 0, pad_right: 0, pad_bottom: 0, pad_left: 0,
        font_size: 14, bold: 0, fg_r: 15, fg_g: 23, fg_b: 42,
        bg_set: 0, bg_r: 255, bg_g: 255, bg_b: 255,
        border_w: 0, bd_r: 203, bd_g: 213, bd_b: 225,
        border_radius: 0, opacity: 100, z_index: 0, overflow: "visible", box_sizing: "content-box",
        top: 0, left: 0
    )

fn _css_parse_px(v_in: string) -> int:
    v := sys_str_trim(sys_str_lower(v_in))
    if v == "" or v == "auto": return -1
    if sys_str_starts(v, "calc(") != 0 and sys_str_ends(v, ")") != 0:
        inner := sys_str_trim(substring(v, 5, string_length(v) - 6))
        plus := sys_str_find_from(inner, " + ", 0)
        if plus > 0:
            return _css_parse_px(substring(inner, 0, plus)) + _css_parse_px(substring(inner, plus + 3, string_length(inner) - plus - 3))
        minus := sys_str_find_from(inner, " - ", 0)
        if minus > 0:
            return _css_parse_px(substring(inner, 0, minus)) - _css_parse_px(substring(inner, minus + 3, string_length(inner) - minus - 3))
    if sys_str_ends(v, "px") != 0: return to_int(substring(v, 0, string_length(v) - 2))
    if sys_str_ends(v, "rem") != 0 or sys_str_ends(v, "em") != 0:
        return int(to_float(substring(v, 0, string_length(v) - 2)) * 16.0)
    return to_int(v)

fn _css_parse_color(v_in: string, &rgb: vector[int]) -> int:
    v := sys_str_trim(sys_str_lower(v_in))
    if sys_str_starts(v, "#") != 0:
        hx := substring(v, 1, string_length(v) - 1)
        if string_length(hx) == 6:
            rgb[(0)] = sys_hex_to_int(substring(hx, 0, 2))
            rgb[(1)] = sys_hex_to_int(substring(hx, 2, 2))
            rgb[(2)] = sys_hex_to_int(substring(hx, 4, 2))
            return 1
        if string_length(hx) == 3:
            rgb[(0)] = sys_hex_to_int(substring(hx, 0, 1)) * 17
            rgb[(1)] = sys_hex_to_int(substring(hx, 1, 1)) * 17
            rgb[(2)] = sys_hex_to_int(substring(hx, 2, 1)) * 17
            return 1
    if v == "red": rgb[(0)] = 220; rgb[(1)] = 38; rgb[(2)] = 38; return 1
    if v == "blue": rgb[(0)] = 37; rgb[(1)] = 99; rgb[(2)] = 235; return 1
    if v == "green": rgb[(0)] = 22; rgb[(1)] = 163; rgb[(2)] = 74; return 1
    if v == "white": rgb[(0)] = 255; rgb[(1)] = 255; rgb[(2)] = 255; return 1
    if v == "black": rgb[(0)] = 0; rgb[(1)] = 0; rgb[(2)] = 0; return 1
    if v == "gray" or v == "grey": rgb[(0)] = 100; rgb[(1)] = 116; rgb[(2)] = 139; return 1
    return 0

fn _css_specificity(sel: string) -> int:
    s := 0
    i := 0
    n := string_length(sel)
    while i < n:
        ch := byte_at(sel, i)
        if ch == 35: s = s + 10000
        elif ch == 46 or ch == 91: s = s + 100
        elif i == 0 or byte_at(sel, i - 1) == 32 or byte_at(sel, i - 1) == 62:
            if ch != 42: s = s + 1
        i = i + 1
    return s

fn _css_parse_decls(block: string) -> vector[CssDecl]:
    out := vector[CssDecl]()
    parts := sys_str_split(block, ";")
    i := 0
    while i < list_size(parts):
        p := sys_str_trim(parts[(i)])
        col := sys_str_find_from(p, ":", 0)
        if col > 0:
            pk := sys_str_lower(sys_str_trim(substring(p, 0, col)))
            pv := sys_str_trim(substring(p, col + 1, string_length(p) - col - 1))
            list_push(out, CssDecl(prop: pk, val: pv))
        i = i + 1
    return out

fn _css_media_matches(hdr: string, vp_w: int) -> int:
    hl := sys_str_lower(hdr)
    mw := sys_str_find_from(hl, "min-width:", 0)
    if mw >= 0:
        w := _css_parse_px(substring(hl, mw + 10, string_length(hl) - mw - 10))
        if w > 0 and vp_w < w: return 0
    xw := sys_str_find_from(hl, "max-width:", 0)
    if xw >= 0:
        w := _css_parse_px(substring(hl, xw + 10, string_length(hl) - xw - 10))
        if w > 0 and vp_w > w: return 0
    return 1

fn _css_parse_rules_vp(css_text: string, vp_w: int, &rules: vector[CssRule]):
    n := string_length(css_text)
    pos := 0
    while pos < n:
        if pos + 1 < n and byte_at(css_text, pos) == 47 and byte_at(css_text, pos + 1) == 42:
            ce := sys_str_find_from(css_text, "*/", pos + 2)
            pos = n if ce < 0 else ce + 2
            continue
        ob := sys_str_find_from(css_text, "{", pos)
        if ob < 0: break
        sel_raw := sys_str_trim(substring(css_text, pos, ob - pos))
        if sys_str_starts(sel_raw, "@media") != 0:
            // Find matching closing brace for @media block
            depth := 1
            k := ob + 1
            while k < n and depth > 0:
                if byte_at(css_text, k) == 123: depth = depth + 1
                elif byte_at(css_text, k) == 125: depth = depth - 1
                k = k + 1
            inner := substring(css_text, ob + 1, k - ob - 2)
            pos = k
            if _css_media_matches(sel_raw, vp_w) != 0:
                _css_parse_rules_vp(inner, vp_w, &rules)
            continue
        cb := sys_str_find_from(css_text, "}", ob + 1)
        if cb < 0: break
        body_raw := substring(css_text, ob + 1, cb - ob - 1)
        pos = cb + 1
        if sys_str_starts(sel_raw, "@") != 0: continue
        sels := sys_str_split(sel_raw, ",")
        si := 0
        while si < list_size(sels):
            s1 := sys_str_trim(sels[(si)])
            if s1 != "":
                list_push(rules, CssRule(sel: s1, spec: _css_specificity(s1), order: list_size(rules), decls: _css_parse_decls(body_raw)))
            si = si + 1

fn css_parse_rules(css_text: string) -> vector[CssRule]:
    rules := vector[CssRule]()
    _css_parse_rules_vp(css_text, 800, &rules)
    return rules

fn _css_apply_decl(&st: CssStyle, prop: string, val_in: string):
    v := sys_str_trim(val_in)
    vl := sys_str_lower(v)
    if prop == "display": st.display = vl
    elif prop == "position": st.position = vl
    elif prop == "flex-direction": st.flex_dir = vl
    elif prop == "justify-content": st.justify = vl
    elif prop == "align-items": st.align = vl
    elif prop == "grid-template-columns": st.grid_cols = vl
    elif prop == "width": st.width = _css_parse_px(v)
    elif prop == "height": st.height = _css_parse_px(v)
    elif prop == "gap": st.gap = _css_parse_px(v)
    elif prop == "top": st.top = _css_parse_px(v)
    elif prop == "left": st.left = _css_parse_px(v)
    elif prop == "margin":
        px := _css_parse_px(v)
        if px >= 0:
            st.margin_top = px; st.margin_right = px; st.margin_bottom = px; st.margin_left = px
    elif prop == "margin-top": st.margin_top = _css_parse_px(v)
    elif prop == "margin-bottom": st.margin_bottom = _css_parse_px(v)
    elif prop == "margin-left": st.margin_left = _css_parse_px(v)
    elif prop == "margin-right": st.margin_right = _css_parse_px(v)
    elif prop == "padding":
        px := _css_parse_px(v)
        if px >= 0:
            st.pad_top = px; st.pad_right = px; st.pad_bottom = px; st.pad_left = px
    elif prop == "padding-top": st.pad_top = _css_parse_px(v)
    elif prop == "padding-bottom": st.pad_bottom = _css_parse_px(v)
    elif prop == "padding-left": st.pad_left = _css_parse_px(v)
    elif prop == "padding-right": st.pad_right = _css_parse_px(v)
    elif prop == "font-size":
        px := _css_parse_px(v)
        if px > 0: st.font_size = px
    elif prop == "font-weight":
        if vl == "bold" or to_int(vl) >= 600: st.bold = 1
        else: st.bold = 0
    elif prop == "color":
        rgb := [st.fg_r, st.fg_g, st.fg_b]
        if _css_parse_color(v, &rgb) != 0:
            st.fg_r = rgb[(0)]; st.fg_g = rgb[(1)]; st.fg_b = rgb[(2)]
    elif prop == "background-color" or prop == "background":
        rgb := [st.bg_r, st.bg_g, st.bg_b]
        if _css_parse_color(v, &rgb) != 0:
            st.bg_set = 1; st.bg_r = rgb[(0)]; st.bg_g = rgb[(1)]; st.bg_b = rgb[(2)]
    elif prop == "border" or prop == "border-width":
        st.border_w = 1
    elif prop == "border-radius":
        px := _css_parse_px(v)
        if px >= 0: st.border_radius = px
    elif prop == "opacity":
        st.opacity = int(to_float(v) * 100.0)
    elif prop == "z-index":
        st.z_index = to_int(v)
    elif prop == "overflow":
        st.overflow = vl
    elif prop == "box-sizing":
        st.box_sizing = vl

fn _css_ua_defaults(&st: CssStyle, tag: string):
    if tag == "html" or tag == "body" or tag == "div" or tag == "section" or tag == "main" or tag == "header" or tag == "footer" or tag == "nav" or tag == "article" or tag == "ul" or tag == "ol" or tag == "li" or tag == "p" or tag == "form" or tag == "table" or tag == "tr":
        st.display = "block"
    if tag == "p" or tag == "ul" or tag == "ol":
        st.margin_top = 8; st.margin_bottom = 8
    if tag == "h1": st.display = "block"; st.font_size = 28; st.bold = 1; st.margin_top = 12; st.margin_bottom = 8
    if tag == "h2": st.display = "block"; st.font_size = 22; st.bold = 1; st.margin_top = 10; st.margin_bottom = 6
    if tag == "h3": st.display = "block"; st.font_size = 18; st.bold = 1; st.margin_top = 8; st.margin_bottom = 4
    if tag == "a": st.fg_r = 29; st.fg_g = 78; st.fg_b = 216
    if tag == "head" or tag == "script" or tag == "style" or tag == "meta" or tag == "title" or tag == "link":
        st.display = "none"

fn css_compute_styles_ext(&t: DomTree, ext_css: string, vp_w: int) -> vector[CssStyle]:
    // Collect <style> text
    css_all := ext_css + "\n"
    st_nodes := dom_query_all(&t, 0, "style")
    si := 0
    while si < list_size(st_nodes):
        ch := t.nodes[(st_nodes[(si)])].children
        ci := 0
        while ci < list_size(ch):
            if t.nodes[(ch[(ci)])].kind == "text": css_all = css_all + t.nodes[(ch[(ci)])].text + "\n"
            ci = ci + 1
        si = si + 1
    rules := vector[CssRule]()
    _css_parse_rules_vp(css_all, vp_w, &rules)
    // Collect CSS custom properties (--*) from :root / html / body rules
    var_keys := vector[string]()
    var_vals := vector[string]()
    vi := 0
    while vi < list_size(rules):
        ds := rules[(vi)].decls
        di := 0
        while di < list_size(ds):
            if sys_str_starts(ds[(di)].prop, "--") != 0:
                list_push(var_keys, ds[(di)].prop)
                list_push(var_vals, ds[(di)].val)
            di = di + 1
        vi = vi + 1
    styles := vector[CssStyle]()
    i := 0
    while i < list_size(t.nodes):
        nd := t.nodes[(i)]
        st := css_default_style()
        // Inherit color/font-size from parent
        if nd.parent >= 0 and nd.parent < list_size(styles):
            pst := styles[(nd.parent)]
            st.fg_r = pst.fg_r; st.fg_g = pst.fg_g; st.fg_b = pst.fg_b
            st.font_size = pst.font_size; st.bold = pst.bold
        if nd.kind == "element":
            _css_ua_defaults(&st, nd.tag)
            // Apply matching rules sorted by (spec, order)
            matched := vector[CssRule]()
            ri := 0
            while ri < list_size(rules):
                if dom_match_selector(&t, i, rules[(ri)].sel) != 0:
                    list_push(matched, rules[(ri)])
                ri = ri + 1
            // Insertion sort by specificity
            mi := 1
            while mi < list_size(matched):
                cur_r := matched[(mi)]
                k := mi - 1
                while k >= 0 and (matched[(k)].spec > cur_r.spec or (matched[(k)].spec == cur_r.spec and matched[(k)].order > cur_r.order)):
                    matched[(k + 1)] = matched[(k)]
                    k = k - 1
                matched[(k + 1)] = cur_r
                mi = mi + 1
            mi = 0
            while mi < list_size(matched):
                ds := matched[(mi)].decls
                di := 0
                while di < list_size(ds):
                    dv := ds[(di)].val
                    if sys_str_starts(dv, "var(") != 0 and sys_str_ends(dv, ")") != 0:
                        vn := sys_str_trim(substring(dv, 4, string_length(dv) - 5))
                        vki := 0
                        while vki < list_size(var_keys):
                            if var_keys[(vki)] == vn: dv = var_vals[(vki)]
                            vki = vki + 1
                    _css_apply_decl(&st, ds[(di)].prop, dv)
                    di = di + 1
                mi = mi + 1
            // Inline style=""
            inl := dom_get_attr(&t, i, "style")
            if inl != "":
                ids := _css_parse_decls(inl)
                di := 0
                while di < list_size(ids):
                    _css_apply_decl(&st, ids[(di)].prop, ids[(di)].val)
                    di = di + 1
        list_push(styles, st)
        i = i + 1
    return styles

fn css_compute_styles(&t: DomTree) -> vector[CssStyle]:
    return css_compute_styles_ext(&t, "", 800)
