// ES6+ JavaScript VM, Heap, Closures, Prototypes & Built-ins (100% Pure Cluster)
import std.sysutil
import std.regex
import std.crypto
import std.fs
import model
import net_fetch
import dom
import dom_arena
import js_lexer
import js_ast

model JsVal:
    kind: string    // "undef", "null", "bool", "num", "str", "obj", "arr", "fn", "native"
    num_val: float
    str_val: string
    ref_id: int

model JsObj:
    keys: vector[string]
    vals: vector[JsVal]
    proto_id: int
    dom_id: int     // >= 0 if wrapping a DomNode

model JsArr:
    items: vector[JsVal]

model JsFn:
    name: string
    params: vector[string]
    body_node: int
    ast_idx: int
    env_id: int
    is_async: int

model JsEnv:
    parent: int
    keys: vector[string]
    vals: vector[JsVal]

model JsVm:
    objs: vector[JsObj]
    arrs: vector[JsArr]
    fns: vector[JsFn]
    envs: vector[JsEnv]
    asts: vector[JsAst]
    dom: DomTree
    global_env: int
    global_obj: int
    steps: int
    max_steps: int
    ret_flag: int
    ret_val: JsVal
    brk_flag: int
    cont_flag: int
    throw_flag: int
    throw_val: JsVal
    microtasks: vector[int]
    timers_fn: vector[int]
    timers_ms: vector[int]
    logs: vector[string]
    errors: vector[string]
    cur_url: string
    cookie_str: string
    allow_localhost: int
    read_only: int
    allow_domains: vector[string]
    block_domains: vector[string]
    custom_headers: vector[BrKv]
    cookies: vector[BrCookie]
    api_logs: vector[BrNetLog]

fn js_undef() -> JsVal:
    return JsVal(kind: "undef", num_val: 0.0, str_val: "", ref_id: -1)

fn js_null() -> JsVal:
    return JsVal(kind: "null", num_val: 0.0, str_val: "", ref_id: -1)

fn js_bool(b: int) -> JsVal:
    return JsVal(kind: "bool", num_val: 1.0 if b != 0 else 0.0, str_val: "true" if b != 0 else "false", ref_id: 1 if b != 0 else 0)

fn js_num(v: float) -> JsVal:
    return JsVal(kind: "num", num_val: v, str_val: "", ref_id: 0)

fn js_str(s: string) -> JsVal:
    return JsVal(kind: "str", num_val: 0.0, str_val: s, ref_id: 0)

fn js_native(name: string, ref_id: int) -> JsVal:
    return JsVal(kind: "native", num_val: 0.0, str_val: name, ref_id: ref_id)

fn js_is_truthy(v: JsVal) -> int:
    if v.kind == "undef" or v.kind == "null": return 0
    if v.kind == "bool": return 1 if v.ref_id != 0 else 0
    if v.kind == "num": return 1 if v.num_val != 0.0 else 0
    if v.kind == "str": return 1 if v.str_val != "" else 0
    return 1

fn js_to_num(v: JsVal) -> float:
    if v.kind == "num": return v.num_val
    if v.kind == "bool": return 1.0 if v.ref_id != 0 else 0.0
    if v.kind == "null": return 0.0
    if v.kind == "str": return to_float(sys_str_trim(v.str_val))
    return 0.0

fn js_to_str(&vm: JsVm, v: JsVal) -> string:
    if v.kind == "undef": return "undefined"
    if v.kind == "null": return "null"
    if v.kind == "bool": return "true" if v.ref_id != 0 else "false"
    if v.kind == "num":
        iv := int(v.num_val)
        if float(iv) == v.num_val: return str(iv)
        return str(v.num_val)
    if v.kind == "str": return v.str_val
    if v.kind == "arr":
        if v.ref_id < 0 or v.ref_id >= list_size(vm.arrs): return ""
        it := vm.arrs[(v.ref_id)].items
        out := ""
        i := 0
        while i < list_size(it):
            if i > 0: out = out + ","
            out = out + js_to_str(&vm, it[(i)])
            i = i + 1
        return out
    if v.kind == "obj": return "[object Object]"
    if v.kind == "fn" or v.kind == "native": return "[Function]"
    return ""

fn js_new_obj(&vm: JsVm, proto_id: int) -> JsVal:
    oid := list_size(vm.objs)
    list_push(vm.objs, JsObj(keys: vector[string](), vals: vector[JsVal](), proto_id: proto_id, dom_id: -1))
    return JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: oid)

fn js_new_arr(&vm: JsVm) -> JsVal:
    aid := list_size(vm.arrs)
    list_push(vm.arrs, JsArr(items: vector[JsVal]()))
    return JsVal(kind: "arr", num_val: 0.0, str_val: "", ref_id: aid)

fn js_obj_set(&vm: JsVm, obj: JsVal, k: string, val: JsVal):
    if obj.kind != "obj" or obj.ref_id < 0 or obj.ref_id >= list_size(vm.objs): return
    // Live DOM bridge properties
    did := vm.objs[(obj.ref_id)].dom_id
    if did >= 0:
        if k == "textContent" or k == "innerText":
            dom_set_text_content(&vm.dom, did, js_to_str(&vm, val))
        elif k == "innerHTML":
            vm.dom.nodes[(did)].children = vector[int]()
            dom_parse_html_into(&vm.dom, did, js_to_str(&vm, val))
        elif k == "id":
            dom_set_attr(&vm.dom, did, "id", js_to_str(&vm, val))
        elif k == "className":
            dom_set_attr(&vm.dom, did, "class", js_to_str(&vm, val))
        elif k == "value":
            dom_set_attr(&vm.dom, did, "value", js_to_str(&vm, val))
        elif k == "href":
            dom_set_attr(&vm.dom, did, "href", js_to_str(&vm, val))
    ks := vm.objs[(obj.ref_id)].keys
    i := 0
    while i < list_size(ks):
        if ks[(i)] == k:
            vm.objs[(obj.ref_id)].vals[(i)] = val
            return
        i = i + 1
    list_push(vm.objs[(obj.ref_id)].keys, k)
    list_push(vm.objs[(obj.ref_id)].vals, val)

fn _js_str_upper(s: string) -> string:
    n := string_length(s)
    buf := mem_alloc(n + 1)
    i := 0
    while i < n:
        b := byte_at(s, i)
        if b >= 97 and b <= 122: b = b - 32
        ptr_write_u8(ptr_add(buf, i), b)
        i = i + 1
    ptr_write_u8(ptr_add(buf, n), 0)
    res := str_from_parts(buf, n)
    mem_free(buf)
    return res

fn js_dom_wrap(&vm: JsVm, nid: int) -> JsVal:
    if nid < 0: return js_null()
    // Reuse existing wrapper if present
    i := 0
    while i < list_size(vm.objs):
        if vm.objs[(i)].dom_id == nid:
            return JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: i)
        i = i + 1
    o := js_new_obj(&vm, -1)
    vm.objs[(o.ref_id)].dom_id = nid
    js_obj_set(&vm, o, "tagName", js_str(_js_str_upper(vm.dom.nodes[(nid)].tag)))
    js_obj_set(&vm, o, "querySelector", js_native("dom.querySelector", nid))
    js_obj_set(&vm, o, "querySelectorAll", js_native("dom.querySelectorAll", nid))
    js_obj_set(&vm, o, "appendChild", js_native("dom.appendChild", nid))
    js_obj_set(&vm, o, "removeChild", js_native("dom.removeChild", nid))
    js_obj_set(&vm, o, "insertBefore", js_native("dom.insertBefore", nid))
    js_obj_set(&vm, o, "insertAdjacentHTML", js_native("dom.insertAdjacentHTML", nid))
    js_obj_set(&vm, o, "setAttribute", js_native("dom.setAttribute", nid))
    js_obj_set(&vm, o, "getAttribute", js_native("dom.getAttribute", nid))
    js_obj_set(&vm, o, "addEventListener", js_native("dom.addEventListener", nid))
    js_obj_set(&vm, o, "dispatchEvent", js_native("dom.dispatchEvent", nid))
    js_obj_set(&vm, o, "attachShadow", js_native("dom.attachShadow", nid))
    js_obj_set(&vm, o, "remove", js_native("dom.removeSelf", nid))
    js_obj_set(&vm, o, "focus", js_native("dom.noop", nid))
    js_obj_set(&vm, o, "blur", js_native("dom.noop", nid))
    js_obj_set(&vm, o, "click", js_native("dom.click", nid))
    js_obj_set(&vm, o, "getBoundingClientRect", js_native("dom.getBoundingClientRect", nid))
    if vm.dom.nodes[(nid)].tag == "iframe":
        sdoc := dom_get_attr(&vm.dom, nid, "srcdoc")
        if sdoc != "":
            if_root := dom_create_element(&vm.dom, "div")
            dom_parse_html_into(&vm.dom, if_root, sdoc)
            dom_append_child(&vm.dom, nid, if_root)
            js_obj_set(&vm, o, "contentDocument", js_dom_wrap(&vm, if_root))
    if vm.dom.nodes[(nid)].tag == "canvas":
        js_obj_set(&vm, o, "width", js_num(300.0))
        js_obj_set(&vm, o, "height", js_num(150.0))
        js_obj_set(&vm, o, "getContext", js_native("canvas.getContext", nid))
        js_obj_set(&vm, o, "toDataURL", js_native("canvas.toDataURL", nid))
    if vm.dom.nodes[(nid)].tag == "video" or vm.dom.nodes[(nid)].tag == "audio":
        js_obj_set(&vm, o, "paused", js_bool(1))
        js_obj_set(&vm, o, "duration", js_num(10.0))
        js_obj_set(&vm, o, "currentTime", js_num(0.0))
        js_obj_set(&vm, o, "readyState", js_num(4.0))
        js_obj_set(&vm, o, "play", js_native("media.play", nid))
        js_obj_set(&vm, o, "pause", js_native("dom.noop", nid))
        js_obj_set(&vm, o, "load", js_native("dom.noop", nid))
        js_obj_set(&vm, o, "canPlayType", js_native("media.canPlayType", nid))
    st := js_new_obj(&vm, -1)
    js_obj_set(&vm, o, "style", st)
    return o

fn js_obj_get(&vm: JsVm, obj: JsVal, k: string) -> JsVal:
    if obj.kind == "str":
        if k == "length": return js_num(float(string_length(obj.str_val)))
        if k == "trim": return js_native("str.trim", 0)
        if k == "toLowerCase": return js_native("str.toLowerCase", 0)
        if k == "toUpperCase": return js_native("str.toUpperCase", 0)
        if k == "includes": return js_native("str.includes", 0)
        if k == "split": return js_native("str.split", 0)
        if k == "slice": return js_native("str.slice", 0)
        if k == "startsWith": return js_native("str.startsWith", 0)
        if k == "endsWith": return js_native("str.endsWith", 0)
        if k == "replace": return js_native("str.replace", 0)
        if k == "indexOf": return js_native("str.indexOf", 0)
        return js_undef()
    if obj.kind == "arr":
        if obj.ref_id < 0 or obj.ref_id >= list_size(vm.arrs): return js_undef()
        if k == "length": return js_num(float(list_size(vm.arrs[(obj.ref_id)].items)))
        if k == "push": return js_native("arr.push", obj.ref_id)
        if k == "pop": return js_native("arr.pop", obj.ref_id)
        if k == "join": return js_native("arr.join", obj.ref_id)
        if k == "map": return js_native("arr.map", obj.ref_id)
        if k == "filter": return js_native("arr.filter", obj.ref_id)
        if k == "forEach": return js_native("arr.forEach", obj.ref_id)
        if k == "find": return js_native("arr.find", obj.ref_id)
        if k == "reduce": return js_native("arr.reduce", obj.ref_id)
        if k == "some": return js_native("arr.some", obj.ref_id)
        if k == "every": return js_native("arr.every", obj.ref_id)
        if k == "reverse": return js_native("arr.reverse", obj.ref_id)
        if k == "toReversed": return js_native("arr.toReversed", obj.ref_id)
        if k == "toSorted": return js_native("arr.toSorted", obj.ref_id)
        if k == "flat": return js_native("arr.flat", obj.ref_id)
        if k == "slice": return js_native("arr.slice", obj.ref_id)
        if k == "includes": return js_native("arr.includes", obj.ref_id)
        if k == "indexOf": return js_native("arr.indexOf", obj.ref_id)
        return js_undef()
    if obj.kind != "obj" or obj.ref_id < 0 or obj.ref_id >= list_size(vm.objs): return js_undef()
    did := vm.objs[(obj.ref_id)].dom_id
    if did >= 0:
        if k == "textContent" or k == "innerText": return js_str(dom_text_content(&vm.dom, did))
        if k == "innerHTML":
            out := ""
            ch := vm.dom.nodes[(did)].children
            ci := 0
            while ci < list_size(ch):
                out = out + dom_serialize_html(&vm.dom, ch[(ci)])
                ci = ci + 1
            return js_str(out)
        if k == "outerHTML": return js_str(dom_serialize_html(&vm.dom, did))
        if k == "id": return js_str(vm.dom.nodes[(did)].dom_id)
        if k == "className": return js_str(vm.dom.nodes[(did)].cls)
        if k == "href": return js_str(dom_get_attr(&vm.dom, did, "href"))
        if k == "value": return js_str(dom_get_attr(&vm.dom, did, "value"))
        if k == "parentNode" or k == "parentElement": return js_dom_wrap(&vm, vm.dom.nodes[(did)].parent)
        if k == "children":
            arr := js_new_arr(&vm)
            ch := vm.dom.nodes[(did)].children
            ci := 0
            while ci < list_size(ch):
                if vm.dom.nodes[(ch[(ci)])].kind == "element":
                    list_push(vm.arrs[(arr.ref_id)].items, js_dom_wrap(&vm, ch[(ci)]))
                ci = ci + 1
            return arr
    cur := obj.ref_id
    depth := 0
    while cur >= 0 and cur < list_size(vm.objs) and depth < 16:
        ks := vm.objs[(cur)].keys
        i := 0
        while i < list_size(ks):
            if ks[(i)] == k: return vm.objs[(cur)].vals[(i)]
            i = i + 1
        cur = vm.objs[(cur)].proto_id
        depth = depth + 1
    return js_undef()

fn _vm_env_new(&vm: JsVm, parent: int) -> int:
    eid := list_size(vm.envs)
    list_push(vm.envs, JsEnv(parent: parent, keys: vector[string](), vals: vector[JsVal]()))
    return eid

fn js_env_def(&vm: JsVm, eid: int, k: string, v: JsVal):
    ks := vm.envs[(eid)].keys
    i := 0
    while i < list_size(ks):
        if ks[(i)] == k:
            vm.envs[(eid)].vals[(i)] = v
            return
        i = i + 1
    list_push(vm.envs[(eid)].keys, k)
    list_push(vm.envs[(eid)].vals, v)

fn js_env_get(&vm: JsVm, eid: int, k: string) -> JsVal:
    cur := eid
    while cur >= 0:
        ks := vm.envs[(cur)].keys
        i := 0
        while i < list_size(ks):
            if ks[(i)] == k: return vm.envs[(cur)].vals[(i)]
            i = i + 1
        cur = vm.envs[(cur)].parent
    return js_obj_get(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: vm.global_obj), k)

fn js_env_set(&vm: JsVm, eid: int, k: string, v: JsVal):
    cur := eid
    while cur >= 0:
        ks := vm.envs[(cur)].keys
        i := 0
        while i < list_size(ks):
            if ks[(i)] == k:
                vm.envs[(cur)].vals[(i)] = v
                return
            i = i + 1
        cur = vm.envs[(cur)].parent
    js_env_def(&vm, vm.global_env, k, v)

fn js_to_json(&vm: JsVm, v: JsVal) -> string:
    if v.kind == "null" or v.kind == "undef": return "null"
    if v.kind == "bool": return "true" if v.ref_id != 0 else "false"
    if v.kind == "num": return js_to_str(&vm, v)
    if v.kind == "str": return "\"" + br_json_escape(v.str_val) + "\""
    if v.kind == "arr":
        it := vm.arrs[(v.ref_id)].items
        out := "["
        i := 0
        while i < list_size(it):
            if i > 0: out = out + ","
            out = out + js_to_json(&vm, it[(i)])
            i = i + 1
        return out + "]"
    if v.kind == "obj":
        ks := vm.objs[(v.ref_id)].keys
        vs := vm.objs[(v.ref_id)].vals
        out := "{"
        cnt := 0
        i := 0
        while i < list_size(ks):
            if vs[(i)].kind != "native" and vs[(i)].kind != "fn" and vs[(i)].kind != "undef":
                if cnt > 0: out = out + ","
                out = out + "\"" + br_json_escape(ks[(i)]) + "\":" + js_to_json(&vm, vs[(i)])
                cnt = cnt + 1
            i = i + 1
        return out + "}"
    return "null"

fn js_new_vm() -> JsVm:
    vm := JsVm(
        objs: vector[JsObj](), arrs: vector[JsArr](), fns: vector[JsFn](),
        envs: vector[JsEnv](), asts: vector[JsAst](), dom: dom_new_tree(),
        global_env: 0, global_obj: 0, steps: 0, max_steps: 250000,
        ret_flag: 0, ret_val: js_undef(), brk_flag: 0, cont_flag: 0,
        throw_flag: 0, throw_val: js_undef(), microtasks: vector[int](),
        timers_fn: vector[int](), timers_ms: vector[int](), logs: vector[string](), errors: vector[string](),
        cur_url: "about:blank", cookie_str: "", allow_localhost: 0,
        read_only: 0, allow_domains: vector[string](), block_domains: vector[string](),
        custom_headers: vector[BrKv](), cookies: vector[BrCookie](), api_logs: vector[BrNetLog]()
    )
    vm.global_env = _vm_env_new(&vm, -1)
    g := js_new_obj(&vm, -1)
    vm.global_obj = g.ref_id
    js_env_def(&vm, vm.global_env, "window", g)
    js_env_def(&vm, vm.global_env, "globalThis", g)

    con := js_new_obj(&vm, -1)
    js_obj_set(&vm, con, "log", js_native("console.log", 0))
    js_obj_set(&vm, con, "warn", js_native("console.log", 0))
    js_obj_set(&vm, con, "error", js_native("console.error", 0))
    js_env_def(&vm, vm.global_env, "console", con)

    jso := js_new_obj(&vm, -1)
    js_obj_set(&vm, jso, "stringify", js_native("JSON.stringify", 0))
    js_obj_set(&vm, jso, "parse", js_native("JSON.parse", 0))
    js_env_def(&vm, vm.global_env, "JSON", jso)

    mth := js_new_obj(&vm, -1)
    js_obj_set(&vm, mth, "floor", js_native("Math.floor", 0))
    js_obj_set(&vm, mth, "ceil", js_native("Math.ceil", 0))
    js_obj_set(&vm, mth, "round", js_native("Math.round", 0))
    js_obj_set(&vm, mth, "abs", js_native("Math.abs", 0))
    js_obj_set(&vm, mth, "max", js_native("Math.max", 0))
    js_obj_set(&vm, mth, "min", js_native("Math.min", 0))
    js_obj_set(&vm, mth, "PI", js_num(3.141592653589793))
    js_env_def(&vm, vm.global_env, "Math", mth)

    objo := js_new_obj(&vm, -1)
    js_obj_set(&vm, objo, "keys", js_native("Object.keys", 0))
    js_obj_set(&vm, objo, "values", js_native("Object.values", 0))
    js_obj_set(&vm, objo, "entries", js_native("Object.entries", 0))
    js_obj_set(&vm, objo, "assign", js_native("Object.assign", 0))
    js_obj_set(&vm, objo, "groupBy", js_native("Object.groupBy", 0))
    js_env_def(&vm, vm.global_env, "Object", objo)

    arro := js_new_obj(&vm, -1)
    js_obj_set(&vm, arro, "isArray", js_native("Array.isArray", 0))
    js_env_def(&vm, vm.global_env, "Array", arro)

    js_env_def(&vm, vm.global_env, "setTimeout", js_native("timer.setTimeout", 0))
    js_env_def(&vm, vm.global_env, "requestAnimationFrame", js_native("timer.setTimeout", 0))
    js_env_def(&vm, vm.global_env, "queueMicrotask", js_native("timer.queueMicrotask", 0))
    js_env_def(&vm, vm.global_env, "parseInt", js_native("global.parseInt", 0))
    js_env_def(&vm, vm.global_env, "parseFloat", js_native("global.parseFloat", 0))

    prmo := js_new_obj(&vm, -1)
    js_obj_set(&vm, prmo, "resolve", js_native("Promise.resolve", 0))
    js_obj_set(&vm, prmo, "reject", js_native("Promise.reject", 0))
    js_obj_set(&vm, prmo, "all", js_native("Promise.all", 0))
    js_env_def(&vm, vm.global_env, "Promise", prmo)

    dto := js_new_obj(&vm, -1)
    js_obj_set(&vm, dto, "now", js_native("Date.now", 0))
    js_env_def(&vm, vm.global_env, "Date", dto)

    js_env_def(&vm, vm.global_env, "Map", js_native("Map.new", 0))
    js_env_def(&vm, vm.global_env, "Set", js_native("Set.new", 0))
    js_env_def(&vm, vm.global_env, "WeakMap", js_native("Map.new", 0))
    js_env_def(&vm, vm.global_env, "WeakSet", js_native("Set.new", 0))
    js_env_def(&vm, vm.global_env, "eval", js_native("global.eval", 0))
    js_env_def(&vm, vm.global_env, "Function", js_native("global.Function", 0))
    js_env_def(&vm, vm.global_env, "atob", js_native("global.atob", 0))
    js_env_def(&vm, vm.global_env, "btoa", js_native("global.btoa", 0))
    js_env_def(&vm, vm.global_env, "Symbol", js_native("global.Symbol", 0))
    js_env_def(&vm, vm.global_env, "Proxy", js_native("global.Proxy", 0))
    js_env_def(&vm, vm.global_env, "RegExp", js_native("RegExp.new", 0))
    js_env_def(&vm, vm.global_env, "TextEncoder", js_native("TextEncoder.new", 0))
    js_env_def(&vm, vm.global_env, "TextDecoder", js_native("TextDecoder.new", 0))
    js_env_def(&vm, vm.global_env, "URLSearchParams", js_native("URLSearchParams.new", 0))
    js_env_def(&vm, vm.global_env, "fetchAll", js_native("web.fetchAll", 0))
    return vm

fn _vm_json_skip_ws(s: string, p: int) -> int:
    n := string_length(s)
    while p < n and (byte_at(s, p) == 32 or byte_at(s, p) == 9 or byte_at(s, p) == 10 or byte_at(s, p) == 13):
        p = p + 1
    return p

fn _vm_json_parse_str(s: string, &pv: vector[int]) -> string:
    p := pv[(0)] + 1
    n := string_length(s)
    out := ""
    while p < n and byte_at(s, p) != 34:
        if byte_at(s, p) == 92 and p + 1 < n:
            nb := byte_at(s, p + 1)
            if nb == 110: out = out + "\n"
            elif nb == 116: out = out + "\t"
            else: out = out + substring(s, p + 1, 1)
            p = p + 2
        else:
            out = out + substring(s, p, 1)
            p = p + 1
    if p < n: p = p + 1
    pv[(0)] = p
    return out

fn _vm_json_parse_val(&vm: JsVm, s: string, &pv: vector[int]) -> JsVal:
    p := _vm_json_skip_ws(s, pv[(0)])
    pv[(0)] = p
    n := string_length(s)
    if p >= n: return js_undef()
    b := byte_at(s, p)
    if b == 34: return js_str(_vm_json_parse_str(s, &pv))
    if b == 116 and p + 4 <= n and substring(s, p, 4) == "true": pv[(0)] = p + 4; return js_bool(1)
    if b == 102 and p + 5 <= n and substring(s, p, 5) == "false": pv[(0)] = p + 5; return js_bool(0)
    if b == 110 and p + 4 <= n and substring(s, p, 4) == "null": pv[(0)] = p + 4; return js_null()
    if b == 91:
        pv[(0)] = p + 1
        arr := js_new_arr(&vm)
        while true:
            pv[(0)] = _vm_json_skip_ws(s, pv[(0)])
            if pv[(0)] >= n or byte_at(s, pv[(0)]) == 93:
                if pv[(0)] < n: pv[(0)] = pv[(0)] + 1
                break
            list_push(vm.arrs[(arr.ref_id)].items, _vm_json_parse_val(&vm, s, &pv))
            pv[(0)] = _vm_json_skip_ws(s, pv[(0)])
            if pv[(0)] < n and byte_at(s, pv[(0)]) == 44: pv[(0)] = pv[(0)] + 1
        return arr
    if b == 123:
        pv[(0)] = p + 1
        obj := js_new_obj(&vm, -1)
        while true:
            pv[(0)] = _vm_json_skip_ws(s, pv[(0)])
            if pv[(0)] >= n or byte_at(s, pv[(0)]) == 125:
                if pv[(0)] < n: pv[(0)] = pv[(0)] + 1
                break
            k := _vm_json_parse_str(s, &pv)
            pv[(0)] = _vm_json_skip_ws(s, pv[(0)])
            if pv[(0)] < n and byte_at(s, pv[(0)]) == 58: pv[(0)] = pv[(0)] + 1
            v := _vm_json_parse_val(&vm, s, &pv)
            js_obj_set(&vm, obj, k, v)
            pv[(0)] = _vm_json_skip_ws(s, pv[(0)])
            if pv[(0)] < n and byte_at(s, pv[(0)]) == 44: pv[(0)] = pv[(0)] + 1
        return obj
    st := p
    while p < n and byte_at(s, p) != 44 and byte_at(s, p) != 93 and byte_at(s, p) != 125 and byte_at(s, p) != 32:
        p = p + 1
    pv[(0)] = p
    return js_num(to_float(substring(s, st, p - st)))

fn js_parse_json_val(&vm: JsVm, s: string) -> JsVal:
    pv := [0]
    return _vm_json_parse_val(&vm, s, &pv)

fn js_new_promise(&vm: JsVm, val: JsVal) -> JsVal:
    p := js_new_obj(&vm, -1)
    js_obj_set(&vm, p, "__is_promise", js_bool(1))
    js_obj_set(&vm, p, "__value", val)
    js_obj_set(&vm, p, "then", js_native("Promise.then", p.ref_id))
    js_obj_set(&vm, p, "catch", js_native("Promise.catch", p.ref_id))
    return p

extern fn fork() -> int
extern fn waitpid(pid: int, status: ptr, opts: int) -> int
extern fn _exit(code: int)

fn js_call(&vm: JsVm, callee: JsVal, this_v: JsVal, args: vector[JsVal]) -> JsVal:
    if vm.steps > vm.max_steps: return js_undef()
    if callee.kind == "fn":
        if callee.ref_id < 0 or callee.ref_id >= list_size(vm.fns): return js_undef()
        f := vm.fns[(callee.ref_id)]
        fenv := _vm_env_new(&vm, f.env_id)
        js_env_def(&vm, fenv, "this", this_v)
        i := 0
        while i < list_size(f.params):
            pn := f.params[(i)]
            if sys_str_starts(pn, "...") != 0:
                rest := js_new_arr(&vm)
                k := i
                while k < list_size(args):
                    list_push(vm.arrs[(rest.ref_id)].items, args[(k)])
                    k = k + 1
                js_env_def(&vm, fenv, substring(pn, 3, string_length(pn) - 3), rest)
                break
            av := args[(i)] if i < list_size(args) else js_undef()
            js_env_def(&vm, fenv, pn, av)
            i = i + 1
        old_rf := vm.ret_flag
        old_rv := vm.ret_val
        vm.ret_flag = 0
        vm.ret_val = js_undef()
        _vm_exec_stmt(&vm, f.ast_idx, f.body_node, fenv)
        res := vm.ret_val
        vm.ret_flag = old_rf
        vm.ret_val = old_rv
        if f.is_async != 0:
            if res.kind == "obj":
                isp := js_obj_get(&vm, res, "__is_promise")
                if isp.kind == "bool" and isp.ref_id != 0: return res
            return js_new_promise(&vm, res)
        return res

    if callee.kind == "native":
        nm := callee.str_val
        a0 := args[(0)] if list_size(args) > 0 else js_undef()
        a1 := args[(1)] if list_size(args) > 1 else js_undef()
        if nm == "console.log":
            line := ""
            i := 0
            while i < list_size(args):
                if i > 0: line = line + " "
                line = line + js_to_str(&vm, args[(i)])
                i = i + 1
            list_push(vm.logs, line)
            return js_undef()
        if nm == "console.error":
            line := ""
            i := 0
            while i < list_size(args):
                if i > 0: line = line + " "
                line = line + js_to_str(&vm, args[(i)])
                i = i + 1
            list_push(vm.errors, line)
            list_push(vm.logs, "ERROR: " + line)
            return js_undef()
        if nm == "JSON.stringify": return js_str(js_to_json(&vm, a0))
        if nm == "JSON.parse": return js_parse_json_val(&vm, js_to_str(&vm, a0))
        if nm == "Date.now": return js_num(1735400000000.0 + float(vm.steps))
        if nm == "Promise.resolve": return js_new_promise(&vm, a0)
        if nm == "Promise.reject": return js_new_promise(&vm, a0)
        if nm == "Promise.all":
            res_arr := js_new_arr(&vm)
            if a0.kind == "arr":
                it := vm.arrs[(a0.ref_id)].items
                pi := 0
                while pi < list_size(it):
                    el := it[(pi)]
                    if el.kind == "obj":
                        isp := js_obj_get(&vm, el, "__is_promise")
                        if isp.kind == "bool" and isp.ref_id != 0:
                            el = js_obj_get(&vm, el, "__value")
                    list_push(vm.arrs[(res_arr.ref_id)].items, el)
                    pi = pi + 1
            return js_new_promise(&vm, res_arr)
        if nm == "Promise.then":
            if a0.kind == "fn":
                pv := js_obj_get(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), "__value")
                res_t := js_call(&vm, a0, js_undef(), [pv])
                // Unwrap returned Promise if res_t has __is_promise == 1
                if res_t.kind == "obj":
                    isp := js_obj_get(&vm, res_t, "__is_promise")
                    if isp.kind == "bool" and isp.ref_id != 0:
                        return res_t
                return js_new_promise(&vm, res_t)
            return js_new_promise(&vm, js_undef())
        if nm == "Promise.catch": return js_new_promise(&vm, js_undef())
        if nm == "global.parseInt": return js_num(float(to_int(js_to_str(&vm, a0))))
        if nm == "global.parseFloat": return js_num(to_float(js_to_str(&vm, a0)))
        if nm == "global.eval": return js_eval(&vm, js_to_str(&vm, a0))
        if nm == "global.Function":
            nargs := list_size(args)
            body_s := "" if nargs == 0 else js_to_str(&vm, args[(nargs - 1)])
            fn_src := "function("
            fi := 0
            while fi < nargs - 1:
                if fi > 0: fn_src = fn_src + ","
                fn_src = fn_src + js_to_str(&vm, args[(fi)])
                fi = fi + 1
            fn_src = fn_src + "){" + body_s + "}"
            return js_eval(&vm, "(" + fn_src + ")")
        if nm == "global.btoa":
            s := js_to_str(&vm, a0)
            n := string_length(s)
            p := mem_alloc(n + 1)
            bi := 0
            while bi < n:
                ptr_write_u8(ptr_add(p, bi), byte_at(s, bi))
                bi = bi + 1
            enc := base64_encode_ptr(p, n)
            mem_free(p)
            return js_str(enc)
        if nm == "global.atob":
            b64 := js_to_str(&vm, a0)
            lp := mem_alloc(8)
            dp := base64_decode_ptr(b64, lp)
            dl := ptr_read(lp)
            mem_free(lp)
            res := ""
            if dl > 0:
                res = str_from_parts(dp, dl)
                mem_free(dp)
            return js_str(res)
        if nm == "global.Symbol":
            return js_str("Symbol(" + js_to_str(&vm, a0) + ")")
        if nm == "global.Proxy":
            return a0
        if nm == "RegExp.new":
            ro := js_new_obj(&vm, -1)
            js_obj_set(&vm, ro, "source", js_str(js_to_str(&vm, a0)))
            js_obj_set(&vm, ro, "test", js_native("RegExp.test", ro.ref_id))
            return ro
        if nm == "RegExp.test":
            pat := js_to_str(&vm, js_obj_get(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), "source"))
            tgt := js_to_str(&vm, a0)
            rx := regex_compile(pat)
            return js_bool(1 if regex_match(&rx, tgt) != 0 else 0)
        if nm == "TextEncoder.new":
            eo := js_new_obj(&vm, -1)
            js_obj_set(&vm, eo, "encode", js_native("TextEncoder.encode", 0))
            return eo
        if nm == "TextEncoder.encode":
            s := js_to_str(&vm, a0)
            arr := js_new_arr(&vm)
            ei := 0
            while ei < string_length(s):
                list_push(vm.arrs[(arr.ref_id)].items, js_num(float(byte_at(s, ei))))
                ei = ei + 1
            return arr
        if nm == "TextDecoder.new":
            do_o := js_new_obj(&vm, -1)
            js_obj_set(&vm, do_o, "decode", js_native("TextDecoder.decode", 0))
            return do_o
        if nm == "TextDecoder.decode":
            if a0.kind == "arr":
                it := vm.arrs[(a0.ref_id)].items
                dn := list_size(it)
                dp := mem_alloc(dn + 1)
                di := 0
                while di < dn:
                    ptr_write_u8(ptr_add(dp, di), int(js_to_num(it[(di)])) & 255)
                    di = di + 1
                ptr_write_u8(ptr_add(dp, dn), 0)
                ds := str_from_parts(dp, dn)
                mem_free(dp)
                return js_str(ds)
            return js_str("")
        if nm == "URLSearchParams.new":
            uo := js_new_obj(&vm, -1)
            qs := js_to_str(&vm, a0)
            if sys_str_starts(qs, "?") != 0: qs = substring(qs, 1, string_length(qs) - 1)
            ust := js_new_obj(&vm, -1)
            ps := sys_str_split(qs, "&")
            pi := 0
            while pi < list_size(ps):
                eq := sys_str_find_from(ps[(pi)], "=", 0)
                if eq > 0:
                    js_obj_set(&vm, ust, substring(ps[(pi)], 0, eq), js_str(substring(ps[(pi)], eq + 1, string_length(ps[(pi)]) - eq - 1)))
                pi = pi + 1
            js_obj_set(&vm, uo, "get", js_native("Map.get", ust.ref_id))
            js_obj_set(&vm, uo, "has", js_native("Map.has", ust.ref_id))
            return uo
        if nm == "Math.floor": return js_num(float(int(js_to_num(a0))))
        if nm == "Math.abs":
            v := js_to_num(a0)
            return js_num(-v if v < 0.0 else v)
        if nm == "Math.max":
            mx := js_to_num(a0)
            i := 1
            while i < list_size(args):
                v := js_to_num(args[(i)])
                if v > mx: mx = v
                i = i + 1
            return js_num(mx)
        if nm == "Math.min":
            mn := js_to_num(a0)
            i := 1
            while i < list_size(args):
                v := js_to_num(args[(i)])
                if v < mn: mn = v
                i = i + 1
            return js_num(mn)
        if nm == "Object.keys":
            out := js_new_arr(&vm)
            if a0.kind == "obj":
                ks := vm.objs[(a0.ref_id)].keys
                i := 0
                while i < list_size(ks):
                    list_push(vm.arrs[(out.ref_id)].items, js_str(ks[(i)]))
                    i = i + 1
            return out
        if nm == "Object.groupBy":
            gobj := js_new_obj(&vm, -1)
            if a0.kind == "arr":
                items := vm.arrs[(a0.ref_id)].items
                gi := 0
                while gi < list_size(items):
                    gitem := items[(gi)]
                    gkey := js_to_str(&vm, js_call(&vm, a1, js_undef(), [gitem, js_num(float(gi))]))
                    garr := js_obj_get(&vm, gobj, gkey)
                    if garr.kind != "arr":
                        garr = js_new_arr(&vm)
                        js_obj_set(&vm, gobj, gkey, garr)
                    list_push(vm.arrs[(garr.ref_id)].items, gitem)
                    gi = gi + 1
            return gobj
        if nm == "Object.values":
            out := js_new_arr(&vm)
            if a0.kind == "obj":
                vs := vm.objs[(a0.ref_id)].vals
                i := 0
                while i < list_size(vs):
                    list_push(vm.arrs[(out.ref_id)].items, vs[(i)])
                    i = i + 1
            return out
        if nm == "Object.entries":
            out := js_new_arr(&vm)
            if a0.kind == "obj":
                ks := vm.objs[(a0.ref_id)].keys
                vs := vm.objs[(a0.ref_id)].vals
                i := 0
                while i < list_size(ks):
                    pair := js_new_arr(&vm)
                    list_push(vm.arrs[(pair.ref_id)].items, js_str(ks[(i)]))
                    list_push(vm.arrs[(pair.ref_id)].items, vs[(i)])
                    list_push(vm.arrs[(out.ref_id)].items, pair)
                    i = i + 1
            return out
        if nm == "Object.assign":
            i := 1
            while i < list_size(args):
                src := args[(i)]
                if src.kind == "obj":
                    ks := vm.objs[(src.ref_id)].keys
                    vs := vm.objs[(src.ref_id)].vals
                    k := 0
                    while k < list_size(ks):
                        js_obj_set(&vm, a0, ks[(k)], vs[(k)])
                        k = k + 1
                i = i + 1
            return a0
        if nm == "Array.isArray": return js_bool(1 if a0.kind == "arr" else 0)
        if nm == "timer.setTimeout":
            if a0.kind == "fn":
                list_push(vm.timers_fn, a0.ref_id)
                list_push(vm.timers_ms, int(js_to_num(a1)))
            return js_num(float(list_size(vm.timers_fn)))
        if nm == "timer.queueMicrotask":
            if a0.kind == "fn": list_push(vm.microtasks, a0.ref_id)
            return js_undef()
        // String methods
        if nm == "str.trim": return js_str(sys_str_trim(this_v.str_val))
        if nm == "str.toLowerCase": return js_str(sys_str_lower(this_v.str_val))
        if nm == "str.toUpperCase": return js_str(_js_str_upper(this_v.str_val))
        if nm == "str.includes": return js_bool(1 if sys_str_find_from(this_v.str_val, js_to_str(&vm, a0), 0) >= 0 else 0)
        if nm == "str.indexOf": return js_num(float(sys_str_find_from(this_v.str_val, js_to_str(&vm, a0), 0)))
        if nm == "str.replace": return js_str(sys_str_replace(this_v.str_val, js_to_str(&vm, a0), js_to_str(&vm, a1)))
        if nm == "str.startsWith": return js_bool(1 if sys_str_starts(this_v.str_val, js_to_str(&vm, a0)) != 0 else 0)
        if nm == "str.endsWith": return js_bool(1 if sys_str_ends(this_v.str_val, js_to_str(&vm, a0)) != 0 else 0)
        if nm == "str.slice":
            slen := string_length(this_v.str_val)
            si := int(js_to_num(a0))
            if si < 0: si = slen + si
            if si < 0: si = 0
            ei := slen if list_size(args) < 2 else int(js_to_num(a1))
            if ei < 0: ei = slen + ei
            if ei > slen: ei = slen
            if ei <= si: return js_str("")
            return js_str(substring(this_v.str_val, si, ei - si))
        if nm == "arr.some":
            cnt := list_size(vm.arrs[(callee.ref_id)].items)
            i := 0
            while i < cnt:
                el := vm.arrs[(callee.ref_id)].items[(i)]
                if js_is_truthy(js_call(&vm, a0, js_undef(), [el, js_num(float(i))])) != 0: return js_bool(1)
                i = i + 1
            return js_bool(0)
        if nm == "arr.every":
            cnt := list_size(vm.arrs[(callee.ref_id)].items)
            i := 0
            while i < cnt:
                el := vm.arrs[(callee.ref_id)].items[(i)]
                if js_is_truthy(js_call(&vm, a0, js_undef(), [el, js_num(float(i))])) == 0: return js_bool(0)
                i = i + 1
            return js_bool(1)
        if nm == "arr.reverse":
            it := vm.arrs[(callee.ref_id)].items
            n := list_size(it)
            rev := vector[JsVal]()
            i := n - 1
            while i >= 0:
                list_push(rev, it[(i)])
                i = i - 1
            vm.arrs[(callee.ref_id)].items = rev
            return this_v
        if nm == "arr.toReversed":
            out := js_new_arr(&vm)
            it := vm.arrs[(callee.ref_id)].items
            i := list_size(it) - 1
            while i >= 0:
                list_push(vm.arrs[(out.ref_id)].items, it[(i)])
                i = i - 1
            return out
        if nm == "arr.toSorted":
            out := js_new_arr(&vm)
            it := vm.arrs[(callee.ref_id)].items
            i := 0
            while i < list_size(it):
                list_push(vm.arrs[(out.ref_id)].items, it[(i)])
                i = i + 1
            n := list_size(vm.arrs[(out.ref_id)].items)
            si := 0
            while si < n:
                sj := si + 1
                while sj < n:
                    va := vm.arrs[(out.ref_id)].items[(si)]
                    vb := vm.arrs[(out.ref_id)].items[(sj)]
                    cmp := 0
                    if a0.kind == "fn":
                        if js_to_num(js_call(&vm, a0, js_undef(), [va, vb])) > 0.0: cmp = 1
                    else:
                        if js_to_str(&vm, va) > js_to_str(&vm, vb): cmp = 1
                    if cmp != 0:
                        vm.arrs[(out.ref_id)].items[(si)] = vb
                        vm.arrs[(out.ref_id)].items[(sj)] = va
                    sj = sj + 1
                si = si + 1
            return out
        if nm == "arr.flat":
            out := js_new_arr(&vm)
            it := vm.arrs[(callee.ref_id)].items
            i := 0
            while i < list_size(it):
                el := it[(i)]
                if el.kind == "arr":
                    k := 0
                    while k < list_size(vm.arrs[(el.ref_id)].items):
                        list_push(vm.arrs[(out.ref_id)].items, vm.arrs[(el.ref_id)].items[(k)])
                        k = k + 1
                else:
                    list_push(vm.arrs[(out.ref_id)].items, el)
                i = i + 1
            return out
        if nm == "arr.slice":
            out := js_new_arr(&vm)
            slen := list_size(vm.arrs[(callee.ref_id)].items)
            si := 0 if list_size(args) == 0 else int(js_to_num(a0))
            if si < 0: si = slen + si
            if si < 0: si = 0
            ei := slen if list_size(args) < 2 else int(js_to_num(a1))
            if ei < 0: ei = slen + ei
            if ei > slen: ei = slen
            i := si
            while i < ei:
                list_push(vm.arrs[(out.ref_id)].items, vm.arrs[(callee.ref_id)].items[(i)])
                i = i + 1
            return out
        if nm == "arr.find":
            cnt := list_size(vm.arrs[(callee.ref_id)].items)
            i := 0
            while i < cnt:
                el := vm.arrs[(callee.ref_id)].items[(i)]
                if js_is_truthy(js_call(&vm, a0, js_undef(), [el, js_num(float(i))])) != 0: return el
                i = i + 1
            return js_undef()
        if nm == "arr.reduce":
            cnt := list_size(vm.arrs[(callee.ref_id)].items)
            acc := a1 if list_size(args) >= 2 else (vm.arrs[(callee.ref_id)].items[(0)] if cnt > 0 else js_undef())
            i := 0 if list_size(args) >= 2 else 1
            while i < cnt:
                el := vm.arrs[(callee.ref_id)].items[(i)]
                acc = js_call(&vm, a0, js_undef(), [acc, el, js_num(float(i))])
                i = i + 1
            return acc
        if nm == "arr.includes":
            cnt := list_size(vm.arrs[(callee.ref_id)].items)
            want := js_to_str(&vm, a0)
            i := 0
            while i < cnt:
                if js_to_str(&vm, vm.arrs[(callee.ref_id)].items[(i)]) == want: return js_bool(1)
                i = i + 1
            return js_bool(0)
        if nm == "str.split":
            parts := sys_str_split(this_v.str_val, js_to_str(&vm, a0))
            arr := js_new_arr(&vm)
            i := 0
            while i < list_size(parts):
                list_push(vm.arrs[(arr.ref_id)].items, js_str(parts[(i)]))
                i = i + 1
            return arr
        // Array methods
        if nm == "arr.push":
            i := 0
            while i < list_size(args):
                list_push(vm.arrs[(callee.ref_id)].items, args[(i)])
                i = i + 1
            return js_num(float(list_size(vm.arrs[(callee.ref_id)].items)))
        if nm == "arr.pop":
            n := list_size(vm.arrs[(callee.ref_id)].items)
            if n == 0: return js_undef()
            popped := vm.arrs[(callee.ref_id)].items[(n - 1)]
            list_pop(vm.arrs[(callee.ref_id)].items)
            return popped
        if nm == "arr.join":
            sep := "," if list_size(args) == 0 else js_to_str(&vm, a0)
            it := vm.arrs[(callee.ref_id)].items
            j_out := ""
            i := 0
            while i < list_size(it):
                if i > 0: j_out = j_out + sep
                j_out = j_out + js_to_str(&vm, it[(i)])
                i = i + 1
            return js_str(j_out)
        if nm == "arr.map":
            out := js_new_arr(&vm)
            cnt := list_size(vm.arrs[(callee.ref_id)].items)
            i := 0
            while i < cnt:
                el := vm.arrs[(callee.ref_id)].items[(i)]
                list_push(vm.arrs[(out.ref_id)].items, js_call(&vm, a0, js_undef(), [el, js_num(float(i))]))
                i = i + 1
            return out
        if nm == "arr.filter":
            out := js_new_arr(&vm)
            cnt := list_size(vm.arrs[(callee.ref_id)].items)
            i := 0
            while i < cnt:
                el := vm.arrs[(callee.ref_id)].items[(i)]
                if js_is_truthy(js_call(&vm, a0, js_undef(), [el, js_num(float(i))])) != 0:
                    list_push(vm.arrs[(out.ref_id)].items, el)
                i = i + 1
            return out
        if nm == "arr.forEach":
            cnt := list_size(vm.arrs[(callee.ref_id)].items)
            i := 0
            while i < cnt:
                el := vm.arrs[(callee.ref_id)].items[(i)]
                _ := js_call(&vm, a0, js_undef(), [el, js_num(float(i))])
                i = i + 1
            return js_undef()
        // DOM methods
        if nm == "dom.querySelector":
            hit := dom_query_one(&vm.dom, callee.ref_id, js_to_str(&vm, a0))
            return js_dom_wrap(&vm, hit)
        if nm == "dom.querySelectorAll":
            hits := dom_query_all(&vm.dom, callee.ref_id, js_to_str(&vm, a0))
            out := js_new_arr(&vm)
            i := 0
            while i < list_size(hits):
                list_push(vm.arrs[(out.ref_id)].items, js_dom_wrap(&vm, hits[(i)]))
                i = i + 1
            return out
        if nm == "dom.createElement":
            nid := dom_create_element(&vm.dom, js_to_str(&vm, a0))
            return js_dom_wrap(&vm, nid)
        if nm == "dom.createTextNode":
            nid := dom_create_text(&vm.dom, js_to_str(&vm, a0))
            return js_dom_wrap(&vm, nid)
        if nm == "dom.getElementById":
            hit := dom_query_one(&vm.dom, 0, "#" + js_to_str(&vm, a0))
            return js_dom_wrap(&vm, hit)
        if nm == "dom.appendChild":
            if a0.kind == "obj" and vm.objs[(a0.ref_id)].dom_id >= 0:
                dom_append_child(&vm.dom, callee.ref_id, vm.objs[(a0.ref_id)].dom_id)
            return a0
        if nm == "dom.removeChild":
            if a0.kind == "obj" and vm.objs[(a0.ref_id)].dom_id >= 0:
                dom_remove_child(&vm.dom, callee.ref_id, vm.objs[(a0.ref_id)].dom_id)
            return a0
        if nm == "dom.insertBefore":
            if a0.kind == "obj" and vm.objs[(a0.ref_id)].dom_id >= 0:
                rid := vm.objs[(a1.ref_id)].dom_id if (a1.kind == "obj" and a1.ref_id >= 0) else -1
                dom_insert_before(&vm.dom, callee.ref_id, vm.objs[(a0.ref_id)].dom_id, rid)
            return a0
        if nm == "dom.setAttribute":
            dom_set_attr(&vm.dom, callee.ref_id, js_to_str(&vm, a0), js_to_str(&vm, a1))
            return js_undef()
        if nm == "dom.getAttribute":
            return js_str(dom_get_attr(&vm.dom, callee.ref_id, js_to_str(&vm, a0)))
        if nm == "dom.addEventListener":
            ev_name := js_to_str(&vm, a0)
            if this_v.kind == "obj" and a1.kind == "fn":
                js_obj_set(&vm, this_v, "__on_" + ev_name, a1)
            return js_undef()
        if nm == "dom.click":
            if this_v.kind == "obj":
                cb := js_obj_get(&vm, this_v, "__on_click")
                if cb.kind == "fn":
                    ev_obj := js_new_obj(&vm, -1)
                    js_obj_set(&vm, ev_obj, "type", js_str("click"))
                    js_obj_set(&vm, ev_obj, "target", this_v)
                    _ := js_call(&vm, cb, this_v, [ev_obj])
            return js_undef()
        if nm == "dom.getBoundingClientRect":
            rc := js_new_obj(&vm, -1)
            js_obj_set(&vm, rc, "x", js_num(16.0))
            js_obj_set(&vm, rc, "y", js_num(56.0))
            js_obj_set(&vm, rc, "width", js_num(768.0))
            js_obj_set(&vm, rc, "height", js_num(24.0))
            js_obj_set(&vm, rc, "top", js_num(56.0))
            js_obj_set(&vm, rc, "left", js_num(16.0))
            return rc
        if nm == "localStorage.setItem":
            js_obj_set(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0), js_str(js_to_str(&vm, a1)))
            return js_undef()
        if nm == "localStorage.getItem":
            lsv := js_obj_get(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0))
            return js_null() if lsv.kind == "undef" else lsv
        if nm == "localStorage.removeItem":
            js_obj_set(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0), js_undef())
            return js_undef()
        if nm == "history.pushState":
            if list_size(args) >= 3:
                vm.cur_url = js_to_str(&vm, args[(2)])
            return js_undef()
        if nm == "Map.new":
            m := js_new_obj(&vm, -1)
            st := js_new_obj(&vm, -1)
            js_obj_set(&vm, m, "set", js_native("Map.set", st.ref_id))
            js_obj_set(&vm, m, "get", js_native("Map.get", st.ref_id))
            js_obj_set(&vm, m, "has", js_native("Map.has", st.ref_id))
            js_obj_set(&vm, m, "delete", js_native("Map.delete", st.ref_id))
            return m
        if nm == "Map.set":
            js_obj_set(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0), a1)
            return this_v
        if nm == "Map.get":
            return js_obj_get(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0))
        if nm == "Map.has":
            mv := js_obj_get(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0))
            return js_bool(1 if mv.kind != "undef" else 0)
        if nm == "Map.delete":
            js_obj_set(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0), js_undef())
            return js_bool(1)
        if nm == "Set.new":
            set_obj := js_new_obj(&vm, -1)
            set_st := js_new_obj(&vm, -1)
            js_obj_set(&vm, set_obj, "add", js_native("Set.add", set_st.ref_id))
            js_obj_set(&vm, set_obj, "has", js_native("Set.has", set_st.ref_id))
            js_obj_set(&vm, set_obj, "delete", js_native("Set.delete", set_st.ref_id))
            return set_obj
        if nm == "Set.add":
            js_obj_set(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0), js_bool(1))
            return this_v
        if nm == "Set.has":
            sv := js_obj_get(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0))
            return js_bool(1 if sv.kind != "undef" else 0)
        if nm == "Set.delete":
            js_obj_set(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0), js_undef())
            return js_bool(1)
        if nm == "resp.text":
            return js_new_promise(&vm, js_str(js_to_str(&vm, js_obj_get(&vm, this_v, "__body"))))
        if nm == "resp.json":
            return js_new_promise(&vm, js_parse_json_val(&vm, js_to_str(&vm, js_obj_get(&vm, this_v, "__body"))))
        if nm == "web.fetch":
            furl := br_resolve_url(vm.cur_url, js_to_str(&vm, a0))
            fmeth := "GET"
            fpost := ""
            if a1.kind == "obj":
                mv := js_obj_get(&vm, a1, "method")
                if mv.kind == "str" and mv.str_val != "": fmeth = _js_str_upper(mv.str_val)
                bv := js_obj_get(&vm, a1, "body")
                if bv.kind == "str": fpost = bv.str_val
            fsess := BrSession(
                current: BrPage(url: "", status: 0, title: "", markdown: "", citations_md: "", raw_html: "", elems: vector[BrElem](), forms: vector[BrForm](), security_warnings: vector[string]()),
                prev_markdown: "", history: vector[string](), forward_stack: vector[string](),
                tabs: vector[BrTab](), active_tab: 0, cookies: vm.cookies,
                storage: vector[BrKv](), custom_headers: vm.custom_headers, net_logs: vector[BrNetLog](),
                http_cache: vector[BrCacheItem](), blocked_ads: 0, adblock: 0, allow_localhost: vm.allow_localhost,
                read_only: vm.read_only, allow_domains: vm.allow_domains, block_domains: vm.block_domains,
                audit_log_path: "", profile_dir: "", proxy_url: "", max_body_bytes: 1048576
            )
            fst := [200]
            ffu := [furl]
            fbody := br_fetch_raw(&fsess, furl, fmeth, fpost, &fst, &ffu)
            list_push(vm.api_logs, BrNetLog(ffu[(0)], fmeth, fst[(0)], 1, string_length(fbody), "page_api"))
            ro := js_new_obj(&vm, -1)
            js_obj_set(&vm, ro, "ok", js_bool(1 if fst[(0)] >= 200 and fst[(0)] < 300 else 0))
            js_obj_set(&vm, ro, "status", js_num(float(fst[(0)])))
            js_obj_set(&vm, ro, "__body", js_str(fbody))
            js_obj_set(&vm, ro, "text", js_native("resp.text", 0))
            js_obj_set(&vm, ro, "json", js_native("resp.json", 0))
            return js_new_promise(&vm, ro)
        if nm == "web.fetchAll":
            res_arr := js_new_arr(&vm)
            if a0.kind == "arr":
                it := vm.arrs[(a0.ref_id)].items
                cnt := list_size(it)
                pids := vector[int]()
                files := vector[string]()
                i := 0
                while i < cnt:
                    furl := br_resolve_url(vm.cur_url, js_to_str(&vm, it[(i)]))
                    tp := f"/tmp/cb_par_{i}_{vm.steps}.txt"
                    list_push(files, tp)
                    pid := fork()
                    if pid == 0:
                        fsess := BrSession(
                            current: BrPage(url: "", status: 0, title: "", markdown: "", citations_md: "", raw_html: "", elems: vector[BrElem](), forms: vector[BrForm](), security_warnings: vector[string]()),
                            prev_markdown: "", history: vector[string](), forward_stack: vector[string](),
                            tabs: vector[BrTab](), active_tab: 0, cookies: vm.cookies,
                            storage: vector[BrKv](), custom_headers: vm.custom_headers, net_logs: vector[BrNetLog](),
                            http_cache: vector[BrCacheItem](), blocked_ads: 0, adblock: 0, allow_localhost: vm.allow_localhost,
                            read_only: vm.read_only, allow_domains: vm.allow_domains, block_domains: vm.block_domains,
                            audit_log_path: "", profile_dir: "", proxy_url: "", max_body_bytes: 1048576
                        )
                        fst := [200]
                        ffu := [furl]
                        fb := br_fetch_raw(&fsess, furl, "GET", "", &fst, &ffu)
                        _ := write_text(tp, fb)
                        _exit(0)
                    list_push(pids, pid)
                    i = i + 1
                i = 0
                st_p := mem_alloc(8)
                while i < list_size(pids):
                    if pids[(i)] > 0: _ := waitpid(pids[(i)], st_p, 0)
                    body_s := read_text(files[(i)]) if path_exists(files[(i)]) != 0 else ""
                    _ := remove_file(files[(i)])
                    list_push(vm.arrs[(res_arr.ref_id)].items, js_str(body_s))
                    i = i + 1
                mem_free(st_p)
            return js_new_promise(&vm, res_arr)
        if nm == "dom.getComputedStyle":
            st_o := js_new_obj(&vm, -1)
            js_obj_set(&vm, st_o, "display", js_str("block"))
            js_obj_set(&vm, st_o, "visibility", js_str("visible"))
            return st_o
        if nm == "dom.MutationObserver":
            mo := js_new_obj(&vm, -1)
            js_obj_set(&vm, mo, "__cb", a0)
            js_obj_set(&vm, mo, "observe", js_native("dom.obsObserve", mo.ref_id))
            js_obj_set(&vm, mo, "disconnect", js_native("dom.noop", 0))
            return mo
        if nm == "dom.obsObserve":
            m_obj := JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id)
            m_cb := js_obj_get(&vm, m_obj, "__cb")
            if m_cb.kind == "fn":
                ents := js_new_arr(&vm)
                ent := js_new_obj(&vm, -1)
                js_obj_set(&vm, ent, "target", a0)
                js_obj_set(&vm, ent, "isIntersecting", js_bool(1))
                cr_o := js_new_obj(&vm, -1)
                js_obj_set(&vm, cr_o, "width", js_num(800.0))
                js_obj_set(&vm, cr_o, "height", js_num(600.0))
                js_obj_set(&vm, ent, "contentRect", cr_o)
                list_push(vm.arrs[(ents.ref_id)].items, ent)
                _ := js_call(&vm, m_cb, m_obj, [ents, m_obj])
            return js_undef()
        if nm == "dom.insertAdjacentHTML":
            dom_parse_html_into(&vm.dom, callee.ref_id, js_to_str(&vm, a1))
            return js_undef()
        if nm == "web.XMLHttpRequest":
            xh := js_new_obj(&vm, -1)
            js_obj_set(&vm, xh, "__method", js_str("GET"))
            js_obj_set(&vm, xh, "__url", js_str(""))
            js_obj_set(&vm, xh, "status", js_num(0.0))
            js_obj_set(&vm, xh, "responseText", js_str(""))
            js_obj_set(&vm, xh, "open", js_native("xhr.open", xh.ref_id))
            js_obj_set(&vm, xh, "send", js_native("xhr.send", xh.ref_id))
            return xh
        if nm == "xhr.open":
            xo := JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id)
            js_obj_set(&vm, xo, "__method", js_str(_js_str_upper(js_to_str(&vm, a0))))
            js_obj_set(&vm, xo, "__url", js_str(br_resolve_url(vm.cur_url, js_to_str(&vm, a1))))
            return js_undef()
        if nm == "xhr.send":
            xo := JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id)
            xm := js_to_str(&vm, js_obj_get(&vm, xo, "__method"))
            xu := js_to_str(&vm, js_obj_get(&vm, xo, "__url"))
            xs := BrSession(
                current: BrPage(url: "", status: 0, title: "", markdown: "", citations_md: "", raw_html: "", elems: vector[BrElem](), forms: vector[BrForm](), security_warnings: vector[string]()),
                prev_markdown: "", history: vector[string](), forward_stack: vector[string](),
                tabs: vector[BrTab](), active_tab: 0, cookies: vm.cookies,
                storage: vector[BrKv](), custom_headers: vm.custom_headers, net_logs: vector[BrNetLog](),
                http_cache: vector[BrCacheItem](), blocked_ads: 0, adblock: 0, allow_localhost: vm.allow_localhost,
                read_only: vm.read_only, allow_domains: vm.allow_domains, block_domains: vm.block_domains,
                audit_log_path: "", profile_dir: "", proxy_url: "", max_body_bytes: 1048576
            )
            xst := [200]
            xfu := [xu]
            xbody := br_fetch_raw(&xs, xu, xm, js_to_str(&vm, a0), &xst, &xfu)
            list_push(vm.api_logs, BrNetLog(xfu[(0)], xm, xst[(0)], 1, string_length(xbody), "page_api"))
            js_obj_set(&vm, xo, "status", js_num(float(xst[(0)])))
            js_obj_set(&vm, xo, "responseText", js_str(xbody))
            xol := js_obj_get(&vm, xo, "onload")
            if xol.kind == "fn": _ := js_call(&vm, xol, xo, vector[JsVal]())
            return js_undef()
        if nm == "dom.createDocumentFragment":
            fid := dom_create_element(&vm.dom, "div")
            return js_dom_wrap(&vm, fid)
        if nm == "dom.attachShadow":
            sh_id := dom_create_element(&vm.dom, "shadow-root")
            dom_append_child(&vm.dom, callee.ref_id, sh_id)
            sh_w := js_dom_wrap(&vm, sh_id)
            js_obj_set(&vm, this_v, "shadowRoot", sh_w)
            return sh_w
        if nm == "dom.dispatchEvent":
            return js_bool(1)
        if nm == "dom.removeSelf":
            return js_undef()
        if nm == "web.AbortController":
            ac := js_new_obj(&vm, -1)
            sig := js_new_obj(&vm, -1)
            js_obj_set(&vm, sig, "aborted", js_bool(0))
            js_obj_set(&vm, ac, "signal", sig)
            js_obj_set(&vm, ac, "abort", js_native("web.abort", sig.ref_id))
            return ac
        if nm == "web.abort":
            js_obj_set(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), "aborted", js_bool(1))
            return js_undef()
        if nm == "web.FormData":
            fd_o := js_new_obj(&vm, -1)
            fd_m := js_new_obj(&vm, -1)
            js_obj_set(&vm, fd_o, "__map", fd_m)
            js_obj_set(&vm, fd_o, "append", js_native("fd.append", fd_m.ref_id))
            js_obj_set(&vm, fd_o, "get", js_native("fd.get", fd_m.ref_id))
            return fd_o
        if nm == "fd.append":
            js_obj_set(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0), a1)
            return js_undef()
        if nm == "fd.get":
            return js_obj_get(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), js_to_str(&vm, a0))
        if nm == "web.CustomEvent":
            ce_o := js_new_obj(&vm, -1)
            js_obj_set(&vm, ce_o, "type", a0)
            if a1.kind == "obj": js_obj_set(&vm, ce_o, "detail", js_obj_get(&vm, a1, "detail"))
            return ce_o
        if nm == "web.Image":
            im_o := js_new_obj(&vm, -1)
            js_obj_set(&vm, im_o, "complete", js_bool(1))
            js_obj_set(&vm, im_o, "width", js_num(100.0))
            js_obj_set(&vm, im_o, "height", js_num(100.0))
            return im_o
        if nm == "web.structuredClone":
            return js_parse_json_val(&vm, js_to_json(&vm, a0))
        if nm == "web.WeakRef":
            wro := js_new_obj(&vm, -1)
            js_obj_set(&vm, wro, "__target", a0)
            js_obj_set(&vm, wro, "deref", js_native("web.WeakRef.deref", wro.ref_id))
            return wro
        if nm == "web.WeakRef.deref":
            return js_obj_get(&vm, JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id), "__target")
        if nm == "web.FinalizationRegistry":
            fro := js_new_obj(&vm, -1)
            js_obj_set(&vm, fro, "register", js_native("dom.noop", 0))
            js_obj_set(&vm, fro, "unregister", js_native("dom.noop", 0))
            return fro
        if nm == "web.URLSearchParams":
            usp := js_new_obj(&vm, -1)
            us_m := js_new_obj(&vm, -1)
            qs := js_to_str(&vm, a0)
            if sys_str_starts(qs, "?") != 0: qs = substring(qs, 1, string_length(qs) - 1)
            qps := sys_str_split(qs, "&")
            qi := 0
            while qi < list_size(qps):
                qe := sys_str_find_from(qps[(qi)], "=", 0)
                if qe > 0:
                    qk := substring(qps[(qi)], 0, qe)
                    qv := substring(qps[(qi)], qe + 1, string_length(qps[(qi)]) - qe - 1)
                    js_obj_set(&vm, us_m, qk, js_str(qv))
                qi = qi + 1
            js_obj_set(&vm, usp, "__map", us_m)
            js_obj_set(&vm, usp, "get", js_native("fd.get", us_m.ref_id))
            js_obj_set(&vm, usp, "set", js_native("fd.set", us_m.ref_id))
            js_obj_set(&vm, usp, "has", js_native("fd.has", us_m.ref_id))
            return usp
        if nm == "canvas.getContext":
            kind_c := sys_str_lower(js_to_str(&vm, a0))
            ctx := js_new_obj(&vm, -1)
            c_fb := js_new_arr(&vm)
            fbi := 0
            while fbi < 4096:
                list_push(vm.arrs[(c_fb.ref_id)].items, js_num(0.0))
                fbi = fbi + 1
            js_obj_set(&vm, ctx, "__fb", c_fb)
            js_obj_set(&vm, ctx, "__w", js_num(32.0))
            js_obj_set(&vm, ctx, "__h", js_num(32.0))
            if kind_c == "2d":
                js_obj_set(&vm, ctx, "fillStyle", js_str("#000000"))
                js_obj_set(&vm, ctx, "strokeStyle", js_str("#000000"))
                js_obj_set(&vm, ctx, "fillRect", js_native("c2d.fillRect", ctx.ref_id))
                js_obj_set(&vm, ctx, "strokeRect", js_native("c2d.fillRect", ctx.ref_id))
                js_obj_set(&vm, ctx, "clearRect", js_native("c2d.clearRect", ctx.ref_id))
                js_obj_set(&vm, ctx, "getImageData", js_native("c2d.getImageData", ctx.ref_id))
                js_obj_set(&vm, ctx, "putImageData", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "beginPath", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "moveTo", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "lineTo", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "arc", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "fill", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "stroke", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "fillText", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "measureText", js_native("c2d.measureText", 0))
                return ctx
            if kind_c == "webgl" or kind_c == "webgl2" or kind_c == "experimental-webgl":
                js_obj_set(&vm, ctx, "VERSION", js_num(7938.0))
                js_obj_set(&vm, ctx, "RENDERER", js_num(7937.0))
                js_obj_set(&vm, ctx, "VERTEX_SHADER", js_num(35633.0))
                js_obj_set(&vm, ctx, "FRAGMENT_SHADER", js_num(35632.0))
                js_obj_set(&vm, ctx, "__cr", js_num(0.0))
                js_obj_set(&vm, ctx, "__cg", js_num(0.0))
                js_obj_set(&vm, ctx, "__cb", js_num(0.0))
                js_obj_set(&vm, ctx, "__ca", js_num(255.0))
                js_obj_set(&vm, ctx, "createShader", js_native("gl.id", 0))
                js_obj_set(&vm, ctx, "shaderSource", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "compileShader", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "createProgram", js_native("gl.id", 0))
                js_obj_set(&vm, ctx, "attachShader", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "linkProgram", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "useProgram", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "createBuffer", js_native("gl.id", 0))
                js_obj_set(&vm, ctx, "bindBuffer", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "bufferData", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "clearColor", js_native("gl.clearColor", ctx.ref_id))
                js_obj_set(&vm, ctx, "clear", js_native("gl.clear", ctx.ref_id))
                js_obj_set(&vm, ctx, "drawArrays", js_native("dom.noop", 0))
                js_obj_set(&vm, ctx, "readPixels", js_native("gl.readPixels", ctx.ref_id))
                js_obj_set(&vm, ctx, "getParameter", js_native("gl.getParameter", 0))
                js_obj_set(&vm, ctx, "getExtension", js_native("gl.getExtension", 0))
                return ctx
            return js_null()
        if nm == "c2d.fillRect":
            fb_v := js_obj_get(&vm, this_v, "__fb")
            fs_s := sys_str_lower(js_to_str(&vm, js_obj_get(&vm, this_v, "fillStyle")))
            c2_r := 0.0; c2_g := 0.0; c2_b := 0.0
            if fs_s == "red" or fs_s == "#ff0000": c2_r = 255.0
            elif fs_s == "green" or fs_s == "#00ff00": c2_g = 255.0
            elif fs_s == "blue" or fs_s == "#0000ff": c2_b = 255.0
            elif fs_s == "white" or fs_s == "#ffffff": c2_r = 255.0; c2_g = 255.0; c2_b = 255.0
            ri := 0
            while ri < 1024:
                vm.arrs[(fb_v.ref_id)].items[(ri * 4)] = js_num(c2_r)
                vm.arrs[(fb_v.ref_id)].items[(ri * 4 + 1)] = js_num(c2_g)
                vm.arrs[(fb_v.ref_id)].items[(ri * 4 + 2)] = js_num(c2_b)
                vm.arrs[(fb_v.ref_id)].items[(ri * 4 + 3)] = js_num(255.0)
                ri = ri + 1
            return js_undef()
        if nm == "c2d.clearRect":
            fb_v := js_obj_get(&vm, this_v, "__fb")
            ci := 0
            while ci < 4096:
                vm.arrs[(fb_v.ref_id)].items[(ci)] = js_num(0.0)
                ci = ci + 1
            return js_undef()
        if nm == "c2d.getImageData":
            fb_v := js_obj_get(&vm, this_v, "__fb")
            ido := js_new_obj(&vm, -1)
            js_obj_set(&vm, ido, "width", js_num(32.0))
            js_obj_set(&vm, ido, "height", js_num(32.0))
            js_obj_set(&vm, ido, "data", fb_v)
            return ido
        if nm == "c2d.measureText":
            mt := js_new_obj(&vm, -1)
            js_obj_set(&vm, mt, "width", js_num(float(string_length(js_to_str(&vm, a0))) * 8.0))
            return mt
        if nm == "gl.clearColor":
            co := JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id)
            js_obj_set(&vm, co, "__cr", js_num(js_to_num(a0) * 255.0))
            js_obj_set(&vm, co, "__cg", js_num(js_to_num(a1) * 255.0))
            a2 := args[(2)] if list_size(args) >= 3 else js_num(0.0)
            a3 := args[(3)] if list_size(args) >= 4 else js_num(1.0)
            js_obj_set(&vm, co, "__cb", js_num(js_to_num(a2) * 255.0))
            js_obj_set(&vm, co, "__ca", js_num(js_to_num(a3) * 255.0))
            return js_undef()
        if nm == "gl.clear":
            co := JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id)
            fb_v := js_obj_get(&vm, co, "__fb")
            gr := js_obj_get(&vm, co, "__cr")
            gg := js_obj_get(&vm, co, "__cg")
            gb := js_obj_get(&vm, co, "__cb")
            ga := js_obj_get(&vm, co, "__ca")
            gi := 0
            while gi < 1024:
                vm.arrs[(fb_v.ref_id)].items[(gi * 4)] = gr
                vm.arrs[(fb_v.ref_id)].items[(gi * 4 + 1)] = gg
                vm.arrs[(fb_v.ref_id)].items[(gi * 4 + 2)] = gb
                vm.arrs[(fb_v.ref_id)].items[(gi * 4 + 3)] = ga
                gi = gi + 1
            return js_undef()
        if nm == "gl.readPixels":
            co := JsVal(kind: "obj", num_val: 0.0, str_val: "", ref_id: callee.ref_id)
            fb_v := js_obj_get(&vm, co, "__fb")
            if list_size(args) >= 7 and args[(6)].kind == "arr":
                out_a := args[(6)].ref_id
                pi := 0
                while pi < list_size(vm.arrs[(out_a)].items) and pi < 4096:
                    vm.arrs[(out_a)].items[(pi)] = vm.arrs[(fb_v.ref_id)].items[(pi)]
                    pi = pi + 1
            return js_undef()
        if nm == "canvas.toDataURL":
            return js_str("data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVQI12NgAAIAAAUAAeImBZsAAAAASUVORK5CYII=")
        if nm == "gl.id": return js_num(1.0)
        if nm == "gl.getParameter":
            gp := int(js_to_num(a0))
            if gp == 7938: return js_str("WebGL 1.0 (cluster-browser software)")
            if gp == 7937: return js_str("Cluster Software Rasterizer")
            return js_num(0.0)
        if nm == "gl.getExtension": return js_new_obj(&vm, -1)
        if nm == "media.play": return js_new_promise(&vm, js_undef())
        if nm == "media.canPlayType":
            mt := js_to_str(&vm, a0)
            if sys_str_find_from(mt, "mp4", 0) >= 0 or sys_str_find_from(mt, "webm", 0) >= 0: return js_str("probably")
            return js_str("maybe")
    return js_undef()

fn _vm_eval_expr(&vm: JsVm, ast_idx: int, nid: int, eid: int) -> JsVal:
    if nid < 0 or vm.steps > vm.max_steps or vm.throw_flag != 0: return js_undef()
    vm.steps = vm.steps + 1
    nd := vm.asts[(ast_idx)].nodes[(nid)]
    k := nd.kind
    if k == "LIT_NUM": return js_num(to_float(nd.op))
    if k == "LIT_STR" or k == "LIT_TMPL": return js_str(nd.op)
    if k == "LIT_REGEX":
        nl := sys_str_find_from(nd.op, "\n", 0)
        pat := nd.op if nl < 0 else substring(nd.op, 0, nl)
        ro := js_new_obj(&vm, -1)
        js_obj_set(&vm, ro, "source", js_str(pat))
        js_obj_set(&vm, ro, "test", js_native("RegExp.test", ro.ref_id))
        return ro
    if k == "LIT_BOOL": return js_bool(1 if nd.op == "true" else 0)
    if k == "LIT_NULL": return js_null()
    if k == "LIT_UNDEF": return js_undef()
    if k == "THIS": return js_env_get(&vm, eid, "this")
    if k == "IDENT": return js_env_get(&vm, eid, nd.op)
    if k == "AWAIT":
        av := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        if av.kind == "obj":
            isp := js_obj_get(&vm, av, "__is_promise")
            if isp.kind == "bool" and isp.ref_id != 0:
                return js_obj_get(&vm, av, "__value")
        return av
    if k == "ARRAY":
        arr := js_new_arr(&vm)
        i := 0
        while i < list_size(nd.items):
            el_id := nd.items[(i)]
            v := _vm_eval_expr(&vm, ast_idx, el_id, eid)
            if (vm.asts[(ast_idx)].nodes[(el_id)].flags & 4) != 0 and v.kind == "arr":
                si := 0
                while si < list_size(vm.arrs[(v.ref_id)].items):
                    list_push(vm.arrs[(arr.ref_id)].items, vm.arrs[(v.ref_id)].items[(si)])
                    si = si + 1
            else:
                list_push(vm.arrs[(arr.ref_id)].items, v)
            i = i + 1
        return arr
    if k == "OBJECT":
        obj := js_new_obj(&vm, -1)
        i := 0
        while i < list_size(nd.keys):
            v := _vm_eval_expr(&vm, ast_idx, nd.items[(i)], eid)
            js_obj_set(&vm, obj, nd.keys[(i)], v)
            i = i + 1
        return obj
    if k == "ARROW" or k == "FN_EXPR":
        fid := list_size(vm.fns)
        list_push(vm.fns, JsFn(name: nd.op, params: nd.keys, body_node: nd.body, ast_idx: ast_idx, env_id: eid, is_async: nd.flags))
        return JsVal(kind: "fn", num_val: 0.0, str_val: nd.op, ref_id: fid)
    if k == "MEMBER":
        obj := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        if nd.flags != 0 and (obj.kind == "null" or obj.kind == "undef"): return js_undef()
        return js_obj_get(&vm, obj, nd.op)
    if k == "INDEX":
        obj := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        idx := _vm_eval_expr(&vm, ast_idx, nd.right, eid)
        if obj.kind == "arr":
            ii := int(js_to_num(idx))
            if ii >= 0 and ii < list_size(vm.arrs[(obj.ref_id)].items):
                return vm.arrs[(obj.ref_id)].items[(ii)]
            return js_undef()
        return js_obj_get(&vm, obj, js_to_str(&vm, idx))
    if k == "CALL":
        this_v := js_undef()
        lnd := vm.asts[(ast_idx)].nodes[(nd.left)]
        callee := js_undef()
        if lnd.kind == "MEMBER":
            this_v = _vm_eval_expr(&vm, ast_idx, lnd.left, eid)
            callee = js_obj_get(&vm, this_v, lnd.op)
        else:
            callee = _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        args := vector[JsVal]()
        i := 0
        while i < list_size(nd.items):
            list_push(args, _vm_eval_expr(&vm, ast_idx, nd.items[(i)], eid))
            i = i + 1
        return js_call(&vm, callee, this_v, args)
    if k == "NEW":
        ctor := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        inst := js_new_obj(&vm, -1)
        args := vector[JsVal]()
        i := 0
        while i < list_size(nd.items):
            list_push(args, _vm_eval_expr(&vm, ast_idx, nd.items[(i)], eid))
            i = i + 1
        if ctor.kind == "fn":
            _ := js_call(&vm, ctor, inst, args)
        elif ctor.kind == "native":
            return js_call(&vm, ctor, inst, args)
        elif ctor.kind == "obj":
            c_fn := js_obj_get(&vm, ctor, "constructor")
            proto := js_obj_get(&vm, ctor, "prototype")
            if proto.kind == "obj": vm.objs[(inst.ref_id)].proto_id = proto.ref_id
            if c_fn.kind == "fn": _ := js_call(&vm, c_fn, inst, args)
        return inst
    if k == "UNARY":
        v := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        if nd.op == "!": return js_bool(1 if js_is_truthy(v) == 0 else 0)
        if nd.op == "~": return js_num(float(~int(js_to_num(v))))
        if nd.op == "-": return js_num(-js_to_num(v))
        if nd.op == "+": return js_num(js_to_num(v))
        if nd.op == "typeof":
            if v.kind == "undef": return js_str("undefined")
            if v.kind == "null": return js_str("object")
            if v.kind == "bool": return js_str("boolean")
            if v.kind == "num": return js_str("number")
            if v.kind == "str": return js_str("string")
            if v.kind == "fn" or v.kind == "native": return js_str("function")
            return js_str("object")
        return js_undef()
    if k == "UPDATE":
        lnd := vm.asts[(ast_idx)].nodes[(nd.left)]
        if lnd.kind == "IDENT":
            cur := js_to_num(js_env_get(&vm, eid, lnd.op))
            nxt := cur + 1.0 if nd.op == "++" else cur - 1.0
            js_env_set(&vm, eid, lnd.op, js_num(nxt))
            return js_num(cur if (nd.flags & 2) != 0 else nxt)
        return js_undef()
    if k == "TERNARY":
        c := _vm_eval_expr(&vm, ast_idx, nd.cond, eid)
        if js_is_truthy(c) != 0: return _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        return _vm_eval_expr(&vm, ast_idx, nd.right, eid)
    if k == "BINARY":
        if nd.op == "&&":
            l := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
            if js_is_truthy(l) == 0: return l
            return _vm_eval_expr(&vm, ast_idx, nd.right, eid)
        if nd.op == "||":
            l := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
            if js_is_truthy(l) != 0: return l
            return _vm_eval_expr(&vm, ast_idx, nd.right, eid)
        if nd.op == "??":
            l := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
            if l.kind != "null" and l.kind != "undef": return l
            return _vm_eval_expr(&vm, ast_idx, nd.right, eid)
        l := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        r := _vm_eval_expr(&vm, ast_idx, nd.right, eid)
        if nd.op == "+":
            if l.kind == "str" or r.kind == "str": return js_str(js_to_str(&vm, l) + js_to_str(&vm, r))
            return js_num(js_to_num(l) + js_to_num(r))
        if nd.op == "-": return js_num(js_to_num(l) - js_to_num(r))
        if nd.op == "*": return js_num(js_to_num(l) * js_to_num(r))
        if nd.op == "/":
            rv := js_to_num(r)
            return js_num(0.0 if rv == 0.0 else js_to_num(l) / rv)
        if nd.op == "%":
            ri := int(js_to_num(r))
            return js_num(0.0 if ri == 0 else float(int(js_to_num(l)) % ri))
        if nd.op == "===" or nd.op == "==":
            if l.kind == "str" and r.kind == "str": return js_bool(1 if l.str_val == r.str_val else 0)
            if l.kind == "num" and r.kind == "num": return js_bool(1 if l.num_val == r.num_val else 0)
            if l.kind == "bool" and r.kind == "bool": return js_bool(1 if l.ref_id == r.ref_id else 0)
            if (l.kind == "null" or l.kind == "undef") and (r.kind == "null" or r.kind == "undef"): return js_bool(1)
            return js_bool(1 if l.kind == r.kind and l.ref_id == r.ref_id and l.kind == "obj" else 0)
        if nd.op == "!==" or nd.op == "!=":
            eq := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
            // reuse == logic cleanly
            if l.kind == "str" and r.kind == "str": return js_bool(1 if l.str_val != r.str_val else 0)
            if l.kind == "num" and r.kind == "num": return js_bool(1 if l.num_val != r.num_val else 0)
            return js_bool(1 if l.kind != r.kind or l.ref_id != r.ref_id else 0)
        if nd.op == "<": return js_bool(1 if js_to_num(l) < js_to_num(r) else 0)
        if nd.op == ">": return js_bool(1 if js_to_num(l) > js_to_num(r) else 0)
        if nd.op == "<=": return js_bool(1 if js_to_num(l) <= js_to_num(r) else 0)
        if nd.op == ">=": return js_bool(1 if js_to_num(l) >= js_to_num(r) else 0)
        if nd.op == "&": return js_num(float(int(js_to_num(l)) & int(js_to_num(r))))
        if nd.op == "|": return js_num(float(int(js_to_num(l)) | int(js_to_num(r))))
        if nd.op == "^": return js_num(float(int(js_to_num(l)) ^ int(js_to_num(r))))
        if nd.op == "<<": return js_num(float(int(js_to_num(l)) << int(js_to_num(r))))
        if nd.op == ">>" or nd.op == ">>>": return js_num(float(int(js_to_num(l)) >> int(js_to_num(r))))
        if nd.op == "in":
            if r.kind == "obj":
                return js_bool(1 if js_obj_get(&vm, r, js_to_str(&vm, l)).kind != "undef" else 0)
            return js_bool(0)
        return js_undef()
    if k == "ASSIGN":
        rhs := _vm_eval_expr(&vm, ast_idx, nd.right, eid)
        lnd := vm.asts[(ast_idx)].nodes[(nd.left)]
        if lnd.kind == "IDENT":
            val := rhs
            if nd.op == "+=":
                cur_v := js_env_get(&vm, eid, lnd.op)
                val = js_str(js_to_str(&vm, cur_v) + js_to_str(&vm, rhs)) if (cur_v.kind == "str" or rhs.kind == "str") else js_num(js_to_num(cur_v) + js_to_num(rhs))
            elif nd.op == "-=":
                val = js_num(js_to_num(js_env_get(&vm, eid, lnd.op)) - js_to_num(rhs))
            js_env_set(&vm, eid, lnd.op, val)
            return val
        if lnd.kind == "MEMBER":
            obj := _vm_eval_expr(&vm, ast_idx, lnd.left, eid)
            js_obj_set(&vm, obj, lnd.op, rhs)
            return rhs
        if lnd.kind == "INDEX":
            obj := _vm_eval_expr(&vm, ast_idx, lnd.left, eid)
            idx := _vm_eval_expr(&vm, ast_idx, lnd.right, eid)
            if obj.kind == "arr":
                ii := int(js_to_num(idx))
                while list_size(vm.arrs[(obj.ref_id)].items) <= ii:
                    list_push(vm.arrs[(obj.ref_id)].items, js_undef())
                vm.arrs[(obj.ref_id)].items[(ii)] = rhs
            else:
                js_obj_set(&vm, obj, js_to_str(&vm, idx), rhs)
            return rhs
    return js_undef()

fn _vm_exec_stmt(&vm: JsVm, ast_idx: int, nid: int, eid: int):
    if nid < 0 or vm.steps > vm.max_steps or vm.ret_flag != 0 or vm.brk_flag != 0 or vm.cont_flag != 0 or vm.throw_flag != 0:
        return
    vm.steps = vm.steps + 1
    nd := vm.asts[(ast_idx)].nodes[(nid)]
    k := nd.kind
    if k == "EMPTY": return
    if k == "EXPR_STMT":
        _ := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        return
    if k == "BLOCK":
        i := 0
        while i < list_size(nd.items):
            _vm_exec_stmt(&vm, ast_idx, nd.items[(i)], eid)
            if vm.ret_flag != 0 or vm.brk_flag != 0 or vm.cont_flag != 0 or vm.throw_flag != 0: break
            i = i + 1
        return
    if k == "VAR":
        v := _vm_eval_expr(&vm, ast_idx, nd.left, eid) if nd.left >= 0 else js_undef()
        if list_size(nd.keys) > 0: js_env_def(&vm, eid, nd.keys[(0)], v)
        return
    if k == "VAR_DESTRUCT":
        rhs := _vm_eval_expr(&vm, ast_idx, nd.left, eid) if nd.left >= 0 else js_undef()
        i := 0
        while i < list_size(nd.keys):
            kn := nd.keys[(i)]
            if nd.op == "[" and rhs.kind == "arr":
                v := vm.arrs[(rhs.ref_id)].items[(i)] if i < list_size(vm.arrs[(rhs.ref_id)].items) else js_undef()
                js_env_def(&vm, eid, kn, v)
            else:
                js_env_def(&vm, eid, kn, js_obj_get(&vm, rhs, kn))
            i = i + 1
        return
    if k == "FN_DECL":
        fid := list_size(vm.fns)
        list_push(vm.fns, JsFn(name: nd.op, params: nd.keys, body_node: nd.body, ast_idx: ast_idx, env_id: eid, is_async: nd.flags))
        if nd.op != "": js_env_def(&vm, eid, nd.op, JsVal(kind: "fn", num_val: 0.0, str_val: nd.op, ref_id: fid))
        return
    if k == "CLASS_DECL":
        cls_obj := js_new_obj(&vm, -1)
        proto := js_new_obj(&vm, -1)
        if list_size(nd.keys) > 0:
            sup := js_env_get(&vm, eid, nd.keys[(0)])
            if sup.kind == "obj":
                sp := js_obj_get(&vm, sup, "prototype")
                if sp.kind == "obj": vm.objs[(proto.ref_id)].proto_id = sp.ref_id
        js_obj_set(&vm, cls_obj, "prototype", proto)
        i := 0
        while i < list_size(nd.items):
            mnd := vm.asts[(ast_idx)].nodes[(nd.items[(i)])]
            fid := list_size(vm.fns)
            list_push(vm.fns, JsFn(name: mnd.op, params: mnd.keys, body_node: mnd.body, ast_idx: ast_idx, env_id: eid, is_async: 0))
            fv := JsVal(kind: "fn", num_val: 0.0, str_val: mnd.op, ref_id: fid)
            if mnd.op == "constructor": js_obj_set(&vm, cls_obj, "constructor", fv)
            elif mnd.flags != 0: js_obj_set(&vm, cls_obj, mnd.op, fv)
            else: js_obj_set(&vm, proto, mnd.op, fv)
            i = i + 1
        js_env_def(&vm, eid, nd.op, cls_obj)
        return
    if k == "RETURN":
        vm.ret_val = _vm_eval_expr(&vm, ast_idx, nd.left, eid) if nd.left >= 0 else js_undef()
        vm.ret_flag = 1
        return
    if k == "BREAK":
        vm.brk_flag = 1
        return
    if k == "CONTINUE":
        vm.cont_flag = 1
        return
    if k == "THROW":
        vm.throw_val = _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        vm.throw_flag = 1
        return
    if k == "TRY":
        _vm_exec_stmt(&vm, ast_idx, nd.body, eid)
        if vm.throw_flag != 0 and nd.alt >= 0:
            vm.throw_flag = 0
            cenv := _vm_env_new(&vm, eid)
            if nd.op != "": js_env_def(&vm, cenv, nd.op, vm.throw_val)
            _vm_exec_stmt(&vm, ast_idx, nd.alt, cenv)
        if nd.right >= 0: _vm_exec_stmt(&vm, ast_idx, nd.right, eid)
        return
    if k == "SWITCH":
        dv := js_to_str(&vm, _vm_eval_expr(&vm, ast_idx, nd.cond, eid))
        matched := 0
        i := 0
        while i < list_size(nd.items):
            cnd := vm.asts[(ast_idx)].nodes[(nd.items[(i)])]
            if matched == 0:
                if cnd.op == "default":
                    matched = 1
                elif cnd.cond >= 0 and js_to_str(&vm, _vm_eval_expr(&vm, ast_idx, cnd.cond, eid)) == dv:
                    matched = 1
            if matched != 0:
                _vm_exec_stmt(&vm, ast_idx, cnd.body, eid)
                if vm.brk_flag != 0:
                    vm.brk_flag = 0
                    break
                if vm.ret_flag != 0 or vm.throw_flag != 0: break
            i = i + 1
        return
    if k == "IF":
        if js_is_truthy(_vm_eval_expr(&vm, ast_idx, nd.cond, eid)) != 0:
            _vm_exec_stmt(&vm, ast_idx, nd.body, eid)
        elif nd.alt >= 0:
            _vm_exec_stmt(&vm, ast_idx, nd.alt, eid)
        return
    if k == "WHILE":
        while vm.steps < vm.max_steps and js_is_truthy(_vm_eval_expr(&vm, ast_idx, nd.cond, eid)) != 0:
            _vm_exec_stmt(&vm, ast_idx, nd.body, eid)
            if vm.brk_flag != 0:
                vm.brk_flag = 0
                break
            if vm.cont_flag != 0: vm.cont_flag = 0
            if vm.ret_flag != 0 or vm.throw_flag != 0: break
        return
    if k == "DO_WHILE":
        while vm.steps < vm.max_steps:
            _vm_exec_stmt(&vm, ast_idx, nd.body, eid)
            if vm.brk_flag != 0:
                vm.brk_flag = 0
                break
            if vm.cont_flag != 0: vm.cont_flag = 0
            if vm.ret_flag != 0 or vm.throw_flag != 0: break
            if js_is_truthy(_vm_eval_expr(&vm, ast_idx, nd.cond, eid)) == 0: break
        return
    if k == "FOR_IN":
        it_v := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        if it_v.kind == "obj":
            ks := vm.objs[(it_v.ref_id)].keys
            i := 0
            while i < list_size(ks) and vm.steps < vm.max_steps:
                fenv := _vm_env_new(&vm, eid)
                js_env_def(&vm, fenv, nd.op, js_str(ks[(i)]))
                _vm_exec_stmt(&vm, ast_idx, nd.body, fenv)
                if vm.brk_flag != 0:
                    vm.brk_flag = 0
                    break
                if vm.cont_flag != 0: vm.cont_flag = 0
                if vm.ret_flag != 0 or vm.throw_flag != 0: break
                i = i + 1
        return
    if k == "FOR":
        fenv := _vm_env_new(&vm, eid)
        if nd.left >= 0: _vm_exec_stmt(&vm, ast_idx, nd.left, fenv)
        while vm.steps < vm.max_steps:
            if nd.cond >= 0 and js_is_truthy(_vm_eval_expr(&vm, ast_idx, nd.cond, fenv)) == 0: break
            _vm_exec_stmt(&vm, ast_idx, nd.body, fenv)
            if vm.brk_flag != 0:
                vm.brk_flag = 0
                break
            if vm.cont_flag != 0: vm.cont_flag = 0
            if vm.ret_flag != 0 or vm.throw_flag != 0: break
            if nd.right >= 0: _ := _vm_eval_expr(&vm, ast_idx, nd.right, fenv)
        return
    if k == "FOR_OF":
        it_v := _vm_eval_expr(&vm, ast_idx, nd.left, eid)
        if it_v.kind == "arr":
            cnt := list_size(vm.arrs[(it_v.ref_id)].items)
            i := 0
            while i < cnt and vm.steps < vm.max_steps:
                fenv := _vm_env_new(&vm, eid)
                js_env_def(&vm, fenv, nd.op, vm.arrs[(it_v.ref_id)].items[(i)])
                _vm_exec_stmt(&vm, ast_idx, nd.body, fenv)
                if vm.brk_flag != 0:
                    vm.brk_flag = 0
                    break
                if vm.cont_flag != 0: vm.cont_flag = 0
                if vm.ret_flag != 0 or vm.throw_flag != 0: break
                i = i + 1
        return

fn js_eval(&vm: JsVm, code: string) -> JsVal:
    ast := js_parse(code)
    aidx := list_size(vm.asts)
    list_push(vm.asts, ast)
    if list_size(vm.asts[(aidx)].nodes) == 0: return js_undef()
    prog := vm.asts[(aidx)].nodes[(0)]
    last_v := js_undef()
    i := 0
    while i < list_size(prog.items):
        st_id := prog.items[(i)]
        st := vm.asts[(aidx)].nodes[(st_id)]
        if st.kind == "EXPR_STMT":
            last_v = _vm_eval_expr(&vm, aidx, st.left, vm.global_env)
        else:
            _vm_exec_stmt(&vm, aidx, st_id, vm.global_env)
        if vm.ret_flag != 0 or vm.throw_flag != 0: break
        i = i + 1
    // Drain microtask queue
    mi := 0
    while mi < list_size(vm.microtasks) and vm.steps < vm.max_steps:
        fid := vm.microtasks[(mi)]
        _ := js_call(&vm, JsVal(kind: "fn", num_val: 0.0, str_val: "", ref_id: fid), js_undef(), vector[JsVal]())
        mi = mi + 1
    vm.microtasks = vector[int]()
    return last_v
