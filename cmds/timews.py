"""Launcher commands for time tracking (`time`, `tt`) and workspaces (`ws <name>`, `ws save <name>`)."""

HELP = [
    ("time  ·  tt", "Today's tracked time per project / app (automatic)", "time"),
    ("ws <name>  ·  ws save <name>", "Open a workspace (apps, folders, URLs, windows) · save the current window layout", "ws "),
]


def _fmt(sec):
    m = int(sec) // 60
    return f"{m // 60}h {m % 60:02d}m" if m >= 60 else f"{m}m"


def _hook(op, **kw):
    return dict({"type": "hook", "mod": "timews", "op": op}, **kw)


def prefix(x, t, low):
    I = x.s._item
    if low in ("time", "tt", "time today", "tracked", "time tracking", "timesheet"):
        tt = x.ctx.get("tt")
        if not tt or not hasattr(tt, "summary"):
            return None
        total, rows = tt.summary()
        on = tt.conf.get("enabled", True)
        cur = tt.cur
        out = [I("view", f"Today  {_fmt(total)} tracked", ("now: " + cur["a"] if cur else ("paused" if not on else "idle")) + "  ·  Enter opens the WORK tab",
                 "chronometer", {"type": "view", "arg": "work"}, "Time", 100, key="tt:total")]
        for i, (name, kind, sec, client) in enumerate(rows[:8]):
            out.append(I("view", name, f"{_fmt(sec)}  ·  {'project' if kind == 'p' else 'app'}" + (f"  ·  {client}" if client else ""),
                         "folder-development" if kind == "p" else "application-x-executable", {"type": "view", "arg": "work"}, "Time", 99 - i * 0.1,
                         key=f"tt:{name}"))
        out.append(I("action", "Weekly report", "markdown + CSV to ~/Documents/COBRA Reports · summary copied", "x-office-document",
                     _hook("report", offset=0), "Time", 90, key="tt:report",
                     alt={"label": "Report for last week", **_hook("report", offset=-1)}))
        out.append(I("action", "Pause time tracking" if on else "Resume time tracking", "all data stays on this machine",
                     "media-playback-pause" if on else "media-playback-start", _hook("track", on=not on), "Time", 89, key="tt:toggle"))
        return out
    if low == "ws" or low.startswith("ws "):
        wsp = x.ctx.get("wsp")
        if not wsp or not hasattr(wsp, "_find"):
            return None
        rest = t[2:].strip()
        rl = rest.lower()
        out = []
        if rl == "save" or rl.startswith("save "):
            name = rest[4:].strip()
            alld = name.lower().endswith(" all") or name.lower() == "all"
            if alld:
                name = name[:-3].strip()
            label = name or "a new layout"
            out.append(I("action", f"Save current layout as “{label}”", ("windows on all desktops" if alld else "windows on this desktop")
                         + "  ·  add “all” for every desktop", "window-duplicate", _hook("save", name=name, all=alld), "Workspaces", 100, key="ws:save"))
            return out
        for w in wsp.data["workspaces"]:
            if rl and rl not in w["name"].lower():
                continue
            its, lay = w.get("items", []), w.get("layout", [])
            sub = " · ".join(wsp.describe(i) for i in its[:4]) + (f"  ·  {len(lay)} windows" if lay else "")
            out.append(I("workspace", w["name"], (sub or "empty") + "  ·  Enter opens it", "preferences-system-windows",
                         _hook("open", id=w["id"]), "Workspaces", 100 - len(out) * 0.1 + (5 if w["name"].lower() == rl else 0), key="ws:" + w["id"],
                         alt={"label": "Save current layout into it", **_hook("save", name=w["name"], all=False)}))
        if not rl:
            out.append(I("action", "Left / right halves", "the two most recent windows", "view-split-left-right", _hook("preset", kind="halves"), "Workspaces", 80, key="ws:halves"))
            out.append(I("action", "Focus centre", "centre the most recent window", "zoom-fit-best", _hook("preset", kind="centre"), "Workspaces", 79, key="ws:centre"))
        out.append(I("action", "ws save <name>", "save the current window layout as a workspace", "window-duplicate",
                     {"type": "fill", "text": "ws save "}, "Workspaces", 70, key="ws:savehint"))
        if not wsp.data["workspaces"]:
            out.insert(0, I("view", "No workspaces yet", "Enter opens the WORK tab to create one (or pick a suggested project)", "preferences-system-windows",
                            {"type": "view", "arg": "work"}, "Workspaces", 101, key="ws:none"))
        return out
    return None


def run(x, a, it):
    op = a.get("op")
    tt, wsp = x.ctx.get("tt"), x.ctx.get("wsp")
    if op == "report" and tt:
        tt.weeklyReport(int(a.get("offset", 0)))
        x.s.toast.emit("writing the report…")
        return "wait"
    if op == "track" and tt:
        tt.setEnabled(bool(a.get("on")))
        return "wait"
    if op == "open" and wsp:
        wsp.open(a.get("id", ""))
        return "hide"
    if op == "save" and wsp:
        wsp.saveLayout(a.get("name", ""), bool(a.get("all")))
        return "wait"
    if op == "preset" and wsp:
        wsp.preset(a.get("kind", ""))
        return "hide"
    return "wait"
