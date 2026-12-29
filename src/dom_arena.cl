// Mutable Arena DOM Tree & Full CSS Selector Matcher (100% Pure Cluster)
import std.sysutil
import dom

model DomNode:
    id: int
    kind: string        // "document", "element", "text"
    tag: string         // lowercase tag name
    dom_id: string
    cls: string
    text: string
    attr_keys: vector[string]
    attr_vals: vector[string]
    parent: int
    children: vector[int]
    style_idx: int

model DomTree:
    nodes: vector[DomNode]
    root_id: int

fn _da_new_node(id: int, kind: string, tag: string, txt: string) -> DomNode:
    return DomNode(
        id: id, kind: kind, tag: tag, dom_id: "", cls: "", text: txt,
        attr_keys: vector[string](), attr_vals: vector[string](),
        parent: -1, children: vector[int](), style_idx: -1
    )

fn dom_new_tree() -> DomTree:
    t := DomTree(nodes: vector[DomNode](), root_id: 0)
    list_push(t.nodes, _da_new_node(0, "document", "#document", ""))
    return t

fn dom_create_element(&t: DomTree, tag_in: string) -> int:
    nid := list_size(t.nodes)
    list_push(t.nodes, _da_new_node(nid, "element", sys_str_lower(tag_in), ""))
    return nid

fn dom_create_text(&t: DomTree, txt: string) -> int:
    nid := list_size(t.nodes)
    list_push(t.nodes, _da_new_node(nid, "text", "#text", txt))
    return nid

fn dom_remove_child(&t: DomTree, parent_id: int, child_id: int):
    if parent_id < 0 or parent_id >= list_size(t.nodes): return
    if child_id < 0 or child_id >= list_size(t.nodes): return
    ch := t.nodes[(parent_id)].children
    nv := vector[int]()
    i := 0
    while i < list_size(ch):
        if ch[(i)] != child_id: list_push(nv, ch[(i)])
        i = i + 1
    t.nodes[(parent_id)].children = nv
    t.nodes[(child_id)].parent = -1

fn dom_append_child(&t: DomTree, parent_id: int, child_id: int):
    if parent_id < 0 or parent_id >= list_size(t.nodes): return
    if child_id < 0 or child_id >= list_size(t.nodes): return
    old_p := t.nodes[(child_id)].parent
    if old_p >= 0: dom_remove_child(&t, old_p, child_id)
    t.nodes[(child_id)].parent = parent_id
    list_push(t.nodes[(parent_id)].children, child_id)

fn dom_insert_before(&t: DomTree, parent_id: int, new_id: int, ref_id: int):
    if parent_id < 0 or parent_id >= list_size(t.nodes): return
    if new_id < 0 or new_id >= list_size(t.nodes): return
    old_p := t.nodes[(new_id)].parent
    if old_p >= 0: dom_remove_child(&t, old_p, new_id)
    t.nodes[(new_id)].parent = parent_id
    ch := t.nodes[(parent_id)].children
    nv := vector[int]()
    inserted := 0
    i := 0
    while i < list_size(ch):
        if ch[(i)] == ref_id and inserted == 0:
            list_push(nv, new_id)
            inserted = 1
        list_push(nv, ch[(i)])
        i = i + 1
    if inserted == 0: list_push(nv, new_id)
    t.nodes[(parent_id)].children = nv

fn dom_set_attr(&t: DomTree, nid: int, k_in: string, v: string):
    if nid < 0 or nid >= list_size(t.nodes): return
    k := sys_str_lower(k_in)
    if k == "id": t.nodes[(nid)].dom_id = v
    elif k == "class": t.nodes[(nid)].cls = v
    ak := t.nodes[(nid)].attr_keys
    i := 0
    while i < list_size(ak):
        if ak[(i)] == k:
            t.nodes[(nid)].attr_vals[(i)] = v
            return
        i = i + 1
    list_push(t.nodes[(nid)].attr_keys, k)
    list_push(t.nodes[(nid)].attr_vals, v)

fn dom_get_attr(&t: DomTree, nid: int, k_in: string) -> string:
    if nid < 0 or nid >= list_size(t.nodes): return ""
    k := sys_str_lower(k_in)
    ak := t.nodes[(nid)].attr_keys
    i := 0
    while i < list_size(ak):
        if ak[(i)] == k: return t.nodes[(nid)].attr_vals[(i)]
        i = i + 1
    return ""

fn dom_has_class(&t: DomTree, nid: int, cls_name: string) -> int:
    if nid < 0 or nid >= list_size(t.nodes): return 0
    parts := sys_str_split(t.nodes[(nid)].cls, " ")
    i := 0
    while i < list_size(parts):
        if sys_str_trim(parts[(i)]) == cls_name: return 1
        i = i + 1
    return 0

fn dom_text_content(&t: DomTree, nid: int) -> string:
    if nid < 0 or nid >= list_size(t.nodes): return ""
    nd := t.nodes[(nid)]
    if nd.kind == "text": return nd.text
    if nd.tag == "script" or nd.tag == "style": return ""
    out := ""
    i := 0
    while i < list_size(nd.children):
        out = out + dom_text_content(&t, nd.children[(i)])
        i = i + 1
    return out

fn dom_set_text_content(&t: DomTree, nid: int, txt: string):
    if nid < 0 or nid >= list_size(t.nodes): return
    if t.nodes[(nid)].kind == "text":
        t.nodes[(nid)].text = txt
        return
    t.nodes[(nid)].children = vector[int]()
    if txt != "":
        tid := dom_create_text(&t, txt)
        dom_append_child(&t, nid, tid)

fn _da_is_void(tag: string) -> int:
    if tag == "br" or tag == "hr" or tag == "img" or tag == "input" or tag == "meta" or tag == "link" or tag == "source" or tag == "area" or tag == "base" or tag == "col" or tag == "embed" or tag == "param" or tag == "track" or tag == "wbr":
        return 1
    return 0

fn dom_serialize_html(&t: DomTree, nid: int) -> string:
    if nid < 0 or nid >= list_size(t.nodes): return ""
    nd := t.nodes[(nid)]
    if nd.kind == "text": return nd.text
    if nd.kind == "document":
        out := ""
        i := 0
        while i < list_size(nd.children):
            out = out + dom_serialize_html(&t, nd.children[(i)])
            i = i + 1
        return out
    out := "<" + nd.tag
    i := 0
    while i < list_size(nd.attr_keys):
        out = out + " " + nd.attr_keys[(i)] + "=\"" + nd.attr_vals[(i)] + "\""
        i = i + 1
    out = out + ">"
    if _da_is_void(nd.tag) != 0: return out
    i = 0
    while i < list_size(nd.children):
        out = out + dom_serialize_html(&t, nd.children[(i)])
        i = i + 1
    out = out + "</" + nd.tag + ">"
    return out

fn _da_parse_attrs(&t: DomTree, nid: int, attr_str: string):
    s := sys_str_trim(attr_str)
    n := string_length(s)
    i := 0
    while i < n:
        while i < n and (byte_at(s, i) == 32 or byte_at(s, i) == 9 or byte_at(s, i) == 10 or byte_at(s, i) == 13):
            i = i + 1
        if i >= n: break
        ks := i
        while i < n and byte_at(s, i) != 61 and byte_at(s, i) != 32 and byte_at(s, i) != 47:
            i = i + 1
        k := sys_str_lower(substring(s, ks, i - ks))
        if k == "":
            i = i + 1
            continue
        while i < n and byte_at(s, i) == 32: i = i + 1
        v := ""
        if i < n and byte_at(s, i) == 61:
            i = i + 1
            while i < n and byte_at(s, i) == 32: i = i + 1
            if i < n and (byte_at(s, i) == 34 or byte_at(s, i) == 39):
                q := byte_at(s, i)
                i = i + 1
                vs := i
                while i < n and byte_at(s, i) != q: i = i + 1
                v = substring(s, vs, i - vs)
                if i < n: i = i + 1
            else:
                vs := i
                while i < n and byte_at(s, i) != 32 and byte_at(s, i) != 9: i = i + 1
                v = substring(s, vs, i - vs)
        dom_set_attr(&t, nid, k, _br_decode_entities(v))

fn dom_parse_html_into(&t: DomTree, parent_id: int, html: string):
    n := string_length(html)
    stack := vector[int]()
    list_push(stack, parent_id)
    pos := 0
    while pos < n:
        lt := sys_str_find_from(html, "<", pos)
        if lt < 0:
            rem := substring(html, pos, n - pos)
            if rem != "":
                tid := dom_create_text(&t, _br_decode_entities(rem))
                dom_append_child(&t, stack[(list_size(stack) - 1)], tid)
            break
        if lt > pos:
            txt := substring(html, pos, lt - pos)
            tid := dom_create_text(&t, _br_decode_entities(txt))
            dom_append_child(&t, stack[(list_size(stack) - 1)], tid)
        if lt + 3 < n and substring(html, lt, 4) == "<!--":
            ce := sys_str_find_from(html, "-->", lt + 4)
            pos = n if ce < 0 else ce + 3
            continue
        gt := sys_str_find_from(html, ">", lt + 1)
        if gt < 0: break
        raw_tag := sys_str_trim(substring(html, lt + 1, gt - lt - 1))
        pos = gt + 1
        if raw_tag == "" or sys_str_starts(raw_tag, "!") != 0 or sys_str_starts(raw_tag, "?") != 0:
            continue
        if sys_str_starts(raw_tag, "/") != 0:
            ctag := sys_str_lower(sys_str_trim(substring(raw_tag, 1, string_length(raw_tag) - 1)))
            k := list_size(stack) - 1
            while k > 0:
                if t.nodes[(stack[(k)])].tag == ctag:
                    while list_size(stack) > k: list_pop(stack)
                    break
                k = k - 1
            continue
        self_close := 0
        if sys_str_ends(raw_tag, "/") != 0:
            self_close = 1
            raw_tag = sys_str_trim(substring(raw_tag, 0, string_length(raw_tag) - 1))
        sp := sys_str_find_from(raw_tag, " ", 0)
        tb := sys_str_find_from(raw_tag, "\t", 0)
        nl := sys_str_find_from(raw_tag, "\n", 0)
        split_at := sp
        if split_at < 0 or (tb >= 0 and tb < split_at): split_at = tb
        if split_at < 0 or (nl >= 0 and nl < split_at): split_at = nl
        tname := sys_str_lower(raw_tag if split_at < 0 else substring(raw_tag, 0, split_at))
        astr := "" if split_at < 0 else substring(raw_tag, split_at + 1, string_length(raw_tag) - split_at - 1)
        nid := dom_create_element(&t, tname)
        if astr != "": _da_parse_attrs(&t, nid, astr)
        dom_append_child(&t, stack[(list_size(stack) - 1)], nid)
        if tname == "script" or tname == "style":
            end_tag := "</" + tname + ">"
            low_rest := sys_str_lower(substring(html, pos, n - pos))
            et := sys_str_find_from(low_rest, end_tag, 0)
            if et >= 0:
                inner := substring(html, pos, et)
                if inner != "":
                    tid := dom_create_text(&t, inner)
                    dom_append_child(&t, nid, tid)
                pos = pos + et + string_length(end_tag)
            continue
        if self_close == 0 and _da_is_void(tname) == 0:
            list_push(stack, nid)

fn _da_elem_index_in_parent(&t: DomTree, nid: int) -> int:
    p := t.nodes[(nid)].parent
    if p < 0: return 1
    ch := t.nodes[(p)].children
    idx := 0
    i := 0
    while i < list_size(ch):
        c := ch[(i)]
        if t.nodes[(c)].kind == "element":
            idx = idx + 1
            if c == nid: return idx
        i = i + 1
    return 1

fn _da_elem_count_in_parent(&t: DomTree, nid: int) -> int:
    p := t.nodes[(nid)].parent
    if p < 0: return 1
    ch := t.nodes[(p)].children
    cnt := 0
    i := 0
    while i < list_size(ch):
        if t.nodes[(ch[(i)])].kind == "element": cnt = cnt + 1
        i = i + 1
    return cnt

fn dom_match_simple(&t: DomTree, nid: int, part_in: string) -> int:
    if nid < 0 or nid >= list_size(t.nodes): return 0
    nd := t.nodes[(nid)]
    if nd.kind != "element": return 0
    s := sys_str_trim(part_in)
    if s == "" or s == "*": return 1
    // Check pseudo-classes :first-child, :last-child, :nth-child(k)
    col := sys_str_find_from(s, ":", 0)
    if col >= 0:
        pseudo := sys_str_lower(substring(s, col + 1, string_length(s) - col - 1))
        base := substring(s, 0, col)
        if base != "" and dom_match_simple(&t, nid, base) == 0: return 0
        if pseudo == "first-child": return 1 if _da_elem_index_in_parent(&t, nid) == 1 else 0
        if pseudo == "last-child": return 1 if _da_elem_index_in_parent(&t, nid) == _da_elem_count_in_parent(&t, nid) else 0
        if sys_str_starts(pseudo, "nth-child(") != 0:
            nstr := substring(pseudo, 10, string_length(pseudo) - 11)
            return 1 if _da_elem_index_in_parent(&t, nid) == to_int(nstr) else 0
        return 0
    // Check attribute [k=v] or [k]
    br := sys_str_find_from(s, "[", 0)
    if br >= 0:
        be := sys_str_find_from(s, "]", br)
        if be < 0: return 0
        base := substring(s, 0, br)
        if base != "" and dom_match_simple(&t, nid, base) == 0: return 0
        inner := substring(s, br + 1, be - br - 1)
        eq := sys_str_find_from(inner, "=", 0)
        if eq < 0:
            ak := sys_str_lower(sys_str_trim(inner))
            i := 0
            while i < list_size(nd.attr_keys):
                if nd.attr_keys[(i)] == ak: return 1
                i = i + 1
            return 0
        ak := sys_str_lower(sys_str_trim(substring(inner, 0, eq)))
        av := _br_unquote(substring(inner, eq + 1, string_length(inner) - eq - 1))
        return 1 if dom_get_attr(&t, nid, ak) == av else 0
    // Compound tag#id.cls1.cls2
    // Split tokens by # and .
    n := string_length(s)
    i := 0
    while i < n:
        ch := byte_at(s, i)
        if ch == 35 or ch == 46:
            i = i + 1
            st := i
            while i < n and byte_at(s, i) != 35 and byte_at(s, i) != 46: i = i + 1
            tok := substring(s, st, i - st)
            if ch == 35 and nd.dom_id != tok: return 0
            if ch == 46 and dom_has_class(&t, nid, tok) == 0: return 0
        else:
            st := i
            while i < n and byte_at(s, i) != 35 and byte_at(s, i) != 46: i = i + 1
            tok := sys_str_lower(substring(s, st, i - st))
            if tok != "*" and nd.tag != tok: return 0
    return 1

fn _da_match_chain(&t: DomTree, nid: int, chain_in: string) -> int:
    chain := sys_str_replace(sys_str_trim(chain_in), ">", " > ")
    raw_toks := sys_str_split(chain, " ")
    toks := vector[string]()
    i := 0
    while i < list_size(raw_toks):
        tk := sys_str_trim(raw_toks[(i)])
        if tk != "": list_push(toks, tk)
        i = i + 1
    if list_size(toks) == 0: return 0
    ti := list_size(toks) - 1
    if dom_match_simple(&t, nid, toks[(ti)]) == 0: return 0
    cur := t.nodes[(nid)].parent
    ti = ti - 1
    while ti >= 0:
        if toks[(ti)] == ">":
            ti = ti - 1
            if ti < 0 or cur < 0 or dom_match_simple(&t, cur, toks[(ti)]) == 0: return 0
            cur = t.nodes[(cur)].parent
            ti = ti - 1
        else:
            found := 0
            while cur >= 0:
                if dom_match_simple(&t, cur, toks[(ti)]) != 0:
                    found = 1
                    cur = t.nodes[(cur)].parent
                    break
                cur = t.nodes[(cur)].parent
            if found == 0: return 0
            ti = ti - 1
    return 1

fn dom_match_selector(&t: DomTree, nid: int, sel_in: string) -> int:
    groups := sys_str_split(sel_in, ",")
    i := 0
    while i < list_size(groups):
        if _da_match_chain(&t, nid, groups[(i)]) != 0: return 1
        i = i + 1
    return 0

fn _da_walk_query(&t: DomTree, nid: int, sel: string, &out: vector[int], first_only: int):
    if nid < 0 or nid >= list_size(t.nodes): return
    if t.nodes[(nid)].kind == "element":
        if dom_match_selector(&t, nid, sel) != 0:
            list_push(out, nid)
            if first_only != 0: return
    ch := t.nodes[(nid)].children
    i := 0
    while i < list_size(ch):
        _da_walk_query(&t, ch[(i)], sel, &out, first_only)
        if first_only != 0 and list_size(out) > 0: return
        i = i + 1

fn dom_query_all(&t: DomTree, root_id: int, sel: string) -> vector[int]:
    out := vector[int]()
    _da_walk_query(&t, root_id, sel, &out, 0)
    return out

fn dom_query_one(&t: DomTree, root_id: int, sel: string) -> int:
    out := vector[int]()
    _da_walk_query(&t, root_id, sel, &out, 1)
    if list_size(out) > 0: return out[(0)]
    return -1
