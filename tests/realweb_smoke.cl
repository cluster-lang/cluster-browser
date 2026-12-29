// Pure-Cluster alternative to tests/realweb_smoke.sh
import std.sysutil

extern fn system(cmd: ptr) -> int

fn _run(cmd: string) -> int:
    cb := mem_alloc(string_length(cmd) + 1)
    i := 0
    while i < string_length(cmd):
        ptr_write_u8(ptr_add(cb, i), byte_at(cmd, i))
        i = i + 1
    ptr_write_u8(ptr_add(cb, string_length(cmd)), 0)
    rc := system(cb)
    mem_free(cb)
    return rc

fn main() -> int:
    bin := "./bin/cluster-browser"
    if sys_argc() >= 1 and sys_arg(0) != "": bin = sys_arg(0)
    urls := [
        "https://en.wikipedia.org/wiki/Web_browser",
        "https://news.ycombinator.com/item?id=51098769",
        "https://react.dev/",
        "https://www.reddit.com/"
    ]
    i := 0
    while i < list_size(urls):
        u := urls[(i)]
        t0 := sys_mono_ms()
        _ := _run("timeout 15 \"" + bin + "\" metadata \"" + u + "\" --engine auto >/dev/null 2>&1 || true")
        dt := sys_mono_ms() - t0
        put "[" + str(dt) + " ms] " + u
        i = i + 1
    return 0
