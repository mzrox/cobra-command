"""Launcher: clients (backend clients.py, ctx `clients`).

`cl <name>` → a client, its open jobs and logins (Enter opens the login page + copies the username · Ctrl+Enter copies the password)
`jobs` / `board` → every open job (`jobs ali` → what Ali is doing) · `job+ client: text` → add a job · client names also show up in a normal search.
Passwords are never put into results; copying one honours the Brain PIN.
"""
import re

HELP = [("cl <client>", "A client's open jobs and logins  ·  ↵ opens the login  ·  ⌃↵ copies the password", "cl "),
        ("jobs", "Every open client job, most urgent first  ·  jobs ali  shows one person's", "jobs"),
        ("job+ client: text", "Add a job to a client  ·  end with  fri 3pm @ali  for a deadline and a person", "job+ "),
        ("report", "This week's update: everyone (for your boss) or one client  ·  ↵ copies it", "report"),
        ("Meta+Shift+J", "Screenshot straight into a client job (pick the job here)", "shot → ")]
DOT = {"doing": "◐", "todo": "○", "waiting": "…", "done": "●"}


def _cl(x):
    return (getattr(x, "ctx", None) or {}).get("clients")


def _client(I, r, score, group="Clients"):
    bits = ([f"{r['open']} open job{'s' if r['open'] != 1 else ''}"] if r["open"] else ["no open jobs"]) + ([f"{r['late']} late"] if r["late"] else [])
    return I("client", r["name"], "  ·  ".join(bits + ([r["host"]] if r["host"] else [])), "user-identity",
             {"type": "hook", "mod": "clients", "op": "show", "id": r["id"]}, group if r["kind"] == "client" else "Mine", score, key="client:" + r["id"],
             ctrl={"label": "Show its logins and jobs here", "type": "fill", "text": "cl " + r["name"]})


def _job(I, j, score):
    sub = "  ·  ".join(b for b in (j["client"], j["label"], f"{j['dueLabel']}" if j["dueTone"] < 0 else f"due {j['dueLabel']}" if j["dueLabel"] else "", j["who"]) if b)
    return I("job", f"{DOT[j['status']]}  {j['title']}", sub, "view-task", {"type": "hook", "mod": "clients", "op": "show", "id": j["cid"]},
             "Jobs", score, key="job:" + j["id"], alt={"label": "Mark done", "type": "hook", "mod": "clients", "op": "done", "id": j["cid"], "job": j["id"]})


def _login(I, cid, l, score):
    return I("login", l["label"], "  ·  ".join(b for b in (l["user"], l["host"]) if b) or "password only", "dialog-password",
             {"type": "hook", "mod": "clients", "op": "open", "id": cid, "login": l["id"]}, "Logins", score, key="login:" + l["id"],
             ctrl={"label": "Copy password", "type": "hook", "mod": "clients", "op": "secret", "id": cid, "login": l["id"]} if l["has"] else None)


def _report(x, d, I):
    import json
    out = [I("report", "Weekly report · everyone", "for your boss  ·  last 7 days  ·  ↵ copies it", "clipboard-list",
             {"type": "hook", "mod": "clients", "op": "report", "id": ""}, "Weekly report", 100, key="report:all")]
    for i, r in enumerate(json.loads(d.reportClients())):
        bits = [f"{r['done']} done" if r["done"] else "", f"{r['doing']} in progress" if r["doing"] else "", f"{r['waiting']} waiting" if r["waiting"] else ""]
        out.append(I("report", f"Update for {r['name']}", "  ·  ".join(b for b in bits if b) + "  ·  ↵ copies it", "send",
                     {"type": "hook", "mod": "clients", "op": "report", "id": r["id"]}, "Weekly report", 90 - i * 0.1, key="report:" + r["id"]))
    return out


def _shot_targets(x, d, I, q):
    import json
    out = []
    rows = [j for j in json.loads(d.board()) if j["status"] != "done"]
    for i, j in enumerate(rows):
        if q and q not in f"{j['title']} {j['client']}".lower():
            continue
        out.append(I("job", j["title"], f"{j['client']}  ·  {j['label']}  ·  ↵ puts the screenshot in this job", "insert-image",
                     {"type": "hook", "mod": "clients", "op": "shot", "id": j["cid"], "job": j["id"]}, "Put the screenshot in…", 99 - i * 0.1, key="shot:" + j["id"]))
    for i, r in enumerate(d.rows(q, "client")[:20]):
        out.append(I("client", r["name"], "the client itself, no job", "user-identity",
                     {"type": "hook", "mod": "clients", "op": "shot", "id": r["id"], "job": ""}, "…or a client", 50 - i * 0.1, key="shotc:" + r["id"]))
    out.append(I("info", "Discard the screenshot", "nothing is kept", "edit-delete", {"type": "hook", "mod": "clients", "op": "shotdrop"}, "…or a client", 1, key="shotdrop"))
    return out


def prefix(x, t, low):
    import json
    sh = re.match(r"^shot\s*→\s*(.*)$", low)
    if sh:
        d = _cl(x)
        if d is None or not d.hasShot():
            return [x.s._item("info", "No screenshot waiting", "press Meta+Shift+J to take one", "camera", {"type": "noop"}, "Screenshot", 100)]
        return _shot_targets(x, d, x.s._item, sh.group(1).strip())
    if low in ("report", "reports", "weekly report", "week report", "weekly", "weekly update"):
        d = _cl(x)
        if d is None:
            return None
        if not d.ready():
            d.activate()
            return [x.s._item("info", "Opening your clients…", "try again in a second", "user-identity", {"type": "noop"}, "Clients", 100)]
        return _report(x, d, x.s._item)
    m = re.match(r"^(?:cl|clients?)(?:\s+(.*))?$", low)
    jb = re.match(r"^(?:jobs?|board)(?:\s+(.+))?$", low)
    ad = re.match(r"^job\+\s*(.*)$", t, re.I | re.S)
    if not (m or jb or ad):
        return None
    d = _cl(x)
    if d is None:
        return None
    I = x.s._item
    if not d.ready():
        d.activate()
        return [I("info", "Opening your clients…", json.loads(d.meta())["error"] or "try again in a second", "user-identity", {"type": "noop"}, "Clients", 100)]
    if jb:
        rows = [j for j in json.loads(d.board()) if j["status"] != "done"]
        if jb.group(1):                                      # `jobs ali`, `jobs me`; anything else is a normal search
            w = jb.group(1).strip()
            rows = [j for j in rows if (w in ("me", "mine") and not j["who"]) or (j["who"] and j["who"].lower().startswith(w))]
            if not rows:
                return None
        return [_job(I, j, 99 - i * 0.1) for i, j in enumerate(rows[:40])] + [
            I("view", "Open all work", f"{len(rows)} open" if rows else "nothing open", "view-calendar-tasks",
              {"type": "hook", "mod": "clients", "op": "show", "id": ""}, "Jobs", 1, key="view:board")]
    if ad:
        who, _, text = ad.group(1).partition(":")
        rows = d.rows(who.strip(), "client")[:8]
        rows.sort(key=lambda r: who.strip().lower() not in r["name"].lower())
        if text.strip():
            return [I("job", f"Add to {r['name']}", text.strip(), "list-add", {"type": "hook", "mod": "clients", "op": "add", "id": r["id"], "text": text.strip()},
                      "New job", 100 - i, key="jobadd:" + r["id"]) for i, r in enumerate(rows[:4])] or [
                    I("info", f"No client matches “{who.strip()}”", "type  cl  to see them all", "user-identity", {"type": "fill", "text": "cl "}, "New job", 100)]
        return [I("client", r["name"], "then type the job", "user-identity", {"type": "fill", "text": f"job+ {r['name']}: "}, "Which client?", 100 - i,
                  key="jobfor:" + r["id"]) for i, r in enumerate(rows)]
    q = (m.group(1) or "").strip()
    rows = d.rows(q)
    named = [r for r in rows if q and q in r["name"].lower()]
    out = []
    if q and (len(named) == 1 or (named and named[0]["name"].lower() == q)):
        r = named[0]
        c = json.loads(d.get(r["id"]))
        out = [_client(I, r, 100)] + [_job(I, j, 90 - i) for i, j in enumerate([j for j in c["jobs"] if j["status"] != "done"][:12])]
        out += [_login(I, r["id"], l, 60 - i) for i, l in enumerate(c["logins"][:15])]
        return out
    out = [_client(I, r, 100 - i * 0.1) for i, r in enumerate(rows[:40])]
    if not out:
        out = [I("info", f"No client matches “{q}”" if q else "No clients yet", "Enter adds it" if q else "type  cl  and a name", "list-add",
                 {"type": "hook", "mod": "clients", "op": "new", "name": t.split(None, 1)[1]} if q else {"type": "hook", "mod": "clients", "op": "show", "id": ""}, "Clients", 100)]
    return out


def merge(x, t, low):
    """Normal search: clients by name, plus their jobs, files and notes (memory only; never logins' secrets or sealed notes)."""
    import json
    d = _cl(x)
    if len(low) < 2 or d is None:
        return []
    if not d.ready():
        d.activate()                                           # decrypt once in its worker; the next keystroke has results
        return []
    I = x.s._item
    out = [_client(I, r, 70 - i) for i, r in enumerate(r for r in d.rows(low) if low in r["name"].lower()) if i < 3]
    if len(low) < 3:
        return out
    for r in json.loads(d.find(low)):
        typ, tl = r["type"], r["title"].lower()
        s = 74 if tl.startswith(low) else 66 if low in tl else 50              # matched inside the text / the client's name
        if typ == "job":
            st = DOT.get(r["status"], "○")
            sub = "  ·  ".join(b for b in (r["client"], "done" if r["status"] == "done" else r["dueLabel"] and ("due " + r["dueLabel"] if r["dueTone"] >= 0 else r["dueLabel"]), r["sub"]) if b)
            out.append(I("job", f"{st}  {r['title']}", sub, "view-task", {"type": "hook", "mod": "clients", "op": "reveal", "id": r["cid"], "t": "job", "item": r["id"]},
                         "Jobs", s - (12 if r["status"] == "done" else 0), key="job:" + r["id"],
                         alt=None if r["status"] == "done" else {"label": "Mark done", "type": "hook", "mod": "clients", "op": "done", "id": r["cid"], "job": r["id"]}))
        elif typ == "file":
            ext = r["title"].rsplit(".", 1)[-1].lower() if "." in r["title"] else ""
            icon = "image-x-generic" if ext in ("png", "jpg", "jpeg", "webp", "gif") else "application-pdf" if ext == "pdf" else "text-x-generic"
            out.append(I("file", r["title"], f"{r['client']}  ·  {r['sub']}  ·  Enter opens · Ctrl+Enter copies the file", icon,
                         {"type": "hook", "mod": "clients", "op": "reveal", "id": r["cid"], "t": "file", "item": r["id"]}, "Client files", s - 4,
                         key="cfile:" + r["id"], ctrl={"label": "Copy file", "type": "hook", "mod": "clients", "op": "copy", "id": r["cid"], "item": r["id"]},
                         alt={"label": "Show it in its client", "type": "hook", "mod": "clients", "op": "show", "id": r["cid"]}))
        elif typ == "note":
            out.append(I("note", r["title"], f"{r['client']}  ·  {r['sub']}" if r["sub"] else r["client"], "text-markdown",
                         {"type": "hook", "mod": "clients", "op": "reveal", "id": r["cid"], "t": "note", "item": r["id"]}, "Client notes", s - 8, key="cnote:" + r["id"]))
    return out


def run(x, a, it):
    d, op = _cl(x), a.get("op")
    if d is None:
        return "wait"
    if op == "show":
        d.show(a.get("id", ""))                              # first: the page picks it up as it opens
        x.s.viewRequest.emit("me" if d.scopeOf(a.get("id", "")) == "mine" else "clients")
        return "wait"
    if op == "report":
        d.copyText(d.weekReport(a.get("id", "")), "update" if a.get("id") else "weekly report")
        return "hide"
    if op == "shot":
        d.attachShot(a["id"], a.get("job", ""))
        return "hide"
    if op == "shotdrop":
        d.dropShot()
        return "hide"
    if op == "reveal":
        d.revealItem(a["id"], a["t"], a["item"])
        x.s.viewRequest.emit("me" if d.scopeOf(a["id"]) == "mine" else "clients")
        return "wait"
    if op == "copy":
        d.copyFile(a["id"], a["item"])
        return "hide"
    if op == "new":
        cid = d.add(a["name"], "client")
        x.s.viewRequest.emit("clients")
        d.show(cid)
        return "wait"
    if op == "done":
        d.setStatus(a["id"], a["job"], "done")
        x.s.toast.emit("job done")
        return "requery"
    if op == "add":
        d.addJob(a["id"], a["text"])
        x.s.toast.emit("job added")
        return "clear"
    if op == "open":
        d.openLogin(a["id"], a["login"])
        return "hide"
    if op == "secret":
        d.copySecret(a["id"], a["login"])
        return "wait" if not d.secure else "hide"
    return "wait"
