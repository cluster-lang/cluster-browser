// ES6+ JavaScript Lexer (100% Pure Cluster)
import std.sysutil

model JsTok:
    kind: string    // "EOF", "NUM", "STR", "TMPL", "ID", "KW", "OP", "PUNC"
    val: string

fn _js_is_ws(b: int) -> int:
    if b == 32 or b == 9 or b == 10 or b == 13: return 1
    return 0

fn _js_is_digit(b: int) -> int:
    if b >= 48 and b <= 57: return 1
    return 0

fn _js_is_id_start(b: int) -> int:
    if (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b == 95 or b == 36: return 1
    return 0

fn _js_is_id_cont(b: int) -> int:
    if _js_is_id_start(b) != 0 or _js_is_digit(b) != 0: return 1
    return 0

fn _js_is_kw(s: string) -> int:
    if s == "let" or s == "const" or s == "var" or s == "function" or s == "return" or s == "if" or s == "else" or s == "while" or s == "do" or s == "for" or s == "of" or s == "in" or s == "break" or s == "continue" or s == "true" or s == "false" or s == "null" or s == "undefined" or s == "new" or s == "this" or s == "class" or s == "extends" or s == "super" or s == "try" or s == "catch" or s == "finally" or s == "throw" or s == "typeof" or s == "instanceof" or s == "async" or s == "await" or s == "switch" or s == "case" or s == "default" or s == "delete":
        return 1
    return 0

fn _js_unescape_char(b: int) -> string:
    if b == 110: return "\n"
    if b == 114: return "\r"
    if b == 116: return "\t"
    if b == 92: return "\\"
    if b == 34: return "\""
    if b == 39: return "'"
    if b == 96: return "`"
    cb := mem_alloc(2)
    ptr_write_u8(cb, b & 255)
    ptr_write_u8(ptr_add(cb, 1), 0)
    res := str_from_parts(cb, 1)
    mem_free(cb)
    return res

fn js_lex(src: string) -> vector[JsTok]:
    toks := vector[JsTok]()
    n := string_length(src)
    i := 0
    while i < n:
        b := byte_at(src, i)
        if _js_is_ws(b) != 0:
            i = i + 1
            continue
        // Comments
        if b == 47 and i + 1 < n:
            b2 := byte_at(src, i + 1)
            if b2 == 47:
                i = i + 2
                while i < n and byte_at(src, i) != 10: i = i + 1
                continue
            if b2 == 42:
                i = i + 2
                while i + 1 < n and not (byte_at(src, i) == 42 and byte_at(src, i + 1) == 47):
                    i = i + 1
                i = i + 2
                continue
        // Regex literal /pattern/flags when / cannot be division
        if b == 47 and i + 1 < n and byte_at(src, i + 1) != 47 and byte_at(src, i + 1) != 42:
            can_re := 0
            if list_size(toks) == 0: can_re = 1
            else:
                pt := toks[(list_size(toks) - 1)]
                if pt.kind == "OP" or pt.val == "(" or pt.val == "[" or pt.val == "{" or pt.val == "," or pt.val == ";" or pt.val == ":" or pt.val == "return":
                    can_re = 1
            if can_re != 0:
                i = i + 1
                pat := ""
                while i < n and byte_at(src, i) != 47:
                    if byte_at(src, i) == 92 and i + 1 < n:
                        pat = pat + substring(src, i, 2)
                        i = i + 2
                    else:
                        pat = pat + substring(src, i, 1)
                        i = i + 1
                if i < n: i = i + 1
                fl := ""
                while i < n and _js_is_id_start(byte_at(src, i)) != 0:
                    fl = fl + substring(src, i, 1)
                    i = i + 1
                list_push(toks, JsTok(kind: "REGEX", val: pat + "\n" + fl))
                continue
        // Numbers
        if _js_is_digit(b) != 0 or (b == 46 and i + 1 < n and _js_is_digit(byte_at(src, i + 1)) != 0):
            st := i
            if b == 48 and i + 1 < n and (byte_at(src, i + 1) == 120 or byte_at(src, i + 1) == 88):
                i = i + 2
                while i < n and (_js_is_digit(byte_at(src, i)) != 0 or (byte_at(src, i) >= 97 and byte_at(src, i) <= 102) or (byte_at(src, i) >= 65 and byte_at(src, i) <= 70)):
                    i = i + 1
                list_push(toks, JsTok(kind: "NUM", val: str(sys_hex_to_int(substring(src, st + 2, i - st - 2)))))
                continue
            while i < n and (_js_is_digit(byte_at(src, i)) != 0 or byte_at(src, i) == 46):
                i = i + 1
            if i < n and (byte_at(src, i) == 101 or byte_at(src, i) == 69):
                i = i + 1
                if i < n and (byte_at(src, i) == 43 or byte_at(src, i) == 45): i = i + 1
                while i < n and _js_is_digit(byte_at(src, i)) != 0: i = i + 1
            list_push(toks, JsTok(kind: "NUM", val: substring(src, st, i - st)))
            continue
        // Strings ' or "
        if b == 34 or b == 39:
            q := b
            i = i + 1
            out := ""
            while i < n and byte_at(src, i) != q:
                if byte_at(src, i) == 92 and i + 1 < n:
                    out = out + _js_unescape_char(byte_at(src, i + 1))
                    i = i + 2
                else:
                    out = out + substring(src, i, 1)
                    i = i + 1
            if i < n: i = i + 1
            list_push(toks, JsTok(kind: "STR", val: out))
            continue
        // Template literal `...`
        if b == 96:
            i = i + 1
            out := ""
            while i < n and byte_at(src, i) != 96:
                if byte_at(src, i) == 92 and i + 1 < n:
                    out = out + _js_unescape_char(byte_at(src, i + 1))
                    i = i + 2
                else:
                    out = out + substring(src, i, 1)
                    i = i + 1
            if i < n: i = i + 1
            list_push(toks, JsTok(kind: "TMPL", val: out))
            continue
        // Identifiers / Keywords
        if _js_is_id_start(b) != 0:
            st := i
            i = i + 1
            while i < n and _js_is_id_cont(byte_at(src, i)) != 0: i = i + 1
            word := substring(src, st, i - st)
            list_push(toks, JsTok(kind: "KW" if _js_is_kw(word) != 0 else "ID", val: word))
            continue
        // Multi-char operators
        if i + 2 < n:
            s3 := substring(src, i, 3)
            if s3 == "===" or s3 == "!==" or s3 == "..." or s3 == ">>>":
                list_push(toks, JsTok(kind: "OP", val: s3))
                i = i + 3
                continue
        if i + 1 < n:
            s2 := substring(src, i, 2)
            if s2 == "==" or s2 == "!=" or s2 == "<=" or s2 == ">=" or s2 == "=>" or s2 == "&&" or s2 == "||" or s2 == "??" or s2 == "?." or s2 == "++" or s2 == "--" or s2 == "+=" or s2 == "-=" or s2 == "*=" or s2 == "/=" or s2 == "**" or s2 == "<<" or s2 == ">>":
                list_push(toks, JsTok(kind: "OP", val: s2))
                i = i + 2
                continue
        // Single-char punctuation / operators
        ch := substring(src, i, 1)
        if ch == "(" or ch == ")" or ch == "{" or ch == "}" or ch == "[" or ch == "]" or ch == ";" or ch == "," or ch == ":" or ch == ".":
            list_push(toks, JsTok(kind: "PUNC", val: ch))
        else:
            list_push(toks, JsTok(kind: "OP", val: ch))
        i = i + 1
    list_push(toks, JsTok(kind: "EOF", val: ""))
    return toks
