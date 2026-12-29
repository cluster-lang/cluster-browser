// Data models for cluster-browser (URLs, DOM, Tabs, Cookies, Network Telemetry, Safety & Audit)

model BrUrl:
    scheme: string
    host: string
    port: int
    path: string

model BrElem:
    id: int
    kind: string
    tag: string
    text: string
    href: string
    name: string
    val: string
    form_id: int
    cls: string
    dom_id: string
    checked: int

model BrForm:
    id: int
    action: string
    method: string

model BrCookie:
    host: string
    name: string
    val: string

model BrNetLog:
    url: string
    method: string
    status: int
    latency_ms: int
    bytes: int
    note: string

model BrCacheItem:
    url: string
    etag: string
    status: int
    body: string

model BrKv:
    key: string
    val: string

model BrPage:
    url: string
    status: int
    title: string
    markdown: string
    citations_md: string
    raw_html: string
    elems: vector[BrElem]
    forms: vector[BrForm]
    security_warnings: vector[string]

model BrTab:
    id: int
    current: BrPage
    history: vector[string]
    forward_stack: vector[string]

model BrSession:
    current: BrPage
    prev_markdown: string
    history: vector[string]
    forward_stack: vector[string]
    tabs: vector[BrTab]
    active_tab: int
    cookies: vector[BrCookie]
    storage: vector[BrKv]
    custom_headers: vector[BrKv]
    net_logs: vector[BrNetLog]
    http_cache: vector[BrCacheItem]
    blocked_ads: int
    adblock: int
    allow_localhost: int
    read_only: int
    allow_domains: vector[string]
    block_domains: vector[string]
    audit_log_path: string
    profile_dir: string
    proxy_url: string
    max_body_bytes: int
    engine_mode: string
    last_engine: string
    fallback_reason: string
