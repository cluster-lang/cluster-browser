// Pure-Cluster Session Memory & Temp Hygiene Budget (WS-S3)
import std.sysutil
import model

fn gc_trim_session(&sess: BrSession):
    while list_size(sess.net_logs) > 256:
        nl := vector[BrNetLog]()
        i := list_size(sess.net_logs) - 256
        while i < list_size(sess.net_logs):
            list_push(nl, sess.net_logs[(i)])
            i = i + 1
        sess.net_logs = nl
    while list_size(sess.http_cache) > 128:
        hc := vector[BrCacheItem]()
        i := list_size(sess.http_cache) - 128
        while i < list_size(sess.http_cache):
            list_push(hc, sess.http_cache[(i)])
            i = i + 1
        sess.http_cache = hc
