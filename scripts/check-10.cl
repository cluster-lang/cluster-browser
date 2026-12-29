// Pure-Cluster alternative to scripts/check-10.sh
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
    if _run("grep -rnE \"google-chrome|dump-dom\" src/") == 0:
        put "FAIL: C4 chrome symbol found in src/"
        return 1
    if _run("bash tests/run_all.sh") != 0: return 1
    if _run("python3 tests/scorecard.py ./bin/cluster-browser") != 0: return 1
    if _run("python3 tests/parity_l1_l5.py ./bin/cluster-browser") != 0: return 1
    if _run("python3 tests/render_parity.py ./bin/cluster-browser") != 0: return 1
    if _run("python3 tests/content_truth.py ./bin/cluster-browser") != 0: return 1
    if _run("python3 tests/content_truth_real.py ./bin/cluster-browser") != 0: return 1
    if _run("python3 tests/speed_truth.py ./bin/cluster-browser") != 0: return 1
    if _run("python3 tests/speed_truth_real.py ./bin/cluster-browser") != 0: return 1
    if _run("python3 tests/blood_gates.py ./bin/cluster-browser") != 0: return 1
    if _run("python3 tests/crawl_bench.py ./bin/cluster-browser") != 0: return 1
    if _run("bash tests/realweb_smoke.sh ./bin/cluster-browser") != 0: return 1
    put "CHECK-10: ALL GATES GREEN (10/10)"
    return 0
