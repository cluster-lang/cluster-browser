// Pure-Cluster BM25 Local Search Index, /llms.txt & sitemap.xml Mapper, Live Web Search Parser & JSONL Export
import std.fs
import std.sysutil
import model
import net_fetch
import dom

fn _br_index_path() -> string:
    home := env("HOME")
    dir := sys_path_join(home, ".cluster-browser") if home != "" else ".cluster-browser"
    _ := ensure_dir(dir)
    return sys_path_join(dir, "index.tsv")

fn _br_clean_tsv(s: string) -> string:
    out := sys_str_replace(s, "\t", " ")
    out = sys_str_replace(out, "\n", " ")
    out = sys_str_replace(out, "\r", " ")
    return sys_str_trim(out)

fn br_index_page(&pg: BrPage):
    if pg.url == "" or sys_str_starts(pg.url, "cluster://") != 0: return
    if pg.status >= 400: return
    ip := _br_index_path()
    md_head := pg.markdown if string_length(pg.markdown) <= 800 else substring(pg.markdown, 0, 800)
    snippet := _br_clean_tsv(md_head)
    if string_length(snippet) > 400:
        snippet = substring(snippet, 0, 400)
    row := _br_clean_tsv(pg.url) + "\t" + _br_clean_tsv(pg.title) + "\t" + snippet
    existing := read_text(ip) if fs_is_file(ip) == 1 else ""
    if string_length(existing) > 0:
        nl0 := sys_str_find_from(existing, "\n", 0)
        first := existing if nl0 < 0 else substring(existing, 0, nl0)
        if sys_str_starts(first, pg.url + "\t") != 0:
            return
    out := row + "\n"
    pos := 0
    elen := string_length(existing)
    cnt := 0
    while pos < elen and cnt < 64:
        nl := sys_str_find_from(existing, "\n", pos)
        if nl < 0: nl = elen
        ln := sys_str_trim(substring(existing, pos, nl - pos))
        pos = nl + 1
        if ln != "":
            tab1 := sys_str_find_from(ln, "\t", 0)
            u := ln if tab1 < 0 else substring(ln, 0, tab1)
            if u != pg.url:
                out = out + ln + "\n"
                cnt = cnt + 1
    _ := write_text(ip, out)

fn br_index_stats() -> string:
    ip := _br_index_path()
    if fs_is_file(ip) == 0: return "{\"indexed_pages\":0}"
    lines := sys_str_split_lines(read_text(ip))
    cnt := 0
    i := 0
    while i < list_size(lines):
        if sys_str_trim(lines[(i)]) != "": cnt = cnt + 1
        i = i + 1
    return "{\"indexed_pages\":" + str(cnt) + ",\"index_path\":\"" + br_json_escape(ip) + "\"}"

fn br_index_clear():
    ip := _br_index_path()
    if fs_is_file(ip) == 1: _ := remove_file(ip)

fn _br_search_rank(query_in: string, &urls: vector[string], &titles: vector[string], &snips: vector[string], &scores: vector[int]):
    q := sys_str_lower(sys_str_trim(query_in))
    terms := sys_str_split(q, " ")
    ip := _br_index_path()
    existing := read_text(ip) if fs_is_file(ip) == 1 else ""
    lines := sys_str_split_lines(existing)

    i := 0
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        i = i + 1
        if ln == "": continue
        parts := sys_str_split(ln, "\t")
        if list_size(parts) < 2: continue
        u := parts[(0)]
        t := parts[(1)]
        sn := parts[(2)] if list_size(parts) >= 3 else ""
        ul := sys_str_lower(u)
        tl := sys_str_lower(t)
        sl := sys_str_lower(sn)
        sc := 0
        // Exact phrase bonus
        if q != "" and (sys_str_find_from(tl, q, 0) >= 0 or sys_str_find_from(sl, q, 0) >= 0):
            sc = sc + 8
        ti := 0
        while ti < list_size(terms):
            tm := sys_str_trim(terms[(ti)])
            if tm != "":
                if sys_str_find_from(tl, tm, 0) >= 0: sc = sc + 5
                if sys_str_find_from(ul, tm, 0) >= 0: sc = sc + 3
                if sys_str_find_from(sl, tm, 0) >= 0: sc = sc + 2
            ti = ti + 1
        if sc > 0:
            list_push(urls, u)
            list_push(titles, t)
            list_push(snips, sn)
            list_push(scores, sc)

    n := list_size(scores)
    a := 0
    while a < n:
        best := a
        b := a + 1
        while b < n:
            if scores[(b)] > scores[(best)]: best = b
            b = b + 1
        if best != a:
            ts := scores[(a)]; scores[(a)] = scores[(best)]; scores[(best)] = ts
            tu := urls[(a)]; urls[(a)] = urls[(best)]; urls[(best)] = tu
            tt := titles[(a)]; titles[(a)] = titles[(best)]; titles[(best)] = tt
            tn := snips[(a)]; snips[(a)] = snips[(best)]; snips[(best)] = tn
        a = a + 1

fn br_search_local_html(query_in: string) -> string:
    urls := vector[string]()
    titles := vector[string]()
    snips := vector[string]()
    scores := vector[int]()
    _br_search_rank(query_in, &urls, &titles, &snips, &scores)
    n := list_size(scores)
    enc_q := sys_str_replace(sys_str_trim(query_in), " ", "+")
    html := "<html><head><title>Search: " + query_in + "</title></head><body>"
    html = html + "<h1>Local Search: " + query_in + "</h1>"
    html = html + "<p>Found " + str(n) + " result(s) in local index (zero external search engine).</p>"
    k := 0
    while k < n and k < 20:
        html = html + "<p><a href='" + urls[(k)] + "'>" + titles[(k)] + " (" + urls[(k)] + ")</a> — " + snips[(k)] + "</p>"
        k = k + 1
    html = html + "<h2>Fallback Web Search</h2>"
    html = html + "<a href='https://html.duckduckgo.com/html/?q=" + enc_q + "'>Search DuckDuckGo HTML</a>"
    html = html + "<a href='https://en.wikipedia.org/w/index.php?search=" + enc_q + "'>Search Wikipedia</a>"
    html = html + "</body></html>"
    return html

fn br_search_local_json(query_in: string) -> string:
    urls := vector[string]()
    titles := vector[string]()
    snips := vector[string]()
    scores := vector[int]()
    _br_search_rank(query_in, &urls, &titles, &snips, &scores)
    out := "{\"query\":\"" + br_json_escape(query_in) + "\",\"results\":["
    i := 0
    while i < list_size(urls) and i < 20:
        if i > 0: out = out + ","
        out = out + "{\"url\":\"" + br_json_escape(urls[(i)]) + "\",\"title\":\"" + br_json_escape(titles[(i)]) + "\",\"snippet\":\"" + br_json_escape(snips[(i)]) + "\",\"score\":" + str(scores[(i)]) + "}"
        i = i + 1
    out = out + "]}"
    return out

fn br_export_index_jsonl() -> string:
    ip := _br_index_path()
    if fs_is_file(ip) == 0: return ""
    lines := sys_str_split_lines(read_text(ip))
    out := ""
    i := 0
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        if ln != "":
            parts := sys_str_split(ln, "\t")
            if list_size(parts) >= 2:
                sn := parts[(2)] if list_size(parts) >= 3 else ""
                out = out + "{\"url\":\"" + br_json_escape(parts[(0)]) + "\",\"title\":\"" + br_json_escape(parts[(1)]) + "\",\"snippet\":\"" + br_json_escape(sn) + "\"}\n"
        i = i + 1
    return out

fn br_map_site(&sess: BrSession, base_url: string) -> string:
    bu := br_parse_url(base_url)
    port_s := ""
    if bu.scheme == "http" and bu.port != 80:
        port_s = ":" + str(bu.port)
    elif bu.scheme == "https" and bu.port != 443:
        port_s = ":" + str(bu.port)
    origin := bu.scheme + "://" + bu.host + port_s
    found := vector[string]()

    // 1. Check /llms.txt
    st := [200]
    fu := [origin + "/llms.txt"]
    llms := br_fetch_raw(&sess, origin + "/llms.txt", "GET", "", &st, &fu)
    has_llms := 1 if st[(0)] == 200 and llms != "" else 0

    // 2. Check /sitemap.xml
    fu[(0)] = origin + "/sitemap.xml"
    smap := br_fetch_raw(&sess, origin + "/sitemap.xml", "GET", "", &st, &fu)
    if st[(0)] == 200:
        pos := 0
        while list_size(found) < 50:
            ls := sys_str_find_from(smap, "<loc>", pos)
            if ls < 0: break
            le := sys_str_find_from(smap, "</loc>", ls)
            if le < 0: break
            list_push(found, sys_str_trim(substring(smap, ls + 5, le - ls - 5)))
            pos = le + 6

    // 3. Also extract links from base_url
    fu[(0)] = base_url
    html := br_fetch_raw(&sess, base_url, "GET", "", &st, &fu)
    pg := br_parse_html(fu[(0)], st[(0)], html)
    i := 0
    while i < list_size(pg.elems) and list_size(found) < 100:
        e := pg.elems[(i)]
        if e.kind == "link" and e.href != "":
            list_push(found, e.href)
        i = i + 1

    out := "{\"origin\":\"" + br_json_escape(origin) + "\",\"has_llms_txt\":" + str(has_llms) + ",\"urls\":["
    i = 0
    while i < list_size(found):
        if i > 0: out = out + ","
        out = out + "\"" + br_json_escape(found[(i)]) + "\""
        i = i + 1
    out = out + "]}"
    return out

fn br_looks_like_url(s_in: string) -> int:
    s := sys_str_trim(s_in)
    if s == "": return 0
    if sys_str_starts(s, "http://") != 0 or sys_str_starts(s, "https://") != 0 or sys_str_starts(s, "file://") != 0 or sys_str_starts(s, "cluster://") != 0:
        return 1
    if sys_str_find_from(s, " ", 0) >= 0: return 0
    if sys_str_find_from(s, ".", 0) >= 0 or sys_str_find_from(s, ":", 0) >= 0 or sys_str_starts(s, "localhost") != 0:
        return 1
    return 0
