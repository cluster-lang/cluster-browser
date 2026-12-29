// Pure-Cluster Tiered JS Bytecode / Script Hash Cache (WS-J1)
import std.sysutil

model JsCacheEntry:
    hash_key: string
    hits: int
    last_ms: int

fn js_hot_hash(code: string) -> string:
    n := string_length(code)
    h := 5381
    i := 0
    lim := n if n <= 2048 else 2048
    while i < lim:
        h = ((h * 33) + (byte_at(code, i) & 255)) & 2147483647
        i = i + 1
    return str(n) + ":" + str(h)

fn js_hot_record(&cache: vector[JsCacheEntry], code: string, dt_ms: int) -> int:
    hk := js_hot_hash(code)
    i := 0
    while i < list_size(cache):
        if cache[(i)].hash_key == hk:
            e := cache[(i)]
            cache[(i)] = JsCacheEntry(hk, e.hits + 1, dt_ms)
            return e.hits + 1
        i = i + 1
    if list_size(cache) < 256:
        list_push(cache, JsCacheEntry(hk, 1, dt_ms))
    return 1
