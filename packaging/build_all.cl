// Pure-Cluster alternative to packaging/build_all.sh
import std.fs
import std.sysutil

extern fn getenv(name: ptr) -> ptr
extern fn system(cmd: ptr) -> int

fn _env(name: string) -> string:
    nb := mem_alloc(string_length(name) + 1)
    i := 0
    while i < string_length(name):
        ptr_write_u8(ptr_add(nb, i), byte_at(name, i))
        i = i + 1
    ptr_write_u8(ptr_add(nb, string_length(name)), 0)
    vp := getenv(nb)
    mem_free(nb)
    if ptr_to_int(vp) == 0: return ""
    return cstr_to_str(vp)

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

fn _detect_cl_root() -> string:
    e := _env("CL_ROOT")
    if e != "" and fs_is_file(e + "/bin/cl") == 1: return e
    c1 := "/media/alamgir/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang"
    if fs_is_file(c1 + "/bin/cl") == 1: return c1
    return "/media/alamgir-zk/debian13-hdd/alamgir-zk/Cluster-Family/cluster-lang"

fn main() -> int:
    cl_root := _detect_cl_root()
    cl := cl_root + "/bin/cl"
    clang := cl_root + "/cluster-compiler-binary/bin/clang"
    if fs_is_file(clang) == 0: clang = "clang"
    rt := cl_root + "/lib/runtime/libcluster_rt.a"
    _ := ensure_dir("dist")
    put "[1/3] Building Linux x86_64 native binary + .deb..."
    if _run("\"" + cl + "\" build src/main.cl -o /tmp/cb_linux.ll --emit-llvm") != 0: return 1
    if _run("\"" + clang + "\" -O2 /tmp/cb_linux.ll \"" + rt + "\" -lm -lpthread -o dist/cluster-browser-linux-amd64") != 0: return 1
    _ := _run("rm -f /tmp/cb_linux.ll")
    if _run("bash packaging/linux/build_deb.sh") != 0: return 1
    put "[2/3] Emitting portable LLVM IR for Windows/macOS targets..."
    if _run("\"" + cl + "\" build src/main.cl -o dist/cluster-browser-portable.ll --emit-llvm") != 0: return 1
    put "[3/3] Done! Artifacts in dist/"
    return _run("ls -lh dist/")
