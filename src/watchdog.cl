// Pure-Cluster Watchdog & Hard Deadline Guard (WS-S1 / WS-S3 / A3 / B1)
import std.sysutil

fn wd_deadline_exceeded(start_ms: int, budget_ms: int) -> int:
    if budget_ms <= 0: return 0
    return 1 if (sys_mono_ms() - start_ms) >= budget_ms else 0

fn wd_nav_budget_ms() -> int:
    return 5000

fn wd_js_budget_ms() -> int:
    return 2000

fn wd_hydrate_quiesce_ticks() -> int:
    return 4

fn wd_max_reveals() -> int:
    return 8

fn wd_reveal_budget_ms() -> int:
    return 1500

fn wd_footer_hydrate_budget_ms() -> int:
    return 1200

fn wd_max_session_mb() -> int:
    return 512
