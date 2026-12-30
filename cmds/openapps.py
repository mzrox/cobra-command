"""Launcher: `stick` (backend openapps.py, ctx `openapps`).

`stick` → every open window, the one you were just in first · `stick name` narrows it. Enter sticks it on top of everything, or unsticks it.
"""
import re

HELP = [("stick <window>", "Keep a window on top of everything, on every desktop  ·  again to unstick", "stick ")]


def prefix(x, t, low):
    m = re.match(r"^(?:un)?stick(?:\s+(.*))?$", low)
    if not m or (getattr(x, "ctx", None) or {}).get("openapps") is None:
        return None
    q = (m.group(1) or "").strip()

    def go():
        I, out = x.s._item, []
        for wid, title, icon, *_ in x._kwin_windows(q):
            if title != "COBRA Command":
                out.append(I("window", title, "Enter sticks it on top, or unsticks it", icon or "window", {"type": "hook", "mod": "openapps", "op": "stick", "id": wid.split("_", 1)[-1]},
                             "Stick a window", 100 - len(out) * 0.1, key="stick:" + wid))
        return out or [I("info", f"No open window matches “{q}”" if q else "Nothing else is open", "", "window", {"type": "noop"}, "Stick a window", 100)]
    return go


def run(x, a, it):
    d = (getattr(x, "ctx", None) or {}).get("openapps")
    if d is not None and a.get("op") == "stick":
        d.toggleStick(a["id"])
        return "hide"
    return "wait"
