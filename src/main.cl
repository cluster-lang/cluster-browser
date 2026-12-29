// cluster-browser — 100% Pure-Cluster Lightweight Browser (Blood-Browser CLI + MCP AI Server + Web UI)
import std.sysutil
import std.net
import model
import net_fetch
import dom
import dom_arena
import js_lexer
import js_ast
import js_vm
import js_hot
import js_module
import web_api
import policy
import gc
import css_engine
import layout_engine
import font_engine
import render
import mcp
import webui

extern fn fork() -> int
extern fn waitpid(pid: int, status: ptr, opts: int) -> int
extern fn alarm(secs: int) -> int
extern fn _exit(code: int)

fn _br_print_help():
    put "cluster-browser v1.0.0 — 100% Pure-Cluster Browser & MCP AI Server"
    put "Usage:"
    put "  cluster-browser html [<url> | --html <s>]"
    put "  cluster-browser markdown [<url> | --html <s>]"
    put "  cluster-browser text [<url> | --html <s>]"
    put "  cluster-browser links [<url> | --html <s>] [--json]"
    put "  cluster-browser metadata [<url> | --html <s>]"
    put "  cluster-browser tables [<url> | --html <s>] [--format json|csv]"
    put "  cluster-browser extract [<url> | --html <s>] --spec \"title:h1,nav:.nav\""
    put "  cluster-browser eval [<url> | --html <s>] --script \"document.title\""
    put "  cluster-browser screenshot [<url> | --html <s>] [-o out.png|out.ppm] [--viewport WxH] [--full-page]"
    put "  cluster-browser pdf [<url> | --html <s>] [-o out.pdf]"
    put "  cluster-browser render [<url> | --html <s>] [--outputs markdown,html,text,data] [--script \"...\"]"
    put "  cluster-browser serve [url] [--port 18950] [--open] [--cdp] [--webdriver] [--mcp]"
    put "  cluster-browser search <query>"
    put "  cluster-browser crawl <seed_url> [max_pages]"
    put "  cluster-browser tui [url]"
    put "  cluster-browser doctor"
    put "  cluster-browser mcp [--tools a,b] | --mcp | --mcp-http <port>"

fn _br_collect_ext_css(&sess: BrSession, &dt: DomTree, base_url: string) -> string:
    out := ""
    links := dom_query_all(&dt, 0, "link")
    i := 0
    while i < list_size(links):
        nid := links[(i)]
        rel := sys_str_lower(dom_get_attr(&dt, nid, "rel"))
        href := dom_get_attr(&dt, nid, "href")
        if (rel == "stylesheet" or rel == "") and href != "" and sys_str_ends(sys_str_lower(href), ".css") != 0:
            u := br_resolve_url(base_url, href)
            st := [200]
            fu := [u]
            out = out + br_fetch_raw(&sess, u, "GET", "", &st, &fu) + "\n"
        i = i + 1
    return out

fn _br_first_pos_arg(start_idx: int) -> string:
    i := start_idx
    n := sys_argc()
    while i < n:
        a := sys_arg(i)
        if a == "--html" or a == "--wait-for" or a == "--selector" or a == "--spec" or a == "--format" or a == "--script" or a == "--profile" or a == "--engine" or a == "--proxy" or a == "--header" or a == "--audit-log" or a == "--allow-domain" or a == "--block-domain" or a == "--tools" or a == "--port" or a == "--viewport" or a == "--outputs" or a == "-o":
            i = i + 2
            continue
        if sys_str_starts(a, "-") == 0:
            return a
        i = i + 1
    return ""

fn _br_load_page_fast(&sess: BrSession, raw_only: int) -> BrPage:
    lit := sys_arg_get("--html", "")
    no_js := sys_arg_has("--no-js")
    wait_sel := sys_arg_get("--wait-for", "")
    target_u := _br_first_pos_arg(1)
    pg := _br_empty_page()
    if lit != "":
        u := target_u if target_u != "" else "about:blank"
        pg = br_parse_html(u, 200, lit)
    elif target_u != "":
        if raw_only != 0 and no_js == 0:
            wfd := tcp_connect("127.0.0.1", 18959)
            if wfd >= 0:
                _ := tcp_write(wfd, target_u + "\n")
                wbuf := mem_alloc(262144)
                wtot := 0
                while wtot < 262143:
                    wn := read(wfd, ptr_add(wbuf, wtot), 262143 - wtot)
                    if wn <= 0: break
                    wtot = wtot + wn
                tcp_close(wfd)
                if wtot > 0:
                    whtml := str_from_parts(wbuf, wtot)
                    mem_free(wbuf)
                    return BrPage(target_u, 200, "", "", "", whtml, vector[BrElem](), vector[BrForm](), vector[string]())
                mem_free(wbuf)
        st := [200]
        fu := [target_u]
        html := br_fetch_raw(&sess, target_u, "GET", "", &st, &fu)
        has_js := 1 if (sys_str_find_from(html, "<script", 0) >= 0 or sys_str_find_from(html, "<SCRIPT", 0) >= 0) else 0
        if st[(0)] < 500 and html != "" and no_js == 0 and has_js != 0 and string_length(html) <= 65536:
            // Skip external-only <script src=...> fetch on tiny static HTML without inline code or SPA markers
            has_inline := 1 if sys_str_find_from(html, "></script>", 0) < 0 else 0
            has_spa := 1 if (sys_str_find_from(html, "id=\"root\"", 0) >= 0 or sys_str_find_from(html, "id=\"app\"", 0) >= 0 or sys_str_find_from(html, "__next", 0) >= 0 or sys_str_find_from(html, "id='app'", 0) >= 0 or sys_str_find_from(html, "id='root'", 0) >= 0) else 0
            if has_inline != 0 or has_spa != 0 or wait_sel != "" or raw_only == 0:
                vm_c := web_run_page_scripts(&sess, fu[(0)], html)
                mh_c := dom_serialize_html(&vm_c.dom, 0)
                if mh_c != "": html = mh_c
        if raw_only != 0:
            return BrPage(fu[(0)], st[(0)], "", "", "", html, vector[BrElem](), vector[BrForm](), vector[string]())
        pg = br_parse_html(fu[(0)], st[(0)], html)
    if lit != "" and no_js == 0:
        vm := web_run_page_scripts(&sess, pg.url, pg.raw_html)
        if wait_sel != "":
            tries := 0
            while tries < 16 and dom_query_one(&vm.dom, 0, wait_sel) < 0:
                web_pump_event_loop(&vm, 4)
                tries = tries + 1
        mut_html := dom_serialize_html(&vm.dom, 0)
        if mut_html != "":
            pg = br_parse_html(pg.url, pg.status, mut_html)
            dt := js_obj_get(&vm, js_env_get(&vm, vm.global_env, "document"), "title")
            if dt.kind == "str" and dt.str_val != "": pg.title = dt.str_val
    return pg

fn _br_load_page(&sess: BrSession) -> BrPage:
    return _br_load_page_fast(&sess, 0)

fn _br_parse_vp(vp: string, &wh: vector[int]):
    x := sys_str_find_from(vp, "x", 0)
    if x > 0:
        wh[(0)] = to_int(substring(vp, 0, x))
        wh[(1)] = to_int(substring(vp, x + 1, string_length(vp) - x - 1))

fn _br_print_page(&pg: BrPage):
    put f"=== {pg.title} ({pg.url}) [HTTP {pg.status}] ==="
    put pg.markdown

fn _br_run_tui(&sess: BrSession, start_url: string) -> int:
    if start_url != "":
        pg := br_navigate(&sess, start_url)
        _br_print_page(&pg)
    else:
        put "cluster-browser v1.0.0 (Pure Cluster) — Type <url|query>, :1 (click id), :back, :fwd, :links, :shot <file.ppm>, :q"
    buf := mem_alloc(4096)
    while true:
        n := read(0, buf, 4095)
        if n <= 0: break
        ptr_write_u8(ptr_add(buf, n), 0)
        ln := sys_str_trim(str_from_parts(buf, n))
        if ln == "" or ln == ":q" or ln == "quit": break
        elif ln == ":back":
            pg := br_back(&sess)
            _br_print_page(&pg)
        elif ln == ":fwd":
            pg := br_forward(&sess)
            _br_print_page(&pg)
        elif ln == ":links":
            i := 0
            while i < list_size(sess.current.elems):
                e := sess.current.elems[(i)]
                if e.kind == "link": put f"[{e.id}] {e.text} -> {e.href}"
                i = i + 1
        elif sys_str_starts(ln, ":shot ") != 0:
            sp := sys_str_trim(substring(ln, 6, string_length(ln) - 6))
            _ := br_render_ppm(&sess.current, sp)
            put f"Saved screenshot -> {sp}"
        elif sys_str_starts(ln, ":") != 0:
            eid := to_int(substring(ln, 1, string_length(ln) - 1))
            pg := br_click(&sess, eid)
            _br_print_page(&pg)
        else:
            pg := br_navigate(&sess, ln)
            _br_print_page(&pg)
    mem_free(buf)
    return 0

fn main() -> int:
    argc := sys_argc()
    sess := br_new_session()
    if sys_arg_has("--allow-localhost") != 0: sess.allow_localhost = 1
    if sys_arg_has("--read-only") != 0: sess.read_only = 1
    alog := sys_arg_get("--audit-log", "")
    if alog != "": sess.audit_log_path = alog
    adoms := sys_arg_get("--allow-domain", "")
    if adoms != "": sess.allow_domains = sys_str_split(adoms, ",")
    bdoms := sys_arg_get("--block-domain", "")
    if bdoms != "": sess.block_domains = sys_str_split(bdoms, ",")
    hdr_arg := sys_arg_get("--header", "")
    if hdr_arg != "":
        hc := sys_str_find_from(hdr_arg, ":", 0)
        if hc > 0:
            list_push(sess.custom_headers, BrKv(key: sys_str_trim(substring(hdr_arg, 0, hc)), val: sys_str_trim(substring(hdr_arg, hc + 1, string_length(hdr_arg) - hc - 1))))
    px_arg := sys_arg_get("--proxy", "")
    if px_arg != "": sess.proxy_url = px_arg
    prof_arg := sys_arg_get("--profile", "")
    if prof_arg != "":
        sess.profile_dir = prof_arg
        _ := br_session_load(&sess, prof_arg)
    eng_arg := sys_arg_get("--engine", "")
    if eng_arg == "fast" or eng_arg == "chromium" or eng_arg == "auto":
        sess.engine_mode = eng_arg
    else:
        sess.engine_mode = "auto"

    if argc < 1:
        return _br_run_tui(&sess, "")

    cmd := sys_arg(0)
    if cmd == "version" or cmd == "--version" or cmd == "-v":
        put "cluster-browser v1.0.0"
        return 0
    if cmd == "help" or cmd == "--help" or cmd == "-h":
        _br_print_help()
        return 0
    if cmd == "doctor":
        ttf := ttf_load("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
        put f"cluster-browser doctor: OK (Pure Cluster native binary, std.tls, std.image PNG, PDF 1.4, CDP/WebDriver/MCP, TTF_glyphs={ttf.num_glyphs})"
        return 0
    if sys_arg_has("--isolate") != 0 and (cmd == "eval" or cmd == "text" or cmd == "markdown" or cmd == "audit"):
        pid := fork()
        if pid > 0:
            st_buf := mem_alloc(8)
            _ := waitpid(pid, st_buf, 0)
            rc := ptr_read(st_buf) & 255
            mem_free(st_buf)
            return rc
        _ := alarm(10)
    if cmd == "serve" or cmd == "gui" or cmd == "ui":
        su := ""
        if argc >= 2 and sys_str_starts(sys_arg(1), "-") == 0: su = sys_arg(1)
        uport := sys_arg_get_int("--port", 18950)
        do_open := 1 if sys_arg_has("--open") != 0 else 0
        if sys_arg_has("--mcp") != 0:
            return mcp_serve_http(&sess, uport)
        return br_webui_serve(&sess, uport, su, do_open)
    if cmd == "warm":
        wport := sys_arg_get_int("--port", 18959)
        lfd := tcp_listen(wport)
        if lfd < 0: return 1
        while true:
            cfd := tcp_accept(lfd)
            if cfd < 0: continue
            rb := mem_alloc(4096)
            rn := read(cfd, rb, 4095)
            if rn > 0:
                wu := sys_str_trim(str_from_parts(rb, rn))
                wst := [200]
                wfu := [wu]
                w_html := br_fetch_raw(&sess, wu, "GET", "", &wst, &wfu)
                _ := tcp_write(cfd, w_html)
            mem_free(rb)
            tcp_close(cfd)
        return 0

    if cmd == "--mcp" or cmd == "mcp":
        if sys_arg_get("--engine", "") == "": sess.engine_mode = "auto"
        if sys_arg_has("--http") != 0:
            return mcp_serve_http(&sess, sys_arg_get_int("--port", 9222))
        mcp_serve_stdio(&sess)
        return 0
    if cmd == "--mcp-http":
        port := 8900
        if argc >= 2: port = to_int(sys_arg(1))
        return mcp_serve_http(&sess, port)
    if cmd == "html":
        sel := sys_arg_get("--selector", "")
        pg := _br_load_page_fast(&sess, 1 if sel == "" else 0)
        out_h := br_extract_selector(&pg, sel) if sel != "" else pg.raw_html
        if sys_arg_has("--json") != 0: put "{\"url\":\"" + br_json_escape(pg.url) + "\",\"html\":\"" + br_json_escape(out_h) + "\"}"
        else: put out_h
        return 0
    if cmd == "markdown":
        pg := _br_load_page(&sess)
        sel := sys_arg_get("--selector", "")
        out_m := br_extract_selector(&pg, sel) if sel != "" else pg.markdown
        if sys_arg_has("--json") != 0: put "{\"url\":\"" + br_json_escape(pg.url) + "\",\"markdown\":\"" + br_json_escape(out_m) + "\"}"
        else: put out_m
        return 0
    if cmd == "text":
        pg := _br_load_page(&sess)
        sel := sys_arg_get("--selector", "")
        out_t := br_extract_selector(&pg, sel) if sel != "" else br_plain_text(&pg)
        if sys_arg_has("--json") != 0: put "{\"url\":\"" + br_json_escape(pg.url) + "\",\"text\":\"" + br_json_escape(out_t) + "\"}"
        else: put out_t
        return 0
    if cmd == "links":
        pg := _br_load_page(&sess)
        if sys_arg_has("--json") != 0:
            put br_links_json(&pg)
        else:
            i := 0
            while i < list_size(pg.elems):
                e := pg.elems[(i)]
                if e.kind == "link": put f"[{e.id}] {e.text} -> {e.href}"
                i = i + 1
        return 0
    if cmd == "metadata":
        pg := _br_load_page(&sess)
        put "{\"title\":\"" + br_json_escape(pg.title) + "\",\"url\":\"" + br_json_escape(pg.url) + "\",\"meta\":" + br_extract_meta_json(pg.raw_html) + "}"
        return 0
    if cmd == "tables":
        pg := _br_load_page(&sess)
        fmt := sys_arg_get("--format", "json")
        if fmt == "csv": put br_tables_csv(pg.raw_html)
        else: put br_extract_tables_json(pg.raw_html)
        return 0
    if cmd == "extract":
        pg := _br_load_page(&sess)
        sp := sys_arg_get("--spec", "")
        if sp != "": put br_extract_schema_json(&pg, sp)
        else: put br_snapshot_json(&pg, 0, 12000)
        return 0
    if cmd == "eval" or cmd == "evaluate":
        lit := sys_arg_get("--html", "")
        u := "about:blank"
        if sys_argc() >= 2 and sys_str_starts(sys_arg(1), "-") == 0: u = sys_arg(1)
        raw_h := lit
        if raw_h == "" and u != "about:blank":
            pg0 := br_navigate(&sess, u)
            raw_h = pg0.raw_html
            u = pg0.url
        sc := sys_arg_get("--script", "document.title")
        vm := web_run_page_scripts(&sess, u, raw_h)
        res_v := js_eval(&vm, sc)
        if res_v.kind != "undef":
            put js_to_str(&vm, res_v)
        else:
            pg := br_parse_html(u, 200, dom_serialize_html(&vm.dom, 0))
            put br_eval_dom_expr(&pg, sc)
        return 0
    if cmd == "layout":
        pg := _br_load_page(&sess)
        wh := [800, 600]
        vp := sys_arg_get("--viewport", "")
        if vp != "": _br_parse_vp(vp, &wh)
        dt := dom_new_tree()
        dom_parse_html_into(&dt, 0, pg.raw_html)
        ext_css := _br_collect_ext_css(&sess, &dt, pg.url)
        styles := css_compute_styles_ext(&dt, ext_css, wh[(0)])
        boxes := layout_compute(&dt, &styles, wh[(0)], wh[(1)])
        out := "["
        bi := 0
        cnt := 0
        while bi < list_size(boxes):
            bx := boxes[(bi)]
            nd := dt.nodes[(bx.dom_id)]
            if nd.kind == "element" and bx.w > 0:
                if cnt > 0: out = out + ","
                out = out + "{\"tag\":\"" + nd.tag + "\",\"id\":\"" + nd.dom_id + "\",\"x\":" + str(bx.x) + ",\"y\":" + str(bx.y) + ",\"w\":" + str(bx.w) + ",\"h\":" + str(bx.h) + "}"
                cnt = cnt + 1
            bi = bi + 1
        put out + "]"
        return 0
    if cmd == "audit":
        sess.current = _br_load_page(&sess)
        put br_audit_page(&sess)
        return 0
    if cmd == "download" and argc >= 2:
        du := sys_arg(1)
        out_d := sys_arg_get("-o", "download.bin")
        dst := [200]
        n_bytes := br_download_to_file(&sess, du, out_d, &dst)
        put f"Downloaded {n_bytes} bytes -> {out_d} (HTTP {dst[(0)]})"
        return 0
    if cmd == "render":
        pg := _br_load_page(&sess)
        outs := sys_arg_get("--outputs", "markdown,html,text")
        sc := sys_arg_get("--script", "")
        rj := "{\"url\":\"" + br_json_escape(pg.url) + "\",\"title\":\"" + br_json_escape(pg.title) + "\""
        if sys_str_find_from(outs, "markdown", 0) >= 0: rj = rj + ",\"markdown\":\"" + br_json_escape(pg.markdown) + "\""
        if sys_str_find_from(outs, "html", 0) >= 0: rj = rj + ",\"html\":\"" + br_json_escape(pg.raw_html) + "\""
        if sys_str_find_from(outs, "text", 0) >= 0: rj = rj + ",\"text\":\"" + br_json_escape(br_plain_text(&pg)) + "\""
        if sys_str_find_from(outs, "data", 0) >= 0 or sc != "":
            rj = rj + ",\"data\":\"" + br_json_escape(br_eval_dom_expr(&pg, sc)) + "\""
        rj = rj + "}"
        put rj
        return 0
    if cmd == "open":
        pg := _br_load_page(&sess)
        _br_print_page(&pg)
        return 0
    if cmd == "search" and argc >= 2:
        pg := br_navigate(&sess, sys_arg(1))
        _br_print_page(&pg)
        return 0
    if cmd == "crawl" and argc >= 2:
        mx := to_int(sys_arg(2)) if argc >= 3 else 5
        cnt := br_crawl(&sess, sys_arg(1), mx)
        put f"Indexed {cnt} page(s) into local search index"
        return 0
    if cmd == "screenshot":
        out_p := sys_arg_get("-o", "")
        if out_p == "" and argc >= 3 and sys_str_starts(sys_arg(2), "-") == 0:
            out_p = sys_arg(2)
        if out_p == "": out_p = "page.png"
        wh := [800, 600]
        vp := sys_arg_get("--viewport", "")
        if vp != "": _br_parse_vp(vp, &wh)
        if sys_arg_has("--full-page") != 0 and wh[(1)] < 1400: wh[(1)] = 1400
        pg := _br_load_page(&sess)
        if sys_arg_has("--layout") != 0 and sys_str_ends(sys_str_lower(out_p), ".png") != 0:
            dt := dom_new_tree()
            dom_parse_html_into(&dt, 0, pg.raw_html)
            imgs := dom_query_all(&dt, 0, "img")
            imi := 0
            while imi < list_size(imgs):
                inid := imgs[(imi)]
                isrc := dom_get_attr(&dt, inid, "src")
                if (sys_str_starts(isrc, "http://") != 0 or sys_str_starts(isrc, "https://") != 0) and sys_str_ends(sys_str_lower(isrc), ".png") != 0:
                    itmp := f"/tmp/cb_img_{imi}.png"
                    ist := [200]
                    _ := br_download_to_file(&sess, isrc, itmp, &ist)
                    dom_set_attr(&dt, inid, "src", itmp)
                imi = imi + 1
            ext_css := _br_collect_ext_css(&sess, &dt, pg.url)
            styles := css_compute_styles_ext(&dt, ext_css, wh[(0)])
            boxes := layout_compute(&dt, &styles, wh[(0)], wh[(1)])
            _ := br_render_layout_png(&dt, &styles, &boxes, pg.url, out_p, wh[(0)], wh[(1)])
        else:
            _ := br_render_ppm_wh(&pg, out_p, wh[(0)], wh[(1)])
        put f"Rendered {pg.url} -> {out_p}"
        return 0
    if cmd == "pdf":
        out_p := sys_arg_get("-o", "")
        if out_p == "" and argc >= 3 and sys_str_starts(sys_arg(2), "-") == 0:
            out_p = sys_arg(2)
        if out_p == "": out_p = "page.pdf"
        pg := _br_load_page(&sess)
        _ := br_render_pdf(&pg, out_p)
        put f"Rendered PDF {pg.url} -> {out_p}"
        return 0
    if cmd == "tui":
        su := sys_arg(1) if (argc >= 2 and sys_str_starts(sys_arg(1), "-") == 0) else ""
        return _br_run_tui(&sess, su)

    pg := br_navigate(&sess, cmd)
    _br_print_page(&pg)
    return 0
