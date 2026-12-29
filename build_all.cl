// Pure-Cluster alternative to build_all.sh
import std.sysutil

extern fn system(cmd: ptr) -> int

fn _run_sh(cmd: string) -> int:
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
    root := sys_cwd()
    return _run_sh("bash /home/alamgir/cluster-codes/build_multi_os.sh \"" + root + "\" cluster-browser")
