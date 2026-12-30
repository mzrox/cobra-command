#!/usr/bin/env python3
"""COBRA Command — tasks · reminders · notes backend (shared hud-pim data)."""
import datetime as dt, fcntl, importlib.machinery, importlib.util, json, os, shutil, sys

from PySide6.QtCore import QFileSystemWatcher, QObject, QTimer, Signal, Slot
from PySide6.QtGui import QColor, QFont, QSyntaxHighlighter, QTextCharFormat
from PySide6.QtQuick import QQuickTextDocument
import re

import vault

_l = importlib.machinery.SourceFileLoader("pim", os.path.expanduser("~/.local/bin/hud-pim"))
_s = importlib.util.spec_from_loader("pim", _l)
pim = importlib.util.module_from_spec(_s); _l.exec_module(pim)
SNIPS = f"{os.environ.get('HUD_PIM_DIR') or pim.DATA}/snippets.json"   # [{id, name, text, uses}] — encrypted at rest (vault.py)


class snips_locked:
    """Like pim.locked, but snippets go through the vault (tasks/reminders/notes stay plain: hud-pim CLI and remindd read them)."""
    def __enter__(self):
        d = os.path.dirname(SNIPS)
        os.makedirs(d, exist_ok=True)
        self.lk = open(f"{d}/.lock", "w"); fcntl.flock(self.lk, fcntl.LOCK_EX)
        self.items = vault.load_json(SNIPS, [])
        if not isinstance(self.items, list):
            self.items = []
        return self.items

    def __exit__(self, *e):
        try:
            if not e[0]:
                vault.save_json(SNIPS, self.items)
        finally:
            fcntl.flock(self.lk, fcntl.LOCK_UN); self.lk.close()


def expand_snippet(text, clip=None):
    """{date} {time} {clipboard} → values. clip() is only called when {clipboard} is used (it blocks)."""
    now = dt.datetime.now()
    text = text.replace("{date}", now.strftime("%Y-%m-%d")).replace("{time}", now.strftime("%H:%M"))
    if "{clipboard}" in text:
        text = text.replace("{clipboard}", clip() if clip else "")
    return text


def fmt(color, bold=False, strike=False):
    f = QTextCharFormat(); f.setForeground(QColor(color))
    if bold: f.setFontWeight(QFont.Bold)
    if strike: f.setFontStrikeOut(True)
    return f


class Markdown(QSyntaxHighlighter):
    RULES = [(re.compile(r"^#{1,6} .*"), fmt("#22d3ee", True)),
             (re.compile(r"^\s*[-*+] \[[xX]\] .*"), fmt("#3a4757", strike=True)),
             (re.compile(r"^\s*(?:[-*+]|\d+\.) (?:\[ \] )?"), fmt("#22d3ee", True)),
             (re.compile(r"\*\*[^*]+\*\*"), fmt("#ffffff", True)),
             (re.compile(r"`[^`]+`"), fmt("#ffb547")),
             (re.compile(r"https?://\S+"), fmt("#67e8f9")),
             (re.compile(r"^> .*"), fmt("#6e7f93")),
             (re.compile(r"^\s*- \d\d \w{3} \d\d:\d\d ·"), fmt("#6e7f93"))]

    def highlightBlock(self, text):
        for rx, f in self.RULES:
            for m in rx.finditer(text):
                self.setFormat(m.start(), m.end() - m.start(), f)


class ThemedMarkdown(QSyntaxHighlighter):
    """v2 frontend: same rules as Markdown, colours from the QML theme (passed as JSON)."""

    def __init__(self, doc, c):
        super().__init__(doc)
        self.rules = [(re.compile(r"^#{1,6} .*"), fmt(c.get("head", "#f6f2f1"), True)),
                      (re.compile(r"^#{1,6} "), fmt(c.get("mark", "#f7693b"), True)),
                      (re.compile(r"^\s*[-*+] \[[xX]\] .*"), fmt(c.get("done", "#6d6866"), strike=True)),
                      (re.compile(r"^\s*(?:[-*+]|\d+\.) (?:\[ \] )?"), fmt(c.get("mark", "#f7693b"), True)),
                      (re.compile(r"\*\*[^*]+\*\*"), fmt(c.get("strong", "#f6f2f1"), True)),
                      (re.compile(r"`[^`]+`"), fmt(c.get("code", "#f0bb3b"))),
                      (re.compile(r"https?://\S+"), fmt(c.get("link", "#65b2f1"))),
                      (re.compile(r"^> .*"), fmt(c.get("quote", "#989291"))),
                      (re.compile(r"^\s*- (?:\d\d \w{3} )?\d\d:\d\d ·"), fmt(c.get("quote", "#989291")))]

    def highlightBlock(self, text):
        for rx, f in self.rules:
            for m in rx.finditer(text):
                self.setFormat(m.start(), m.end() - m.start(), f)


class Pim(QObject):
    changed = Signal()

    def __init__(self):
        super().__init__()
        os.makedirs(pim.DATA, exist_ok=True); os.makedirs(pim.NOTES, exist_ok=True)
        self.w = QFileSystemWatcher([pim.DATA, pim.NOTES])
        self.deb = QTimer(singleShot=True, interval=150); self.deb.timeout.connect(self.changed)
        self.w.directoryChanged.connect(lambda *_: self.deb.start())
        self.clock = QTimer(interval=30000); self.clock.timeout.connect(self.changed); self.clock.start()

    # ── reads (JSON strings; QML parses) ──
    @Slot(result=str)
    def tasks(self):
        now = dt.datetime.now(); today = now.date().isoformat()
        out = []
        for t in sorted(pim.load(pim.TASKS), key=pim.task_sort_key):
            if t["done"] and t["doneAt"][:10] != today: continue       # finished today stay visible, struck through
            d = t["due"]
            sec = "done" if t["done"] else "overdue" if d and d[:10] < today else "today" if d and d[:10] == today \
                else "upcoming" if d else "someday"
            out.append({**t, "section": sec, "when": pim.human(d, now) if d else ""})
        order = ["overdue", "today", "upcoming", "someday", "done"]
        out.sort(key=lambda t: order.index(t["section"]))
        return json.dumps(out)

    @Slot(result=str)
    def reminders(self):
        now = dt.datetime.now()
        rs = sorted(pim.load(pim.REMS), key=lambda r: r["at"])
        up = [{**r, "when": pim.human(dt.datetime.fromisoformat(r["at"]), now), "left": pim.until(r["at"], now)}
              for r in rs if not r["fired"]]
        past = [{**r, "when": pim.human(dt.datetime.fromisoformat(r["at"]), now), "left": ""}
                for r in rs if r["fired"]][-4:][::-1]
        return json.dumps({"up": up, "past": past})

    @Slot(result=str)
    def notes(self):
        out = []
        for f in pim.notes_list():
            p = f"{pim.NOTES}/{f}"
            try: body = open(p, errors="replace").read(600)
            except OSError: continue
            lines = [l.strip("#-*> ").strip() for l in body.splitlines() if l.strip()]
            snippet = " · ".join(lines[1:3]) if len(lines) > 1 else ""
            age = dt.datetime.now() - dt.datetime.fromtimestamp(os.path.getmtime(p))
            ago = "now" if age.seconds < 60 and not age.days else f"{age.seconds // 60}m" if age.seconds < 3600 and not age.days \
                else f"{age.seconds // 3600}h" if not age.days else f"{age.days}d"
            out.append({"name": f[:-3], "snippet": snippet[:90], "ago": ago})
        return json.dumps(out)

    @Slot(result=str)
    def stats(self):
        s = pim.summary()
        return json.dumps({"open": s["open"], "today": s["today"], "notes": len(pim.notes_list()),
                           "rems": len(pim.upcoming())})

    @Slot(QObject)
    def highlight(self, qdoc):
        self._hl = Markdown(qdoc.textDocument())

    @Slot(QObject, str)
    def highlightThemed(self, qdoc, colors):
        """v2: markdown highlighting with theme colours (JSON {head, mark, done, strong, code, link, quote})."""
        try: c = json.loads(colors or "{}")
        except ValueError: c = {}
        self._hls = getattr(self, "_hls", [])
        self._hls.append(ThemedMarkdown(qdoc.textDocument(), c))

    # ── writes ──
    @Slot(str, result=str)
    def capture(self, text):
        text = text.strip()
        if not text: return ""
        head, _, rest = text.partition(" ")
        try:
            if head.lower() in ("r", "remind", "r:") and rest:
                r = pim.rem_add(rest); return f"◷  {r['title']} · {pim.human(dt.datetime.fromisoformat(r['at']))}"
            if head.lower() in ("n", "note", "n:") and rest:
                p = pim.note_path(rest)
                if not os.path.exists(p): open(p, "w").write(f"# {rest}\n\n")
                return "note:" + os.path.basename(p)[:-3]
            t = pim.task_add(rest if head.lower() in ("t", "task", "t:") and rest else text)
            return f"✓  {t['title']}" + (f" · {pim.human(t['due'])}" if t["due"] else "")
        except SystemExit as e:
            return f"!  {e}"

    @Slot(str)
    def toggleTask(self, tid):
        with pim.locked(pim.TASKS) as items:
            for t in items:
                if t["id"] == tid:
                    t["done"] = not t["done"]
                    t["doneAt"] = dt.datetime.now().isoformat(timespec="seconds") if t["done"] else ""

    @Slot(str, str)
    def renameTask(self, tid, title):
        if title.strip(): pim.task_set(tid, title=title.strip())

    @Slot(str, str)
    def setTaskPrio(self, tid, prio):
        """v2: priority "high" | "" | "low"."""
        if prio in ("high", "", "low"): pim.task_set(tid, prio=prio)

    @Slot(str)
    def deleteTask(self, tid):
        with pim.locked(pim.TASKS) as items:
            items[:] = [t for t in items if t["id"] != tid]

    @Slot(str)
    def deleteReminder(self, rid):
        with pim.locked(pim.REMS) as items:
            items[:] = [r for r in items if r["id"] != rid]
        pim.poke_daemon()

    @Slot(str, result=str)
    def readNote(self, name):
        try: return open(f"{pim.NOTES}/{name}.md").read()
        except OSError: return ""

    @Slot(str, str)
    def writeNote(self, name, text):
        p = f"{pim.NOTES}/{name}.md"
        tmp = p + ".tmp"
        with open(tmp, "w") as f: f.write(text)
        os.replace(tmp, p)

    @Slot(result=str)
    def newNote(self):
        base = f"Note {dt.datetime.now():%d %b %H%M}"
        name, n = base, 2
        while os.path.exists(f"{pim.NOTES}/{name}.md"): name = f"{base} {n}"; n += 1
        open(f"{pim.NOTES}/{name}.md", "w").write(f"# {name}\n\n")
        return name

    @Slot(str, str, result=str)
    def renameNote(self, name, new):
        """v2: rename a note file. Returns the new name ('' if it can't be renamed)."""
        new = " ".join(new.replace("/", "-").split()).strip(". ")
        if not new or new == name: return name if new == name else ""
        src, dst = f"{pim.NOTES}/{name}.md", f"{pim.NOTES}/{new}.md"
        if not os.path.exists(src) or os.path.exists(dst): return ""
        try: os.replace(src, dst)
        except OSError: return ""
        return new

    @Slot(str)
    def trashNote(self, name):
        os.makedirs(f"{pim.NOTES}/.trash", exist_ok=True)
        try: shutil.move(f"{pim.NOTES}/{name}.md", f"{pim.NOTES}/.trash/{name}.md")
        except OSError: pass

    # ── snippets (text expander) ──
    @Slot(result=str)
    def snippets(self):
        """All snippets, most used first, then by name."""
        items = [s for s in (vault.load_json(SNIPS, []) or []) if isinstance(s, dict) and s.get("id")]
        items.sort(key=lambda s: (-int(s.get("uses", 0)), s.get("name", "").lower()))
        return json.dumps([{"id": s["id"], "name": s.get("name", ""), "text": s.get("text", ""), "uses": int(s.get("uses", 0))}
                           for s in items], ensure_ascii=False)

    @Slot(str, str, result=str)
    def addSnippet(self, name, text):
        import uuid
        s = {"id": uuid.uuid4().hex[:8], "name": name.strip() or "Snippet", "text": text, "uses": 0}
        with snips_locked() as items:
            items.append(s)
        return s["id"]

    @Slot(str, str, str)
    def updateSnippet(self, sid, name, text):
        with snips_locked() as items:
            for s in items:
                if s.get("id") == sid:
                    s["name"] = name.strip() or s.get("name") or "Snippet"; s["text"] = text

    @Slot(str)
    def deleteSnippet(self, sid):
        with snips_locked() as items:
            items[:] = [s for s in items if s.get("id") != sid]

    def useSnippet(self, sid):
        """Count a use (ranking). Plain method — called from search."""
        with snips_locked() as items:
            for s in items:
                if s.get("id") == sid:
                    s["uses"] = int(s.get("uses", 0)) + 1
