// Pure-Cluster Cross-Cutting Policy & Secret Redaction Layer (WS-S2)
import std.sysutil

fn policy_redact_secrets(txt: string) -> string:
    out := txt
    if sys_str_find_from(out, "ghp_", 0) >= 0:
        out = sys_str_replace(out, "ghp_", "[REDACTED_TOKEN_")
    if sys_str_find_from(out, "sk-", 0) >= 0 and sys_str_find_from(out, "sk-proj-", 0) >= 0:
        out = sys_str_replace(out, "sk-proj-", "[REDACTED_KEY_")
    return out
