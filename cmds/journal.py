"""Launcher: `j <text>` appends to today's journal · `journal` opens it · `habit <name>` checks a habit today · `habits` opens habits."""
import re

HELP = [("j <text>", "Add a line to today's journal (private)", "j "),
        ("journal  ·  habits", "Open the journal / habit tracker (Organize tab)", "journal"),
        ("habit <name>", "Check a habit for today", "habit ")]


def prefix(x, t, low):
    jr = x.ctx.get("journal") if getattr(x, "ctx", None) else None
    if jr is None:
        return None
    I = x.s._item
    m = re.match(r"^j\s+(.+)$", t, re.S)
    if m:
        txt = " ".join(m.group(1).split())
        return [I("capture", f"Journal:  {txt[:120]}", "Enter adds it to today's entry  ·  private, stays on this machine", "story-editor",
                  {"type": "hook", "mod": "journal", "op": "append", "text": txt}, "Journal", 100, key="journal:append",
                  ctrl={"label": "Add and open the journal", "type": "hook", "mod": "journal", "op": "append", "text": txt, "open": True})]
    if low in ("journal", "diary", "jrnl"):
        return [I("view", "Open today's journal", "Organize → Journal  ·  mood, tags, weekly review", "story-editor",
                  {"type": "hook", "mod": "journal", "op": "open", "page": "journal"}, "Journal", 100, key="journal:open")]
    if low in ("habits", "habit"):
        rows = [I("view", "Open the habit tracker", "Organize → Habits", "view-calendar-tasks",
                  {"type": "hook", "mod": "journal", "op": "open", "page": "habits"}, "Habits", 100, key="journal:habits")]
        for i, h in enumerate(__import__("json").loads(jr.habits())):
            rows.append(I("action", ("✓ " if h["today"] else "") + h["name"],
                          f"{'done today' if h['today'] else 'Enter checks it for today'}  ·  {h['streak']} day streak  ·  {h['month']}% this month",
                          "checkbox", {"type": "hook", "mod": "journal", "op": "habit", "name": h["name"]}, "Habits", 99 - i, key="habit:" + h["id"]))
        return rows
    m = re.match(r"^habit\s+(.+)$", t, re.I)
    if m:
        name = m.group(1).strip()
        h = jr.find_habit(name)
        if not h:
            return [I("info", f"No habit “{name}”", "add habits in Organize → Habits", "view-calendar-tasks",
                      {"type": "hook", "mod": "journal", "op": "open", "page": "habits"}, "Habits", 100, key="habit:none")]
        return [I("action", f"Check “{h['name']}” for today", "Enter marks it done", "checkbox",
                  {"type": "hook", "mod": "journal", "op": "habit", "name": h["name"]}, "Habits", 100, key="habit:" + h["id"])]
    return None


def run(x, a, it):
    jr = x.ctx.get("journal")
    if jr is None:
        return "wait"
    op = a.get("op")
    if op == "append":
        jr.append(a.get("text", ""))
        x.s.toast.emit("✎  added to today's journal")
        if a.get("open"):
            jr.requestOpen("journal")
            x.s.viewRequest.emit("organize")
        return "clear"
    if op == "open":
        jr.requestOpen(a.get("page", "journal"))
        x.s.viewRequest.emit("organize")
        return "clear"
    if op == "habit":
        x.s.toast.emit(jr.check_habit(a.get("name", "")))
        return "clear"
    return "wait"
