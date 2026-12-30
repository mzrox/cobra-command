#!/usr/bin/env python3
"""cobra-link — lets Claude Duet (claude.ai custom connector) read and change COBRA's tasks, reminders, notes and payments.

A tiny MCP server (Streamable HTTP, JSON responses, stateless) on 127.0.0.1:47731, reached from the internet only
through the ngrok tunnel (cobra-link-tunnel.service). The URL path carries a random secret: /<token>/mcp.
Shared on purpose: tasks, reminders, notes, payments, client jobs (client names + jobs only), a read-only laptop status.
Never shared: vault, client logins/messages/files/notes/contact details, documents, passwords, clipboard, screenshots, settings. Nothing here deletes.
Every call is written to ~/.local/share/cobra-link/activity.log (tool name + short summary).
Turn on/off with `cobra-link on|off`. Writes go to the same files COBRA uses, so COBRA shows them at once.
"""
import asyncio, concurrent.futures, datetime as dt, hmac, importlib.machinery, importlib.util, json, os, pwd, re, secrets, \
    shutil, socket, sys, threading, time

from aiohttp import web

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
_l = importlib.machinery.SourceFileLoader("hudpim", pwd.getpwuid(os.getuid()).pw_dir + "/.local/bin/hud-pim")
_s = importlib.util.spec_from_loader("hudpim", _l)
pim = importlib.util.module_from_spec(_s); _l.exec_module(pim)
import clients as clmod, payments, vault                    # noqa: E402
from PySide6.QtCore import QObject                         # noqa: E402

HOST, PORT = "127.0.0.1", int(os.environ.get("COBRA_LINK_PORT", "47731"))
CONF = os.path.expanduser("~/.config/cobra-link")
LOGDIR = os.path.expanduser("~/.local/share/cobra-link")
LOG = f"{LOGDIR}/activity.log"
MAX_BODY = 256 * 1024
RATE = 60                                                  # calls per minute
VERSIONS = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
NAME_RE = re.compile(r"^[^/\\\x00]{1,80}$")


def token():
    os.makedirs(CONF, mode=0o700, exist_ok=True)
    p = f"{CONF}/token"
    if not os.path.exists(p):
        fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        os.write(fd, secrets.token_urlsafe(32).encode()); os.close(fd)
    return open(p).read().strip()


def log(tool, summary, ok=True):
    os.makedirs(LOGDIR, mode=0o700, exist_ok=True)
    try:
        if os.path.getsize(LOG) > 1_000_000:
            os.replace(LOG, LOG + ".1")
    except OSError:
        pass
    with open(LOG, "a") as f:
        f.write(f"{dt.datetime.now():%Y-%m-%d %H:%M:%S}  {'ok ' if ok else 'ERR'}  {tool:<15} {summary[:160]}\n")


class Oops(Exception):
    """A problem to tell the caller about (shown to Claude as a tool error)."""


# ── tasks & reminders ────────────────────────────────────────────────────────
def _task_out(t, now):
    return {"id": t["id"], "title": t["title"], "done": t["done"], "priority": t.get("prio", ""), "project": t.get("project", ""),
            "due": t["due"], "due_human": pim.human(t["due"], now) if t["due"] else "", "created": t["created"]}


def tasks_list(a):
    now = dt.datetime.now(); today = now.date().isoformat()
    ts = sorted(pim.load(pim.TASKS), key=pim.task_sort_key)
    if not a.get("include_done"):
        ts = [t for t in ts if not t["done"] or t["doneAt"][:10] == today]
    return [_task_out(t, now) for t in ts], f"{len(ts)} tasks"


def task_add(a):
    text = str(a.get("text", "")).strip()[:300]
    if not text:
        raise Oops("text is empty")
    try:
        t = pim.task_add(text)
    except SystemExit as e:
        raise Oops(str(e))
    return _task_out(t, dt.datetime.now()), f"+ {t['title']}"


def _due(s):
    s = str(s).strip()
    if not s:
        return ""
    when, rest = pim.parse_when(s.split())
    if when is None or rest:
        try:
            when = dt.date.fromisoformat(s) if len(s) == 10 else dt.datetime.fromisoformat(s)
        except ValueError:
            raise Oops(f"due: couldn't read {s!r} (try 'tomorrow 5pm', 'fri', '2026-12-20')")
    return when.isoformat(timespec="minutes") if isinstance(when, dt.datetime) else when.isoformat()


def task_update(a):
    tid = str(a.get("id", ""))
    with pim.locked(pim.TASKS) as items:
        t = next((t for t in items if t["id"] == tid), None)
        if not t:
            raise Oops(f"no task with id {tid!r} (use tasks_list)")
        if "title" in a and str(a["title"]).strip():
            t["title"] = str(a["title"]).strip()[:300]
        if "priority" in a:
            if a["priority"] not in ("high", "", "low"):
                raise Oops("priority must be 'high', 'low' or ''")
            t["prio"] = a["priority"]
        if "due" in a:
            t["due"] = _due(a["due"])
        if "done" in a:
            t["done"] = bool(a["done"])
            t["doneAt"] = dt.datetime.now().isoformat(timespec="seconds") if t["done"] else ""
        out = _task_out(t, dt.datetime.now())
    return out, f"~ {out['title']} " + ",".join(k for k in ("title", "priority", "due", "done") if k in a)


def reminders_list(a):
    now = dt.datetime.now()
    rs = [{"id": r["id"], "title": r["title"], "at": r["at"], "when": pim.human(dt.datetime.fromisoformat(r["at"]), now)}
          for r in pim.upcoming()]
    return rs, f"{len(rs)} reminders"


def reminder_add(a):
    text = str(a.get("text", "")).strip()[:300]
    try:
        r = pim.rem_add(text)
    except SystemExit as e:
        raise Oops(str(e))
    return {"id": r["id"], "title": r["title"], "at": r["at"], "when": pim.human(dt.datetime.fromisoformat(r["at"]))}, \
        f"+ {r['title']} @ {r['at']}"


# ── notes ────────────────────────────────────────────────────────────────────
def _note(name):
    name = str(name).strip()
    if name.endswith(".md"):
        name = name[:-3]
    if not NAME_RE.match(name) or name.startswith(".") or ".." in name:
        raise Oops("bad note name")
    return name, f"{pim.NOTES}/{name}.md"


def notes_list(a):
    q = str(a.get("search", "")).strip().lower()
    out = []
    for f in pim.notes_list():
        p = f"{pim.NOTES}/{f}"
        if q:
            try:
                if q not in f.lower() and q not in open(p, errors="replace").read(200_000).lower():
                    continue
            except OSError:
                continue
        out.append({"name": f[:-3], "modified": dt.datetime.fromtimestamp(os.path.getmtime(p)).isoformat(timespec="minutes"),
                    "size": os.path.getsize(p)})
    return out[:200], f"{len(out)} notes" + (f" for {q!r}" if q else "")


def note_read(a):
    name, p = _note(a.get("name", ""))
    try:
        return {"name": name, "text": open(p, errors="replace").read(400_000)}, name
    except FileNotFoundError:
        raise Oops(f"no note named {name!r} (use notes_list)")


def note_write(a):
    mode = a.get("mode", "append")
    text = str(a.get("text", ""))
    if len(text) > 200_000:
        raise Oops("text too long")
    title = str(a.get("name", "")).strip()
    name, p = _note(pim.slug(title) if mode == "create" else title)
    exists = os.path.exists(p)
    os.makedirs(pim.NOTES, exist_ok=True)
    if mode == "create":
        if exists:
            raise Oops(f"a note named {name!r} exists; use mode 'append' or 'replace'")
        body = text if text.lstrip().startswith("#") else f"# {title}\n\n{text}"
    elif not exists:
        raise Oops(f"no note named {name!r}; use mode 'create'")
    elif mode == "append":
        old = open(p, errors="replace").read()
        body = old + ("" if old.endswith("\n") or not old else "\n") + text + ("" if text.endswith("\n") else "\n")
    elif mode == "replace":
        os.makedirs(f"{pim.NOTES}/.trash", exist_ok=True)              # keep the old text, just in case
        shutil.copy2(p, f"{pim.NOTES}/.trash/{name} (before Duet {dt.datetime.now():%Y-%m-%d %H%M%S}).md")
        body = text
    else:
        raise Oops("mode must be 'create', 'append' or 'replace'")
    tmp = f"{p}.link.tmp"
    with open(tmp, "w") as f:
        f.write(body)
    os.replace(tmp, p)
    return {"name": name, "mode": mode, "chars": len(body)}, f"{mode} {name}"


# ── payments ─────────────────────────────────────────────────────────────────
class _Pay(payments.Payments):
    """COBRA's own payment logic; writes synchronously (the caller holds payments.flock())."""
    def _save(self):
        vault.write_bytes(payments.DATA, json.dumps(self._d, ensure_ascii=False).encode(), encrypt_=True)
        self._mt = payments._mtime()


_pay = None


def _payments(fn):
    global _pay
    if _pay is None:
        _pay = _Pay(None)
        _pay.toast.connect(lambda m: _pay._msgs.append(m))
    _pay._msgs = []
    with payments.flock():
        _pay._load(force=True)
        if _pay._d is None:
            raise Oops(_pay._err or "payments are locked")
        return fn(_pay)


def _pay_out(r):
    return {k: r[k] for k in ("id", "amount", "cur", "money", "cause", "who", "dir", "date", "paid", "note")} | \
        {"paid_on": r["paidOn"], "direction": "they owe me" if r["dir"] == "in" else "I owe them"}


def _pay_fields(a):
    f = {}
    for src, dst in (("amount", "amount"), ("currency", "cur"), ("cause", "cause"), ("who", "who"), ("date", "date"),
                     ("note", "note"), ("paid", "paid"), ("paid_on", "paidOn")):
        if src in a and a[src] is not None:
            f[dst] = a[src]
    if "direction" in a:
        d = str(a["direction"]).lower()
        if d not in ("in", "out"):
            raise Oops("direction must be 'in' (they pay me) or 'out' (I pay them)")
        f["dir"] = d
    return f


def payments_list(a):
    show = a.get("show", "open")
    if show not in ("open", "paid", "all"):
        raise Oops("show must be 'open', 'paid' or 'all'")
    rows = _payments(lambda p: p.rows(show, str(a.get("search", ""))))
    meta = _payments(lambda p: json.loads(p.meta()))
    return {"payments": [_pay_out(r) for r in rows], "owed_to_me": meta["owedToMe"], "i_owe": meta["iOwe"]}, \
        f"{len(rows)} {show}"


def payment_add(a):
    f = _pay_fields(a)
    if not f.get("cause") and not f.get("who"):
        raise Oops("give at least 'cause' or 'who'")

    def go(p):
        pid = p.add(json.dumps(f))
        if not pid:
            raise Oops("; ".join(m.lstrip("! ") for m in p._msgs) or "couldn't add")
        return _pay_out(json.loads(p.get(pid)))
    out = _payments(go)
    return out, f"+ {out['money']} {out['dir']} {out['who']} · {out['cause'][:40]}"


def payment_update(a):
    pid = str(a.get("id", ""))
    f = _pay_fields(a)

    def go(p):
        if not p._p(pid):
            raise Oops(f"no payment with id {pid!r} (use payments_list)")
        if not p.update(pid, json.dumps(f)):
            raise Oops("; ".join(m.lstrip("! ") for m in p._msgs) or "couldn't update")
        return _pay_out(json.loads(p.get(pid)))
    out = _payments(go)
    return out, f"~ {out['money']} {out['who']} " + ",".join(f)


# ── client jobs (names + jobs only: never logins, messages, files, notes, contact details) ─────────────
SHARE_KINDS = ("client", "project")


class _Cl(clmod.Clients):
    """COBRA's own client/job logic without the app parts; writes synchronously (the caller holds clients.flock())."""
    def __init__(self):
        QObject.__init__(self)
        self.x, self._lock, self._d, self._err, self._mt, self._writing = None, threading.RLock(), None, "", 0, 0

    def _save(self):
        vault.write_bytes(clmod.DATA, json.dumps(self._d, ensure_ascii=False).encode(), encrypt_=True)
        self._mt = clmod._mtime()


_cl = None


def _clients(fn):
    global _cl
    if _cl is None:
        _cl = _Cl()
        _cl.toast.connect(lambda m: _cl._msgs.append(m))
    _cl._msgs = []
    with clmod.flock():
        _cl._load(force=True)
        if _cl._d is None:
            raise Oops(_cl._err or "clients are locked")
        return fn(_cl)


def _shared(cl):
    return [c for c in cl._d["clients"] if c["kind"] in SHARE_KINDS]


def _find(cl, who):
    who = str(who or "").strip()
    cs = _shared(cl)
    hit = [c for c in cs if c["id"] == who] or [c for c in cs if c["name"].lower() == who.lower()] \
        or [c for c in cs if who.lower() in c["name"].lower()]
    if len(hit) != 1:
        names = ", ".join(c["name"] for c in hit[:8]) if hit else "none"
        raise Oops(f"client {who!r}: {'no match' if not hit else 'several match: ' + names} (use clients_list)")
    return hit[0]


def _job_out(c, j):
    lab = clmod.due_label(j["due"])[0] if j["due"] and j["status"] != "done" else ""
    return {"client_id": c["id"], "client": c["name"], "job_id": j["id"], "title": j["title"], "status": j["status"],
            "status_label": clmod.LABEL[j["status"]], "due": j["due"], "due_label": lab, "for": j.get("who", ""),
            "what_they_asked": j["ask"][:3000], "what_i_did": j["work"][:3000],
            "steps": [{"text": st["t"], "done": st["done"]} for st in j["steps"]],
            "files": [f["name"] for f in c["files"] if f.get("job") == j["id"]],
            "done_on": dt.date.fromtimestamp(j["done_at"]).isoformat() if j.get("done_at") else ""}


def clients_list(a):
    def go(cl):
        out = []
        for c in _shared(cl):
            op = [j for j in c["jobs"] if j["status"] != "done"]
            out.append({"id": c["id"], "name": c["name"], "kind": c["kind"], "archived": c["status"] == "archived",
                        "site": clmod.host(c["site"]), "open_jobs": len(op), "late_jobs": sum(clmod.due_label(j["due"])[1] < 0 for j in op)})
        return sorted(out, key=lambda r: (r["archived"], not r["open_jobs"], r["name"].lower()))
    out = _clients(go)
    return out, f"{len(out)} clients"


def client_jobs_list(a):
    def go(cl):
        cs = [_find(cl, a["client"])] if a.get("client") else [c for c in _shared(cl) if c["status"] != "archived"]
        rows = [(c, j) for c in cs for j in c["jobs"] if a.get("include_done") or j["status"] != "done"]
        rows.sort(key=lambda r: (r[1]["status"] == "done", clmod.due_key(r[1]["due"]), -r[1]["updated"]))
        return [_job_out(c, j) for c, j in rows[:300]]
    out = _clients(go)
    return out, f"{len(out)} jobs" + (f" for {a['client']}" if a.get("client") else "")


def client_job_add(a):
    title = str(a.get("title", "")).strip()[:300]
    if not title:
        raise Oops("title is empty")
    ask = str(a.get("what_they_asked", "")).strip()[:40000]

    def go(cl):
        c = _find(cl, a.get("client"))
        jid = cl.addJob(c["id"], title + ("\n" + ask if ask else ""))
        if not jid:
            raise Oops("couldn't add the job")
        return _job_out(c, cl._in(c, "jobs", jid))
    out = _clients(go)
    return out, f"+ {out['client']}: {out['title'][:60]}"


def client_job_update(a):
    st = a.get("status")
    if st is not None and st not in clmod.STATUSES:
        raise Oops("status must be one of " + ", ".join(clmod.STATUSES))
    f = {k: a[k] for k in ("title", "due") if k in a}
    f |= {dst: a[src] for src, dst in (("for", "who"), ("what_they_asked", "ask"), ("what_i_did", "work")) if src in a}

    def go(cl):
        c = _find(cl, a.get("client_id"))
        j = cl._in(c, "jobs", str(a.get("job_id", "")))
        if not j:
            raise Oops(f"no job {a.get('job_id')!r} for {c['name']} (use client_jobs_list)")
        if f and not cl.updateJob(c["id"], j["id"], json.dumps(f)):
            raise Oops("due: " + ("; ".join(m.lstrip("! ") for m in cl._msgs) or "couldn't read the date"))
        if st:
            cl.setStatus(c["id"], j["id"], st)
        c = cl._c(c["id"])
        return _job_out(c, cl._in(c, "jobs", j["id"]))
    out = _clients(go)
    return out, f"~ {out['client']}: {out['title'][:50]} " + ",".join([*a.keys() - {"client_id", "job_id"}])


# ── laptop (read only) ───────────────────────────────────────────────────────
def laptop_status(a):
    def rd(p):
        try: return open(p).read().strip()
        except OSError: return ""
    mem = dict((l.split(":")[0], int(l.split()[1])) for l in open("/proc/meminfo") if l.split()[0][:-1] in ("MemTotal", "MemAvailable"))
    du = shutil.disk_usage(os.path.expanduser("~"))
    up = int(float(rd("/proc/uptime").split()[0] or 0))
    s = socket.socket(socket.AF_UNIX)
    try:
        s.settimeout(1); s.connect(os.environ.get("HUD_COMMAND_SOCK") or f"{os.environ.get('XDG_RUNTIME_DIR', '/run/user/1000')}/hud-command.sock"); cobra = True
    except OSError:
        cobra = False
    finally:
        s.close()
    return {"battery_percent": int(rd("/sys/class/power_supply/BAT0/capacity") or -1), "battery": rd("/sys/class/power_supply/BAT0/status"),
            "plugged_in": rd("/sys/class/power_supply/AC/online") == "1", "uptime": f"{up // 3600}h {up % 3600 // 60}m",
            "memory_used_gb": round((mem["MemTotal"] - mem["MemAvailable"]) / 1048576, 1), "memory_total_gb": round(mem["MemTotal"] / 1048576, 1),
            "disk_free_gb": round(du.free / 1e9, 1), "cobra_running": cobra, "local_time": dt.datetime.now().isoformat(timespec="minutes")}, "status"


def overview(a):
    now = dt.datetime.now(); today = now.date().isoformat()
    open_t = pim.open_tasks()
    od = [t for t in open_t if t["due"] and t["due"][:10] < today]
    td = [t for t in open_t if t["due"] and t["due"][:10] == today]
    try:
        meta = _payments(lambda p: json.loads(p.meta()))
        pay = {"unpaid_owed_to_me": meta["owedToMe"], "unpaid_i_owe": meta["iOwe"], "unpaid_count": meta["open"]}
    except Oops as e:
        pay = {"error": str(e)}
    try:
        jobs = [j for j in client_jobs_list({})[0] if j["due"] and j["due"][:10] <= today]
    except Oops as e:
        jobs = {"error": str(e)}
    return {"today": today, "client_jobs_due_or_late": jobs, "open_tasks": len(open_t), "overdue": [_task_out(t, now) for t in od],
            "due_today": [_task_out(t, now) for t in td], "next_reminders": reminders_list({})[0][:5],
            "payments": pay, "laptop": laptop_status({})[0]}, "overview"


# ── MCP plumbing ─────────────────────────────────────────────────────────────
S, I, B, A = {"type": "string"}, {"type": "integer"}, {"type": "boolean"}, {"type": "number"}
PAYF = {"amount": {"type": ["number", "string"], "description": "e.g. 45000, '45k', '1.5 lakh'"},
        "currency": {**S, "description": "PKR, USD, EUR, GBP, AED, SAR, CAD, AUD, INR. Default: the one used most."},
        "cause": {**S, "description": "what the payment is for"},
        "who": {**S, "description": "the other person or company"},
        "direction": {"type": "string", "enum": ["in", "out"], "description": "in = they pay me, out = I pay them"},
        "date": {**S, "description": "date added (editable): '2026-12-01', 'yesterday', '12 dec'. Default today."},
        "paid": B, "paid_on": {**S, "description": "date it was paid, when paid=true (default today)"}, "note": S}
RO, RW = {"readOnlyHint": True}, {"readOnlyHint": False, "destructiveHint": False}
TOOLS = {
    "overview": (overview, "Today at a glance: overdue and due-today tasks, next reminders, unpaid payment totals, laptop status.", {}, RO),
    "tasks_list": (tasks_list, "List COBRA tasks (open ones plus those finished today).", {"include_done": B}, RO),
    "task_add": (task_add, "Add a task. Plain text; a date/time at the start or end sets the due date "
                 "('call Ali tomorrow 5pm'), '!high' / '!low' sets priority, '+word' sets a project.", {"text": S}, RW, ["text"]),
    "task_update": (task_update, "Change a task: title, done, priority ('high'|'low'|''), due ('fri 3pm', '2026-12-20', '' to clear).",
                    {"id": S, "title": S, "done": B, "priority": S, "due": S}, RW, ["id"]),
    "reminders_list": (reminders_list, "Upcoming reminders (they pop up on the laptop at that time).", {}, RO),
    "reminder_add": (reminder_add, "Add a reminder that pops up on the laptop: 'tomorrow 9am dentist', '18:30 call mom', 'in 2h tea'.",
                     {"text": S}, RW, ["text"]),
    "notes_list": (notes_list, "List notes (markdown files), newest first. Optional search in names and text.", {"search": S}, RO),
    "note_read": (note_read, "Read a note by name.", {"name": S}, RO, ["name"]),
    "note_write": (note_write, "Write a note. mode 'create' (new note, name = title), 'append' (add to the end, default) or "
                   "'replace' (whole text; the old text is kept in the note trash).",
                   {"name": S, "text": S, "mode": {"type": "string", "enum": ["create", "append", "replace"]}}, RW, ["name", "text"]),
    "payments_list": (payments_list, "Payments added by hand: money people owe me (in) and money I owe (out). "
                      "show 'open' (not paid, default), 'paid' or 'all'; optional search.",
                      {"show": {"type": "string", "enum": ["open", "paid", "all"]}, "search": S}, RO),
    "payment_add": (payment_add, "Add a payment.", PAYF, RW, ["amount"]),
    "payment_update": (payment_update, "Change a payment, e.g. mark it paid (paid=true) or fix the date added.", {"id": S, **PAYF}, RW, ["id"]),
    "clients_list": (clients_list, "Clients and projects (names, site, open/late job counts). No logins or contact details.", {}, RO),
    "client_jobs_list": (client_jobs_list, "Jobs given by clients (the Clients page): title, status (todo | doing | waiting = waiting on "
                         "them | done), due, who it's for, what they asked, what I did, steps. Optional client (name or id); "
                         "open jobs only unless include_done.", {"client": S, "include_done": B}, RO),
    "client_job_add": (client_job_add, "Add a job for a client. title may end with a deadline ('fix footer fri 3pm') and "
                       "'@name' for who does it. what_they_asked = the client's request text.",
                       {"client": S, "title": S, "what_they_asked": S}, RW, ["client", "title"]),
    "client_job_update": (client_job_update, "Change a client job: status (todo|doing|waiting|done), title, due ('fri 3pm', '' to clear), "
                          "for (who does it), what_they_asked, what_i_did.",
                          {"client_id": S, "job_id": S, "status": {"type": "string", "enum": ["todo", "doing", "waiting", "done"]},
                           "title": S, "due": S, "for": S, "what_they_asked": S, "what_i_did": S}, RW, ["client_id", "job_id"]),
    "laptop_status": (laptop_status, "Read-only: battery, memory, free disk, uptime, whether COBRA is running.", {}, RO),
}
INSTRUCTIONS = ("COBRA is the user's personal command centre on their laptop. Planner tasks (tasks_*), client jobs (client_*), "
                "reminders, notes and payments here are the "
                "same ones the user sees in COBRA; changes show up there at once. Nothing can be deleted through this link. "
                "Ask the user before adding payments or replacing a note.")


def tool_list():
    out = []
    for name, (fn, desc, props, ann, *req) in TOOLS.items():
        schema = {"type": "object", "properties": props, "additionalProperties": False}
        if req:
            schema["required"] = req[0]
        out.append({"name": name, "description": desc, "inputSchema": schema,
                    "annotations": {**ann, "openWorldHint": False, "title": name.replace("_", " ")}})
    return out


POOL = concurrent.futures.ThreadPoolExecutor(max_workers=1, thread_name_prefix="link")   # one change at a time
_calls = []


async def rpc(msg):
    if not isinstance(msg, dict) or msg.get("jsonrpc") != "2.0" or "method" not in msg:
        return {"jsonrpc": "2.0", "id": None, "error": {"code": -32600, "message": "invalid request"}}
    mid, m, p = msg.get("id"), msg["method"], msg.get("params") or {}
    if mid is None:                                          # notification
        return None
    ok = lambda r: {"jsonrpc": "2.0", "id": mid, "result": r}
    if m == "initialize":
        v = p.get("protocolVersion")
        ci = p.get("clientInfo") or {}
        log("connect", f"{str(ci.get('name', '?'))[:40]} {str(ci.get('version', ''))[:20]}")
        return ok({"protocolVersion": v if v in VERSIONS else VERSIONS[0], "capabilities": {"tools": {"listChanged": False}},
                   "serverInfo": {"name": "cobra", "title": "COBRA", "version": "1.0"}, "instructions": INSTRUCTIONS})
    if m == "ping":
        return ok({})
    if m == "tools/list":
        return ok({"tools": tool_list()})
    if m == "tools/call":
        name, args = p.get("name"), p.get("arguments") or {}
        if name not in TOOLS or not isinstance(args, dict):
            return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32602, "message": f"unknown tool {name!r}"}}
        now = time.time()
        _calls[:] = [t for t in _calls if now - t < 60]
        if len(_calls) >= RATE:
            return ok({"content": [{"type": "text", "text": "Too many calls; wait a minute."}], "isError": True})
        _calls.append(now)
        try:
            res, summ = await asyncio.get_running_loop().run_in_executor(POOL, TOOLS[name][0], args)
            log(name, summ)
            return ok({"content": [{"type": "text", "text": json.dumps(res, ensure_ascii=False)}], "isError": False})
        except Oops as e:
            log(name, str(e), False)
            return ok({"content": [{"type": "text", "text": str(e)}], "isError": True})
        except Exception as e:
            log(name, f"{e.__class__.__name__}", False)
            return ok({"content": [{"type": "text", "text": f"COBRA error: {e.__class__.__name__}"}], "isError": True})
    return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": f"method not found: {m}"}}


def make_app(tok):
    async def mcp(req):
        if not hmac.compare_digest(req.match_info["tok"].encode(), tok.encode()):
            await asyncio.sleep(0.5)
            raise web.HTTPNotFound()
        if req.method != "POST":
            return web.Response(status=405, headers={"Allow": "POST"})
        if req.content_length and req.content_length > MAX_BODY:
            raise web.HTTPRequestEntityTooLarge(max_size=MAX_BODY, actual_size=req.content_length)
        try:
            body = json.loads(await req.content.read(MAX_BODY + 1) or b"null")
        except ValueError:
            return web.json_response({"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "parse error"}}, status=400)
        if isinstance(body, list):
            out = [r for r in [await rpc(x) for x in body[:20]] if r]
        else:
            out = await rpc(body)
        return web.json_response(out) if out else web.Response(status=202)

    async def nothing(req):
        await asyncio.sleep(0.5)
        raise web.HTTPNotFound()

    app = web.Application(client_max_size=MAX_BODY)
    app.router.add_route("*", "/{tok}/mcp", mcp)
    app.router.add_route("*", "/{tail:.*}", nothing)
    return app


if __name__ == "__main__":
    web.run_app(make_app(token()), host=HOST, port=PORT, access_log=None, print=None)
