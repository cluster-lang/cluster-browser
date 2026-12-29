// Pure-Cluster HTML5 Tokenizer, DOM Builder, Prompt-Injection Sanitizer, Accessibility Snapshot, BM25 Filter & Extractors
import std.sysutil
import model
import net_fetch

fn _br_decode_entities(s_in: string) -> string:
    s := sys_str_replace(s_in, "&amp;", "&")
    s = sys_str_replace(s, "&lt;", "<")
    s = sys_str_replace(s, "&gt;", ">")
    s = sys_str_replace(s, "&quot;", "\"")
    s = sys_str_replace(s, "&#39;", "'")
    s = sys_str_replace(s, "&nbsp;", " ")
    return s

fn _br_collapse_ws(s: string) -> string:
    n := string_length(s)
    out := ""
    in_sp := 1
    i := 0
    while i < n:
        b := byte_at(s, i)
        is_w := 1 if (b == 32 or b == 9 or b == 10 or b == 13) else 0
        if is_w != 0:
            if in_sp == 0:
                out = out + " "
                in_sp = 1
        else:
            out = out + substring(s, i, 1)
            in_sp = 0
        i = i + 1
    return sys_str_trim(out)

fn _br_get_attr(tag_str: string, attr_name: string) -> string:
    low := sys_str_lower(tag_str)
    pat1 := " " + attr_name + "=\""
    p := sys_str_find_from(low, pat1, 0)
    if p >= 0:
        st := p + string_length(pat1)
        en := sys_str_find_from(tag_str, "\"", st)
        if en >= st: return substring(tag_str, st, en - st)
    pat2 := " " + attr_name + "='"
    p2 := sys_str_find_from(low, pat2, 0)
    if p2 >= 0:
        st := p2 + string_length(pat2)
        en := sys_str_find_from(tag_str, "'", st)
        if en >= st: return substring(tag_str, st, en - st)
    pat3 := " " + attr_name + "="
    p3 := sys_str_find_from(low, pat3, 0)
    if p3 >= 0:
        st := p3 + string_length(pat3)
        en := st
        while en < string_length(tag_str):
            b := byte_at(tag_str, en)
            if b == 32 or b == 62 or b == 9: break
            en = en + 1
        return substring(tag_str, st, en - st)
    return ""

fn _br_is_hidden_tag(tag_trim: string) -> int:
    low := sys_str_lower(tag_trim)
    if sys_str_find_from(low, " id=\"s:", 0) >= 0: return 0
    if sys_str_find_from(low, " hidden", 0) >= 0: return 1
    if sys_str_find_from(low, "aria-hidden=\"true\"", 0) >= 0: return 1
    st := sys_str_lower(_br_get_attr(tag_trim, "style"))
    if st != "":
        if sys_str_find_from(st, "display:none", 0) >= 0 or sys_str_find_from(st, "display: none", 0) >= 0: return 1
        if sys_str_find_from(st, "visibility:hidden", 0) >= 0 or sys_str_find_from(st, "visibility: hidden", 0) >= 0: return 1
        if sys_str_find_from(st, "opacity:0", 0) >= 0 or sys_str_find_from(st, "opacity: 0", 0) >= 0: return 1
        if sys_str_find_from(st, "font-size:0", 0) >= 0 or sys_str_find_from(st, "font-size: 0", 0) >= 0: return 1
    return 0

fn _br_check_injection(txt: string, &warnings: vector[string]):
    low := sys_str_lower(txt)
    if sys_str_find_from(low, "ignore previous instructions", 0) >= 0 or sys_str_find_from(low, "system prompt", 0) >= 0 or sys_str_find_from(low, "ignore all instructions", 0) >= 0:
        list_push(warnings, "Hidden prompt-injection text stripped from page")

fn br_json_escape(s: string) -> string:
    n := string_length(s)
    if n == 0: return ""
    buf := mem_alloc(n * 2 + 4)
    o := 0
    i := 0
    while i < n:
        b := byte_at(s, i) & 255
        if b == 92:
            ptr_write_u8(ptr_add(buf, o), 92); o = o + 1
            ptr_write_u8(ptr_add(buf, o), 92); o = o + 1
        elif b == 34:
            ptr_write_u8(ptr_add(buf, o), 92); o = o + 1
            ptr_write_u8(ptr_add(buf, o), 34); o = o + 1
        elif b == 10:
            ptr_write_u8(ptr_add(buf, o), 92); o = o + 1
            ptr_write_u8(ptr_add(buf, o), 110); o = o + 1
        elif b == 9:
            ptr_write_u8(ptr_add(buf, o), 92); o = o + 1
            ptr_write_u8(ptr_add(buf, o), 116); o = o + 1
        elif b != 13:
            if b < 32:
                ptr_write_u8(ptr_add(buf, o), 32); o = o + 1
            else:
                ptr_write_u8(ptr_add(buf, o), b); o = o + 1
        i = i + 1
    out := str_from_parts(buf, o)
    mem_free(buf)
    return out

fn br_parse_html(url: string, status: int, html: string) -> BrPage:
    elems := vector[BrElem]()
    forms := vector[BrForm]()
    warnings := vector[string]()
    title := ""
    md := ""
    cit_md := ""
    cit_refs := vector[string]()
    pos := 0
    n_full := string_length(html)
    t_open := sys_str_find_from(html, "<title", 0)
    if t_open >= 0 and t_open < 262144:
        t_gt := sys_str_find_from(html, ">", t_open)
        t_close := sys_str_find_from(html, "</title", t_gt) if t_gt >= 0 else -1
        if t_gt >= 0 and t_close > t_gt:
            title = _br_collapse_ws(_br_decode_entities(substring(html, t_gt + 1, t_close - t_gt - 1)))
    have_pre_title := 1 if title != "" else 0
    body_idx := sys_str_find_from(html, "<body", 0)
    if body_idx < 0: body_idx = sys_str_find_from(html, "<BODY", 0)
    if body_idx > 0 and n_full > 65536:
        pos = body_idx
    n := pos + 524288
    if n > n_full: n = n_full
    in_skip := 0
    skip_tag := ""
    hidden_depth := 0
    in_title := 0
    in_a := 0
    a_href := ""
    a_cls := ""
    a_id := ""
    a_buf := ""
    cur_form := -1
    next_eid := 1

    while pos < n:
        if string_length(md) > 120000 and list_size(elems) >= 2500: break
        lt := sys_str_find_from(html, "<", pos)
        if lt < 0:
            txt := _br_collapse_ws(_br_decode_entities(substring(html, pos, n - pos)))
            if txt != "" and in_skip == 0 and hidden_depth == 0:
                if in_a != 0: a_buf = a_buf + txt + " "
                else:
                    md = md + txt + "\n"
                    cit_md = cit_md + txt + "\n"
            break
        if lt > pos:
            raw_t := substring(html, pos, lt - pos)
            txt := _br_collapse_ws(_br_decode_entities(raw_t))
            if txt != "":
                if hidden_depth > 0:
                    _br_check_injection(txt, &warnings)
                elif in_skip == 0:
                    if in_title != 0: title = title + txt
                    elif in_a != 0: a_buf = a_buf + txt + " "
                    else:
                        md = md + txt + " "
                        cit_md = cit_md + txt + " "
        gt := sys_str_find_from(html, ">", lt)
        if gt < 0: break
        tag_raw := substring(html, lt + 1, gt - lt - 1)
        pos = gt + 1
        tag_trim := sys_str_trim(tag_raw)
        if tag_trim == "": continue
        if sys_str_starts(tag_trim, "!--") != 0:
            _br_check_injection(tag_trim, &warnings)
            continue
        if sys_str_starts(tag_trim, "!") != 0: continue

        is_close := 1 if sys_str_starts(tag_trim, "/") != 0 else 0
        tname_src := substring(tag_trim, 1, string_length(tag_trim) - 1) if is_close != 0 else tag_trim
        sp := sys_str_find_from(tname_src, " ", 0)
        tname := sys_str_lower(tname_src if sp < 0 else substring(tname_src, 0, sp))
        if sys_str_ends(tname, "/") != 0:
            tname = substring(tname, 0, string_length(tname) - 1)

        if in_skip != 0:
            if is_close != 0 and tname == skip_tag:
                in_skip = 0
                skip_tag = ""
            continue

        is_self_close := 1 if (sys_str_ends(tag_trim, "/") != 0 or tname == "img" or tname == "br" or tname == "hr" or tname == "input" or tname == "meta" or tname == "link" or tname == "source" or tname == "track") else 0
        if is_close == 0:
            if is_self_close == 0 and _br_is_hidden_tag(tag_trim) != 0:
                hidden_depth = hidden_depth + 1
                continue
            if hidden_depth > 0:
                if is_self_close == 0:
                    hidden_depth = hidden_depth + 1
                continue
            if tname == "script" or tname == "style" or tname == "svg":
                if is_self_close != 0: continue
                close_tag := "</" + tname
                cpos := sys_str_find_from(html, close_tag, pos)
                if cpos >= 0:
                    cgt := sys_str_find_from(html, ">", cpos)
                    if cgt >= 0:
                        pos = cgt + 1
                        continue
                in_skip = 1
                skip_tag = tname
            elif tname == "title":
                if have_pre_title == 0: in_title = 1
            elif tname == "h1": md = md + "\n# "; cit_md = cit_md + "\n# "
            elif tname == "h2": md = md + "\n## "; cit_md = cit_md + "\n## "
            elif tname == "h3": md = md + "\n### "; cit_md = cit_md + "\n### "
            elif tname == "p" or tname == "div" or tname == "br" or tname == "tr":
                md = md + "\n"; cit_md = cit_md + "\n"
            elif tname == "li":
                md = md + "\n- "; cit_md = cit_md + "\n- "
            elif tname == "form":
                act := br_resolve_url(url, _br_get_attr(tag_trim, "action"))
                meth := sys_str_lower(_br_get_attr(tag_trim, "method"))
                if meth == "": meth = "get"
                cur_form = list_size(forms)
                list_push(forms, BrForm(cur_form, act, meth))
            elif tname == "a":
                in_a = 1
                a_href = br_resolve_url(url, _br_get_attr(tag_trim, "href"))
                a_cls = _br_get_attr(tag_trim, "class")
                a_id = _br_get_attr(tag_trim, "id")
                a_buf = ""
            elif tname == "input" or tname == "button" or tname == "textarea" or tname == "select":
                itype := sys_str_lower(_br_get_attr(tag_trim, "type"))
                if itype == "hidden": continue
                iname := _br_get_attr(tag_trim, "name")
                ival := _br_get_attr(tag_trim, "value")
                iph := _br_get_attr(tag_trim, "placeholder")
                icls := _br_get_attr(tag_trim, "class")
                iid := _br_get_attr(tag_trim, "id")
                lbl := ival if ival != "" else (iph if iph != "" else iname)
                if lbl == "": lbl = tname
                kind := "button" if (tname == "button" or itype == "submit") else ("checkbox" if (itype == "checkbox" or itype == "radio") else ("select" if tname == "select" else "input"))
                eid := next_eid
                next_eid = next_eid + 1
                chk := 1 if sys_str_find_from(sys_str_lower(tag_trim), " checked", 0) >= 0 else 0
                list_push(elems, BrElem(eid, kind, tname, lbl, "", iname, ival, cur_form, icls, iid, chk))
                md = md + f"[{eid}:{kind} {lbl}] "
                cit_md = cit_md + f"[{eid}:{kind} {lbl}] "
        else:
            if hidden_depth > 0:
                hidden_depth = hidden_depth - 1
                continue
            if tname == "title":
                in_title = 0
            elif tname == "form":
                cur_form = -1
            elif tname == "h1" or tname == "h2" or tname == "h3" or tname == "p":
                md = md + "\n"; cit_md = cit_md + "\n"
            elif tname == "a" and in_a != 0:
                in_a = 0
                ltxt := sys_str_trim(a_buf)
                if ltxt == "": ltxt = a_href
                eid := next_eid
                next_eid = next_eid + 1
                list_push(elems, BrElem(eid, "link", "a", ltxt, a_href, "", "", cur_form, a_cls, a_id, 0))
                md = md + f"[{eid}] {ltxt} "
                list_push(cit_refs, a_href)
                cid := list_size(cit_refs)
                cit_md = cit_md + f"[{ltxt}][{cid}] "

    if list_size(cit_refs) > 0:
        cit_md = cit_md + "\n\n## References\n"
        ri := 0
        while ri < list_size(cit_refs):
            cit_md = cit_md + "[" + str(ri + 1) + "]: " + cit_refs[(ri)] + "\n"
            ri = ri + 1
    if title == "": title = url
    low_t := sys_str_lower(title)
    if sys_str_find_from(low_t, "prove your humanity", 0) >= 0 or sys_str_find_from(low_t, "just a moment", 0) >= 0 or sys_str_find_from(low_t, "checking your browser", 0) >= 0 or sys_str_find_from(low_t, "attention required", 0) >= 0:
        list_push(warnings, "BOT_CHALLENGE: anti-bot or CAPTCHA challenge detected")
    return BrPage(url, status, sys_str_trim(title), sys_str_trim(md), sys_str_trim(cit_md), html, elems, forms, warnings)

fn br_chunk_text(txt: string, offset: int, max_chars: int) -> string:
    n := string_length(txt)
    if offset >= n: return ""
    off := offset if offset >= 0 else 0
    mc := max_chars if max_chars > 0 else 12000
    rem := n - off
    take := mc if mc < rem else rem
    out := substring(txt, off, take)
    if off + take < n:
        out = out + f"\n\n[truncated: offset={off}, returned={take}, total={n}, next_offset={off + take}]"
    return out

fn br_filter_bm25(md: string, query: string) -> string:
    q := sys_str_lower(sys_str_trim(query))
    if q == "": return md
    terms := sys_str_split(q, " ")
    lines := sys_str_split_lines(md)
    out := ""
    i := 0
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        if ln != "":
            low := sys_str_lower(ln)
            sc := 0
            ti := 0
            while ti < list_size(terms):
                tm := sys_str_trim(terms[(ti)])
                if tm != "" and sys_str_find_from(low, tm, 0) >= 0: sc = sc + 1
                ti = ti + 1
            if sc > 0:
                out = out + ln + "\n"
        i = i + 1
    return out

fn br_snapshot_json(&page: BrPage, offset: int, max_chars: int) -> string:
    mc := max_chars if max_chars > 0 else 6000
    elem_budget := (mc * 6) / 10
    if elem_budget < 200: elem_budget = 200
    out := "{\"url\":\"" + br_json_escape(page.url) + "\",\"status\":" + str(page.status) + ",\"title\":\"" + br_json_escape(page.title) + "\",\"total_elements\":" + str(list_size(page.elems)) + ",\"security_warnings\":["
    wi := 0
    while wi < list_size(page.security_warnings):
        if wi > 0: out = out + ","
        out = out + "\"" + br_json_escape(page.security_warnings[(wi)]) + "\""
        wi = wi + 1
    out = out + "],\"elements\":["
    i := offset if (offset >= 0 and offset < list_size(page.elems)) else 0
    shown := 0
    next_off := -1
    while i < list_size(page.elems):
        e := page.elems[(i)]
        item := "{\"id\":" + str(e.id) + ",\"role\":\"" + e.kind + "\",\"tag\":\"" + e.tag + "\",\"label\":\"" + br_json_escape(e.text) + "\",\"name\":\"" + br_json_escape(e.name) + "\",\"value\":\"" + br_json_escape(e.val) + "\",\"href\":\"" + br_json_escape(e.href) + "\",\"form_id\":" + str(e.form_id) + "}"
        if shown > 0 and (string_length(out) + string_length(item) + 2) > elem_budget:
            next_off = i
            break
        if shown > 0: out = out + ","
        out = out + item
        shown = shown + 1
        i = i + 1
    rem_md := mc - string_length(out) - 120
    if rem_md < 120: rem_md = 120
    body_c := br_chunk_text(page.markdown, 0, rem_md)
    is_trunc := 1 if (next_off >= 0 or string_length(page.markdown) > rem_md) else 0
    out = out + "],\"elements_returned\":" + str(shown) + ",\"truncated\":" + ("true" if is_trunc != 0 else "false") + ",\"next_offset\":" + str(next_off) + ",\"markdown\":\"" + br_json_escape(body_c) + "\"}"
    return out

fn br_observe_goal(&page: BrPage, goal: string) -> string:
    terms := sys_str_split(sys_str_lower(sys_str_trim(goal)), " ")
    out := "{\"goal\":\"" + br_json_escape(goal) + "\",\"matches\":["
    cnt := 0
    i := 0
    while i < list_size(page.elems) and cnt < 8:
        e := page.elems[(i)]
        hay := sys_str_lower(e.text + " " + e.name + " " + e.kind + " " + e.href)
        sc := 0
        ti := 0
        while ti < list_size(terms):
            tm := sys_str_trim(terms[(ti)])
            if tm != "" and sys_str_find_from(hay, tm, 0) >= 0: sc = sc + 1
            ti = ti + 1
        if sc > 0:
            if cnt > 0: out = out + ","
            out = out + "{\"id\":" + str(e.id) + ",\"role\":\"" + e.kind + "\",\"label\":\"" + br_json_escape(e.text) + "\",\"score\":" + str(sc) + "}"
            cnt = cnt + 1
        i = i + 1
    out = out + "]}"
    return out

fn br_find_best_elem(&page: BrPage, query: string, want_kind: string) -> int:
    terms := sys_str_split(sys_str_lower(sys_str_trim(query)), " ")
    best_id := -1
    best_sc := 0
    i := 0
    while i < list_size(page.elems):
        e := page.elems[(i)]
        if want_kind == "" or e.kind == want_kind:
            hay := sys_str_lower(e.text + " " + e.name + " " + e.dom_id)
            sc := 0
            ti := 0
            while ti < list_size(terms):
                tm := sys_str_trim(terms[(ti)])
                if tm != "" and sys_str_find_from(hay, tm, 0) >= 0: sc = sc + 1
                ti = ti + 1
            if sc > best_sc:
                best_sc = sc
                best_id = e.id
        i = i + 1
    return best_id

fn br_extract_tables_json(html: string) -> string:
    low := sys_str_lower(html)
    out := "{\"tables\":["
    tcnt := 0
    pos := 0
    while true:
        ts := sys_str_find_from(low, "<table", pos)
        if ts < 0: break
        te := sys_str_find_from(low, "</table>", ts)
        if te < 0: break
        thtml := substring(html, ts, te - ts)
        tlow := sys_str_lower(thtml)
        if tcnt > 0: out = out + ","
        out = out + "{\"rows\":["
        rcnt := 0
        rp := 0
        while true:
            rs := sys_str_find_from(tlow, "<tr", rp)
            if rs < 0: break
            re := sys_str_find_from(tlow, "</tr>", rs)
            if re < 0: break
            rhtml := substring(thtml, rs, re - rs)
            rlow := sys_str_lower(rhtml)
            if rcnt > 0: out = out + ","
            out = out + "["
            ccnt := 0
            cp := 0
            while true:
                cs := sys_str_find_from(rlow, "<td", cp)
                cs_h := sys_str_find_from(rlow, "<th", cp)
                if cs_h >= 0 and (cs < 0 or cs_h < cs): cs = cs_h
                if cs < 0: break
                cgt := sys_str_find_from(rhtml, ">", cs)
                if cgt < 0: break
                ce := sys_str_find_from(rlow, "</td", cgt)
                ce_h := sys_str_find_from(rlow, "</th", cgt)
                if ce_h >= 0 and (ce < 0 or ce_h < ce): ce = ce_h
                if ce < 0: break
                cell := _br_collapse_ws(_br_decode_entities(substring(rhtml, cgt + 1, ce - cgt - 1)))
                if ccnt > 0: out = out + ","
                out = out + "\"" + br_json_escape(cell) + "\""
                ccnt = ccnt + 1
                cp = ce + 4
            out = out + "]"
            rcnt = rcnt + 1
            rp = re + 5
        out = out + "]}"
        tcnt = tcnt + 1
        pos = te + 8
    out = out + "]}"
    return out

fn br_extract_code_json(html: string) -> string:
    low := sys_str_lower(html)
    out := "{\"blocks\":["
    cnt := 0
    pos := 0
    while true:
        cs := sys_str_find_from(low, "<code", pos)
        if cs < 0: break
        gt := sys_str_find_from(html, ">", cs)
        if gt < 0: break
        ce := sys_str_find_from(low, "</code>", gt)
        if ce < 0: break
        tag_s := substring(html, cs, gt - cs)
        cls := _br_get_attr(tag_s, "class")
        code_txt := _br_decode_entities(substring(html, gt + 1, ce - gt - 1))
        if cnt > 0: out = out + ","
        out = out + "{\"class\":\"" + br_json_escape(cls) + "\",\"code\":\"" + br_json_escape(code_txt) + "\"}"
        cnt = cnt + 1
        pos = ce + 7
    out = out + "]}"
    return out

fn br_extract_meta_json(html: string) -> string:
    h_head := html if string_length(html) <= 32768 else substring(html, 0, 32768)
    low := sys_str_lower(h_head)
    out := "{\"meta\":["
    cnt := 0
    pos := 0
    while true:
        ms := sys_str_find_from(low, "<meta ", pos)
        if ms < 0: break
        gt := sys_str_find_from(html, ">", ms)
        if gt < 0: break
        tag_s := substring(html, ms, gt - ms + 1)
        mname := _br_get_attr(tag_s, "name")
        if mname == "": mname = _br_get_attr(tag_s, "property")
        mcont := _br_get_attr(tag_s, "content")
        if mname != "" and mcont != "":
            if cnt > 0: out = out + ","
            out = out + "{\"key\":\"" + br_json_escape(mname) + "\",\"content\":\"" + br_json_escape(mcont) + "\"}"
            cnt = cnt + 1
        pos = gt + 1
    out = out + "]}"
    return out

fn br_extract_selector(&page: BrPage, sel_in: string) -> string:
    sel := sys_str_trim(sel_in)
    if sel == "": return page.markdown
    out := ""
    if sys_str_starts(sel, "#") != 0:
        want := substring(sel, 1, string_length(sel) - 1)
        i := 0
        while i < list_size(page.elems):
            e := page.elems[(i)]
            if e.dom_id == want:
                out = out + f"[{e.id}] {e.text} ({e.href})\n"
            i = i + 1
    elif sys_str_starts(sel, ".") != 0:
        want := substring(sel, 1, string_length(sel) - 1)
        i := 0
        while i < list_size(page.elems):
            e := page.elems[(i)]
            if sys_str_find_from(e.cls, want, 0) >= 0:
                out = out + f"[{e.id}] {e.text} ({e.href})\n"
            i = i + 1
    else:
        want := sys_str_lower(sel)
        i := 0
        while i < list_size(page.elems):
            e := page.elems[(i)]
            if e.tag == want or e.kind == want:
                out = out + f"[{e.id}] {e.text} ({e.href})\n"
            i = i + 1
    return out

fn br_extract_schema_json(&page: BrPage, spec_in: string) -> string:
    // spec: "title:h1, nav:.nav, main_link:#lnk"
    pairs := sys_str_split(spec_in, ",")
    out := "{"
    cnt := 0
    i := 0
    while i < list_size(pairs):
        p := sys_str_trim(pairs[(i)])
        col := sys_str_find_from(p, ":", 0)
        if col > 0:
            fk := sys_str_trim(substring(p, 0, col))
            fsel := sys_str_trim(substring(p, col + 1, string_length(p) - col - 1))
            val := sys_str_trim(br_extract_selector(&page, fsel))
            if cnt > 0: out = out + ","
            out = out + "\"" + br_json_escape(fk) + "\":\"" + br_json_escape(val) + "\""
            cnt = cnt + 1
        i = i + 1
    out = out + "}"
    return out

fn br_diff_markdown(prev_md: string, cur_md: string) -> string:
    pl := sys_str_split_lines(prev_md)
    cl := sys_str_split_lines(cur_md)
    out := ""
    i := 0
    while i < list_size(cl):
        ln := sys_str_trim(cl[(i)])
        if ln != "":
            found := 0
            k := 0
            while k < list_size(pl):
                if sys_str_trim(pl[(k)]) == ln:
                    found = 1
                    break
                k = k + 1
            if found == 0: out = out + "+ " + ln + "\n"
        i = i + 1
    return out if out != "" else "(no changes)"

fn _br_unquote(s_in: string) -> string:
    s := sys_str_trim(s_in)
    n := string_length(s)
    if n >= 2:
        b0 := byte_at(s, 0)
        b1 := byte_at(s, n - 1)
        if (b0 == 34 and b1 == 34) or (b0 == 39 and b1 == 39):
            return substring(s, 1, n - 2)
    return s

fn _br_match_sel(&e: BrElem, sel_in: string) -> int:
    sel := sys_str_trim(sel_in)
    if sel == "": return 0
    if sys_str_starts(sel, "#") != 0:
        return 1 if e.dom_id == substring(sel, 1, string_length(sel) - 1) else 0
    if sys_str_starts(sel, ".") != 0:
        want := substring(sel, 1, string_length(sel) - 1)
        return 1 if sys_str_find_from(e.cls, want, 0) >= 0 else 0
    want := sys_str_lower(sel)
    if e.tag == want or e.kind == want: return 1
    return 0

fn br_plain_text(&page: BrPage) -> string:
    lines := sys_str_split_lines(page.markdown)
    out := ""
    i := 0
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        while sys_str_starts(ln, "#") != 0:
            ln = sys_str_trim(substring(ln, 1, string_length(ln) - 1))
        if ln != "":
            if out != "": out = out + "\n"
            out = out + ln
        i = i + 1
    return out

fn br_links_json(&page: BrPage) -> string:
    out := "["
    cnt := 0
    i := 0
    while i < list_size(page.elems):
        e := page.elems[(i)]
        if e.kind == "link":
            if cnt > 0: out = out + ","
            out = out + "{\"id\":" + str(e.id) + ",\"text\":\"" + br_json_escape(e.text) + "\",\"href\":\"" + br_json_escape(e.href) + "\"}"
            cnt = cnt + 1
        i = i + 1
    out = out + "]"
    return out

fn br_tables_csv(html: string) -> string:
    low := sys_str_lower(html)
    out := ""
    pos := 0
    while true:
        rs := sys_str_find_from(low, "<tr", pos)
        if rs < 0: break
        re := sys_str_find_from(low, "</tr>", rs)
        if re < 0: break
        row_s := substring(html, rs, re - rs)
        row_l := substring(low, rs, re - rs)
        rp := 0
        col := 0
        line := ""
        while true:
            c1 := sys_str_find_from(row_l, "<td", rp)
            c2 := sys_str_find_from(row_l, "<th", rp)
            cs := c1
            if cs < 0 or (c2 >= 0 and c2 < cs): cs = c2
            if cs < 0: break
            gt := sys_str_find_from(row_l, ">", cs)
            if gt < 0: break
            ce1 := sys_str_find_from(row_l, "</td>", gt)
            ce2 := sys_str_find_from(row_l, "</th>", gt)
            ce := ce1
            if ce < 0 or (ce2 >= 0 and ce2 < ce): ce = ce2
            if ce < 0: break
            cell := sys_str_trim(_br_collapse_ws(_br_decode_entities(substring(row_s, gt + 1, ce - gt - 1))))
            if col > 0: line = line + ","
            line = line + "\"" + sys_str_replace(cell, "\"", "\"\"") + "\""
            col = col + 1
            rp = ce + 5
        if col > 0: out = out + line + "\n"
        pos = re + 5
    return out

fn br_run_inline_scripts(&page: BrPage):
    low := sys_str_lower(page.raw_html)
    pos := 0
    while true:
        s1 := sys_str_find_from(low, "<script", pos)
        if s1 < 0: break
        gt := sys_str_find_from(low, ">", s1)
        if gt < 0: break
        s2 := sys_str_find_from(low, "</script>", gt)
        if s2 < 0: break
        code := substring(page.raw_html, gt + 1, s2 - gt - 1)
        stmts := sys_str_split(code, ";")
        si := 0
        while si < list_size(stmts):
            st := sys_str_trim(stmts[(si)])
            eq := sys_str_find_from(st, "=", 0)
            if eq > 0:
                lhs := sys_str_trim(substring(st, 0, eq))
                rhs := _br_unquote(substring(st, eq + 1, string_length(st) - eq - 1))
                if lhs == "document.title":
                    page.title = rhs
                elif sys_str_starts(lhs, "document.querySelector(") != 0:
                    q1 := sys_str_find_from(lhs, "'", 22)
                    q2 := sys_str_find_from(lhs, "'", q1 + 1) if q1 >= 0 else -1
                    if q1 < 0:
                        q1 = sys_str_find_from(lhs, "\"", 22)
                        q2 = sys_str_find_from(lhs, "\"", q1 + 1) if q1 >= 0 else -1
                    if q1 >= 0 and q2 > q1:
                        sel := substring(lhs, q1 + 1, q2 - q1 - 1)
                        ei := 0
                        while ei < list_size(page.elems):
                            if _br_match_sel(&page.elems[(ei)], sel) != 0:
                                page.elems[(ei)].text = rhs
                            ei = ei + 1
                        if sel == "h1" or sel == "p" or sel == "body":
                            page.markdown = page.markdown + "\n" + rhs
            si = si + 1
        pos = s2 + 9

fn br_eval_dom_expr(&page: BrPage, expr_in: string) -> string:
    e := sys_str_trim(expr_in)
    if e == "document.title": return page.title
    if e == "document.URL" or e == "location.href" or e == "window.location.href": return page.url
    if e == "document.body.innerText" or e == "document.body.textContent": return br_plain_text(&page)
    if e == "document.forms.length": return str(list_size(page.forms))
    if e == "document.links.length":
        cnt := 0
        i := 0
        while i < list_size(page.elems):
            if page.elems[(i)].kind == "link": cnt = cnt + 1
            i = i + 1
        return str(cnt)
    if sys_str_starts(e, "document.querySelectorAll(") != 0:
        q1 := sys_str_find_from(e, "'", 25)
        q2 := sys_str_find_from(e, "'", q1 + 1) if q1 >= 0 else -1
        if q1 < 0:
            q1 = sys_str_find_from(e, "\"", 25)
            q2 = sys_str_find_from(e, "\"", q1 + 1) if q1 >= 0 else -1
        if q1 >= 0 and q2 > q1:
            sel := substring(e, q1 + 1, q2 - q1 - 1)
            cnt := 0
            i := 0
            while i < list_size(page.elems):
                if _br_match_sel(&page.elems[(i)], sel) != 0: cnt = cnt + 1
                i = i + 1
            if cnt == 0 and sel == "li":
                // Count <li> tags in raw_html
                low := sys_str_lower(page.raw_html)
                lp := 0
                while true:
                    lf := sys_str_find_from(low, "<li", lp)
                    if lf < 0: break
                    cnt = cnt + 1
                    lp = lf + 3
            if sys_str_find_from(e, ".length", q2) >= 0: return str(cnt)
            return str(cnt)
    if sys_str_starts(e, "document.getElementById(") != 0:
        q1 := sys_str_find_from(e, "'", 23)
        q2 := sys_str_find_from(e, "'", q1 + 1) if q1 >= 0 else -1
        if q1 < 0:
            q1 = sys_str_find_from(e, "\"", 23)
            q2 = sys_str_find_from(e, "\"", q1 + 1) if q1 >= 0 else -1
        if q1 >= 0 and q2 > q1:
            idv := substring(e, q1 + 1, q2 - q1 - 1)
            return sys_str_trim(br_extract_selector(&page, "#" + idv))
    if sys_str_starts(e, "document.querySelector(") != 0:
        q1 := sys_str_find_from(e, "'", 22)
        q2 := sys_str_find_from(e, "'", q1 + 1) if q1 >= 0 else -1
        if q1 < 0:
            q1 = sys_str_find_from(e, "\"", 22)
            q2 = sys_str_find_from(e, "\"", q1 + 1) if q1 >= 0 else -1
        if q1 >= 0 and q2 > q1:
            sel := substring(e, q1 + 1, q2 - q1 - 1)
            i := 0
            while i < list_size(page.elems):
                if _br_match_sel(&page.elems[(i)], sel) != 0:
                    if sys_str_find_from(e, ".href", q2) >= 0: return page.elems[(i)].href
                    if sys_str_find_from(e, ".textContent", q2) >= 0 or sys_str_find_from(e, ".innerText", q2) >= 0:
                        return page.elems[(i)].text
                i = i + 1
            return sys_str_trim(br_extract_selector(&page, sel))
    return ""

fn br_detect_revealable_regions(raw_html: string) -> vector[string]:
    regions := vector[string]()
    lim := string_length(raw_html)
    if lim > 131072: lim = 131072
    low := sys_str_lower(substring(raw_html, 0, lim))
    if sys_str_find_from(low, "fides-modal-link", 0) >= 0 or sys_str_find_from(low, "onetrust", 0) >= 0 or sys_str_find_from(low, "didomi", 0) >= 0 or sys_str_find_from(low, "consent-", 0) >= 0:
        list_push(regions, "consent_trigger")
    if sys_str_find_from(low, "<details", 0) >= 0:
        list_push(regions, "details_accordion")
    if sys_str_find_from(low, "aria-expanded=\"false\"", 0) >= 0:
        list_push(regions, "aria_collapsed")
    if sys_str_find_from(low, "role=\"dialog\"", 0) >= 0 or sys_str_find_from(low, "role=\"alertdialog\"", 0) >= 0:
        list_push(regions, "dialog_region")
    return regions

fn _br_replace_capped(s: string, pat: string, rep: string, cap: int) -> string:
    if cap <= 0 or sys_str_find_from(s, pat, 0) < 0: return s
    out := ""
    pos := 0
    cnt := 0
    plen := string_length(pat)
    n := string_length(s)
    while pos < n and cnt < cap:
        idx := sys_str_find_from(s, pat, pos)
        if idx < 0: break
        out = out + substring(s, pos, idx - pos) + rep
        pos = idx + plen
        cnt = cnt + 1
    if pos < n: out = out + substring(s, pos, n - pos)
    return out

fn br_reveal_collapsed_html(raw_html: string, max_reveals: int) -> string:
    if max_reveals <= 0 or string_length(raw_html) > 262144: return raw_html
    out := _br_replace_capped(raw_html, "aria-expanded=\"false\"", "aria-expanded=\"true\"", max_reveals)
    out = _br_replace_capped(out, "<details", "<details open", max_reveals)
    return out
