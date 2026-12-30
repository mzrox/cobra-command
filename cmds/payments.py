"""Launcher: payments (backend payments.py, ctx `pay`). `pay` / `payments` → what's not paid · `pay+ 45k logo from Ali` → add one."""
import json

HELP = [("pay", "Payments not paid yet, both ways  ·  ↵ marks paid", "pay"),
        ("pay+ 45k logo from Ali", "Add a payment  ·  “to Hamza” = you pay", "pay+ ")]


def _p(x):
    return (getattr(x, "ctx", None) or {}).get("pay")


def _view(I, title="Open Payments", sub="Ctrl+M", score=1):
    return I("view", title, sub, "wallet", {"type": "view", "arg": "payments"}, "Payments", score, key="view:payments")


def prefix(x, t, low):
    p = _p(x)
    if p is None:
        return None
    I = x.s._item
    if low.startswith("pay+"):
        txt = t.strip()[4:].strip()
        if not p.ready():
            p.activate()
            return [I("info", "Opening payments…", "try again in a second", "wallet", {"type": "noop"}, "Payments", 100)]
        q = json.loads(p.quick(txt)) if txt else {}
        if not q:
            return [I("info", "Add a payment…", "amount first: 45k logo from Ali  ·  5000 rs to Hamza for rent", "wallet", {"type": "noop"}, "Payments", 100)]
        who = (q["who"] + " pays you") if q["dir"] == "in" and q["who"] else ("you pay " + q["who"]) if q["who"] else ("someone pays you" if q["dir"] == "in" else "you pay")
        return [I("payment", f"Add {q['money']}", "  ·  ".join(b for b in (who, q["cause"], "today") if b), "list-add",
                  {"type": "hook", "mod": "payments", "op": "add", "f": q}, "Payments", 100, key="payadd")]
    if low not in ("pay", "payments", "payment", "owed", "owe", "unpaid"):
        return None
    if not p.ready():
        p.activate()
        return [_view(I, "Open Payments", "loading…", 100)]
    m = json.loads(p.meta())
    out = []
    for i, r in enumerate(p.rows("open")[:30]):
        who = (r["who"] + " pays you") if r["dir"] == "in" else ("you pay " + r["who"]) if r["who"] else "you pay"
        out.append(I("payment", f"{'+' if r['dir'] == 'in' else '−'} {r['money']}  {r['cause']}", f"{who}  ·  added {r['dateLabel']}  ·  ↵ marks paid",
                     "wallet", {"type": "hook", "mod": "payments", "op": "paid", "id": r["id"]}, "Not paid", 99 - i * 0.1, key="pay:" + r["id"],
                     ctrl={"label": "Open Payments", "type": "view", "arg": "payments"}))
    sub = "  ·  ".join(b for b in (f"owed to you {m['owedToMe']}" if m["owedToMe"] else "", f"you owe {m['iOwe']}" if m["iOwe"] else "") if b)
    out.append(_view(I, "Open Payments", sub or "nothing open", 1 if out else 100))
    return out


def merge(x, t, low):
    """Normal search: payments whose cause / person / note / amount match."""
    p = _p(x)
    if len(low) < 3 or p is None:
        return []
    if not p.ready():
        p.activate()
        return []
    I, out = x.s._item, []
    for i, r in enumerate(p.rows("all", low)[:12]):
        who = (r["who"] + " pays you") if r["dir"] == "in" else ("you pay " + r["who"]) if r["who"] else "you pay"
        hit = low in r["cause"].lower() or low in r["who"].lower()
        out.append(I("payment", f"{'+' if r['dir'] == 'in' else '−'} {r['money']}  {r['cause']}",
                     "  ·  ".join(b for b in (who, "paid " + r["paidOn"] if r["paid"] else "not paid", "added " + r["dateLabel"]) if b),
                     "wallet", {"type": "hook", "mod": "payments", "op": "show", "id": r["id"]}, "Payments", (64 if hit else 50) - (10 if r["paid"] else 0) - i * 0.1,
                     key="pay:" + r["id"], alt=None if r["paid"] else {"label": "Mark paid", "type": "hook", "mod": "payments", "op": "paid", "id": r["id"]}))
    return out


def run(x, a, it):
    p = _p(x)
    if p is None:
        return "wait"
    if a.get("op") == "add":
        if p.add(json.dumps(a["f"])):
            x.s.toast.emit("payment added")
            return "clear"
        return "wait"
    if a.get("op") == "show":
        p.show(a["id"])
        x.s.viewRequest.emit("payments")
        return "wait"
    if a.get("op") == "paid":
        p.setPaid(a["id"], True)
        return "requery"
    return "wait"
