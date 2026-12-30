#!/usr/bin/env python3
"""See and use desktop app windows through the accessibility layer (AT-SPI), like a person would.

  desktop_ax.py apps                 apps that have windows
  desktop_ax.py look <app>           numbered buttons, fields, links, text in that app's front window
  desktop_ax.py press <n>            click item n from the last look
  desktop_ax.py type <n> <text>      put text into field n
  desktop_ax.py read <n>             full text of item n
  desktop_ax.py focus <n>            move keyboard focus to item n

Runs as its own process so a stuck app can never freeze COBRA. Item numbers live in ~/.cache/cobra-ai/ax.json.
"""
import json, os, sys, warnings
warnings.simplefilter("ignore")

import gi
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi

CACHE = os.path.expanduser("~/.cache/cobra-ai/ax.json")
ACT = {"push button", "toggle button", "check box", "radio button", "menu item", "check menu item", "radio menu item",
       "link", "entry", "password text", "combo box", "list item", "page tab", "slider", "spin button", "menu",
       "tree item", "table cell", "button", "switch", "icon"}
TEXT = {"label", "static", "heading", "paragraph", "text", "status bar", "notification", "alert", "caption"}
MAX = 160


def apps():
    d = Atspi.get_desktop(0)
    out = []
    for i in range(d.get_child_count()):
        a = d.get_child_at_index(i)
        if not a:
            continue
        try:
            wins = [a.get_child_at_index(j) for j in range(min(a.get_child_count(), 12))]
            titles = [w.get_name() for w in wins if w and w.get_name()]           # an app's top-level children are its windows
        except Exception:
            continue
        if titles:
            out.append((i, a.get_name() or "?", titles))
    return out


def states(x):
    try:
        return x.get_state_set()
    except Exception:
        return None


def find_app(q):
    q = q.lower().strip()
    best = None
    for i, name, titles in apps():
        hay = [name.lower()] + [t.lower() for t in titles]
        score = 3 if name.lower() == q else 2 if q in name.lower() else 1 if any(q in t for t in hay) else 0
        if score and (not best or score > best[0]):
            best = (score, i, name)
    return best


def front_window(a):
    wins = []
    for j in range(a.get_child_count()):
        w = a.get_child_at_index(j)
        if w:
            wins.append((j, w))
    for j, w in wins:
        s = states(w)
        if s and s.contains(Atspi.StateType.ACTIVE):
            return j, w
    return wins[-1] if wins else (None, None)


def value_of(x):
    try:
        n = Atspi.Text.get_character_count(x)
        if n:
            return Atspi.Text.get_text(x, 0, min(n, 300))
    except Exception:
        pass
    return ""


def look(q):
    hit = find_app(q)
    if not hit:
        names = ", ".join(sorted({n for _, n, _ in apps()}))
        return f"no open app matches '{q}'. Open apps: {names or 'none (is the app running?)'}", False
    _, ai, name = hit
    a = Atspi.get_desktop(0).get_child_at_index(ai)
    wj, w = front_window(a)
    if w is None:
        return f"{name} has no window", False
    refs, lines = {}, [f"App: {name}  ·  Window: {w.get_name()}"]
    seen_text = set()

    def walk(x, path, depth):
        if len(refs) >= MAX or depth > 40:
            return
        try:
            role, nm = x.get_role_name(), (x.get_name() or "").strip()
            s = states(x)
        except Exception:
            return
        if s and not s.contains(Atspi.StateType.SHOWING) and depth > 1:
            return
        if role in ACT or (s and s.contains(Atspi.StateType.EDITABLE) and role not in ("document web", "document frame")):
            n = len(refs) + 1
            refs[n] = [ai, wj] + path
            val = value_of(x) if role in ("entry", "password text", "text", "combo box", "spin button") else ""
            if role == "password text":
                val = "•••" if val else ""
            extra = ""
            if s and s.contains(Atspi.StateType.CHECKED):
                extra += " [checked]"
            if s and s.contains(Atspi.StateType.SELECTED):
                extra += " [selected]"
            if s and not s.contains(Atspi.StateType.ENABLED):
                extra += " [disabled]"
            lines.append(f"[{n}] {role} \"{nm}\"" + (f" = \"{val}\"" if val else "") + extra)
        elif role in TEXT and nm and nm not in seen_text and len(seen_text) < 60:
            seen_text.add(nm)
            lines.append(f"    {nm[:200]}")
        try:
            kids = x.get_child_count()
        except Exception:
            kids = 0
        for k in range(min(kids, 400)):
            try:
                c = x.get_child_at_index(k)
            except Exception:
                c = None
            if c:
                walk(c, path + [k], depth + 1)

    walk(w, [], 0)
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    json.dump({"app": name, "refs": refs}, open(CACHE, "w"))
    if not refs:
        lines.append("(no buttons or fields found — the app may not support accessibility; use keyboard shortcuts or run_command)")
    return "\n".join(lines), True


def resolve(n):
    try:
        c = json.load(open(CACHE))
        path = c["refs"][str(int(n))]
    except Exception:
        return None, "unknown item number — run 'look <app>' first"
    x = Atspi.get_desktop(0)
    for i in path:
        try:
            x = x.get_child_at_index(int(i))
        except Exception:
            x = None
        if x is None:
            return None, "that item is gone (the window changed) — run 'look' again"
    return x, ""


def press(n):
    x, err = resolve(n)
    if not x:
        return err, False
    nm = x.get_name() or x.get_role_name()
    try:
        k = Atspi.Action.get_n_actions(x)
        names = [(Atspi.Action.get_name(x, i) or "").lower() for i in range(k)]
        for want in ("click", "press", "activate", "toggle", "jump", "open", "select"):
            if want in names:
                Atspi.Action.do_action(x, names.index(want))
                return f"pressed \"{nm}\" — run 'look' again to see the result", True
        if k:
            Atspi.Action.do_action(x, 0)
            return f"pressed \"{nm}\" ({names[0]}) — run 'look' again to see the result", True
    except Exception:
        pass
    try:
        Atspi.Component.grab_focus(x)
        return f"\"{nm}\" can't be clicked; focused it instead", True
    except Exception as e:
        return f"couldn't press \"{nm}\": {e}", False


def type_(n, text):
    x, err = resolve(n)
    if not x:
        return err, False
    try:
        if Atspi.EditableText.set_text_contents(x, text):
            return f"typed into \"{x.get_name() or x.get_role_name()}\"", True
    except Exception:
        pass
    try:
        Atspi.EditableText.insert_text(x, 0, text, len(text))
        return f"typed into \"{x.get_name() or x.get_role_name()}\"", True
    except Exception as e:
        return f"that item doesn't take text ({e.__class__.__name__}); press it or pick an entry field", False


def read(n):
    x, err = resolve(n)
    if not x:
        return err, False
    t = value_of(x)
    if not t:
        try:
            t = Atspi.Text.get_text(x, 0, -1)
        except Exception:
            t = ""
    return (t or x.get_name() or x.get_description() or "(no text)")[:6000], True


def focus(n):
    x, err = resolve(n)
    if not x:
        return err, False
    try:
        Atspi.Component.grab_focus(x)
        return "focused", True
    except Exception as e:
        return f"couldn't focus: {e}", False


def main(argv):
    if not argv:
        return "say apps, look <app>, press <n>, type <n> <text>, read <n> or focus <n>", False
    cmd, rest = argv[0].lower(), argv[1:]
    if cmd in ("apps", "list"):
        a = apps()
        return ("\n".join(f"{n}: " + " | ".join(t[:80] for t in ts[:4]) for _, n, ts in a) or "no app windows found"), True
    if cmd in ("look", "see", "show"):
        return look(" ".join(rest)) if rest else ("say which app, e.g. look dolphin", False)
    if cmd in ("press", "click"):
        return press(rest[0]) if rest else ("which item number?", False)
    if cmd in ("type", "fill", "write"):
        return type_(rest[0], " ".join(rest[1:])) if len(rest) >= 2 else ("say type <n> <text>", False)
    if cmd == "read":
        return read(rest[0]) if rest else ("which item number?", False)
    if cmd == "focus":
        return focus(rest[0]) if rest else ("which item number?", False)
    return f"unknown desktop command '{cmd}'", False


if __name__ == "__main__":
    out, ok = main(sys.argv[1:])
    print(out)
    sys.exit(0 if ok else 1)
