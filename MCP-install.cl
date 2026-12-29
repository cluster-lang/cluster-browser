// Pure-Cluster MCP Installer Script (OpenCode, Antigravity/AGY, Claude Code)
import std.fs
import std.sysutil

extern fn getenv(name: ptr) -> ptr
extern fn system(cmd: ptr) -> int

fn _mi_getenv(name: string) -> string:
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

fn _mi_run(cmd: string) -> int:
    cb := mem_alloc(string_length(cmd) + 1)
    i := 0
    while i < string_length(cmd):
        ptr_write_u8(ptr_add(cb, i), byte_at(cmd, i))
        i = i + 1
    ptr_write_u8(ptr_add(cb, string_length(cmd)), 0)
    rc := system(cb)
    mem_free(cb)
    return rc

fn _mi_upsert_json(path: string, root_key: string, entry_json: string):
    raw := ""
    if path_exists(path) != 0: raw = sys_str_trim(read_text(path))
    if raw == "" or sys_str_starts(raw, "{") == 0:
        _ := write_text(path, "{\n  \"" + root_key + "\": {\n    \"cluster-browser\": " + entry_json + "\n  }\n}\n")
        return
    if sys_str_find_from(raw, "\"cluster-browser\"", 0) >= 0:
        return
    rk := "\"" + root_key + "\""
    pos := sys_str_find_from(raw, rk, 0)
    if pos >= 0:
        ob := sys_str_find_from(raw, "{", pos)
        if ob >= 0:
            before := substring(raw, 0, ob + 1)
            after := substring(raw, ob + 1, string_length(raw) - ob - 1)
            comma := "," if sys_str_starts(sys_str_trim(after), "}") == 0 else ""
            _ := write_text(path, before + "\n    \"cluster-browser\": " + entry_json + comma + after)
            return
    // Append root_key before final }
    rb := string_length(raw) - 1
    while rb > 0 and byte_at(raw, rb) != 125: rb = rb - 1
    before := sys_str_trim(substring(raw, 0, rb))
    comma := "," if string_length(before) > 1 else ""
    _ := write_text(path, before + comma + "\n  \"" + root_key + "\": {\n    \"cluster-browser\": " + entry_json + "\n  }\n}\n")

fn main() -> int:
    home := _mi_getenv("HOME")
    bin := home + "/.local/bin/cluster-browser"
    if path_exists(bin) == 0:
        bin = "./bin/cluster-browser"
    if path_exists(bin) == 0:
        put "Error: cluster-browser binary not found."
        return 1

    do_claude := 1 if (sys_argc() == 0 or sys_arg_has("--all") != 0 or sys_arg_has("--claude-code") != 0 or sys_arg_has("--claude") != 0) else 0
    do_opencode := 1 if (sys_argc() == 0 or sys_arg_has("--all") != 0 or sys_arg_has("--opencode") != 0) else 0
    do_agy := 1 if (sys_argc() == 0 or sys_arg_has("--all") != 0 or sys_arg_has("--agy") != 0 or sys_arg_has("--antigravity") != 0) else 0

    put f"Using cluster-browser binary: {bin}"

    if do_claude != 0:
        _mi_upsert_json(home + "/.claude.json", "mcpServers", "{\"command\":\"" + bin + "\",\"args\":[\"mcp\"]}")
        put f"[Claude Code] Configured {home}/.claude.json"

    if do_opencode != 0:
        _ := _mi_run("mkdir -p \"" + home + "/.config/opencode\"")
        _mi_upsert_json(home + "/.config/opencode/opencode.json", "mcp", "{\"type\":\"local\",\"command\":[\"" + bin + "\",\"mcp\"],\"enabled\":true}")
        put f"[OpenCode] Configured {home}/.config/opencode/opencode.json"

    if do_agy != 0:
        _ := _mi_run("mkdir -p \"" + home + "/.gemini/antigravity\"")
        _mi_upsert_json(home + "/.gemini/antigravity/mcp_config.json", "mcpServers", "{\"command\":\"" + bin + "\",\"args\":[\"mcp\"]}")
        put f"[AGY / Antigravity] Configured {home}/.gemini/antigravity/mcp_config.json"

    put "Done! cluster-browser MCP installed."
    return 0
