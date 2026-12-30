"""WORK tab launcher commands: projects (proj / pj), client sites (sites, site+), and "work" to open the tab.
Backends: x.ctx["proj"] (projects.py), x.ctx["sites"] (sites.py). Everything here reads cached state only.
"""
import re, time, urllib.parse

HELP = [
    ("proj …  /  pj …", "Project cockpit: ↵ VS Code · ⌃↵ terminal · ⇧↵ dev server", "proj "),
    ("sites", "Client sites: up/down, response time, SSL, WordPress", "sites"),
    ("site+ url", "Monitor a client site (uptime · SSL · WP updates)", "site+ "),
    ("work", "Open the WORK tab (projects · time · workspaces · sites)", "work"),
]

_ICON = {"astro": "folder-development", "next": "folder-development", "wordpress": "folder-html", "wp theme": "folder-html",
         "wp plugin": "folder-html", "php": "folder-html", "python": "folder-development"}


def _ago(t):
    if not t:
        return "never checked"
    s = max(0, time.time() - t)
    return "just now" if s < 60 else f"{int(s // 60)}m ago" if s < 3600 else f"{int(s // 3600)}h ago" if s < 86400 else f"{int(s // 86400)}d ago"


def _work_item(x, score=100):
    return x.s._item("view", "Open the WORK tab", "projects · time tracking · workspaces · client sites", "folder-development",
                     {"type": "view", "arg": "work"}, "Work", score, key="view:work")


def _projects(x, q):
    pj = x.ctx.get("proj")
    if pj is None:
        return []
    rows = pj.find(q)
    if pj.list() == "[]":
        pj.refresh()                                       # first use before the tab was opened: fill the cache
    I = x.s._item
    out = []
    for i, r in enumerate(rows[:30]):
        bits = []
        if r["branch"]:
            bits.append("⎇ " + r["branch"])
        if r["dirty"]:
            bits.append(f"●{r['dirty']} changed")
        if r["ahead"] or r["behind"]:
            bits.append((f"↑{r['ahead']} " if r["ahead"] else "") + (f"↓{r['behind']}" if r["behind"] else ""))
        if r["stack"]:
            bits.append(r["stack"])
        if r["dev"]:
            bits.append(f"dev :{r['port']}")
        bits.append(r["short"])
        alt = ({"label": "Stop dev server" if r["dev"] else f"Start dev server ({r['pm']} run {r['script']})", "type": "hook", "mod": "work",
                "op": "dev", "path": r["path"]} if r["script"] else None)
        out.append(I("project", ("★ " if r["pinned"] else "") + r["name"], "  ·  ".join(bits),
                     _ICON.get(r["stack"], "folder-git" if r["git"] else "folder"),
                     {"type": "editor", "path": r["path"]}, "Projects", 100 - i * 0.1, key="proj:" + r["path"],
                     alt=alt, ctrl={"label": "Terminal here", "type": "term_at", "path": r["path"]},
                     preview={"type": "project", "path": r["path"]}))
    if not out:
        out.append(I("info", "No project matches" if q else "Scanning projects…", "the WORK tab lists every git repo it finds",
                     "folder-git", {"type": "view", "arg": "work"}, "Projects", 50))
    return out


def _sites(x, q):
    st = x.ctx.get("sites")
    I = x.s._item
    if st is None:
        return []
    import json
    rows = json.loads(st.list())
    q = q.lower()
    out = []
    order = {"down": 0, "slow": 1, "up": 2}
    rows.sort(key=lambda r: order.get(r["state"], 3))
    for i, r in enumerate(rows):
        if q and q not in r["title"].lower() and q not in r["url"].lower():
            continue
        dot = {"up": "●", "slow": "◐", "down": "✕"}.get(r["state"], "○")
        bits = [f"{r['ms']} ms" if r["ms"] >= 0 else (r["err"] or "down")]
        if r["ssl"] != -9999:
            bits.append(f"SSL {r['ssl']}d")
        if r["wp"]:
            bits.append("WP " + (r["wpVer"] or "?") + (f" → {r['latest']}" if r["outdated"] else ""))
        bits.append(_ago(r["checked"]))
        out.append(I("site", f"{dot}  {r['title']}", "  ·  ".join(bits), "applications-internet", {"type": "url", "url": r["url"]},
                     "Sites", 100 - i * 0.1, key="site:" + r["id"],
                     alt={"label": "Check now", "type": "hook", "mod": "work", "op": "check", "id": r["id"]}))
    if rows:
        s = st.summary()
        out.append(I("site", "Check all sites now", f"{s['up']} up · {s['slow']} slow · {s['down']} down", "view-refresh",
                     {"type": "hook", "mod": "work", "op": "check", "id": ""}, "Sites", 60))
    else:
        out.append(I("info", "No sites monitored yet", "type  site+ https://client.com  to add one", "applications-internet",
                     {"type": "fill", "text": "site+ "}, "Sites", 60))
    out.append(_work_item(x, 50))
    return out


def prefix(x, t, low):
    if low in ("work", "work tab", "worktab", "cockpit"):
        return [_work_item(x)]
    m = re.match(r"^(?:proj|pj)(?:\s+(.*))?$", low)
    if m:
        return _projects(x, (m.group(1) or "").strip())
    m = re.match(r"^sites(?:\s+(.*))?$", low)
    if m:
        return _sites(x, (m.group(1) or "").strip())
    m = re.match(r"^site\+\s*(.*)$", t, re.I)
    if m:
        url = m.group(1).strip()
        I = x.s._item
        if not url:
            return [I("info", "Add a client site…", "type the URL after  site+   (optional: site+ url | name | must-contain text)",
                      "list-add", {"type": "noop"}, "Sites", 100)]
        parts = [p.strip() for p in url.split("|")]
        host = urllib.parse.urlsplit(parts[0] if "://" in parts[0] else "https://" + parts[0]).netloc or parts[0]
        return [I("site", f"Monitor {host}", "uptime · response time · SSL days · WordPress version  ·  checks every 10 min",
                  "list-add", {"type": "hook", "mod": "work", "op": "add", "url": parts[0], "name": parts[1] if len(parts) > 1 else "",
                               "kw": parts[2] if len(parts) > 2 else ""}, "Sites", 100)]
    return None


def run(x, a, it):
    op = a.get("op")
    toast = x.s.toast.emit
    if op == "dev":
        pj = x.ctx.get("proj")
        if pj:
            pj.devToggle(a["path"])
        return "wait"
    if op == "check":
        st = x.ctx.get("sites")
        if st:
            st.checkNow(a.get("id", ""))
            toast("checking…")
        return "wait"
    if op == "add":
        st = x.ctx.get("sites")
        if not st:
            return "wait"
        err = st.add(a.get("url", ""), a.get("name", ""), a.get("kw", ""))
        toast(f"✕  {err}" if err else "✓  added · checking…")
        return "wait" if err else "clear"
    return "wait"
