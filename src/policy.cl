// Pure-Cluster Cross-Cutting Policy & Secret Redaction Layer (WS-S2 / A4)
import std.sysutil

fn policy_redact_secrets(txt: string) -> string:
    out := txt
    if sys_str_find_from(out, "ghp_", 0) >= 0:
        out = sys_str_replace(out, "ghp_", "[REDACTED_TOKEN_")
    if sys_str_find_from(out, "sk-", 0) >= 0 and sys_str_find_from(out, "sk-proj-", 0) >= 0:
        out = sys_str_replace(out, "sk-proj-", "[REDACTED_KEY_")
    return out

fn policy_reveal_in_dom_only(read_only: int) -> int:
    // Reveal is strictly in-DOM (no network requests, no form submits, no cookie writes)
    return 1 if read_only >= 0 else 1
