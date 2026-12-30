"""Ask COBRA what it can do: "can you …?" / "how do I …?" → the matching features, or an honest "no".
Also: `features` (everything, by area), `unused` (what you've never used, after the tracking period)."""
import re, time

import features as FT

HELP = [("can you … ?  ·  how do I … ?", "Ask in plain words: COBRA shows the feature that does it, or says it can't", "can you "),
        ("features", "Everything COBRA can do, in one list", "features"),
        ("unused", "Features you've never used (review after 30 days)", "unused")]

GROUP = "COBRA can do this"


def _hook(op, **kw):
    return dict({"type": "hook", "mod": "features", "op": op}, **kw)


def item(x, f, sub=None, score=90, group=GROUP, key=None):
    how = FT.how_text(f)
    hint = (f"open: {how}" if f["how"].startswith("view:") else f"type:  {how}") if f["how"] else "just type it"
    return x.s._item("help", f["title"], sub or f"{hint}   ·   {f['desc']}", "help-about", FT.action(f), group, score,
                     key=key or f"feat:{f['id']}", ctrl={"label": "Hide from tips", **_hook("hide", id=f["id"])})


def prefix(x, t, low):
    I = x.s._item
    if low in ("features", "feature list", "what can you do", "what can cobra do", "what can you do?", "what can cobra do?", "abilities"):
        return [item(x, f, score=100 - i * 0.1) for i, f in enumerate(FT.FEATS)]
    if low in ("unused", "unused features", "features unused", "never used"):
        days, un = FT.days_tracked(), FT.unused()
        if days < FT.REVIEW_DAYS:
            ready = time.strftime("%d %b", time.localtime(FT._load()["since"] + FT.REVIEW_DAYS * 86400))
            head = I("info", f"Tracking for {int(days)} day(s) — full review ready on {ready}",
                     f"{len(FT.FEATS) - len(un)} of {len(FT.FEATS)} features used so far · nothing is sent anywhere", "view-statistics",
                     {"type": "noop"}, "Unused", 101, key="feat:unused-head")
        else:
            head = I("info", f"{len(un)} features unused in {int(days)} days",
                     "Enter tries one · Ctrl+Enter hides it from tips · tell Claude which to remove for good", "view-statistics",
                     {"type": "noop"}, "Unused", 101, key="feat:unused-head")
        return [head] + [item(x, f, group="Unused", score=100 - i * 0.1) for i, f in enumerate(un)]
    if not FT.is_question(t):
        return None
    found = FT.match(t, 5)
    top = found[0][0] if found else 0
    hits = [(s, f) for s, f in found if s >= max(0.5, top * 0.6)]     # only the strong ones: one clear answer beats five maybes
    q = t.strip().rstrip("?")
    ask = I("ai", f"Ask the assistant:  {q}", "it knows COBRA's features too · Enter asks", "claude-desktop", {"type": "fill", "text": "@ " + t},
            "Not it?", 1, key="feat:ask")
    if not hits:
        return [I("info", "No COBRA feature for that (that I know of)", "Enter asks the assistant instead — it can often do it with commands",
                  "dialog-information", {"type": "fill", "text": "@ " + t}, "COBRA", 100, key="feat:none")]
    return [item(x, f, score=100 - i) for i, (s, f) in enumerate(hits)] + [ask]


def merge(x, t, low):
    """Normal search: if what you typed describes a feature (and isn't already its command), show it under the real results."""
    if len(low) < 4 or FT.is_question(t):
        return []
    hits = FT.match(t, 2)
    return [item(x, f, group="Features", score=30 + min(s, 1.5) * 10) for s, f in hits if s >= 1.0 and not f["rx"].search(t)][:2]


def run(x, a, it):
    if a.get("op") == "hide":
        FT.hide(a.get("id", ""))
        x.s.toast.emit("hidden from tips")
        return "requery"
    return None
