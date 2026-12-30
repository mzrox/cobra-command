"""COBRA: "ask your own stuff" — one local search over what you keep in COBRA, for the assistant.

Sources (read when asked, never indexed in the background, nothing leaves the laptop):
  notes (~/Notes), journal, Planner tasks, client jobs (what they asked / what was done / steps) + client notes and messages,
  payments, Me locker document titles/notes (only while the locker is unlocked), call notes.
Never: passwords / logins' secrets, sealed client notes, file contents of encrypted documents.
search(ctx, q) → [(score, item)] best first; item = {kind, title, date, where, text}. as_context() formats hits for the model.
"""
import datetime as dt, glob, json, math, os, re, time
from collections import Counter

MONTHS = {m.lower(): i for i, m in enumerate(["January", "February", "March", "April", "May", "June", "July", "August",
                                              "September", "October", "November", "December"], 1)}
MONTHS.update({k[:3]: v for k, v in list(MONTHS.items())})
STOP = set("a an the and or of to in on for with at by from is are was were be been i me my we our you your it its this that what "
           "when where which who how did do does have has had about any there their they them can could would should will "
           "tell show find give list all some much many last".split())


def tokens(s):
    return [w for w in re.findall(r"[a-z0-9][a-z0-9'+.-]*", (s or "").lower()) if w not in STOP and len(w) > 1]


def _iso(ts):
    try:
        return dt.date.fromtimestamp(ts).isoformat() if ts else ""
    except (OverflowError, OSError, ValueError):
        return ""


def gather(ctx):
    """Everything searchable, as small text items. Reads memory where the app already has it loaded."""
    out = []
    add = lambda kind, title, date, where, text: out.append({"kind": kind, "title": title or "", "date": date or "",
                                                              "where": where, "text": re.sub(r"\s+\n", "\n", text or "").strip()})
    # notes
    try:
        nd = ctx["search"].pim_notes_dir()
        for p in glob.glob(os.path.join(glob.escape(nd), "**", "*.md"), recursive=True)[:800]:
            if "/." in p[len(nd):]:
                continue
            try:
                with open(p, errors="replace") as f:
                    t = f.read(6000)
                add("note", os.path.basename(p)[:-3], _iso(os.path.getmtime(p)), "Notes", t)
            except OSError:
                pass
    except Exception:
        pass
    # journal (encrypted at rest; vault decrypts)
    try:
        import journal
        j = ctx.get("journal")
        for p in sorted(glob.glob(os.path.join(glob.escape(journal.JDIR), "????-??-??.md")))[-400:]:
            d = os.path.basename(p)[:-3]
            t = j.read(d) if j is not None else ""
            if t.strip():
                add("journal", "Journal " + d, d, "Journal", t[:5000])
    except Exception:
        pass
    # Planner tasks
    try:
        for tk in json.loads(ctx["pim"].tasks()):
            add("task", tk["title"], (tk.get("doneAt") or "")[:10] or "", "Planner",
                ("done" if tk.get("done") else "open") + (f", {tk['when']}" if tk.get("when") else "") + (f", project {tk['project']}" if tk.get("project") else ""))
    except Exception:
        pass
    # clients: jobs, notes, messages (no logins, no sealed notes)
    cl = ctx.get("clients")
    if cl is not None and cl.ready():
        from clients import sites_of
        with cl._lock:
            for c in (cl._d or {}).get("clients", []):
                where = ("Client " if c["kind"] == "client" else "Me · ") + c["name"]
                sites = " ".join(sites_of(c))
                for jb in c["jobs"]:
                    steps = "; ".join(("[x] " if s["done"] else "[ ] ") + s["t"] for s in jb["steps"])
                    body = "\n".join(b for b in (f"status: {jb['status']}" + (f", done {_iso(jb.get('done_at'))}" if jb.get("done_at") else "")
                                                 + (f", due {jb['due']}" if jb.get("due") else "") + (f", done by {jb['who']}" if jb.get("who") else ""),
                                                 "asked: " + jb["ask"] if jb["ask"].strip() else "", "done: " + jb["work"] if jb["work"].strip() else "",
                                                 "steps: " + steps if steps else "", "site: " + sites if sites else "") if b)
                    add("job", jb["title"], _iso(jb.get("done_at") or jb.get("updated") or jb.get("created")), where, body)
                for n in c["notes"]:
                    if not n.get("sealed"):
                        add("client note", n["title"], _iso(n.get("updated") or n.get("created")), where, n["text"][:4000])
                for m in c["messages"]:
                    add("message", m["title"], _iso(m.get("updated") or m.get("created")), where, m["text"][:3000])
    # payments
    pay = ctx.get("pay")
    if pay is not None and pay.ready():
        for r in pay.rows("all"):
            who = (r["who"] + " pays me") if r["dir"] == "in" else ("I pay " + r["who"]) if r["who"] else "I pay"
            add("payment", f"{r['money']} {r['cause']}", r["date"], "Payments",
                f"{who}; added {r['dateLabel']}; " + (f"paid {r['paidOn']}" if r["paid"] else "not paid yet") + (f"; invoice {r['inv']}" if r.get("inv") else ""))
    # Me locker: titles / notes / expiry only, and only while it is open
    docs = ctx.get("docs")
    try:
        rows = docs.find("") if docs is not None else None
        for r in rows or []:
            add("document", r["title"], "", "Me locker",
                f"{r['catLabel']} · {r['filename']}" + (f" · expires {r['expiryLabel']}" if r.get("expiryLabel") else "") + (f"\n{r['notes']}" if r.get("notes") else ""))
    except Exception:
        pass
    # call notes
    calls = ctx.get("calls")
    if calls is not None:
        try:
            for c in calls.all_records():
                todo = "; ".join(t["t"] for t in c.get("todos", []))
                add("call", c.get("title") or "Call", _iso(c.get("started")), "Call notes",
                    (c.get("summary") or "") + (f"\nto-dos: {todo}" if todo else "") + "\n" + (c.get("transcript") or "")[:4000])
        except Exception:
            pass
    return out


def _month_filter(q):
    """'in october' / 'last month' → (year, month) or None."""
    low = q.lower()
    today = dt.date.today()
    if "last month" in low:
        d = today.replace(day=1) - dt.timedelta(days=1)
        return d.year, d.month
    if "this month" in low:
        return today.year, today.month
    for w in re.findall(r"[a-z]+", low):
        if w not in MONTHS:
            continue
        if len(w) == 3 and not re.search(rf"\b(in|during|since|of|from)\s+{w}\b", low):     # "may", "mar": only "in may"
            continue
        if True:
            m = MONTHS[w]
            y = today.year if m <= today.month else today.year - 1
            ym = re.search(rf"{w}\w*\s+(20\d\d)", low)
            return (int(ym.group(1)) if ym else y), m
    return None


def search(ctx, q, k=8, items=None):
    items = gather(ctx) if items is None else items
    qt = set(tokens(q))
    ym = _month_filter(q)
    if ym:
        qt -= {w for w in qt if w in MONTHS or w.isdigit()}
    if not qt and not ym:
        return []
    toks = [set(tokens(f"{it['title']} {it['where']} {it['text']}")) for it in items]
    n = len(items) or 1
    df = Counter(t for ts in toks for t in ts)
    idf = {t: math.log(1 + n / c) for t, c in df.items()}
    scored = []
    for it, ts in zip(items, toks):
        s = sum(idf.get(t, 0) for t in qt & ts)
        title = set(tokens(it["title"] + " " + it["where"]))
        s += 0.6 * sum(idf.get(t, 0) for t in qt & title)                    # names / titles count more
        if ym:
            if it["date"][:7] == f"{ym[0]}-{ym[1]:02d}":
                s += 2.5 if qt else 3
            elif qt:
                s *= 0.35
            else:
                continue
        if s > 0:
            scored.append((s / (1 + 0.15 * math.log(1 + len(ts))), it))
    scored.sort(key=lambda x: -x[0])
    if not scored:
        return []
    best = scored[0][0]
    return [x for x in scored[:k] if x[0] >= best * 0.25]


def as_context(hits, limit=5200):
    out, used = [], 0
    for _, it in hits:
        head = f"[{it['kind']} · {it['where']}" + (f" · {it['date']}" if it["date"] else "") + f"] {it['title']}"
        body = it["text"][:900]
        block = head + ("\n" + body if body else "")
        if used + len(block) > limit:
            break
        out.append(block)
        used += len(block)
    return "\n\n".join(out)


PERSONAL = re.compile(r"\b(did i|have i|i did|i've|my|mine|me|when did|what did|who did|how much|owe|owes|paid|invoice|client|job|call|"
                      r"note|journal|task|document|passport|told|said|asked|last (week|month)|this (week|month)|yesterday)\b", re.I)


def looks_personal(q):
    return bool(PERSONAL.search(q or ""))
