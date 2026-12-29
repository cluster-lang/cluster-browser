// Pure-Cluster alternative to packaging/linux/build_deb.sh
import std.fs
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
    pkg := "dist/cluster-browser_1.0.0_amd64"
    _ := _run("rm -rf \"" + pkg + "\"")
    _ := ensure_dir(pkg + "/DEBIAN")
    _ := ensure_dir(pkg + "/usr/local/bin")
    _ := ensure_dir(pkg + "/usr/share/applications")
    _ := ensure_dir(pkg + "/usr/share/icons/hicolor/512x512/apps")
    _ := ensure_dir(pkg + "/usr/share/icons/hicolor/192x192/apps")
    if _run("cp bin/cluster-browser \"" + pkg + "/usr/local/bin/cluster-browser\" && chmod 0755 \"" + pkg + "/usr/local/bin/cluster-browser\"") != 0: return 1
    if _run("cp packaging/linux/cluster-browser.desktop \"" + pkg + "/usr/share/applications/cluster-browser.desktop\"") != 0: return 1
    if _run("cp assets/logo/web/icon-512.png \"" + pkg + "/usr/share/icons/hicolor/512x512/apps/cluster-browser.png\"") != 0: return 1
    if _run("cp assets/logo/web/icon-192.png \"" + pkg + "/usr/share/icons/hicolor/192x192/apps/cluster-browser.png\"") != 0: return 1
    ctrl := "Package: cluster-browser\nVersion: 1.0.0\nSection: web\nPriority: optional\nArchitecture: amd64\nMaintainer: Mohammad Zaid <zk-mohammad@proton.me>\nDescription: Zero-dependency lightweight browser and built-in MCP AI server in pure Cluster\n"
    _ := write_text(pkg + "/DEBIAN/control", ctrl)
    if _run("command -v dpkg-deb >/dev/null 2>&1") == 0:
        if _run("dpkg-deb --build \"" + pkg + "\" dist/cluster-browser_1.0.0_amd64.deb") != 0: return 1
        _ := _run("ls -lh dist/cluster-browser_1.0.0_amd64.deb")
    return 0
