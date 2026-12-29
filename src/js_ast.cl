// ES6+ JavaScript Flat-Arena AST Parser (100% Pure Cluster)
import std.sysutil
import js_lexer

model JsNode:
    id: int
    kind: string
    op: string
    left: int
    right: int
    cond: int
    body: int
    alt: int
    items: vector[int]
    keys: vector[string]
    flags: int

model JsAst:
    nodes: vector[JsNode]
    toks: vector[JsTok]
    pos: int

fn _ast_new(&a: JsAst, kind: string, op: string) -> int:
    nid := list_size(a.nodes)
    list_push(a.nodes, JsNode(
        id: nid, kind: kind, op: op, left: -1, right: -1, cond: -1, body: -1, alt: -1,
        items: vector[int](), keys: vector[string](), flags: 0
    ))
    return nid

fn _ast_cur(&a: JsAst) -> JsTok:
    if a.pos >= list_size(a.toks): return JsTok(kind: "EOF", val: "")
    return a.toks[(a.pos)]

fn _ast_peek(&a: JsAst, off: int) -> JsTok:
    idx := a.pos + off
    if idx < 0 or idx >= list_size(a.toks): return JsTok(kind: "EOF", val: "")
    return a.toks[(idx)]

fn _ast_next(&a: JsAst) -> JsTok:
    t := _ast_cur(&a)
    if a.pos < list_size(a.toks): a.pos = a.pos + 1
    return t

fn _ast_match(&a: JsAst, v: string) -> int:
    t := _ast_cur(&a)
    if t.val == v and t.kind != "EOF":
        a.pos = a.pos + 1
        return 1
    return 0

fn _ast_semi(&a: JsAst):
    _ := _ast_match(&a, ";")

// Forward declarations via mutual recursion
fn js_parse_expr(&a: JsAst) -> int:
    return _ast_assign(&a)

fn js_parse_stmt(&a: JsAst) -> int:
    t := _ast_cur(&a)
    if t.kind == "EOF": return _ast_new(&a, "EMPTY", "")
    if t.val == ";":
        _ := _ast_next(&a)
        return _ast_new(&a, "EMPTY", "")
    if t.val == "{": return _ast_block(&a)
    if t.val == "let" or t.val == "const" or t.val == "var": return _ast_var(&a, 1)
    if t.val == "function": return _ast_fn(&a, 1, 0)
    if t.val == "async" and _ast_peek(&a, 1).val == "function":
        _ := _ast_next(&a)
        return _ast_fn(&a, 1, 1)
    if t.val == "class": return _ast_class(&a)
    if t.val == "return":
        _ := _ast_next(&a)
        nd := _ast_new(&a, "RETURN", "")
        if _ast_cur(&a).val != ";" and _ast_cur(&a).val != "}" and _ast_cur(&a).kind != "EOF":
            nd_v := js_parse_expr(&a)
            a.nodes[(nd)].left = nd_v
        _ast_semi(&a)
        return nd
    if t.val == "break":
        _ := _ast_next(&a)
        _ast_semi(&a)
        return _ast_new(&a, "BREAK", "")
    if t.val == "continue":
        _ := _ast_next(&a)
        _ast_semi(&a)
        return _ast_new(&a, "CONTINUE", "")
    if t.val == "throw":
        _ := _ast_next(&a)
        nd := _ast_new(&a, "THROW", "")
        v := js_parse_expr(&a)
        a.nodes[(nd)].left = v
        _ast_semi(&a)
        return nd
    if t.val == "if": return _ast_if(&a)
    if t.val == "while": return _ast_while(&a)
    if t.val == "do": return _ast_do_while(&a)
    if t.val == "for": return _ast_for(&a)
    if t.val == "try": return _ast_try(&a)
    if t.val == "switch": return _ast_switch(&a)
    ex := js_parse_expr(&a)
    _ast_semi(&a)
    nd := _ast_new(&a, "EXPR_STMT", "")
    a.nodes[(nd)].left = ex
    return nd

fn _ast_block(&a: JsAst) -> int:
    _ := _ast_match(&a, "{")
    blk := _ast_new(&a, "BLOCK", "")
    while _ast_cur(&a).val != "}" and _ast_cur(&a).kind != "EOF":
        st := js_parse_stmt(&a)
        list_push(a.nodes[(blk)].items, st)
    _ := _ast_match(&a, "}")
    return blk

fn _ast_var(&a: JsAst, eat_semi: int) -> int:
    kw := _ast_next(&a).val
    blk := _ast_new(&a, "BLOCK", "")
    while true:
        nm_tok := _ast_next(&a)
        if nm_tok.val == "[" or nm_tok.val == "{":
            // Destructuring pattern: collect names until ] or }
            close_ch := "]" if nm_tok.val == "[" else "}"
            pnames := vector[string]()
            while _ast_cur(&a).val != close_ch and _ast_cur(&a).kind != "EOF":
                pt := _ast_next(&a)
                if pt.kind == "ID": list_push(pnames, pt.val)
            _ := _ast_match(&a, close_ch)
            rhs := -1
            if _ast_match(&a, "=") != 0: rhs = js_parse_expr(&a)
            vd := _ast_new(&a, "VAR_DESTRUCT", nm_tok.val)
            a.nodes[(vd)].keys = pnames
            a.nodes[(vd)].left = rhs
            list_push(a.nodes[(blk)].items, vd)
        else:
            vd := _ast_new(&a, "VAR", kw)
            list_push(a.nodes[(vd)].keys, nm_tok.val)
            if _ast_match(&a, "=") != 0:
                init := _ast_assign(&a)
                a.nodes[(vd)].left = init
            list_push(a.nodes[(blk)].items, vd)
        if _ast_match(&a, ",") == 0: break
    if eat_semi != 0: _ast_semi(&a)
    if list_size(a.nodes[(blk)].items) == 1: return a.nodes[(blk)].items[(0)]
    return blk

fn _ast_fn(&a: JsAst, is_decl: int, is_async: int) -> int:
    _ := _ast_match(&a, "function")
    nm := ""
    if _ast_cur(&a).kind == "ID": nm = _ast_next(&a).val
    _ := _ast_match(&a, "(")
    params := vector[string]()
    while _ast_cur(&a).val != ")" and _ast_cur(&a).kind != "EOF":
        if _ast_match(&a, "...") != 0:
            if _ast_cur(&a).kind == "ID":
                list_push(params, "..." + _ast_next(&a).val)
        elif _ast_cur(&a).kind == "ID":
            list_push(params, _ast_next(&a).val)
        elif _ast_cur(&a).val == "{" or _ast_cur(&a).val == "[":
            cch := "}" if _ast_cur(&a).val == "{" else "]"
            _ := _ast_next(&a)
            while _ast_cur(&a).val != cch and _ast_cur(&a).kind != "EOF": _ := _ast_next(&a)
            _ := _ast_match(&a, cch)
            list_push(params, "_arg" + str(list_size(params)))
        if _ast_match(&a, "=") != 0:
            _ := _ast_assign(&a) // skip default expr parse for now
        _ := _ast_match(&a, ",")
    _ := _ast_match(&a, ")")
    bd := _ast_block(&a)
    nd := _ast_new(&a, "FN_DECL" if is_decl != 0 else "FN_EXPR", nm)
    a.nodes[(nd)].keys = params
    a.nodes[(nd)].body = bd
    a.nodes[(nd)].flags = is_async
    return nd

fn _ast_class(&a: JsAst) -> int:
    _ := _ast_match(&a, "class")
    nm := _ast_next(&a).val
    sup := ""
    if _ast_match(&a, "extends") != 0:
        sup = _ast_next(&a).val
    _ := _ast_match(&a, "{")
    cls := _ast_new(&a, "CLASS_DECL", nm)
    if sup != "": a.nodes[(cls)].keys = [sup]
    while _ast_cur(&a).val != "}" and _ast_cur(&a).kind != "EOF":
        is_st := _ast_match(&a, "static")
        mn := _ast_next(&a).val
        _ := _ast_match(&a, "(")
        params := vector[string]()
        while _ast_cur(&a).val != ")" and _ast_cur(&a).kind != "EOF":
            if _ast_cur(&a).kind == "ID": list_push(params, _ast_next(&a).val)
            _ := _ast_match(&a, ",")
        _ := _ast_match(&a, ")")
        bd := _ast_block(&a)
        mnd := _ast_new(&a, "FN_EXPR", mn)
        a.nodes[(mnd)].keys = params
        a.nodes[(mnd)].body = bd
        a.nodes[(mnd)].flags = is_st
        list_push(a.nodes[(cls)].items, mnd)
    _ := _ast_match(&a, "}")
    return cls

fn _ast_if(&a: JsAst) -> int:
    _ := _ast_match(&a, "if")
    _ := _ast_match(&a, "(")
    c := js_parse_expr(&a)
    _ := _ast_match(&a, ")")
    b := js_parse_stmt(&a)
    alt := -1
    if _ast_match(&a, "else") != 0: alt = js_parse_stmt(&a)
    nd := _ast_new(&a, "IF", "")
    a.nodes[(nd)].cond = c
    a.nodes[(nd)].body = b
    a.nodes[(nd)].alt = alt
    return nd

fn _ast_while(&a: JsAst) -> int:
    _ := _ast_match(&a, "while")
    _ := _ast_match(&a, "(")
    c := js_parse_expr(&a)
    _ := _ast_match(&a, ")")
    b := js_parse_stmt(&a)
    nd := _ast_new(&a, "WHILE", "")
    a.nodes[(nd)].cond = c
    a.nodes[(nd)].body = b
    return nd

fn _ast_do_while(&a: JsAst) -> int:
    _ := _ast_match(&a, "do")
    b := js_parse_stmt(&a)
    _ := _ast_match(&a, "while")
    _ := _ast_match(&a, "(")
    c := js_parse_expr(&a)
    _ := _ast_match(&a, ")")
    _ast_semi(&a)
    nd := _ast_new(&a, "DO_WHILE", "")
    a.nodes[(nd)].cond = c
    a.nodes[(nd)].body = b
    return nd

fn _ast_for(&a: JsAst) -> int:
    _ := _ast_match(&a, "for")
    _ := _ast_match(&a, "(")
    // Check for (let/const/var x of/in expr)
    if (_ast_cur(&a).val == "let" or _ast_cur(&a).val == "const" or _ast_cur(&a).val == "var") and (_ast_peek(&a, 2).val == "of" or _ast_peek(&a, 2).val == "in"):
        _ := _ast_next(&a)
        vname := _ast_next(&a).val
        kind_kw := _ast_next(&a).val
        iter_e := js_parse_expr(&a)
        _ := _ast_match(&a, ")")
        b := js_parse_stmt(&a)
        nd := _ast_new(&a, "FOR_OF" if kind_kw == "of" else "FOR_IN", vname)
        a.nodes[(nd)].left = iter_e
        a.nodes[(nd)].body = b
        return nd
    init := -1
    if _ast_cur(&a).val != ";":
        if _ast_cur(&a).val == "let" or _ast_cur(&a).val == "const" or _ast_cur(&a).val == "var":
            init = _ast_var(&a, 0)
        else:
            init = js_parse_expr(&a)
    _ := _ast_match(&a, ";")
    c := -1
    if _ast_cur(&a).val != ";": c = js_parse_expr(&a)
    _ := _ast_match(&a, ";")
    step := -1
    if _ast_cur(&a).val != ")": step = js_parse_expr(&a)
    _ := _ast_match(&a, ")")
    b := js_parse_stmt(&a)
    nd := _ast_new(&a, "FOR", "")
    a.nodes[(nd)].left = init
    a.nodes[(nd)].cond = c
    a.nodes[(nd)].right = step
    a.nodes[(nd)].body = b
    return nd

fn _ast_try(&a: JsAst) -> int:
    _ := _ast_match(&a, "try")
    tb := _ast_block(&a)
    cb := -1
    cname := ""
    if _ast_match(&a, "catch") != 0:
        if _ast_match(&a, "(") != 0:
            cname = _ast_next(&a).val
            _ := _ast_match(&a, ")")
        cb = _ast_block(&a)
    fb := -1
    if _ast_match(&a, "finally") != 0: fb = _ast_block(&a)
    nd := _ast_new(&a, "TRY", cname)
    a.nodes[(nd)].body = tb
    a.nodes[(nd)].alt = cb
    a.nodes[(nd)].right = fb
    return nd

fn _ast_switch(&a: JsAst) -> int:
    _ := _ast_match(&a, "switch")
    _ := _ast_match(&a, "(")
    disc := js_parse_expr(&a)
    _ := _ast_match(&a, ")")
    _ := _ast_match(&a, "{")
    sw := _ast_new(&a, "SWITCH", "")
    a.nodes[(sw)].cond = disc
    while _ast_cur(&a).val != "}" and _ast_cur(&a).kind != "EOF":
        is_def := 0
        ce := -1
        if _ast_match(&a, "case") != 0:
            ce = js_parse_expr(&a)
        elif _ast_match(&a, "default") != 0:
            is_def = 1
        _ := _ast_match(&a, ":")
        blk := _ast_new(&a, "BLOCK", "")
        while _ast_cur(&a).val != "case" and _ast_cur(&a).val != "default" and _ast_cur(&a).val != "}" and _ast_cur(&a).kind != "EOF":
            list_push(a.nodes[(blk)].items, js_parse_stmt(&a))
        cnd := _ast_new(&a, "CASE", "default" if is_def != 0 else "")
        a.nodes[(cnd)].cond = ce
        a.nodes[(cnd)].body = blk
        list_push(a.nodes[(sw)].items, cnd)
    _ := _ast_match(&a, "}")
    return sw

fn _ast_assign(&a: JsAst) -> int:
    // Arrow function: id => ...
    if _ast_cur(&a).kind == "ID" and _ast_peek(&a, 1).val == "=>":
        pname := _ast_next(&a).val
        _ := _ast_next(&a)
        nd := _ast_new(&a, "ARROW", "")
        a.nodes[(nd)].keys = [pname]
        if _ast_cur(&a).val == "{":
            a.nodes[(nd)].body = _ast_block(&a)
        else:
            ex := _ast_assign(&a)
            ret := _ast_new(&a, "RETURN", "")
            a.nodes[(ret)].left = ex
            a.nodes[(nd)].body = ret
        return nd
    lhs := _ast_ternary(&a)
    op := _ast_cur(&a).val
    if op == "=" or op == "+=" or op == "-=" or op == "*=" or op == "/=":
        _ := _ast_next(&a)
        rhs := _ast_assign(&a)
        nd := _ast_new(&a, "ASSIGN", op)
        a.nodes[(nd)].left = lhs
        a.nodes[(nd)].right = rhs
        return nd
    return lhs

fn _ast_ternary(&a: JsAst) -> int:
    c := _ast_logic_or(&a)
    if _ast_match(&a, "?") != 0:
        t := _ast_assign(&a)
        _ := _ast_match(&a, ":")
        f := _ast_assign(&a)
        nd := _ast_new(&a, "TERNARY", "")
        a.nodes[(nd)].cond = c
        a.nodes[(nd)].left = t
        a.nodes[(nd)].right = f
        return nd
    return c

fn _ast_bin_left(&a: JsAst, next_fn_id: int, ops: vector[string]) -> int:
    return _ast_logic_and(&a) // placeholder, concrete levels below

fn _ast_logic_or(&a: JsAst) -> int:
    l := _ast_logic_and(&a)
    while _ast_cur(&a).val == "||" or _ast_cur(&a).val == "??":
        op := _ast_next(&a).val
        r := _ast_logic_and(&a)
        nd := _ast_new(&a, "BINARY", op)
        a.nodes[(nd)].left = l
        a.nodes[(nd)].right = r
        l = nd
    return l

fn _ast_logic_and(&a: JsAst) -> int:
    l := _ast_bit_or(&a)
    while _ast_cur(&a).val == "&&":
        op := _ast_next(&a).val
        r := _ast_bit_or(&a)
        nd := _ast_new(&a, "BINARY", op)
        a.nodes[(nd)].left = l
        a.nodes[(nd)].right = r
        l = nd
    return l

fn _ast_bit_or(&a: JsAst) -> int:
    l := _ast_bit_xor(&a)
    while _ast_cur(&a).val == "|":
        op := _ast_next(&a).val
        r := _ast_bit_xor(&a)
        nd := _ast_new(&a, "BINARY", op)
        a.nodes[(nd)].left = l
        a.nodes[(nd)].right = r
        l = nd
    return l

fn _ast_bit_xor(&a: JsAst) -> int:
    l := _ast_bit_and(&a)
    while _ast_cur(&a).val == "^":
        op := _ast_next(&a).val
        r := _ast_bit_and(&a)
        nd := _ast_new(&a, "BINARY", op)
        a.nodes[(nd)].left = l
        a.nodes[(nd)].right = r
        l = nd
    return l

fn _ast_bit_and(&a: JsAst) -> int:
    l := _ast_eq(&a)
    while _ast_cur(&a).val == "&":
        op := _ast_next(&a).val
        r := _ast_eq(&a)
        nd := _ast_new(&a, "BINARY", op)
        a.nodes[(nd)].left = l
        a.nodes[(nd)].right = r
        l = nd
    return l

fn _ast_eq(&a: JsAst) -> int:
    l := _ast_rel(&a)
    while _ast_cur(&a).val == "===" or _ast_cur(&a).val == "!==" or _ast_cur(&a).val == "==" or _ast_cur(&a).val == "!=":
        op := _ast_next(&a).val
        r := _ast_rel(&a)
        nd := _ast_new(&a, "BINARY", op)
        a.nodes[(nd)].left = l
        a.nodes[(nd)].right = r
        l = nd
    return l

fn _ast_rel(&a: JsAst) -> int:
    l := _ast_shift(&a)
    while _ast_cur(&a).val == "<" or _ast_cur(&a).val == ">" or _ast_cur(&a).val == "<=" or _ast_cur(&a).val == ">=" or _ast_cur(&a).val == "instanceof" or _ast_cur(&a).val == "in":
        op := _ast_next(&a).val
        r := _ast_shift(&a)
        nd := _ast_new(&a, "BINARY", op)
        a.nodes[(nd)].left = l
        a.nodes[(nd)].right = r
        l = nd
    return l

fn _ast_shift(&a: JsAst) -> int:
    l := _ast_add(&a)
    while _ast_cur(&a).val == "<<" or _ast_cur(&a).val == ">>" or _ast_cur(&a).val == ">>>":
        op := _ast_next(&a).val
        r := _ast_add(&a)
        nd := _ast_new(&a, "BINARY", op)
        a.nodes[(nd)].left = l
        a.nodes[(nd)].right = r
        l = nd
    return l

fn _ast_add(&a: JsAst) -> int:
    l := _ast_mul(&a)
    while _ast_cur(&a).val == "+" or _ast_cur(&a).val == "-":
        op := _ast_next(&a).val
        r := _ast_mul(&a)
        nd := _ast_new(&a, "BINARY", op)
        a.nodes[(nd)].left = l
        a.nodes[(nd)].right = r
        l = nd
    return l

fn _ast_mul(&a: JsAst) -> int:
    l := _ast_unary(&a)
    while _ast_cur(&a).val == "*" or _ast_cur(&a).val == "/" or _ast_cur(&a).val == "%" or _ast_cur(&a).val == "**":
        op := _ast_next(&a).val
        r := _ast_unary(&a)
        nd := _ast_new(&a, "BINARY", op)
        a.nodes[(nd)].left = l
        a.nodes[(nd)].right = r
        l = nd
    return l

fn _ast_unary(&a: JsAst) -> int:
    ck := _ast_cur(&a).kind
    v := _ast_cur(&a).val
    if ck != "STR" and ck != "TMPL" and ck != "REGEX":
        if v == "!" or v == "-" or v == "+" or v == "~" or v == "typeof" or v == "await" or v == "delete":
            _ := _ast_next(&a)
            r := _ast_unary(&a)
            nd := _ast_new(&a, "AWAIT" if v == "await" else "UNARY", v)
            a.nodes[(nd)].left = r
            return nd
        if v == "++" or v == "--":
            _ := _ast_next(&a)
            r := _ast_unary(&a)
            nd := _ast_new(&a, "UPDATE", v)
            a.nodes[(nd)].left = r
            return nd
    return _ast_postfix(&a)

fn _ast_postfix(&a: JsAst) -> int:
    expr := -1
    if _ast_cur(&a).val == "new":
        _ := _ast_next(&a)
        callee := _ast_primary(&a)
        while _ast_cur(&a).val == "." or _ast_cur(&a).val == "?.":
            nv := _ast_next(&a).val
            prop := _ast_next(&a).val
            mnd := _ast_new(&a, "MEMBER", prop)
            a.nodes[(mnd)].left = callee
            if nv == "?.": a.nodes[(mnd)].flags = 1
            callee = mnd
        nnd := _ast_new(&a, "NEW", "")
        a.nodes[(nnd)].left = callee
        if _ast_cur(&a).val == "(":
            _ := _ast_next(&a)
            while _ast_cur(&a).val != ")" and _ast_cur(&a).kind != "EOF":
                if _ast_match(&a, "...") != 0:
                    sp := js_parse_expr(&a)
                    a.nodes[(sp)].flags = a.nodes[(sp)].flags | 4
                    list_push(a.nodes[(nnd)].items, sp)
                else:
                    list_push(a.nodes[(nnd)].items, _ast_assign(&a))
                _ := _ast_match(&a, ",")
            _ := _ast_match(&a, ")")
        expr = nnd
    else:
        expr = _ast_primary(&a)
    while true:
        v := _ast_cur(&a).val
        if v == "." or v == "?.":
            _ := _ast_next(&a)
            prop := _ast_next(&a).val
            nd := _ast_new(&a, "MEMBER", prop)
            a.nodes[(nd)].left = expr
            if v == "?.": a.nodes[(nd)].flags = 1
            expr = nd
        elif v == "[":
            _ := _ast_next(&a)
            idx := js_parse_expr(&a)
            _ := _ast_match(&a, "]")
            nd := _ast_new(&a, "INDEX", "")
            a.nodes[(nd)].left = expr
            a.nodes[(nd)].right = idx
            expr = nd
        elif v == "(":
            _ := _ast_next(&a)
            nd := _ast_new(&a, "CALL", "")
            a.nodes[(nd)].left = expr
            while _ast_cur(&a).val != ")" and _ast_cur(&a).kind != "EOF":
                if _ast_match(&a, "...") != 0:
                    sp := js_parse_expr(&a)
                    a.nodes[(sp)].flags = a.nodes[(sp)].flags | 4
                    list_push(a.nodes[(nd)].items, sp)
                else:
                    list_push(a.nodes[(nd)].items, _ast_assign(&a))
                _ := _ast_match(&a, ",")
            _ := _ast_match(&a, ")")
            expr = nd
        elif v == "++" or v == "--":
            _ := _ast_next(&a)
            nd := _ast_new(&a, "UPDATE", v)
            a.nodes[(nd)].left = expr
            a.nodes[(nd)].flags = 2
            expr = nd
        else:
            break
    return expr

fn _ast_is_arrow_parens(&a: JsAst) -> int:
    // Look ahead past (...) to see if => follows
    k := 1
    depth := 1
    while a.pos + k < list_size(a.toks) and depth > 0:
        tk := a.toks[(a.pos + k)].val
        if tk == "(": depth = depth + 1
        elif tk == ")": depth = depth - 1
        k = k + 1
    if a.pos + k < list_size(a.toks) and a.toks[(a.pos + k)].val == "=>": return 1
    return 0

fn _ast_primary(&a: JsAst) -> int:
    t := _ast_cur(&a)
    if t.kind == "NUM":
        _ := _ast_next(&a)
        return _ast_new(&a, "LIT_NUM", t.val)
    if t.kind == "STR":
        _ := _ast_next(&a)
        return _ast_new(&a, "LIT_STR", t.val)
    if t.kind == "TMPL":
        _ := _ast_next(&a)
        return _ast_new(&a, "LIT_TMPL", t.val)
    if t.kind == "REGEX":
        _ := _ast_next(&a)
        return _ast_new(&a, "LIT_REGEX", t.val)
    if t.val == "true" or t.val == "false":
        _ := _ast_next(&a)
        return _ast_new(&a, "LIT_BOOL", t.val)
    if t.val == "null":
        _ := _ast_next(&a)
        return _ast_new(&a, "LIT_NULL", "")
    if t.val == "undefined":
        _ := _ast_next(&a)
        return _ast_new(&a, "LIT_UNDEF", "")
    if t.val == "this":
        _ := _ast_next(&a)
        return _ast_new(&a, "THIS", "")
    if t.val == "function":
        return _ast_fn(&a, 0, 0)
    if t.val == "async" and _ast_peek(&a, 1).val == "function":
        _ := _ast_next(&a)
        return _ast_fn(&a, 0, 1)
    if t.val == "(":
        if _ast_is_arrow_parens(&a) != 0:
            _ := _ast_next(&a)
            params := vector[string]()
            while _ast_cur(&a).val != ")" and _ast_cur(&a).kind != "EOF":
                if _ast_match(&a, "...") != 0 and _ast_cur(&a).kind == "ID":
                    list_push(params, "..." + _ast_next(&a).val)
                elif _ast_cur(&a).kind == "ID":
                    list_push(params, _ast_next(&a).val)
                _ := _ast_match(&a, ",")
            _ := _ast_match(&a, ")")
            _ := _ast_match(&a, "=>")
            nd := _ast_new(&a, "ARROW", "")
            a.nodes[(nd)].keys = params
            if _ast_cur(&a).val == "{":
                a.nodes[(nd)].body = _ast_block(&a)
            else:
                ex := _ast_assign(&a)
                ret := _ast_new(&a, "RETURN", "")
                a.nodes[(ret)].left = ex
                a.nodes[(nd)].body = ret
            return nd
        _ := _ast_next(&a)
        ex := js_parse_expr(&a)
        _ := _ast_match(&a, ")")
        return ex
    if t.val == "[":
        _ := _ast_next(&a)
        nd := _ast_new(&a, "ARRAY", "")
        while _ast_cur(&a).val != "]" and _ast_cur(&a).kind != "EOF":
            if _ast_match(&a, "...") != 0:
                sp := _ast_assign(&a)
                a.nodes[(sp)].flags = a.nodes[(sp)].flags | 4
                list_push(a.nodes[(nd)].items, sp)
            else:
                list_push(a.nodes[(nd)].items, _ast_assign(&a))
            _ := _ast_match(&a, ",")
        _ := _ast_match(&a, "]")
        return nd
    if t.val == "{":
        _ := _ast_next(&a)
        nd := _ast_new(&a, "OBJECT", "")
        while _ast_cur(&a).val != "}" and _ast_cur(&a).kind != "EOF":
            kt := _ast_next(&a)
            kname := kt.val
            if _ast_match(&a, ":") != 0:
                val_e := _ast_assign(&a)
                list_push(a.nodes[(nd)].keys, kname)
                list_push(a.nodes[(nd)].items, val_e)
            elif _ast_cur(&a).val == "(":
                _ := _ast_match(&a, "(")
                params := vector[string]()
                while _ast_cur(&a).val != ")" and _ast_cur(&a).kind != "EOF":
                    if _ast_cur(&a).kind == "ID": list_push(params, _ast_next(&a).val)
                    _ := _ast_match(&a, ",")
                _ := _ast_match(&a, ")")
                bd := _ast_block(&a)
                fnd := _ast_new(&a, "FN_EXPR", kname)
                a.nodes[(fnd)].keys = params
                a.nodes[(fnd)].body = bd
                list_push(a.nodes[(nd)].keys, kname)
                list_push(a.nodes[(nd)].items, fnd)
            else:
                // Shorthand { x }
                list_push(a.nodes[(nd)].keys, kname)
                list_push(a.nodes[(nd)].items, _ast_new(&a, "IDENT", kname))
            _ := _ast_match(&a, ",")
        _ := _ast_match(&a, "}")
        return nd
    if t.kind == "ID" or t.kind == "KW":
        _ := _ast_next(&a)
        return _ast_new(&a, "IDENT", t.val)
    _ := _ast_next(&a)
    return _ast_new(&a, "LIT_UNDEF", "")

fn js_parse(src: string) -> JsAst:
    toks := js_lex(src)
    a := JsAst(nodes: vector[JsNode](), toks: toks, pos: 0)
    prog := _ast_new(&a, "BLOCK", "")
    while _ast_cur(&a).kind != "EOF":
        st := js_parse_stmt(&a)
        list_push(a.nodes[(prog)].items, st)
    return a
