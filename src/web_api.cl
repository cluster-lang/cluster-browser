// Web Platform APIs, Event Loop & SPA Script Runner (100% Pure Cluster)
import std.sysutil
import model
import net_fetch
import dom
import dom_arena
import js_lexer
import js_ast
import js_vm

fn web_init_vm(&vm: JsVm, url: string, raw_html: string):
    vm.cur_url = url
    dom_parse_html_into(&vm.dom, 0, raw_html)
    doc := js_dom_wrap(&vm, 0)
    js_obj_set(&vm, doc, "createElement", js_native("dom.createElement", 0))
    js_obj_set(&vm, doc, "createTextNode", js_native("dom.createTextNode", 0))
    js_obj_set(&vm, doc, "getElementById", js_native("dom.getElementById", 0))
    js_obj_set(&vm, doc, "URL", js_str(url))
    js_obj_set(&vm, doc, "readyState", js_str("complete"))
    body_id := dom_query_one(&vm.dom, 0, "body")
    if body_id >= 0: js_obj_set(&vm, doc, "body", js_dom_wrap(&vm, body_id))
    else: js_obj_set(&vm, doc, "body", doc)
    head_id := dom_query_one(&vm.dom, 0, "head")
    if head_id >= 0: js_obj_set(&vm, doc, "head", js_dom_wrap(&vm, head_id))
    title_id := dom_query_one(&vm.dom, 0, "title")
    js_obj_set(&vm, doc, "title", js_str(dom_text_content(&vm.dom, title_id) if title_id >= 0 else ""))
    links_arr := js_new_arr(&vm)
    a_nodes := dom_query_all(&vm.dom, 0, "a")
    ai := 0
    while ai < list_size(a_nodes):
        ln_obj := js_dom_wrap(&vm, a_nodes[(ai)])
        js_arr_v := links_arr.ref_id
        list_push(vm.arrs[(js_arr_v)].items, ln_obj)
        ai = ai + 1
    js_obj_set(&vm, doc, "links", links_arr)
    js_env_def(&vm, vm.global_env, "document", doc)

    loc := js_new_obj(&vm, -1)
    js_obj_set(&vm, loc, "href", js_str(url))
    js_env_def(&vm, vm.global_env, "location", loc)

    nav := js_new_obj(&vm, -1)
    js_obj_set(&vm, nav, "userAgent", js_str("cluster-browser/1.0.0"))
    js_env_def(&vm, vm.global_env, "navigator", nav)

    ls_store := js_new_obj(&vm, -1)
    ls := js_new_obj(&vm, -1)
    js_obj_set(&vm, ls, "setItem", js_native("localStorage.setItem", ls_store.ref_id))
    js_obj_set(&vm, ls, "getItem", js_native("localStorage.getItem", ls_store.ref_id))
    js_obj_set(&vm, ls, "removeItem", js_native("localStorage.removeItem", ls_store.ref_id))
    js_env_def(&vm, vm.global_env, "localStorage", ls)
    js_env_def(&vm, vm.global_env, "sessionStorage", ls)

    hist := js_new_obj(&vm, -1)
    js_obj_set(&vm, hist, "pushState", js_native("history.pushState", 0))
    js_obj_set(&vm, hist, "replaceState", js_native("history.pushState", 0))
    js_env_def(&vm, vm.global_env, "history", hist)

    perf := js_new_obj(&vm, -1)
    js_obj_set(&vm, perf, "now", js_native("Date.now", 0))
    js_env_def(&vm, vm.global_env, "performance", perf)

    js_env_def(&vm, vm.global_env, "getComputedStyle", js_native("dom.getComputedStyle", 0))
    js_env_def(&vm, vm.global_env, "MutationObserver", js_native("dom.MutationObserver", 0))
    js_env_def(&vm, vm.global_env, "IntersectionObserver", js_native("dom.MutationObserver", 0))
    js_env_def(&vm, vm.global_env, "ResizeObserver", js_native("dom.MutationObserver", 0))
    js_env_def(&vm, vm.global_env, "PerformanceObserver", js_native("dom.MutationObserver", 0))
    js_env_def(&vm, vm.global_env, "AbortController", js_native("web.AbortController", 0))
    js_env_def(&vm, vm.global_env, "FormData", js_native("web.FormData", 0))
    js_env_def(&vm, vm.global_env, "XMLHttpRequest", js_native("web.XMLHttpRequest", 0))
    js_env_def(&vm, vm.global_env, "CustomEvent", js_native("web.CustomEvent", 0))
    js_env_def(&vm, vm.global_env, "Image", js_native("web.Image", 0))
    js_env_def(&vm, vm.global_env, "requestAnimationFrame", js_native("timer.setTimeout", 0))
    js_env_def(&vm, vm.global_env, "requestIdleCallback", js_native("timer.setTimeout", 0))
    js_env_def(&vm, vm.global_env, "structuredClone", js_native("web.structuredClone", 0))
    js_env_def(&vm, vm.global_env, "WeakRef", js_native("web.WeakRef", 0))
    js_env_def(&vm, vm.global_env, "FinalizationRegistry", js_native("web.FinalizationRegistry", 0))
    js_env_def(&vm, vm.global_env, "URLSearchParams", js_native("web.URLSearchParams", 0))
    js_obj_set(&vm, doc, "createDocumentFragment", js_native("dom.createDocumentFragment", 0))
    js_env_def(&vm, vm.global_env, "fetch", js_native("web.fetch", 0))

fn web_pump_event_loop(&vm: JsVm, max_ticks: int):
    tick := 0
    idle_ticks := 0
    while tick < max_ticks and vm.steps < vm.max_steps:
        did_work := 0
        if list_size(vm.microtasks) > 0:
            mts := vm.microtasks
            vm.microtasks = vector[int]()
            i := 0
            while i < list_size(mts) and vm.steps < vm.max_steps:
                _ := js_call(&vm, JsVal(kind: "fn", num_val: 0.0, str_val: "", ref_id: mts[(i)]), js_undef(), vector[JsVal]())
                i = i + 1
            did_work = 1
        elif list_size(vm.timers_fn) > 0:
            tfn := vm.timers_fn[(0)]
            // Shift queue
            nf := vector[int]()
            nm := vector[int]()
            i := 1
            while i < list_size(vm.timers_fn):
                list_push(nf, vm.timers_fn[(i)])
                list_push(nm, vm.timers_ms[(i)])
                i = i + 1
            vm.timers_fn = nf
            vm.timers_ms = nm
            _ := js_call(&vm, JsVal(kind: "fn", num_val: 0.0, str_val: "", ref_id: tfn), js_undef(), vector[JsVal]())
            did_work = 1
        if did_work == 0:
            idle_ticks = idle_ticks + 1
            if idle_ticks >= 4: break
        else:
            idle_ticks = 0
        tick = tick + 1

fn web_run_page_scripts(&sess: BrSession, url: string, raw_html: string) -> JsVm:
    vm := js_new_vm()
    vm.allow_localhost = sess.allow_localhost
    vm.read_only = sess.read_only
    vm.allow_domains = sess.allow_domains
    vm.block_domains = sess.block_domains
    vm.custom_headers = sess.custom_headers
    vm.cookies = sess.cookies
    web_init_vm(&vm, url, raw_html)
    scripts := dom_query_all(&vm.dom, 0, "script")
    t_start := sys_mono_ms()
    ext_cnt := 0
    i := 0
    while i < list_size(scripts) and vm.steps < vm.max_steps and (sys_mono_ms() - t_start) < 250:
        snid := scripts[(i)]
        src_attr := dom_get_attr(&vm.dom, snid, "src")
        code := ""
        if src_attr != "":
            if ext_cnt >= 2 or (sys_mono_ms() - t_start) > 100 or string_length(raw_html) > 65536:
                i = i + 1
                continue
            ext_cnt = ext_cnt + 1
            resolved := br_resolve_url(url, src_attr)
            st := [200]
            fu := [resolved]
            code = br_fetch_raw(&sess, resolved, "GET", "", &st, &fu)
        else:
            code = dom_text_content(&vm.dom, snid)
            // Note: dom_text_content skips script tag text; read child text node directly
            if code == "":
                ch := vm.dom.nodes[(snid)].children
                ci := 0
                while ci < list_size(ch):
                    if vm.dom.nodes[(ch[(ci)])].kind == "text":
                        code = code + vm.dom.nodes[(ch[(ci)])].text
                    ci = ci + 1
        if sys_str_trim(code) != "" and string_length(code) <= 16384:
            _ := js_eval(&vm, code)
        i = i + 1
    web_pump_event_loop(&vm, 96)
    ai_l := 0
    while ai_l < list_size(vm.api_logs):
        list_push(sess.net_logs, vm.api_logs[(ai_l)])
        ai_l = ai_l + 1
    return vm
