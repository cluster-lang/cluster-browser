// Pure-Cluster ES Module Graph & Import Map Resolver (WS-J2)
import std.sysutil

fn js_mod_extract_imports(src: string) -> vector[string]:
    specs := vector[string]()
    pos := 0
    n := string_length(src)
    while pos < n:
        im := sys_str_find_from(src, "import ", pos)
        if im < 0: break
        fr := sys_str_find_from(src, "from ", im)
        if fr < 0 or fr > im + 200:
            pos = im + 7
            continue
        q1 := sys_str_find_from(src, "\"", fr)
        q2 := sys_str_find_from(src, "'", fr)
        qs := q1
        qch := "\""
        if q2 >= 0 and (qs < 0 or q2 < qs):
            qs = q2
            qch = "'"
        if qs < 0:
            pos = fr + 5
            continue
        qe := sys_str_find_from(src, qch, qs + 1)
        if qe > qs:
            list_push(specs, substring(src, qs + 1, qe - qs - 1))
            pos = qe + 1
        else:
            pos = qs + 1
    return specs
