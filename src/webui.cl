// Pure-Cluster Modern Interactive Browser UI Server (Human + AI Agent Inspector)
import std.net
import std.fs
import std.sysutil
import std.crypto
import model
import net_fetch
import dom
import dom_arena
import js_vm
import web_api
import render
import search
import mcp

extern fn system(cmd: ptr) -> int
extern fn setsockopt(fd: int, level: int, opt: int, val: ptr, len: int) -> int
extern fn fork() -> int
extern fn waitpid(pid: int, status: ptr, opts: int) -> int
extern fn _exit(code: int)

fn _ui_set_timeout(fd: int, ms: int):
    tv := mem_alloc(16)
    ptr_write(tv, ms / 1000)
    ptr_write(ptr_add(tv, 8), (ms % 1000) * 1000)
    _ := setsockopt(fd, 1, 20, tv, 16)
    mem_free(tv)

fn _ui_url_decode(s: string) -> string:
    out := ""
    n := string_length(s)
    i := 0
    while i < n:
        b := byte_at(s, i)
        if b == 43:
            out = out + " "
            i = i + 1
        elif b == 37 and i + 2 < n:
            hx := substring(s, i + 1, 2)
            v := sys_hex_to_int(hx)
            cb := mem_alloc(2)
            ptr_write_u8(cb, v & 255)
            ptr_write_u8(ptr_add(cb, 1), 0)
            out = out + str_from_parts(cb, 1)
            mem_free(cb)
            i = i + 3
        else:
            out = out + substring(s, i, 1)
            i = i + 1
    return out

fn _ui_query_param(path: string, key: string) -> string:
    qm := sys_str_find_from(path, "?", 0)
    if qm < 0: return ""
    qs := substring(path, qm + 1, string_length(path) - qm - 1)
    parts := sys_str_split(qs, "&")
    i := 0
    while i < list_size(parts):
        p := parts[(i)]
        eq := sys_str_find_from(p, "=", 0)
        if eq > 0:
            k := substring(p, 0, eq)
            if k == key:
                return _ui_url_decode(substring(p, eq + 1, string_length(p) - eq - 1))
        i = i + 1
    return ""

fn _ui_state_json(&sess: BrSession) -> string:
    _br_sync_tab(&sess)
    snap := br_snapshot_json(&sess.current, 0, 24000)
    tabs := "["
    i := 0
    while i < list_size(sess.tabs):
        t := sess.tabs[(i)]
        if i > 0: tabs = tabs + ","
        tt := t.current.title if t.current.title != "" else "New Tab"
        tabs = tabs + "{\"id\":" + str(t.id) + ",\"url\":\"" + br_json_escape(t.current.url) + "\",\"title\":\"" + br_json_escape(tt) + "\"}"
        i = i + 1
    tabs = tabs + "]"

    logs := "["
    i = 0
    start_l := 0
    if list_size(sess.net_logs) > 30: start_l = list_size(sess.net_logs) - 30
    while i + start_l < list_size(sess.net_logs):
        nl := sess.net_logs[(i + start_l)]
        if i > 0: logs = logs + ","
        logs = logs + "{\"url\":\"" + br_json_escape(nl.url) + "\",\"method\":\"" + nl.method + "\",\"status\":" + str(nl.status) + ",\"latency_ms\":" + str(nl.latency_ms) + ",\"bytes\":" + str(nl.bytes) + ",\"note\":\"" + nl.note + "\"}"
        i = i + 1
    logs = logs + "]"

    tbls := br_extract_tables_json(sess.current.raw_html)
    codes := br_extract_code_json(sess.current.raw_html)
    idx_st := br_index_stats()
    return "{\"active_tab\":" + str(sess.active_tab) + ",\"blocked_ads\":" + str(sess.blocked_ads) + ",\"page\":" + snap + ",\"tabs\":" + tabs + ",\"logs\":" + logs + ",\"tables\":" + tbls + ",\"codes\":" + codes + ",\"index\":" + idx_st + "}"

fn _ui_html_page() -> string:
    h := "<!DOCTYPE html><html><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'>"
    h = h + "<title>Cluster Browser</title><style>"
    h = h + ":root{--blood:#dc1f3a;--blood-60:#ea7989;--blood-10:#fce9eb;--bg:#0c0c0d;--panel:#141416;--card:#19191a;--bd:#262628;--tx:#f4f4f5;--mut:#999;--acc:#dc1f3a;--btn:#dc1f3a;}"
    h = h + "body.light{--bg:#fff;--panel:#fff;--card:#f2f2f2;--bd:#e5e7eb;--tx:#000;--mut:#666;--acc:#dc1f3a;--btn:#dc1f3a;}"
    h = h + "*{box-sizing:border-box}body{margin:0;font-family:system-ui,-apple-system,sans-serif;background:var(--bg);color:var(--tx);display:flex;flex-direction:column;height:100vh}"
    h = h + ".tabs{display:flex;gap:6px;padding:8px 12px 0;background:var(--bg);border-bottom:1px solid var(--bd);overflow-x:auto}"
    h = h + ".tab{padding:7px 14px;border-radius:8px 8px 0 0;background:var(--panel);color:var(--mut);cursor:pointer;font-size:13px;border:1px solid transparent;white-space:nowrap}"
    h = h + ".tab.active{background:var(--card);color:var(--tx);border-color:var(--bd);border-bottom-color:var(--card);border-top:2px solid var(--blood)}"
    h = h + ".bar{display:flex;gap:8px;padding:10px 12px;background:var(--panel);border-bottom:1px solid var(--bd);align-items:center}"
    h = h + ".brand{font-weight:800;color:var(--blood);font-size:14px;padding-right:6px;white-space:nowrap;letter-spacing:-0.02em}"
    h = h + "button{background:var(--card);color:var(--tx);border:1px solid var(--bd);border-radius:8px;padding:7px 12px;cursor:pointer;font-size:13px}"
    h = h + "button:hover{border-color:var(--blood)}button.go{background:var(--btn);border-color:var(--btn);color:#fff;font-weight:600}"
    h = h + "input.url{flex:1;background:var(--bg);color:var(--tx);border:1px solid var(--bd);border-radius:8px;padding:8px 12px;font-size:14px;outline:none;font-family:ui-monospace,monospace}"
    h = h + "input.url:focus{border-color:var(--blood)}"
    h = h + ".subbar{display:flex;gap:8px;padding:8px 12px;background:var(--panel);border-bottom:1px solid var(--bd);align-items:center;flex-wrap:wrap}"
    h = h + ".pill{padding:5px 12px;border-radius:999px;font-size:12px;background:var(--card);color:var(--mut);cursor:pointer;border:1px solid var(--bd)}"
    h = h + ".pill.on{background:var(--blood);color:#fff;border-color:var(--blood);font-weight:600}"
    h = h + ".badge{margin-left:auto;font-size:12px;color:var(--mut);font-family:ui-monospace,monospace}"
    h = h + ".main{flex:1;overflow:auto;padding:20px;max-width:1040px;width:100%;margin:0 auto}"
    h = h + ".card{background:var(--panel);border:1px solid var(--bd);border-radius:12px;padding:18px;margin-bottom:16px}"
    h = h + "h1,h2,h3{margin-top:0;color:var(--tx)}.md{line-height:1.65;white-space:pre-wrap;font-size:15px}"
    h = h + ".elems{display:flex;flex-wrap:wrap;gap:8px;margin-top:12px}"
    h = h + ".el{background:var(--card);border:1px solid var(--bd);border-radius:8px;padding:6px 10px;font-size:13px;cursor:pointer;color:var(--blood-60)}"
    h = h + ".el:hover{border-color:var(--blood);background:rgba(220,31,58,0.12)}"
    h = h + "pre{background:#0c0c0d;color:#f4f4f5;padding:12px;border-radius:8px;overflow:auto;font-size:12px;border:1px solid var(--bd);font-family:ui-monospace,monospace}"
    h = h + "table{width:100%;border-collapse:collapse;font-size:13px}th,td{border:1px solid var(--bd);padding:6px 10px;text-align:left}th{background:var(--card)}"
    h = h + ".warn{background:#451a03;border:1px solid #f59e0b;color:#fde68a;padding:8px 12px;border-radius:8px;margin-bottom:12px;font-size:13px}"
    h = h + "</style></head><body>"
    h = h + "<div class='tabs' id='tabs'></div>"
    h = h + "<div class='bar'><span class='brand'>CLUSTER BROWSER</span>"
    h = h + "<button onclick='act(\"/api/back\")'>Back</button>"
    h = h + "<button onclick='act(\"/api/forward\")'>Fwd</button>"
    h = h + "<button onclick='act(\"/api/reload\")'>Reload</button>"
    h = h + "<input class='url' id='url' placeholder='Enter URL (https://...) or search local index...' onkeydown='if(event.key===\"Enter\")go()'/>"
    h = h + "<button class='go' onclick='go()'>Go / Search</button>"
    h = h + "<button onclick='act(\"/api/tab_new\")'>+ Tab</button>"
    h = h + "<button onclick='document.body.classList.toggle(\"light\")'>Theme</button></div>"
    h = h + "<div class='subbar'>"
    h = h + "<span class='pill on' id='p_reader' onclick='setView(\"reader\")'>Reader View</span>"
    h = h + "<span class='pill' id='p_links' onclick='setView(\"links\")'>Interactive Elements</span>"
    h = h + "<span class='pill' id='p_data' onclick='setView(\"data\")'>Tables & Code</span>"
    h = h + "<span class='pill' id='p_snap' onclick='setView(\"snap\")'>AI Snapshot (JSON)</span>"
    h = h + "<span class='pill' id='p_net' onclick='setView(\"net\")'>Network & Index</span>"
    h = h + "<span class='badge' id='meta'>Ready</span></div>"
    h = h + "<div class='main' id='main'></div>"
    h = h + "<script>"
    h = h + "let V='reader',S=null;"
    h = h + "function setView(v){V=v;['reader','links','data','snap','net'].forEach(k=>document.getElementById('p_'+k).className='pill'+(k===v?' on':''));render();}"
    h = h + "async function act(u){const r=await fetch(u);S=await r.json();document.getElementById('url').value=S.page.url||'';render();}"
    h = h + "function go(){const u=document.getElementById('url').value.trim();if(u)act('/api/nav?u='+encodeURIComponent(u));}"
    h = h + "function render(){if(!S)return;const p=S.page;"
    h = h + "document.getElementById('meta').textContent='HTTP '+p.status+' | Ads blocked: '+S.blocked_ads+' | Indexed: '+(S.index?S.index.indexed_pages:0);"
    h = h + "document.getElementById('tabs').innerHTML=S.tabs.map(function(t){return '<div class=\"tab'+(t.id===S.active_tab?' active':'')+'\" onclick=\"act(\\'/api/tab_switch?id='+t.id+'\\')\">'+(t.title||'Tab '+t.id).slice(0,24)+'</div>';}).join('');"
    h = h + "let out='';if(p.security_warnings&&p.security_warnings.length){out+='<div class=\"warn\">Security Guard: '+p.security_warnings.join(', ')+'</div>';}"
    h = h + "if(V==='reader'){out+='<div class=\"card\"><h2>'+(p.title||'Cluster Browser')+'</h2><div class=\"md\">'+(p.markdown||'').replace(/</g,'&lt;')+'</div></div>';"
    h = h + "const links=(p.elements||[]).filter(function(e){return e.role==='link';});if(links.length){out+='<div class=\"card\"><h3>Links ('+links.length+')</h3><div class=\"elems\">'+links.slice(0,40).map(function(e){return '<span class=\"el\" onclick=\"act(\\'/api/click?id='+e.id+'\\')\">['+e.id+'] '+e.label+'</span>';}).join('')+'</div></div>';}}"
    h = h + "else if(V==='links'){out+='<div class=\"card\"><h3>Interactive Elements ('+(p.elements||[]).length+')</h3><div class=\"elems\">'+(p.elements||[]).map(function(e){return e.role==='input'?'<input placeholder=\"'+e.label+'\" style=\"padding:6px;border-radius:6px;background:#090d16;color:#fff;border:1px solid #334155\" onchange=\"fetch(\\'/api/type?id='+e.id+'&t=\\'+encodeURIComponent(this.value))\"/>':'<span class=\"el\" onclick=\"act(\\'/api/click?id='+e.id+'\\')\">['+e.id+':'+e.role+'] '+e.label+'</span>';}).join('')+'</div></div>';}"
    h = h + "else if(V==='data'){out+='<div class=\"card\"><h3>Tables</h3>'+(S.tables.tables||[]).map(function(tb){return '<table>'+tb.rows.map(function(r){return '<tr>'+r.map(function(c){return '<td>'+c+'</td>';}).join('')+'</tr>';}).join('')+'</table><br/>';}).join('')+'<h3>Code Blocks</h3>'+(S.codes.blocks||[]).map(function(b){return '<pre>'+b.code.replace(/</g,'&lt;')+'</pre>';}).join('')+'</div>';}"
    h = h + "else if(V==='snap'){out+='<div class=\"card\"><h3>AI Accessibility Snapshot</h3><pre>'+JSON.stringify(p,null,2).replace(/</g,'&lt;')+'</pre></div>';}"
    h = h + "else if(V==='net'){out+='<div class=\"card\"><h3>Network Telemetry</h3><table><tr><th>Method</th><th>Status</th><th>Latency</th><th>Bytes</th><th>URL</th><th>Note</th></tr>'+(S.logs||[]).map(function(l){return '<tr><td>'+l.method+'</td><td>'+l.status+'</td><td>'+l.latency_ms+' ms</td><td>'+l.bytes+'</td><td>'+l.url+'</td><td>'+l.note+'</td></tr>';}).join('')+'</table></div>';}"
    h = h + "document.getElementById('main').innerHTML=out;}"
    h = h + "act('/api/state');</script></body></html>"
    return h

fn _ui_send_resp(cfd: int, code: int, ctype: string, body: string):
    hdr := f"HTTP/1.1 {code} OK\r\nContent-Type: {ctype}\r\nContent-Length: {string_length(body)}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
    _ := tcp_write(cfd, hdr + body)

fn _ui_req_header(req: string, name_low: string) -> string:
    lines := sys_str_split_lines(req)
    i := 1
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        if ln == "": break
        col := sys_str_find_from(ln, ":", 0)
        if col > 0:
            k := sys_str_lower(sys_str_trim(substring(ln, 0, col)))
            if k == name_low:
                return sys_str_trim(substring(ln, col + 1, string_length(ln) - col - 1))
        i = i + 1
    return ""

fn _ui_ws_accept(ws_key: string) -> string:
    hx := sha1(ws_key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")
    raw := mem_alloc(20)
    i := 0
    while i < 20:
        b := sys_hex_to_int(substring(hx, i * 2, 2))
        ptr_write_u8(ptr_add(raw, i), b & 255)
        i = i + 1
    b64 := base64_encode_ptr(raw, 20)
    mem_free(raw)
    return b64

fn _ui_ws_send_text(cfd: int, msg: string):
    mlen := string_length(msg)
    hdr_len := 2
    if mlen >= 126 and mlen <= 65535: hdr_len = 4
    elif mlen > 65535: hdr_len = 10
    buf := mem_alloc(hdr_len + mlen)
    ptr_write_u8(buf, 129) // FIN + text frame
    if mlen < 126:
        ptr_write_u8(ptr_add(buf, 1), mlen)
    elif mlen <= 65535:
        ptr_write_u8(ptr_add(buf, 1), 126)
        ptr_write_u8(ptr_add(buf, 2), (mlen >> 8) & 255)
        ptr_write_u8(ptr_add(buf, 3), mlen & 255)
    else:
        ptr_write_u8(ptr_add(buf, 1), 127)
        ptr_write_u8(ptr_add(buf, 2), 0)
        ptr_write_u8(ptr_add(buf, 3), 0)
        ptr_write_u8(ptr_add(buf, 4), 0)
        ptr_write_u8(ptr_add(buf, 5), 0)
        ptr_write_u8(ptr_add(buf, 6), (mlen >> 24) & 255)
        ptr_write_u8(ptr_add(buf, 7), (mlen >> 16) & 255)
        ptr_write_u8(ptr_add(buf, 8), (mlen >> 8) & 255)
        ptr_write_u8(ptr_add(buf, 9), mlen & 255)
    i := 0
    while i < mlen:
        ptr_write_u8(ptr_add(buf, hdr_len + i), byte_at(msg, i))
        i = i + 1
    _ := write(cfd, buf, hdr_len + mlen)
    mem_free(buf)

fn _ui_ws_read_frame(cfd: int, &op_v: vector[int]) -> string:
    hbuf := mem_alloc(2)
    n := read(cfd, hbuf, 2)
    if n < 2:
        mem_free(hbuf)
        op_v[(0)] = 8
        return ""
    b0 := ptr_read_u8(hbuf) & 255
    b1 := ptr_read_u8(ptr_add(hbuf, 1)) & 255
    mem_free(hbuf)
    op_v[(0)] = b0 & 15
    if op_v[(0)] == 8: return ""
    masked := (b1 >> 7) & 1
    plen := b1 & 127
    if plen == 126:
        eb := mem_alloc(2)
        if read(cfd, eb, 2) < 2:
            mem_free(eb)
            op_v[(0)] = 8
            return ""
        plen = ((ptr_read_u8(eb) & 255) << 8) | (ptr_read_u8(ptr_add(eb, 1)) & 255)
        mem_free(eb)
    elif plen == 127:
        eb := mem_alloc(8)
        if read(cfd, eb, 8) < 8:
            mem_free(eb)
            op_v[(0)] = 8
            return ""
        plen = ((ptr_read_u8(ptr_add(eb, 4)) & 255) << 24) | ((ptr_read_u8(ptr_add(eb, 5)) & 255) << 16) | ((ptr_read_u8(ptr_add(eb, 6)) & 255) << 8) | (ptr_read_u8(ptr_add(eb, 7)) & 255)
        mem_free(eb)
    mkey := mem_alloc(4)
    if masked != 0:
        _ := read(cfd, mkey, 4)
    if plen <= 0 or plen > 1048576:
        mem_free(mkey)
        return ""
    pbuf := mem_alloc(plen + 1)
    got := 0
    while got < plen:
        r := read(cfd, ptr_add(pbuf, got), plen - got)
        if r <= 0: break
        got = got + r
    if masked != 0:
        i := 0
        while i < got:
            v := (ptr_read_u8(ptr_add(pbuf, i)) & 255) ^ (ptr_read_u8(ptr_add(mkey, i % 4)) & 255)
            ptr_write_u8(ptr_add(pbuf, i), v)
            i = i + 1
    ptr_write_u8(ptr_add(pbuf, got), 0)
    res := str_from_parts(pbuf, got)
    mem_free(pbuf)
    mem_free(mkey)
    return res

fn _ui_read_file_b64(fpath: string) -> string:
    bs := fs_read_bytes(fpath)
    n := list_size(bs)
    if n <= 0: return ""
    p := mem_alloc(n)
    i := 0
    while i < n:
        ptr_write_u8(ptr_add(p, i), bs[(i)] & 255)
        i = i + 1
    b64 := base64_encode_ptr(p, n)
    mem_free(p)
    return b64

fn _ui_send_file_bytes(cfd: int, ctype: string, fpath: string):
    bs := fs_read_bytes(fpath)
    n := list_size(bs)
    hdr := f"HTTP/1.1 200 OK\r\nContent-Type: {ctype}\r\nContent-Length: {n}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
    _ := tcp_write(cfd, hdr)
    if n > 0:
        p := mem_alloc(n)
        i := 0
        while i < n:
            ptr_write_u8(ptr_add(p, i), bs[(i)] & 255)
            i = i + 1
        _ := write(cfd, p, n)
        mem_free(p)

fn _ui_cdp_handle(&sess: BrSession, msg: string) -> string:
    id_raw := _mcp_json_get_id(msg)
    meth := _mcp_json_get_str(msg, "method")
    res := "{}"
    if meth == "Browser.getVersion":
        res = "{\"protocolVersion\":\"1.3\",\"product\":\"cluster-browser/1.0.0\",\"userAgent\":\"cluster-browser/1.0\"}"
    elif meth == "Browser.getBrowserContexts":
        res = "{\"browserContextIds\":[]}"
    elif meth == "Page.enable" or meth == "Runtime.enable" or meth == "DOM.enable" or meth == "Network.enable" or meth == "Target.setAutoAttach" or meth == "Emulation.setDeviceMetricsOverride" or meth == "Input.dispatchMouseEvent" or meth == "Input.dispatchKeyEvent":
        res = "{}"
    elif meth == "DOM.querySelector":
        sel := _mcp_json_get_str(msg, "selector")
        dt := dom_new_tree()
        dom_parse_html_into(&dt, 0, sess.current.raw_html)
        nid := dom_query_one(&dt, 0, sel)
        res = "{\"nodeId\":" + str(nid if nid >= 0 else 0) + "}"
    elif meth == "Target.getTargets":
        res = "{\"targetInfos\":[{\"targetId\":\"0\",\"type\":\"page\",\"title\":\"" + br_json_escape(sess.current.title) + "\",\"url\":\"" + br_json_escape(sess.current.url) + "\",\"attached\":true}]}"
    elif meth == "Target.createTarget":
        u := _mcp_json_get_str(msg, "url")
        tid := br_tab_new(&sess, u)
        res = "{\"targetId\":\"" + str(tid) + "\"}"
    elif meth == "Target.attachToTarget":
        res = "{\"sessionId\":\"cdp-0\"}"
    elif meth == "Page.navigate":
        u := _mcp_json_get_str(msg, "url")
        if u != "": _ := br_navigate(&sess, u)
        res = "{\"frameId\":\"0\"}"
    elif meth == "Runtime.evaluate":
        ex := _mcp_json_get_str(msg, "expression")
        vm := web_run_page_scripts(&sess, sess.current.url, sess.current.raw_html)
        rv := js_eval(&vm, ex)
        val := js_to_str(&vm, rv) if rv.kind != "undef" else br_eval_dom_expr(&sess.current, ex)
        res = "{\"result\":{\"type\":\"string\",\"value\":\"" + br_json_escape(val) + "\"}}"
    elif meth == "DOM.getDocument":
        res = "{\"root\":{\"nodeId\":1,\"nodeType\":9,\"documentURL\":\"" + br_json_escape(sess.current.url) + "\"}}"
    elif meth == "Page.captureScreenshot":
        tp := "/tmp/cb_cdp_shot.png"
        _ := br_render_ppm(&sess.current, tp)
        res = "{\"data\":\"" + _ui_read_file_b64(tp) + "\"}"
    return "{\"id\":" + id_raw + ",\"result\":" + res + "}"

fn _ui_serve_ws_cdp(cfd: int, &sess: BrSession, ws_key: string):
    acc := _ui_ws_accept(ws_key)
    hs := "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + acc + "\r\n\r\n"
    _ := tcp_write(cfd, hs)
    _ui_set_timeout(cfd, 30000)
    while true:
        op_v := [0]
        payload := _ui_ws_read_frame(cfd, &op_v)
        if op_v[(0)] == 8: break
        if op_v[(0)] == 1 and payload != "":
            _ui_ws_send_text(cfd, _ui_cdp_handle(&sess, payload))

fn _ui_v1_load(&sess: BrSession, path: string, body: string) -> BrPage:
    u := _mcp_json_get_str(body, "url")
    if u == "": u = _ui_query_param(path, "url")
    lit := _mcp_json_get_str(body, "html")
    if lit == "": lit = _ui_query_param(path, "html")
    pg := sess.current
    if lit != "":
        pg = br_parse_html(u if u != "" else "about:blank", 200, lit)
        br_run_inline_scripts(&pg)
    elif u != "":
        pg = br_navigate(&sess, u)
        br_run_inline_scripts(&pg)
    return pg

fn _ui_launch_window(port: int):
    url := f"http://127.0.0.1:{port}/"
    cmd := f"nohup xdg-open {url} >/dev/null 2>&1 &"
    cbuf := mem_alloc(string_length(cmd) + 1)
    ci := 0
    while ci < string_length(cmd):
        ptr_write_u8(ptr_add(cbuf, ci), byte_at(cmd, ci))
        ci = ci + 1
    ptr_write_u8(ptr_add(cbuf, string_length(cmd)), 0)
    _ := system(cbuf)
    mem_free(cbuf)

fn br_webui_serve(&sess: BrSession, port: int, start_url: string, open_browser: int) -> int:
    if start_url != "":
        _ := br_navigate(&sess, start_url)
    else:
        home_html := "<html><head><title>Cluster Browser</title></head><body><h1>Cluster Browser v1.0</h1><p>100% Pure-Cluster zero-dependency browser for humans and AI agents.</p><p>Enter any URL (https://...) or search query in the bar above, or try a link below:</p><a href='https://example.com'>Example.com</a><a href='https://cluster-lang.org'>Cluster-Lang.org</a></body></html>"
        sess.current = br_parse_html("cluster://home", 200, home_html)
        _br_sync_tab(&sess)

    sfd := tcp_listen(port)
    if sfd < 0:
        if open_browser != 0:
            _ui_launch_window(port)
            return 0
        put f"Error: failed to bind Web UI on port {port}"
        return 1
    put f"Cluster Browser UI running at http://127.0.0.1:{port}/"
    if open_browser != 0:
        _ui_launch_window(port)

    while true:
        cfd := tcp_accept(sfd)
        if cfd < 0: continue
        _ui_set_timeout(cfd, 2000)
        req := tcp_read(cfd, 32768)
        if string_length(req) == 0:
            tcp_close(cfd)
            continue
        sp1 := sys_str_find_from(req, " ", 0)
        sp2 := sys_str_find_from(req, " ", sp1 + 1) if sp1 > 0 else -1
        path := "/" if (sp1 < 0 or sp2 <= sp1) else substring(req, sp1 + 1, sp2 - sp1 - 1)
        he := sys_str_find_from(req, "\r\n\r\n", 0)
        req_body := "" if he < 0 else substring(req, he + 4, string_length(req) - he - 4)
        ws_key := _ui_req_header(req, "sec-websocket-key")
        if ws_key != "":
            _ui_serve_ws_cdp(cfd, &sess, ws_key)
            tcp_close(cfd)
            continue

        qm := sys_str_find_from(path, "?", 0)
        route := path if qm < 0 else substring(path, 0, qm)

        if sys_arg_has("--isolate") != 0 and sys_str_starts(route, "/v1/") != 0:
            wpid := fork()
            if wpid > 0:
                wst := mem_alloc(8)
                _ := waitpid(wpid, wst, 0)
                mem_free(wst)
                tcp_close(cfd)
                continue

        if route == "/" or route == "/index.html":
            _ui_send_resp(cfd, 200, "text/html; charset=utf-8", _ui_html_page())
        elif route == "/health" or route == "/ready":
            _ui_send_resp(cfd, 200, "application/json", "{\"status\":\"ok\",\"browser\":\"cluster-browser/1.0.0\"}")
        elif route == "/metrics":
            _ui_send_resp(cfd, 200, "text/plain; charset=utf-8", f"cluster_browser_tabs {list_size(sess.tabs)}\ncluster_browser_net_requests {list_size(sess.net_logs)}\ncluster_browser_blocked_ads {sess.blocked_ads}\n")
        elif route == "/openapi.json":
            _ui_send_resp(cfd, 200, "application/json", "{\"openapi\":\"3.0.3\",\"info\":{\"title\":\"cluster-browser\",\"version\":\"1.0.0\"},\"paths\":{\"/v1/html\":{},\"/v1/markdown\":{},\"/v1/text\":{},\"/v1/links\":{},\"/v1/metadata\":{},\"/v1/tables\":{},\"/v1/extract\":{},\"/v1/evaluate\":{},\"/v1/render\":{},\"/v1/screenshot\":{},\"/v1/pdf\":{}}}")
        elif route == "/v1/html":
            t0 := sys_mono_ms()
            pg := _ui_v1_load(&sess, path, req_body)
            if _ui_query_param(path, "json") == "true" or sys_str_find_from(req_body, "\"json\":true", 0) >= 0:
                _ui_send_resp(cfd, 200, "application/json", "{\"content\":\"" + br_json_escape(pg.raw_html) + "\",\"timings\":{\"total_ms\":" + str(sys_mono_ms() - t0) + "}}")
            else:
                _ui_send_resp(cfd, 200, "text/html; charset=utf-8", pg.raw_html)
        elif route == "/v1/markdown":
            t0 := sys_mono_ms()
            pg := _ui_v1_load(&sess, path, req_body)
            if _ui_query_param(path, "json") == "true" or sys_str_find_from(req_body, "\"json\":true", 0) >= 0:
                _ui_send_resp(cfd, 200, "application/json", "{\"content\":\"" + br_json_escape(pg.markdown) + "\",\"timings\":{\"total_ms\":" + str(sys_mono_ms() - t0) + "}}")
            else:
                _ui_send_resp(cfd, 200, "text/markdown; charset=utf-8", pg.markdown)
        elif route == "/v1/text":
            t0 := sys_mono_ms()
            pg := _ui_v1_load(&sess, path, req_body)
            txt_o := br_plain_text(&pg)
            if _ui_query_param(path, "json") == "true" or sys_str_find_from(req_body, "\"json\":true", 0) >= 0:
                _ui_send_resp(cfd, 200, "application/json", "{\"content\":\"" + br_json_escape(txt_o) + "\",\"timings\":{\"total_ms\":" + str(sys_mono_ms() - t0) + "}}")
            else:
                _ui_send_resp(cfd, 200, "text/plain; charset=utf-8", txt_o)
        elif route == "/v1/links":
            pg := _ui_v1_load(&sess, path, req_body)
            _ui_send_resp(cfd, 200, "application/json", br_links_json(&pg))
        elif route == "/v1/metadata":
            pg := _ui_v1_load(&sess, path, req_body)
            _ui_send_resp(cfd, 200, "application/json", "{\"title\":\"" + br_json_escape(pg.title) + "\",\"url\":\"" + br_json_escape(pg.url) + "\",\"meta\":" + br_extract_meta_json(pg.raw_html) + "}")
        elif route == "/v1/tables":
            pg := _ui_v1_load(&sess, path, req_body)
            _ui_send_resp(cfd, 200, "application/json", br_extract_tables_json(pg.raw_html))
        elif route == "/v1/extract":
            pg := _ui_v1_load(&sess, path, req_body)
            sp := _mcp_json_get_str(req_body, "spec")
            if sp == "": sp = _ui_query_param(path, "spec")
            _ui_send_resp(cfd, 200, "application/json", br_extract_schema_json(&pg, sp) if sp != "" else br_snapshot_json(&pg, 0, 12000))
        elif route == "/v1/evaluate":
            pg := _ui_v1_load(&sess, path, req_body)
            sc := _mcp_json_get_str(req_body, "script")
            if sc == "": sc = _ui_query_param(path, "script")
            vm := web_run_page_scripts(&sess, pg.url, pg.raw_html)
            rv := js_eval(&vm, sc)
            ev_s := js_to_str(&vm, rv) if rv.kind != "undef" else br_eval_dom_expr(&pg, sc)
            _ui_send_resp(cfd, 200, "application/json", "{\"result\":\"" + br_json_escape(ev_s) + "\"}")
        elif route == "/v1/render":
            pg := _ui_v1_load(&sess, path, req_body)
            sc := _mcp_json_get_str(req_body, "script")
            rj := "{\"url\":\"" + br_json_escape(pg.url) + "\",\"title\":\"" + br_json_escape(pg.title) + "\",\"markdown\":\"" + br_json_escape(pg.markdown) + "\",\"text\":\"" + br_json_escape(br_plain_text(&pg)) + "\",\"html\":\"" + br_json_escape(pg.raw_html) + "\""
            if sc != "": rj = rj + ",\"data\":\"" + br_json_escape(br_eval_dom_expr(&pg, sc)) + "\""
            rj = rj + "}"
            _ui_send_resp(cfd, 200, "application/json", rj)
        elif route == "/v1/screenshot":
            t0 := sys_mono_ms()
            pg := _ui_v1_load(&sess, path, req_body)
            tp := "/tmp/cb_v1_shot.png"
            _ := br_render_ppm(&pg, tp)
            if _ui_query_param(path, "json") == "true" or sys_str_find_from(req_body, "\"json\":true", 0) >= 0:
                _ui_send_resp(cfd, 200, "application/json", "{\"contentType\":\"image/png\",\"base64\":\"" + _ui_read_file_b64(tp) + "\",\"timings\":{\"total_ms\":" + str(sys_mono_ms() - t0) + "}}")
            else:
                _ui_send_file_bytes(cfd, "image/png", tp)
        elif route == "/v1/pdf":
            t0 := sys_mono_ms()
            pg := _ui_v1_load(&sess, path, req_body)
            tp := "/tmp/cb_v1_page.pdf"
            _ := br_render_pdf(&pg, tp)
            if _ui_query_param(path, "json") == "true" or sys_str_find_from(req_body, "\"json\":true", 0) >= 0:
                _ui_send_resp(cfd, 200, "application/json", "{\"contentType\":\"application/pdf\",\"base64\":\"" + _ui_read_file_b64(tp) + "\",\"timings\":{\"total_ms\":" + str(sys_mono_ms() - t0) + "}}")
            else:
                _ui_send_file_bytes(cfd, "application/pdf", tp)
        elif route == "/api/state":
            _ui_send_resp(cfd, 200, "application/json", _ui_state_json(&sess))
        elif route == "/api/nav":
            u := _ui_query_param(path, "u")
            if u != "": _ := br_navigate(&sess, u)
            _ui_send_resp(cfd, 200, "application/json", _ui_state_json(&sess))
        elif route == "/api/click":
            eid := to_int(_ui_query_param(path, "id"))
            _ := br_click(&sess, eid)
            _ui_send_resp(cfd, 200, "application/json", _ui_state_json(&sess))
        elif route == "/api/type":
            eid := to_int(_ui_query_param(path, "id"))
            t := _ui_query_param(path, "t")
            _ := br_type_elem(&sess, eid, t)
            _ui_send_resp(cfd, 200, "application/json", "{\"ok\":true}")
        elif route == "/api/back":
            _ := br_back(&sess)
            _ui_send_resp(cfd, 200, "application/json", _ui_state_json(&sess))
        elif route == "/api/forward":
            _ := br_forward(&sess)
            _ui_send_resp(cfd, 200, "application/json", _ui_state_json(&sess))
        elif route == "/api/reload":
            _ := br_reload(&sess)
            _ui_send_resp(cfd, 200, "application/json", _ui_state_json(&sess))
        elif route == "/api/tab_new":
            _ := br_tab_new(&sess, "")
            _ui_send_resp(cfd, 200, "application/json", _ui_state_json(&sess))
        elif route == "/api/tab_switch":
            tid := to_int(_ui_query_param(path, "id"))
            _ := br_tab_switch(&sess, tid)
            _ui_send_resp(cfd, 200, "application/json", _ui_state_json(&sess))
        elif route == "/json/version":
            _ui_send_resp(cfd, 200, "application/json", "{\"Browser\":\"cluster-browser/1.0.0\",\"Protocol-Version\":\"1.3\",\"User-Agent\":\"cluster-browser/1.0\",\"webSocketDebuggerUrl\":\"ws://127.0.0.1:" + str(port) + "/devtools/browser/0\"}")
        elif route == "/json/list" or route == "/json":
            _ui_send_resp(cfd, 200, "application/json", "[{\"id\":\"0\",\"type\":\"page\",\"title\":\"" + br_json_escape(sess.current.title) + "\",\"url\":\"" + br_json_escape(sess.current.url) + "\",\"webSocketDebuggerUrl\":\"ws://127.0.0.1:" + str(port) + "/devtools/page/0\"}]")
        elif route == "/session":
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":{\"sessionId\":\"0\",\"capabilities\":{\"browserName\":\"cluster-browser\"}}}")
        elif route == "/session/0":
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":null}")
        elif route == "/session/0/title":
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":\"" + br_json_escape(sess.current.title) + "\"}")
        elif route == "/session/0/url":
            u_wd := _mcp_json_get_str(req_body, "url")
            if u_wd != "": _ := br_navigate(&sess, u_wd)
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":\"" + br_json_escape(sess.current.url) + "\"}")
        elif route == "/session/0/source":
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":\"" + br_json_escape(sess.current.raw_html) + "\"}")
        elif route == "/session/0/execute/sync":
            sc_wd := _mcp_json_get_str(req_body, "script")
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":\"" + br_json_escape(br_eval_dom_expr(&sess.current, sc_wd)) + "\"}")
        elif route == "/session/0/screenshot":
            tp := "/tmp/cb_wd_shot.png"
            _ := br_render_ppm(&sess.current, tp)
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":\"" + _ui_read_file_b64(tp) + "\"}")
        elif route == "/session/0/element":
            val_wd := _mcp_json_get_str(req_body, "value")
            eid_wd := br_find_best_elem(&sess.current, val_wd, "")
            if eid_wd < 0: eid_wd = 1
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":{\"element-6066-11e4-a52e-4f735466cecf\":\"" + str(eid_wd) + "\"}}")
        elif sys_str_starts(route, "/session/0/element/") != 0 and sys_str_ends(route, "/click") != 0:
            _ := br_click(&sess, 1)
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":null}")
        elif sys_str_starts(route, "/session/0/element/") != 0 and sys_str_ends(route, "/value") != 0:
            txt_wd := _mcp_json_get_str(req_body, "text")
            _ := br_type_elem(&sess, 1, txt_wd)
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":null}")
        elif sys_str_starts(route, "/session/0/element/") != 0 and sys_str_ends(route, "/text") != 0:
            _ui_send_resp(cfd, 200, "application/json", "{\"value\":\"" + br_json_escape(br_plain_text(&sess.current)) + "\"}")
        else:
            _ui_send_resp(cfd, 404, "text/plain", "Not Found")
        tcp_close(cfd)
        if sys_arg_has("--isolate") != 0 and sys_str_starts(route, "/v1/") != 0:
            _exit(0)
    return 0
