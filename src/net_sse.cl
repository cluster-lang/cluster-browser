// Pure-Cluster Server-Sent Events (SSE / text/event-stream) Parser
import std.sysutil

model SseEvent:
    event_type: string
    data: string
    last_id: string

fn sse_parse_stream(raw: string) -> vector[SseEvent]:
    events := vector[SseEvent]()
    lines := sys_str_split_lines(raw)
    cur_ev := "message"
    cur_data := ""
    cur_id := ""
    i := 0
    while i < list_size(lines):
        ln := sys_str_trim(lines[(i)])
        if ln == "":
            if cur_data != "":
                list_push(events, SseEvent(cur_ev, cur_data, cur_id))
            cur_ev = "message"
            cur_data = ""
        elif sys_str_starts(ln, ":") != 0:
            // comment line
            _ := 0
        elif sys_str_starts(ln, "event:") != 0:
            cur_ev = sys_str_trim(substring(ln, 6, string_length(ln) - 6))
        elif sys_str_starts(ln, "id:") != 0:
            cur_id = sys_str_trim(substring(ln, 3, string_length(ln) - 3))
        elif sys_str_starts(ln, "data:") != 0:
            dv := sys_str_trim(substring(ln, 5, string_length(ln) - 5))
            if cur_data != "": cur_data = cur_data + "\n" + dv
            else: cur_data = dv
        i = i + 1
    if cur_data != "":
        list_push(events, SseEvent(cur_ev, cur_data, cur_id))
    return events
