// Pure-Cluster HTTP/1.1, TLS 1.3 HTTPS, Gzip/Deflate, ETag Cache, SSRF Guard, Network Telemetry & Audit
import std.net
import std.tls
import std.compress
import std.fs
import std.sysutil
import model
import net_http2
import net_ws
import net_sse
import watchdog

extern fn open(path: ptr, flags: int, mode: int) -> int
extern fn read(fd: int, buf: ptr, n: int) -> int
extern fn write(fd: int, buf: ptr, n: int) -> int
extern fn close(fd: int) -> int
extern fn setsockopt(fd: int, level: int, opt: int, val: ptr, len: int) -> int

fn _br_set_sock_timeout(fd: int, secs: int):
    tv := mem_alloc(16)
    ptr_write(tv, secs)
    ptr_write(ptr_add(tv, 8), 0)
    _ := setsockopt(fd, 1, 20, tv, 16)
    _ := setsockopt(fd, 1, 21, tv, 16)
    mem_free(tv)

fn _br_http_body_complete(raw_resp: string) -> int:
    he := sys_str_find_from(raw_resp, "\r\n\r\n", 0)
    if he < 0: return 0
    hdrs := substring(raw_resp, 0, he)
    body_start := he + 4
    body_len := string_length(raw_resp) - body_start
    cl_s := _br_find_hdr(hdrs, "content-length")
    if cl_s != "":
        cl := to_int(cl_s)
        if cl >= 0 and body_len >= cl: return 1
    te := sys_str_lower(_br_find_hdr(hdrs, "transfer-encoding"))
    if sys_str_find_from(te, "chunked", 0) >= 0:
        if body_len >= 5 and sys_str_starts(substring(raw_resp, body_start, 5), "0\r\n\r\n") != 0: return 1
        if sys_str_find_from(raw_resp, "\r\n0\r\n\r\n", body_start) >= 0: return 1
    return 0

fn br_parse_url(url_in: string) -> BrUrl:
    u := sys_str_trim(url_in)
    if sys_str_starts(u, "file://") != 0:
        return BrUrl("file", "", 0, substring(u, 7, string_length(u) - 7))
    scheme := "http"
    rest := u
    if sys_str_starts(u, "https://") != 0:
        scheme = "https"
        rest = substring(u, 8, string_length(u) - 8)
    elif sys_str_starts(u, "http://") != 0:
        scheme = "http"
        rest = substring(u, 7, string_length(u) - 7)
    sl := sys_str_find_from(rest, "/", 0)
    hp := rest if sl < 0 else substring(rest, 0, sl)
    path := "/" if sl < 0 else substring(rest, sl, string_length(rest) - sl)
    col := sys_str_find_from(hp, ":", 0)
    host := hp if col < 0 else substring(hp, 0, col)
    def_p := 443 if scheme == "https" else 80
    port := def_p if col < 0 else to_int(substring(hp, col + 1, string_length(hp) - (col + 1)))
    if port <= 0: port = def_p
    return BrUrl(scheme, host, port, path)

fn br_resolve_url(base_url: string, rel_in: string) -> string:
    r := sys_str_trim(rel_in)
    if r == "" or byte_at(r, 0) == 35:
        return base_url
    if sys_str_starts(r, "http://") != 0:
        return r
    if sys_str_starts(r, "https://") != 0:
        return r
    if sys_str_starts(r, "file://") != 0:
        return r
    bu := br_parse_url(base_url)
    if bu.scheme == "file":
        if sys_str_starts(r, "/") != 0:
            return "file://" + r
        return "file://" + sys_path_join(sys_path_dirname(bu.path), r)
    port_s := ""
    if bu.scheme == "http" and bu.port != 80:
        port_s = ":" + str(bu.port)
    elif bu.scheme == "https" and bu.port != 443:
        port_s = ":" + str(bu.port)
    origin := bu.scheme + "://" + bu.host + port_s
    if string_length(r) >= 2 and byte_at(r, 0) == 47 and byte_at(r, 1) == 47:
        return bu.scheme + ":" + r
    if sys_str_starts(r, "/") != 0:
        return origin + r
    dir_p := sys_path_dirname(bu.path)
    if dir_p == "" or dir_p == ".": dir_p = "/"
    if sys_str_ends(dir_p, "/") == 0: dir_p = dir_p + "/"
    return origin + dir_p + r

fn br_is_private_host(host: string) -> int:
    h := sys_str_lower(sys_str_trim(host))
    if h == "localhost" or h == "0.0.0.0" or h == "::1" or h == "[::1]": return 1
    if sys_str_starts(h, "127.") != 0: return 1
    if sys_str_starts(h, "10.") != 0: return 1
    if sys_str_starts(h, "169.254.") != 0: return 1
    if sys_str_starts(h, "192.168.") != 0: return 1
    if sys_str_starts(h, "172.16.") != 0 or sys_str_starts(h, "172.17.") != 0 or sys_str_starts(h, "172.18.") != 0 or sys_str_starts(h, "172.19.") != 0: return 1
    return 0

fn br_is_ad_domain(host: string) -> int:
    h := sys_str_lower(host)
    if sys_str_find_from(h, "doubleclick.net", 0) >= 0: return 1
    if sys_str_find_from(h, "googlesyndication.com", 0) >= 0: return 1
    if sys_str_find_from(h, "google-analytics.com", 0) >= 0: return 1
    if sys_str_find_from(h, "googletagmanager.com", 0) >= 0: return 1
    if sys_str_find_from(h, "adservice.google", 0) >= 0: return 1
    if sys_str_find_from(h, "connect.facebook.net", 0) >= 0: return 1
    if sys_str_find_from(h, "scorecardresearch.com", 0) >= 0: return 1
    return 0

fn _br_domain_allowed(&sess: BrSession, host: string) -> int:
    h := sys_str_lower(host)
    bi := 0
    while bi < list_size(sess.block_domains):
        if sys_str_find_from(h, sys_str_lower(sess.block_domains[(bi)]), 0) >= 0: return 0
        bi = bi + 1
    if list_size(sess.allow_domains) == 0: return 1
    ai := 0
    while ai < list_size(sess.allow_domains):
        if sys_str_find_from(h, sys_str_lower(sess.allow_domains[(ai)]), 0) >= 0: return 1
        ai = ai + 1
    return 0

fn br_audit_append(&sess: BrSession, action: string, url: string, status: int, note: string):
    if sess.audit_log_path == "": return
    line := "{\"ts_ms\":" + str(sys_time_ms()) + ",\"action\":\"" + action + "\",\"url\":\"" + url + "\",\"status\":" + str(status) + ",\"note\":\"" + note + "\"}\n"
    prev := read_text(sess.audit_log_path) if fs_is_file(sess.audit_log_path) == 1 else ""
    _ := write_text(sess.audit_log_path, prev + line)

fn _br_cookie_header(&sess: BrSession, host: string) -> string:
    out := ""
    i := 0
    while i < list_size(sess.cookies):
        c := sess.cookies[(i)]
        if c.host == host or sys_str_ends(host, "." + c.host) != 0:
            if out != "": out = out + "; "
            out = out + c.name + "=" + c.val
        i = i + 1
    return out

fn _br_store_cookies(&sess: BrSession, host: string, hdrs: string):
    lines := sys_str_split_lines(hdrs)
    i := 0
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        low := sys_str_lower(ln)
        if sys_str_starts(low, "set-cookie:") != 0:
            val_part := sys_str_trim(substring(ln, 11, string_length(ln) - 11))
            semi := sys_str_find_from(val_part, ";", 0)
            nv := val_part if semi < 0 else substring(val_part, 0, semi)
            eq := sys_str_find_from(nv, "=", 0)
            if eq > 0:
                cn := sys_str_trim(substring(nv, 0, eq))
                cv := sys_str_trim(substring(nv, eq + 1, string_length(nv) - (eq + 1)))
                found := 0
                ci := 0
                while ci < list_size(sess.cookies):
                    if sess.cookies[(ci)].host == host and sess.cookies[(ci)].name == cn:
                        sess.cookies[(ci)] = BrCookie(host, cn, cv)
                        found = 1
                        break
                    ci = ci + 1
                if found == 0 and list_size(sess.cookies) < 128:
                    list_push(sess.cookies, BrCookie(host, cn, cv))
        i = i + 1

fn _br_find_hdr(hdrs: string, name_low: string) -> string:
    lines := sys_str_split_lines(hdrs)
    i := 0
    nlen := string_length(name_low)
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        low := sys_str_lower(ln)
        if sys_str_starts(low, name_low + ":") != 0:
            return sys_str_trim(substring(ln, nlen + 1, string_length(ln) - (nlen + 1)))
        i = i + 1
    return ""

fn _br_decode_chunked(body: string) -> string:
    n := string_length(body)
    if n == 0: return ""
    buf := mem_alloc(n + 1)
    o := 0
    pos := 0
    while pos < n:
        eol := sys_str_find_from(body, "\r\n", pos)
        if eol < 0: break
        sz := sys_hex_to_int(sys_str_trim(substring(body, pos, eol - pos)))
        pos = eol + 2
        if sz <= 0: break
        if pos + sz > n: sz = n - pos
        ci := 0
        while ci < sz:
            ptr_write_u8(ptr_add(buf, o), byte_at(body, pos + ci) & 255)
            o = o + 1
            ci = ci + 1
        pos = pos + sz + 2
    out := str_from_parts(buf, o)
    mem_free(buf)
    return out

fn _br_buf_append(buf: ptr, tot: int, max_b: int, s: string) -> int:
    sl := string_length(s)
    if tot + sl > max_b: sl = max_b - tot
    i := 0
    while i < sl:
        ptr_write_u8(ptr_add(buf, tot + i), byte_at(s, i) & 255)
        i = i + 1
    return tot + sl

fn _br_buf_has_chunk_end(buf: ptr, body_start: int, tot: int) -> int:
    if tot - body_start >= 5:
        if (ptr_read_u8(ptr_add(buf, tot - 5)) & 255) == 48 and (ptr_read_u8(ptr_add(buf, tot - 4)) & 255) == 13 and (ptr_read_u8(ptr_add(buf, tot - 3)) & 255) == 10 and (ptr_read_u8(ptr_add(buf, tot - 2)) & 255) == 13 and (ptr_read_u8(ptr_add(buf, tot - 1)) & 255) == 10:
            return 1
    return 0

fn _br_read_http_tls(th: int, max_b: int, t0: int, &keep_ok: vector[int]) -> string:
    buf := mem_alloc(max_b + 1)
    tot := 0
    he := -1
    cl := -1
    is_chunked := 0
    conn_close := 0
    is_h11 := 0
    while tot < max_b and (sys_mono_ms() - t0) < 12000:
        ch := tls_socket_read(th, 16384)
        if string_length(ch) == 0: break
        tot = _br_buf_append(buf, tot, max_b, ch)
        if he < 0:
            he = _br_find_hdr_end_ptr(buf, tot)
            if he >= 0:
                hdrs := str_from_parts(buf, he)
                if sys_str_starts(hdrs, "HTTP/1.1") != 0: is_h11 = 1
                cl_s := _br_find_hdr(hdrs, "content-length")
                if cl_s != "": cl = to_int(cl_s)
                te := sys_str_lower(_br_find_hdr(hdrs, "transfer-encoding"))
                if sys_str_find_from(te, "chunked", 0) >= 0: is_chunked = 1
                cc := sys_str_lower(_br_find_hdr(hdrs, "connection"))
                if sys_str_find_from(cc, "close", 0) >= 0: conn_close = 1
        if he >= 0:
            if cl >= 0 and tot >= he + 4 + cl:
                if is_h11 != 0 and conn_close == 0: keep_ok[(0)] = 1
                break
            if is_chunked != 0 and _br_buf_has_chunk_end(buf, he + 4, tot) != 0:
                if is_h11 != 0 and conn_close == 0: keep_ok[(0)] = 1
                break
    out := str_from_parts(buf, tot)
    mem_free(buf)
    return out

fn _br_read_http_tcp(fd: int, max_b: int, t0: int, &keep_ok: vector[int]) -> string:
    buf := mem_alloc(max_b + 1)
    tot := 0
    he := -1
    cl := -1
    is_chunked := 0
    conn_close := 0
    is_h11 := 0
    while tot < max_b and (sys_mono_ms() - t0) < 12000:
        ch := tcp_read(fd, 16384)
        if string_length(ch) == 0: break
        tot = _br_buf_append(buf, tot, max_b, ch)
        if he < 0:
            he = _br_find_hdr_end_ptr(buf, tot)
            if he >= 0:
                hdrs := str_from_parts(buf, he)
                if sys_str_starts(hdrs, "HTTP/1.1") != 0: is_h11 = 1
                cl_s := _br_find_hdr(hdrs, "content-length")
                if cl_s != "": cl = to_int(cl_s)
                te := sys_str_lower(_br_find_hdr(hdrs, "transfer-encoding"))
                if sys_str_find_from(te, "chunked", 0) >= 0: is_chunked = 1
                cc := sys_str_lower(_br_find_hdr(hdrs, "connection"))
                if sys_str_find_from(cc, "close", 0) >= 0: conn_close = 1
        if he >= 0:
            if cl >= 0 and tot >= he + 4 + cl:
                if is_h11 != 0 and conn_close == 0: keep_ok[(0)] = 1
                break
            if is_chunked != 0 and _br_buf_has_chunk_end(buf, he + 4, tot) != 0:
                if is_h11 != 0 and conn_close == 0: keep_ok[(0)] = 1
                break
    out := str_from_parts(buf, tot)
    mem_free(buf)
    return out

fn _br_str_to_byte_vec(s: string) -> vector[int]:
    v := vector[int]()
    n := string_length(s)
    i := 0
    while i < n:
        list_push(v, byte_at(s, i) & 255)
        i = i + 1
    return v

fn br_normalize_url(url_in: string) -> string:
    u := br_parse_url(url_in)
    if u.scheme == "file": return "file://" + u.path
    p := u.path if u.path != "" else "/"
    ps := ""
    if u.scheme == "http" and u.port != 80:
        ps = ":" + str(u.port)
    elif u.scheme == "https" and u.port != 443:
        ps = ":" + str(u.port)
    return u.scheme + "://" + sys_str_lower(u.host) + ps + p

fn br_cors_allowed(hdrs: string, origin: string) -> int:
    aco := sys_str_trim(_br_find_hdr(hdrs, "access-control-allow-origin"))
    if aco == "*": return 1
    if origin != "" and aco == origin: return 1
    return 0

fn _br_has_hsts(&sess: BrSession, host: string) -> int:
    key := "__hsts:" + sys_str_lower(host)
    i := 0
    while i < list_size(sess.storage):
        if sess.storage[(i)].key == key: return 1
        i = i + 1
    return 0

fn _br_record_hsts(&sess: BrSession, host: string, hdrs: string):
    sts := _br_find_hdr(hdrs, "strict-transport-security")
    if sts == "": return
    key := "__hsts:" + sys_str_lower(host)
    i := 0
    while i < list_size(sess.storage):
        if sess.storage[(i)].key == key: return
        i = i + 1
    if list_size(sess.storage) < 256:
        list_push(sess.storage, BrKv(key, "1"))

fn _br_ka_take(&sess: BrSession, key: string) -> int:
    ki := -1
    hi := -1
    i := 0
    while i < list_size(sess.storage):
        if sess.storage[(i)].key == "__ka_key": ki = i
        elif sess.storage[(i)].key == "__ka_h": hi = i
        i = i + 1
    if ki >= 0 and hi >= 0 and sess.storage[(ki)].val == key:
        h := to_int(sess.storage[(hi)].val)
        sess.storage[(ki)] = BrKv("__ka_key", "")
        sess.storage[(hi)] = BrKv("__ka_h", "-1")
        return h
    return -1

fn _br_ka_put(&sess: BrSession, key: string, h: int):
    ki := -1
    hi := -1
    i := 0
    while i < list_size(sess.storage):
        if sess.storage[(i)].key == "__ka_key": ki = i
        elif sess.storage[(i)].key == "__ka_h": hi = i
        i = i + 1
    if ki >= 0: sess.storage[(ki)] = BrKv("__ka_key", key)
    else: list_push(sess.storage, BrKv("__ka_key", key))
    if hi >= 0: sess.storage[(hi)] = BrKv("__ka_h", str(h))
    else: list_push(sess.storage, BrKv("__ka_h", str(h)))

fn br_fetch_raw(&sess: BrSession, url_in: string, method: string, post_body: string, &status_out: vector[int], &final_url_out: vector[string]) -> string:
    t0 := sys_mono_ms()
    if sess.read_only != 0 and method != "GET" and method != "HEAD":
        status_out[(0)] = 403
        final_url_out[(0)] = url_in
        br_audit_append(&sess, method, url_in, 403, "blocked_read_only")
        return "<html><head><title>Read-Only Mode</title></head><body><p>Blocked mutation in --read-only mode</p></body></html>"

    cur_url := br_normalize_url(url_in)
    cur_method := method
    cur_body := post_body
    seen_urls := vector[string]()
    hops := 0
    while hops < 10:
        u := br_parse_url(cur_url)
        if u.scheme == "http" and _br_has_hsts(&sess, u.host) != 0:
            cur_url = "https://" + u.host + u.path
            u = br_parse_url(cur_url)
        si := 0
        cyc := 0
        while si < list_size(seen_urls):
            if seen_urls[(si)] == cur_url:
                cyc = 1
                break
            si = si + 1
        if cyc != 0:
            status_out[(0)] = 310
            final_url_out[(0)] = cur_url
            return ""
        list_push(seen_urls, cur_url)
        if u.scheme == "file":
            if fs_is_file(u.path) == 1:
                txt := read_text(u.path)
                status_out[(0)] = 200
                final_url_out[(0)] = cur_url
                list_push(sess.net_logs, BrNetLog(cur_url, cur_method, 200, sys_mono_ms() - t0, string_length(txt), "file"))
                return txt
            status_out[(0)] = 404
            final_url_out[(0)] = cur_url
            return "<html><head><title>404 Not Found</title></head><body><h1>404 File Not Found</h1><p>" + u.path + "</p></body></html>"

        if sess.allow_localhost == 0 and br_is_private_host(u.host) != 0:
            status_out[(0)] = 403
            final_url_out[(0)] = cur_url
            list_push(sess.net_logs, BrNetLog(cur_url, cur_method, 403, sys_mono_ms() - t0, 0, "ssrf_blocked"))
            br_audit_append(&sess, cur_method, cur_url, 403, "ssrf_blocked")
            return "<html><head><title>SSRF Blocked</title></head><body><p>Blocked private/loopback IP by SSRF guard</p></body></html>"

        if _br_domain_allowed(&sess, u.host) == 0:
            status_out[(0)] = 403
            final_url_out[(0)] = cur_url
            list_push(sess.net_logs, BrNetLog(cur_url, cur_method, 403, sys_mono_ms() - t0, 0, "domain_blocked"))
            br_audit_append(&sess, cur_method, cur_url, 403, "domain_blocked")
            return "<html><head><title>Domain Blocked</title></head><body><p>Domain not permitted by policy</p></body></html>"

        if sess.adblock != 0 and br_is_ad_domain(u.host) != 0:
            sess.blocked_ads = sess.blocked_ads + 1
            status_out[(0)] = 403
            final_url_out[(0)] = cur_url
            list_push(sess.net_logs, BrNetLog(cur_url, cur_method, 403, sys_mono_ms() - t0, 0, "adblock"))
            return "<html><head><title>Blocked</title></head><body><p>Blocked by cluster-browser adblock</p></body></html>"

        cached_etag := ""
        cached_idx := -1
        if cur_method == "GET":
            ci := 0
            while ci < list_size(sess.http_cache):
                if sess.http_cache[(ci)].url == cur_url:
                    cached_idx = ci
                    cached_etag = sess.http_cache[(ci)].etag
                    break
                ci = ci + 1

        ck := _br_cookie_header(&sess, u.host)
        req_target := cur_url if (sess.proxy_url != "" and u.scheme == "http") else u.path
        req := cur_method + " " + req_target + " HTTP/1.1\r\nHost: " + u.host + "\r\nUser-Agent: cluster-browser/1.0\r\nAccept: text/html,application/json,application/xhtml+xml\r\nAccept-Encoding: gzip, deflate\r\nConnection: keep-alive\r\n"
        if ck != "": req = req + "Cookie: " + ck + "\r\n"
        if cached_etag != "": req = req + "If-None-Match: " + cached_etag + "\r\n"
        hi := 0
        while hi < list_size(sess.custom_headers):
            ch_kv := sess.custom_headers[(hi)]
            req = req + ch_kv.key + ": " + ch_kv.val + "\r\n"
            hi = hi + 1
        if cur_method == "POST" or cur_method == "PUT":
            req = req + "Content-Type: application/x-www-form-urlencoded\r\nContent-Length: " + str(string_length(cur_body)) + "\r\n"
        req = req + "\r\n" + cur_body

        raw_resp := ""
        max_b := sess.max_body_bytes if sess.max_body_bytes > 0 else 2097152
        ka_key := u.scheme + "://" + u.host + ":" + str(u.port)
        if u.scheme == "https":
            th := _br_ka_take(&sess, ka_key)
            reused := 1 if th >= 0 else 0
            if th < 0: th = tls_socket_connect(u.host, u.port, 1)
            if th < 0:
                status_out[(0)] = 502
                final_url_out[(0)] = cur_url
                list_push(sess.net_logs, BrNetLog(cur_url, cur_method, 502, sys_mono_ms() - t0, 0, "tls_error"))
                return "<html><head><title>TLS Error</title></head><body><h1>TLS Connection Failed</h1></body></html>"
            nw := tls_socket_write(th, req)
            if nw <= 0 and reused != 0:
                tls_socket_close(th)
                th = tls_socket_connect(u.host, u.port, 1)
                if th >= 0: _ := tls_socket_write(th, req)
                reused = 0
            if th < 0:
                status_out[(0)] = 502
                final_url_out[(0)] = cur_url
                return "<html><head><title>TLS Error</title></head><body><h1>TLS Connection Failed</h1></body></html>"
            keep_ok := [0]
            raw_resp = _br_read_http_tls(th, max_b, t0, &keep_ok)
            if raw_resp == "" and reused != 0:
                tls_socket_close(th)
                th = tls_socket_connect(u.host, u.port, 1)
                if th >= 0:
                    _ := tls_socket_write(th, req)
                    keep_ok[(0)] = 0
                    raw_resp = _br_read_http_tls(th, max_b, t0, &keep_ok)
            if keep_ok[(0)] != 0:
                _br_ka_put(&sess, ka_key, th)
            else:
                tls_socket_close(th)
        else:
            conn_host := u.host
            conn_port := u.port
            if sess.proxy_url != "":
                pu := br_parse_url(sess.proxy_url)
                if pu.host != "":
                    conn_host = pu.host
                    conn_port = pu.port
            fd := _br_ka_take(&sess, ka_key) if sess.proxy_url == "" else -1
            reused_h := 1 if fd >= 0 else 0
            if fd < 0: fd = tcp_connect(conn_host, conn_port)
            if fd < 0:
                status_out[(0)] = 502
                final_url_out[(0)] = cur_url
                list_push(sess.net_logs, BrNetLog(cur_url, cur_method, 502, sys_mono_ms() - t0, 0, "connect_error"))
                return "<html><head><title>Connection Error</title></head><body><h1>Connection Failed</h1></body></html>"
            _br_set_sock_timeout(fd, 10)
            nw := tcp_write(fd, req)
            if nw <= 0 and reused_h != 0:
                tcp_close(fd)
                fd = tcp_connect(conn_host, conn_port)
                if fd >= 0:
                    _br_set_sock_timeout(fd, 10)
                    _ := tcp_write(fd, req)
                reused_h = 0
            if fd < 0:
                status_out[(0)] = 502
                final_url_out[(0)] = cur_url
                return "<html><head><title>Connection Error</title></head><body><h1>Connection Failed</h1></body></html>"
            keep_ok_h := [0]
            raw_resp = _br_read_http_tcp(fd, max_b, t0, &keep_ok_h)
            if raw_resp == "" and reused_h != 0:
                tcp_close(fd)
                fd = tcp_connect(conn_host, conn_port)
                if fd >= 0:
                    _br_set_sock_timeout(fd, 10)
                    _ := tcp_write(fd, req)
                    keep_ok_h[(0)] = 0
                    raw_resp = _br_read_http_tcp(fd, max_b, t0, &keep_ok_h)
            if sess.proxy_url == "" and keep_ok_h[(0)] != 0:
                _br_ka_put(&sess, ka_key, fd)
            else:
                tcp_close(fd)

        he := sys_str_find_from(raw_resp, "\r\n\r\n", 0)
        if he < 0:
            status_out[(0)] = 200
            final_url_out[(0)] = cur_url
            return raw_resp
        hdrs := substring(raw_resp, 0, he)
        body := substring(raw_resp, he + 4, string_length(raw_resp) - (he + 4))
        sp1 := sys_str_find_from(hdrs, " ", 0)
        sc := 200
        if sp1 > 0:
            sc = to_int(substring(hdrs, sp1 + 1, 3))
        _br_store_cookies(&sess, u.host, hdrs)
        if u.scheme == "https": _br_record_hsts(&sess, u.host, hdrs)
        if sc == 304 and cached_idx >= 0:
            citem := sess.http_cache[(cached_idx)]
            status_out[(0)] = citem.status
            final_url_out[(0)] = cur_url
            list_push(sess.net_logs, BrNetLog(cur_url, cur_method, 304, sys_mono_ms() - t0, string_length(citem.body), "etag_cache_hit"))
            return citem.body

        te := sys_str_lower(_br_find_hdr(hdrs, "transfer-encoding"))
        if sys_str_find_from(te, "chunked", 0) >= 0:
            body = _br_decode_chunked(body)

        ce := sys_str_lower(_br_find_hdr(hdrs, "content-encoding"))
        if sys_str_find_from(ce, "gzip", 0) >= 0:
            bv := _br_str_to_byte_vec(body)
            dec := gzip_decompress_str(&bv)
            if dec != "": body = dec
        elif sys_str_find_from(ce, "deflate", 0) >= 0:
            bv := _br_str_to_byte_vec(body)
            dec_v := deflate_decompress(&bv)
            if list_size(dec_v) > 0: body = cmp_bytes_to_str(&dec_v)

        if sc == 301 or sc == 302 or sc == 303 or sc == 307 or sc == 308:
            loc := _br_find_hdr(hdrs, "location")
            if loc != "":
                cur_url = br_resolve_url(cur_url, loc)
                if sc == 303:
                    cur_method = "GET"
                    cur_body = ""
                hops = hops + 1
                continue

        resp_etag := _br_find_hdr(hdrs, "etag")
        if cur_method == "GET" and sc == 200 and resp_etag != "" and list_size(sess.http_cache) < 128:
            list_push(sess.http_cache, BrCacheItem(cur_url, resp_etag, sc, body))

        list_push(sess.net_logs, BrNetLog(cur_url, cur_method, sc, sys_mono_ms() - t0, string_length(body), ce))
        br_audit_append(&sess, cur_method, cur_url, sc, "ok")
        status_out[(0)] = sc
        final_url_out[(0)] = cur_url
        return body
    status_out[(0)] = 310
    final_url_out[(0)] = cur_url
    return ""

fn _br_find_hdr_end_ptr(buf: ptr, n: int) -> int:
    i := 0
    while i + 3 < n:
        if (ptr_read_u8(ptr_add(buf, i)) & 255) == 13 and (ptr_read_u8(ptr_add(buf, i + 1)) & 255) == 10 and (ptr_read_u8(ptr_add(buf, i + 2)) & 255) == 13 and (ptr_read_u8(ptr_add(buf, i + 3)) & 255) == 10:
            return i
        i = i + 1
    return -1

fn br_download_to_file(&sess: BrSession, url: string, out_path: string, &status_out: vector[int]) -> int:
    u := br_parse_url(url)
    if sess.allow_localhost == 0 and br_is_private_host(u.host) != 0:
        status_out[(0)] = 403
        return -1
    pbuf := mem_alloc(string_length(out_path) + 1)
    pi := 0
    while pi < string_length(out_path):
        ptr_write_u8(ptr_add(pbuf, pi), byte_at(out_path, pi))
        pi = pi + 1
    ptr_write_u8(ptr_add(pbuf, string_length(out_path)), 0)
    ofd := open(pbuf, 577, 420)
    mem_free(pbuf)
    if ofd < 0:
        status_out[(0)] = 500
        return -1
    total := 0
    if u.scheme == "http":
        conn_host := u.host
        conn_port := u.port
        req_t := u.path
        if sess.proxy_url != "":
            pu := br_parse_url(sess.proxy_url)
            if pu.host != "": conn_host = pu.host; conn_port = pu.port; req_t = url
        fd := tcp_connect(conn_host, conn_port)
        if fd < 0:
            _ := close(ofd)
            status_out[(0)] = 502
            return -1
        req := "GET " + req_t + " HTTP/1.1\r\nHost: " + u.host + "\r\nUser-Agent: cluster-browser/1.0\r\nConnection: close\r\n\r\n"
        _ := tcp_write(fd, req)
        buf := mem_alloc(65536)
        hdr_done := 0
        while true:
            n := read(fd, buf, 65536)
            if n <= 0: break
            if hdr_done == 0:
                he := _br_find_hdr_end_ptr(buf, n)
                if he >= 0:
                    hdr_s := str_from_parts(buf, he)
                    sp1 := sys_str_find_from(hdr_s, " ", 0)
                    if sp1 > 0: status_out[(0)] = to_int(substring(hdr_s, sp1 + 1, 3))
                    hdr_done = 1
                    rem := n - (he + 4)
                    if rem > 0:
                        _ := write(ofd, ptr_add(buf, he + 4), rem)
                        total = total + rem
                    continue
            _ := write(ofd, buf, n)
            total = total + n
        mem_free(buf)
        tcp_close(fd)
        _ := close(ofd)
        return total
    // Streaming HTTPS download (no 2 MB cap)
    th := tls_socket_connect(u.host, u.port, 1)
    if th < 0:
        _ := close(ofd)
        status_out[(0)] = 502
        return -1
    req := "GET " + u.path + " HTTP/1.1\r\nHost: " + u.host + "\r\nUser-Agent: cluster-browser/1.0\r\nConnection: close\r\n\r\n"
    _ := tls_socket_write(th, req)
    hdr_done := 0
    while true:
        ch := tls_socket_read(th, 32768)
        clen := string_length(ch)
        if clen == 0: break
        data_s := ch
        if hdr_done == 0:
            he := sys_str_find_from(ch, "\r\n\r\n", 0)
            if he >= 0:
                hdr_s := substring(ch, 0, he)
                sp1 := sys_str_find_from(hdr_s, " ", 0)
                if sp1 > 0: status_out[(0)] = to_int(substring(hdr_s, sp1 + 1, 3))
                hdr_done = 1
                data_s = substring(ch, he + 4, clen - (he + 4))
        dlen := string_length(data_s)
        if dlen > 0:
            wbuf := mem_alloc(dlen)
            wi := 0
            while wi < dlen:
                ptr_write_u8(ptr_add(wbuf, wi), byte_at(data_s, wi))
                wi = wi + 1
            _ := write(ofd, wbuf, dlen)
            mem_free(wbuf)
            total = total + dlen
    tls_socket_close(th)
    _ := close(ofd)
    return total
