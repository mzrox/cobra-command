"""Launcher commands: focus blocks and weekly hours (also what the AI uses through her `cobra` tool).

  focus 50 [label]   start a focus block (Do Not Disturb on)      focus stop · focus +10
  hours / time week  tracked hours this week, per project
"""
import json
import re

HELP = [
    ("focus 50 [label]  ·  focus stop", "Focus block: Do Not Disturb until it ends · focus +10 adds time", "focus 50 "),
    ("hours  ·  time week", "Tracked hours this week, per project", "hours"),
]


def prefix(x, t, low):
    I = x.s._item
    m = re.match(r"^focus(?:\s+(.*))?$", low)
    if m:
        arg = (m.group(1) or "").strip()
        pomo = x.ctx.get("pomo")
        st = json.loads(pomo.state()) if pomo else {}
        if arg in ("stop", "end", "off", "cancel"):
            return [I("focus", "Stop the focus block", "minutes so far still count" if st.get("running") else "no focus block running",
                      "chronometer", {"type": "hook", "mod": "focusweek", "op": "stop"}, "Focus", 100)]
        mm = re.match(r"^\+\s*(\d+)", arg)
        if mm:
            return [I("focus", f"Add {mm.group(1)} min to the focus block", "", "chronometer",
                      {"type": "hook", "mod": "focusweek", "op": "extend", "min": int(mm.group(1))}, "Focus", 100)]
        mm = re.match(r"^(\d+)\s*(?:m|min|mins|minutes)?\s*(.*)$", arg)
        mins, label = (int(mm.group(1)), mm.group(2).strip()) if mm else (25, arg)
        label = (t.split(None, 2)[2] if mm and len(t.split(None, 2)) > 2 else label) or "Focus"
        sub = (f"running: {st.get('label')} — Enter replaces it" if st.get("running") else "Do Not Disturb until it ends")
        return [I("focus", f"Focus {mins} min" + (f" · {label}" if label != "Focus" else ""), sub, "chronometer",
                  {"type": "hook", "mod": "focusweek", "op": "start", "min": mins, "label": label}, "Focus", 100)]
    if low in ("hours", "time week", "week hours", "hours this week", "tt week"):
        tt = x.ctx.get("tt")
        if not tt:
            return None
        st = json.loads(tt.state())
        out = [I("time", f"This week  {st.get('weekDur', '0m')} tracked", f"today {st.get('todayDur', '0m')} · focus {st.get('focusWeek', 0)} min",
                 "chronometer", {"type": "view", "arg": "work"}, "Hours", 100)]
        for i, p in enumerate(st.get("projects", [])[:10]):
            out.append(I("time", f"{p['name']}  {p['dur']}", ("client: " + p["client"]) if p.get("client") else "last 7 days",
                         "folder-development", {"type": "view", "arg": "work"}, "Hours", 99 - i * 0.1, key=f"hours:{p['name']}"))
        return out
    return None


def run(x, a, it):
    pomo = x.ctx.get("pomo")
    if not pomo:
        return "wait"
    op = a.get("op")
    if op == "start":
        pomo.start(int(a.get("min", 25)), a.get("label", "Focus"))
    elif op == "stop":
        pomo.stop()
    elif op == "extend":
        pomo.extend(int(a.get("min", 5)))
    return "keep"
