"""COBRA Command — universal search: apps, settings, actions, calculator, files, folders, tasks, notes,
reminders, clipboard, emoji, processes, Wi-Fi, Bluetooth, shell commands and the web."""
import ast, glob, json, math, operator, os, re, shlex, subprocess, threading, time, unicodedata, urllib.parse
import configparser, traceback

from PySide6.QtCore import QObject, Signal, Slot

from system import HOME, sh, spawn
import features

DATA = f"{HOME}/.local/share/hud-pim"
FREQ = f"{DATA}/frecency.json"

WEB = {
    "g": ("Google", "https://www.google.com/search?q={}", "web-browser"),
    "yt": ("YouTube", "https://www.youtube.com/results?search_query={}", "youtube"),
    "gh": ("GitHub", "https://github.com/search?q={}", "github"),
    "wiki": ("Wikipedia", "https://en.wikipedia.org/w/index.php?search={}", "wikipedia"),
    "aur": ("AUR", "https://aur.archlinux.org/packages?K={}", "archlinux"),
    "aw": ("Arch Wiki", "https://wiki.archlinux.org/index.php?search={}", "archlinux"),
    "maps": ("Google Maps", "https://www.google.com/maps/search/{}", "maps"),
    "tr": ("Translate", "https://translate.google.com/?sl=auto&tl=en&text={}", "translate"),
    "gpt": ("ChatGPT", "https://chatgpt.com/?q={}", "chatgpt"),
    "rd": ("Reddit", "https://www.reddit.com/search/?q={}", "reddit"),
}


def score(q, *fields):
    """Fuzzy score of query q against fields (higher is better, 0 = no match)."""
    q = q.lower().strip()
    if not q:
        return 0
    best = 0
    for i, f in enumerate(fields):
        if not f:
            continue
        f = f.lower()
        weight = 1.0 if i == 0 else 0.6
        if f == q:
            s = 100
        elif f.startswith(q):
            s = 90 - min(len(f) - len(q), 20) * 0.3
        elif re.search(r"(^|[\s\-_./])" + re.escape(q), f):
            s = 75
        elif q in f:
            s = 60
        elif len(q) >= 3 and q.replace("-", "") in f.replace("-", "").replace(" ", ""):
            s = 62 if f.replace("-", "").startswith(q.replace("-", "")) else 52   # "wifi" ↔ "Wi-Fi & Networking"
        else:
            words = q.split()
            if len(words) > 1 and all(w in f for w in words):
                s = 55
            else:
                s = 0
                if i == 0 and len(q) >= 2:                     # subsequence from a word start ("ff" → firefox, "vsc" → visual studio code)
                    for m in re.finditer(r"(^|[\s\-_./])" + re.escape(q[0]), f):
                        it = iter(f[m.end() - 1:])
                        if all(ch in it for ch in q):
                            s = 38; break
        best = max(best, s * weight)
    return best


# ── calculator ───────────────────────────────────────────────────────────────
_OPS = {ast.Add: operator.add, ast.Sub: operator.sub, ast.Mult: operator.mul, ast.Div: operator.truediv,
        ast.Pow: operator.pow, ast.Mod: operator.mod, ast.FloorDiv: operator.floordiv, ast.USub: operator.neg, ast.UAdd: operator.pos}
_FUN = {k: getattr(math, k) for k in ("sqrt", "sin", "cos", "tan", "log", "log10", "log2", "exp", "floor", "ceil", "factorial")}
_FUN.update(abs=abs, round=round, pi=math.pi, e=math.e)


def _ev(n):
    if isinstance(n, ast.Expression):
        return _ev(n.body)
    if isinstance(n, ast.Constant) and isinstance(n.value, (int, float)):
        return n.value
    if isinstance(n, ast.BinOp) and type(n.op) in _OPS:
        a, b = _ev(n.left), _ev(n.right)
        if isinstance(n.op, ast.Pow) and abs(b) > 1000:
            raise ValueError
        return _OPS[type(n.op)](a, b)
    if isinstance(n, ast.UnaryOp) and type(n.op) in _OPS:
        return _OPS[type(n.op)](_ev(n.operand))
    if isinstance(n, ast.Name) and n.id in _FUN and not callable(_FUN[n.id]):
        return _FUN[n.id]
    if isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and callable(_FUN.get(n.func.id)):
        return _FUN[n.func.id](*[_ev(a) for a in n.args])
    raise ValueError


def quick_calc(expr):
    e = expr.replace("^", "**").replace("×", "*").replace("÷", "/").replace(",", "")
    e = re.sub(r"(\d+(?:\.\d+)?)\s*%\s*of\s*(\d+(?:\.\d+)?)", r"(\1/100*\2)", e)
    v = _ev(ast.parse(e, mode="eval"))
    if isinstance(v, float):
        if v.is_integer() and abs(v) < 1e15:
            v = int(v)
        else:
            v = float(f"{v:.10g}")
    return f"{v:,}" if isinstance(v, int) and abs(v) >= 10000 else str(v)


def looks_math(t):
    return bool(re.fullmatch(r"[\d\s+\-*/().,^%×÷]+|.*\d.*%\s*of\s*\d.*|(sqrt|sin|cos|tan|log|exp|abs|round|factorial)\(.*", t)) \
        and bool(re.search(r"\d", t)) and bool(re.search(r"[+\-*/^%×÷(]|of", t))


def looks_units(t):
    return bool(re.search(r"\d.*\b(to|in|as)\b\s+\S+$", t)) or t.startswith("=")


# ── apps & settings ──────────────────────────────────────────────────────────
def desktop_dirs():
    dirs = [f"{HOME}/.local/share/applications", f"{HOME}/.local/share/flatpak/exports/share/applications",
            "/var/lib/flatpak/exports/share/applications"]
    for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":"):
        dirs.append(os.path.join(d, "applications"))
    out = []
    for d in dirs:
        if os.path.isdir(d) and d not in out:
            out.append(d)
    return out


def load_apps():
    apps, seen = [], set()
    for d in desktop_dirs():
        for path in glob.glob(f"{d}/**/*.desktop", recursive=True):
            did = os.path.relpath(path, d).replace("/", "-")
            if did in seen:
                continue
            seen.add(did)
            cp = configparser.RawConfigParser(strict=False, interpolation=None)
            cp.optionxform = str
            try:
                cp.read(path, encoding="utf-8")
                e = cp["Desktop Entry"]
            except Exception:
                continue
            if e.get("Type", "Application") != "Application" or e.get("Hidden") == "true":
                continue
            only, notin = e.get("OnlyShowIn", ""), e.get("NotShowIn", "")
            if (only and "KDE" not in only) or "KDE" in notin:
                continue
            if did.startswith("kcm_mobile"):
                continue
            kcm = did.startswith("kcm_") or "systemsettings kcm_" in e.get("Exec", "")
            if e.get("NoDisplay") == "true" and not kcm:
                continue
            apps.append({"id": did, "path": path, "name": e.get("Name", did), "generic": e.get("GenericName", ""),
                         "comment": e.get("Comment", ""), "keywords": e.get("Keywords", "").replace(";", " "),
                         "icon": e.get("Icon", "application-x-executable"), "kcm": kcm,
                         "exec": e.get("Exec", "")})
    return apps


# ── built-in actions ─────────────────────────────────────────────────────────
ACTIONS = [
    # id, title, keywords, icon, kind of action, confirm?
    ("lock", "Lock screen", "lock screen away", "system-lock-screen", ("power", "lock"), False),
    ("sleep", "Sleep", "suspend sleep", "system-suspend", ("power", "sleep"), False),
    ("logout", "Log out", "logout log out sign out", "system-log-out", ("power", "logout"), True),
    ("reboot", "Restart", "restart reboot", "system-reboot", ("power", "reboot"), True),
    ("shutdown", "Shut down", "shutdown shut down power off poweroff turn off", "system-shutdown", ("power", "shutdown"), True),
    ("wifi", "Toggle Wi-Fi", "wifi wi-fi wireless network internet", "network-wireless", ("toggle", "wifi"), False),
    ("bt", "Toggle Bluetooth", "bluetooth bt", "preferences-system-bluetooth", ("toggle", "bt"), False),
    ("dnd", "Toggle Do Not Disturb", "dnd do not disturb notifications quiet focus", "notifications-disabled", ("toggle", "dnd"), False),
    ("night", "Toggle night light", "night light night color blue light warm", "redshift-status-on", ("toggle", "night"), False),
    ("caffeine", "Toggle caffeine (keep awake)", "caffeine keep awake no sleep inhibit coffee", "caffeine-cup-full", ("toggle", "caffeine"), False),
    ("mute", "Mute / unmute sound", "mute unmute sound audio silence", "audio-volume-muted", ("toggle", "mute"), False),
    ("play", "Play / pause music", "play pause music media song", "media-playback-start", ("media", "PlayPause"), False),
    ("next", "Next track", "next track skip song", "media-skip-forward", ("media", "Next"), False),
    ("prev", "Previous track", "previous track back song", "media-skip-backward", ("media", "Previous"), False),
    ("shot", "Screenshot — select area", "screenshot screen capture snip print", "spectacle", ("spawn", ["spectacle", "-r"]), False),
    ("shotfull", "Screenshot — whole screen", "screenshot full screen capture print", "spectacle", ("spawn", ["spectacle", "-f"]), False),
    ("trash", "Empty trash", "empty trash bin recycle", "user-trash-full", ("spawn", ["gio", "trash", "--empty"]), True),
    ("term", "Open terminal", "terminal console shell kitty", "utilities-terminal", ("terminal", ""), False),
    ("files", "Open home folder", "files home folder dolphin explorer", "user-home", ("open", HOME), False),
    ("dl", "Open Downloads", "downloads folder", "folder-download", ("open", f"{HOME}/Downloads"), False),
    ("settings", "System Settings", "settings preferences control panel", "preferences-system", ("spawn", ["systemsettings"]), False),
    ("monitor", "System monitor", "task manager system monitor processes", "utilities-system-monitor", ("view", "system"), False),
    ("openapps", "Open apps", "open apps windows running manage stick pin always on top", "preferences-system-windows", ("view", "apps"), False),
    ("payments", "Payments", "payments money owe owed paid unpaid debt", "wallet", ("view", "payments"), False),
    ("convert", "Convert files", "convert file format image video audio document pdf jpg png webp mp4 mp3", "document-export", ("view", "convert"), False),
    ("clip", "Clipboard history", "clipboard history paste copied", "edit-paste", ("view", "clipboard"), False),
    ("organize", "Tasks, reminders & notes", "tasks todo reminders notes organizer board", "view-task", ("view", "organize"), False),
    ("clearclip", "Clear clipboard history", "clear clipboard history", "edit-clear-history", ("clearclip", ""), True),
    ("quit", "Quit COBRA Command", "quit exit close command", "application-exit", ("quit", ""), False),
]


def emoji_table():
    out = []
    for lo, hi in ((0x1F300, 0x1F5FF), (0x1F600, 0x1F64F), (0x1F680, 0x1F6FF), (0x1F900, 0x1F9FF), (0x1FA70, 0x1FAFF), (0x2600, 0x26FF), (0x2700, 0x27BF)):
        for cp in range(lo, hi + 1):
            try:
                out.append((chr(cp), unicodedata.name(chr(cp)).lower()))
            except ValueError:
                pass
    return out


class Search(QObject):
    results = Signal(int, str)      # generation, json [items]
    toast = Signal(str)
    output = Signal(str, str)       # title, text (shell output / long text)
    viewRequest = Signal(str)
    hideRequest = Signal()
    previewReady = Signal()
    previewData = Signal(int, str)  # token from previewAsync, preview json

    def __init__(self, system, pim):
        super().__init__()
        self.sys, self.pim = system, pim
        self.gen = 0
        self.apps = load_apps()
        self.emoji = None
        try:
            self.freq = json.load(open(FREQ))
        except Exception:
            self.freq = {}
        self.view = "home"
        self._prefixed = False
        from extras import Extras
        self.x = Extras(self)

    # ── frecency ──
    def bump(self, key):
        f = self.freq.get(key, {"n": 0, "t": 0})
        f["n"] += 1; f["t"] = time.time()
        self.freq[key] = f
        try:
            tmp = FREQ + ".tmp"
            json.dump(self.freq, open(tmp, "w")); os.replace(tmp, FREQ)
        except OSError:
            pass

    def boost(self, key):
        f = self.freq.get(key)
        if not f:
            return 0
        age_days = (time.time() - f["t"]) / 86400
        return min(f["n"], 30) * (2.0 if age_days < 1 else 1.2 if age_days < 7 else 0.6)

    @Slot(result=str)
    def frequent(self):
        ranked = sorted((a for a in self.apps if not a["kcm"]), key=lambda a: -self.boost("app:" + a["id"]))
        top = [a for a in ranked if self.boost("app:" + a["id"]) > 0][:8]
        if len(top) < 8:
            for name in ("brave-browser", "org.kde.dolphin", "kitty", "code", "org.kde.konsole", "systemsettings", "spotify", "firefox"):
                for a in self.apps:
                    if a["id"].startswith(name) and a not in top and len(top) < 8:
                        top.append(a)
        return json.dumps([self._app_item(a, 0) for a in top])

    @Slot(result=str)
    def sceneItems(self):
        return json.dumps(self.x._scenes("", everything=True)[:-1])

    @Slot()
    def reloadApps(self):
        self.apps = load_apps()

    @Slot()
    def warm(self):
        """Palette opened: load clients / payments / the locker index (once, in their own workers) so the first keystroke finds them."""
        c = getattr(self.x, "ctx", None) or {}
        for k in ("clients", "pay"):
            if c.get(k) is not None and not c[k].ready():
                c[k].activate()
        d = c.get("docs")
        if d is not None and d._docs is None and not d._is_locked():
            d.activate()

    @Slot(str)
    def setView(self, v):
        self.view = v
        try:
            features.mark_view(v)
        except Exception:
            pass

    @Slot(result=str)
    def suggestions(self):
        """Empty palette: one or two things useful right now + daily 'did you know' tips (features.py)."""
        try:
            pomo = self.x.ctx.get("pomo") if getattr(self.x, "ctx", None) else None
            running = bool(json.loads(pomo.state()).get("running")) if pomo else False
            out = []
            for i, (f, why) in enumerate(features.suggest(running)):
                act = {"type": "fill", "text": "unused"} if f["id"] == "help" else features.action(f)
                title = why if f["id"] == "help" else f["title"]
                out.append(self._item("help", title, (why + "   ·   " + ("open: " if f["how"].startswith("view:") else "type:  ") + features.how_text(f)) if f["id"] != "help" else "Enter shows them",
                                      "help-about", act, "Suggested for you", 100 - i, key="sug:" + f["id"],
                                      ctrl={"label": "Hide from tips", "type": "hook", "mod": "features", "op": "hide", "id": f["id"]}))
            out.append(self._item("help", "Not sure what COBRA can do? Just ask", "type a question:  can you …?   ·   how do I …?   ·   features lists everything",
                                  "help-about", {"type": "fill", "text": "can you "}, "Suggested for you", 1, key="sug:ask"))
            return json.dumps(out)
        except Exception:
            traceback.print_exc()
            return "[]"

    @Slot(str, str)
    def aiText(self, op, text):
        """Writing tool on a given text (clipboard view ✨ menu): streams into the output panel like `fix …` does."""
        if op not in self.x.TEXT_OPS:
            return
        self.gen += 1
        gen = self.gen
        self.results.emit(gen, json.dumps([self._item("writing", f"{self.x.TEXT_OPS[op][0]}:  clipboard entry", "working — the result streams in on the right",
                                                      "document-edit", {"type": "noop"}, "Writing", 100, key="aitext:busy")]))
        threading.Thread(target=self.x.ai_text, args=(op, text, "English", gen), daemon=True).start()

    # ── query ──
    @Slot(str, result=int)
    def query(self, text):
        self.gen += 1
        gen = self.gen
        self._prefixed = False
        self._last_text = text
        items = self._fast(text)
        if callable(items):                                    # slow prefix provider → run off the UI thread
            fn = items
            items = [self._item("info", "working…", "", "view-refresh", {"type": "noop"}, "", 1)]

            def bg():
                try:
                    res = self._rank(fn(), capped=False)
                except Exception as e:
                    res = [self._item("info", f"error: {e}", "", "dialog-error", {"type": "noop"}, "", 1)]
                if gen == self.gen:
                    self.results.emit(gen, json.dumps(res))
            threading.Thread(target=bg, daemon=True).start()
        self.results.emit(gen, json.dumps(items))
        if self._needs_slow(text) and not self._prefixed:
            threading.Thread(target=self._slow, args=(gen, text, items), daemon=True).start()
        return gen

    def _needs_slow(self, text):
        t = text.strip()
        return len(t) >= 2

    def _item(self, kind, title, sub="", icon="", action=None, group="", score_=0, alt=None, preview=None, key=None, confirm=False, ctrl=None):
        return {"kind": kind, "title": title, "sub": sub, "icon": icon, "action": action or {}, "group": group or kind,
                "score": score_, "alt": alt, "ctrl": ctrl, "preview": preview, "key": key or f"{kind}:{title}", "confirm": confirm}

    def _app_item(self, a, s):
        return self._item("setting" if a["kcm"] else "app", a["name"],
                          a["comment"] or a["generic"] or ("System Settings" if a["kcm"] else ""),
                          a["icon"], {"type": "app", "path": a["path"], "exec": a["exec"], "kcm": a["kcm"]},
                          "Settings" if a["kcm"] else "Apps", s, key="app:" + a["id"],
                          alt={"label": "Show desktop file", "type": "reveal", "path": a["path"]})

    def _fast(self, text):
        self.raw = text                                        # untrimmed: "s " (list snippets) vs a lone "s"
        t = text.strip()
        low = t.lower()
        out = []
        if not t:
            return out

        # prefixes ------------------------------------------------------------
        if t.startswith(">"):
            cmd = t[1:].strip()
            if cmd:
                out.append(self._item("shell", f"Run  {cmd}", "Enter runs here and shows the output · Shift+Enter opens it in the terminal",
                                      "utilities-terminal", {"type": "shell", "cmd": cmd}, "Command", 100,
                                      alt={"label": "Run in terminal", "type": "terminal", "cmd": cmd}))
            return out
        if t.startswith(":") and len(t) > 1:
            return self._emoji(t[1:].strip())
        px = self.x.prefix(t, low)
        if px is not None:
            self._prefixed = True
            return px if callable(px) else self._rank(px, capped=False)
        m = re.match(r"^(\w+)\s+(.+)$", t)
        if m and m.group(1).lower() in WEB:
            name, url, icon = WEB[m.group(1).lower()]
            q = m.group(2)
            return [self._item("web", f"Search {name} for “{q}”", url.format(urllib.parse.quote_plus(q)).split("?")[0],
                               icon, {"type": "url", "url": url.format(urllib.parse.quote_plus(q))}, "Web", 100)]
        if low.startswith("?") and len(t) > 1:
            q = t[1:].strip()
            return [self._web(q, 100)]
        if re.match(r"^(c|clip)\s+", low) or low in ("c", "clip", "clipboard"):
            return self._clip(re.sub(r"^(c|clip|clipboard)\s*", "", t, flags=re.I))
        m = re.match(r"^(kill|k!)\s*(.*)$", low)
        if m:
            return self._procs(m.group(2).strip())
        if t.startswith(("/", "~")):
            return self._paths(t)

        # capture (t / r / n prefixes, or the organizer view)
        cap = self._capture_items(t)
        out += cap

        # calculator
        if looks_math(t):
            try:
                v = quick_calc(t)
                out.append(self._item("calc", v, f"= {t}", "accessories-calculator", {"type": "copy", "text": v.replace(",", "")},
                                      "Calculator", 99, preview={"type": "calc", "expr": t, "value": v}))
            except Exception:
                pass

        # system control phrases
        out += self._control(low)

        # actions
        for aid, title, kw, icon, act, confirm in ACTIONS:
            s = score(low, title, kw)
            if len(low) >= 2 and any(w.startswith(low) for w in kw.split()):
                s = max(s, 72)
            if s >= 55:
                out.append(self._item("action", title, "Action", icon, {"type": act[0], "arg": act[1]}, "Actions",
                                      s + self.boost("act:" + aid), key="act:" + aid, confirm=confirm))

        # "settings sound" → only System Settings pages
        ms = re.match(r"^(settings?|preferences?|config)\s+(.+)$", low)
        if ms:
            for a in self.apps:
                if a["kcm"]:
                    s2 = score(ms.group(2), a["name"], a["keywords"], a["comment"])
                    if s2 >= 45:
                        out.append(self._app_item(a, s2 + 15))

        # apps + settings
        for a in self.apps:
            s = score(low, a["name"], a["generic"], a["keywords"], a["id"].replace(".desktop", ""))
            if s >= 35:
                out.append(self._app_item(a, s + self.boost("app:" + a["id"]) - (8 if a["kcm"] else 0)))

        # tasks / reminders / notes (titles)
        out += self._pim(low)
        out += self.x.merge(t, low)
        return self._rank(out)

    def _rank(self, items, capped=True):
        order = {"Command": 0, "AI plan": 0, "Capture": 1, "Calculator": 1, "Toolbox": 1, "Schedule": 1, "Control": 2, "Apps": 3, "Actions": 3,
                 "Scenes": 3, "Windows": 3, "Settings": 4, "Tasks": 5, "Projects": 5, "Reminders": 5, "Notes": 6, "Bookmarks": 6,
                 "History": 7, "Files": 7, "Folders": 7, "Clients": 4, "Mine": 5, "Jobs": 5, "Payments": 5, "Documents": 6, "Client files": 6, "Client notes": 6, "Wi-Fi": 3, "Bluetooth": 3, "Processes": 2,
                 "Clipboard": 2, "Emoji": 2, "Web": 9, "AI": 9, "Snippets": 7, "Writing": 0}
        caps = {"Apps": 6, "Settings": 4, "Actions": 5, "Files": 8, "Notes": 5, "Tasks": 5, "Reminders": 3, "Folders": 5,
                "Windows": 5, "History": 6, "Bookmarks": 4, "Projects": 4, "Scenes": 4, "Snippets": 4,
                "Clients": 3, "Mine": 3, "Jobs": 6, "Payments": 4, "Documents": 4, "Client files": 5, "Client notes": 3}
        # best hit first: highest-scoring item decides which group leads
        groups = {}
        for it in sorted(items, key=lambda x: -x["score"]):
            g = groups.setdefault(it["group"], [])
            if not capped or len(g) < caps.get(it["group"], 40):
                g.append(it)
        ranked = sorted(groups.items(), key=lambda kv: (kv[0] in ("Web", "AI") and kv[1][0]["score"] < 90, -kv[1][0]["score"] + order.get(kv[0], 8) * 2))
        return [it for _, g in ranked for it in g]

    def _web(self, q, s=1):
        return self._item("web", f"Search the web for “{q}”", "Google", "web-browser",
                          {"type": "url", "url": "https://www.google.com/search?q=" + urllib.parse.quote_plus(q)}, "Web", s,
                          alt={"label": "Ask ChatGPT", "type": "url", "url": "https://chatgpt.com/?q=" + urllib.parse.quote_plus(q)})

    def _capture_items(self, t):
        m = re.match(r"^(t|task|r|remind|n|note)\s+(.+)$", t, re.I)
        out = []
        if m:
            k = m.group(1).lower()[0]
            body = m.group(2)
            label = {"t": "Add task", "r": "Set reminder", "n": "Open / create note"}[k]
            icon = {"t": "view-task", "r": "appointment-reminder", "n": "document-new"}[k]
            out.append(self._item("capture", f"{label}:  {body}", "Enter to save", icon, {"type": "capture", "text": t}, "Capture", 98))
        elif self.view == "organize":
            out.append(self._item("capture", f"Add task:  {t}", "Enter to save · r … for a reminder · n … for a note", "view-task",
                                  {"type": "capture", "text": t}, "Capture", 97))
        return out

    def _control(self, low):
        out = []
        m = re.match(r"^(vol|volume|sound)\s*(\d{1,3})%?$", low)
        if m:
            v = int(m.group(2))
            out.append(self._item("control", f"Set volume to {v}%", "Sound", "audio-volume-high", {"type": "volume", "value": v}, "Control", 99))
        m = re.match(r"^(bri|brightness|screen)\s*(\d{1,3})%?$", low)
        if m:
            v = int(m.group(2))
            out.append(self._item("control", f"Set brightness to {v}%", "Screen", "display-brightness", {"type": "brightness", "value": v}, "Control", 99))
        m = re.match(r"^(wifi|wi-fi|bt|bluetooth|dnd|night|caffeine)\s+(on|off)$", low)
        if m:
            name = {"wi-fi": "wifi", "bluetooth": "bt"}.get(m.group(1), m.group(1))
            out.append(self._item("control", f"Turn {m.group(1)} {m.group(2)}", "Toggle", "configure", {"type": "setToggle", "name": name, "on": m.group(2) == "on"}, "Control", 99))
        m = re.match(r"^(timer|countdown)\s+(.+)$", low)
        if m:
            out.append(self._item("capture", f"Timer: {m.group(2)}", "A reminder pops up when it's done", "chronometer",
                                  {"type": "capture", "text": f"r {m.group(2)} ⏱ Timer done"}, "Capture", 98))
        if low in ("ip", "my ip", "ip address"):
            ip = json.loads(self.sys.stats())["ip"]
            out.append(self._item("control", ip or "No network", "Local IP — Enter to copy", "network-wired", {"type": "copy", "text": ip}, "Control", 99))
        return out

    def _pim(self, low):
        out = []
        try:
            for tk in json.loads(self.pim.tasks()):
                s = score(low, tk["title"], tk.get("project", ""))
                if s >= 55:
                    out.append(self._item("task", tk["title"], ("✓ done" if tk["done"] else (tk["when"] or "task")) + (f"  ·  +{tk['project']}" if tk.get("project") else ""),
                                          "checkbox" if tk["done"] else "view-task", {"type": "toggleTask", "id": tk["id"]}, "Tasks", s - 5,
                                          alt={"label": "Open organizer", "type": "view", "arg": "organize"}))
            rem = json.loads(self.pim.reminders())
            for r in rem["up"]:
                s = score(low, r["title"])
                if s >= 55:
                    out.append(self._item("reminder", r["title"], f"{r['when']}  ·  {r['left']}", "appointment-reminder",
                                          {"type": "view", "arg": "organize"}, "Reminders", s - 5))
            for n in json.loads(self.pim.notes()):
                s = score(low, n["name"])
                if s >= 55:
                    out.append(self._item("note", n["name"], n["snippet"] or "note", "text-markdown",
                                          {"type": "note", "name": n["name"]}, "Notes", s + 6, key="note:" + n["name"],
                                          preview={"type": "note", "name": n["name"]}))
            for sn in json.loads(self.pim.snippets()):               # snippets: below notes / apps
                s = score(low, sn["name"])
                if s >= 60:
                    out.append(self._snip_item(sn, s - 25))
        except Exception:
            pass
        return out

    def _snip_item(self, sn, s):
        first = next((l.strip() for l in sn["text"].splitlines() if l.strip()), "")
        return self._item("snippet", sn["name"], (first[:110] or "(empty)") + "   ·   Enter copies it", "insert-text",
                          {"type": "snippet", "id": sn["id"], "text": sn["text"]}, "Snippets", s, key="snip:" + sn["id"],
                          alt={"label": "Edit in the organizer", "type": "view", "arg": "organize"},
                          preview={"type": "text", "text": sn["text"][:4000]})

    def snippets_list(self, q):
        """`s <query>` → matching snippets (all of them for an empty query)."""
        out = []
        for i, sn in enumerate(json.loads(self.pim.snippets())):
            s = 80 - i * 0.01 if not q else max(score(q, sn["name"]), score(q, sn["text"][:400]) * 0.8)
            if s >= 40:
                out.append(self._snip_item(sn, s))
        return out

    # ── slow providers (thread) ──
    def _slow(self, gen, text, fast):
        t = text.strip()
        low = t.lower()
        extra = []
        if t.startswith((">", ":", "/", "~", "?")) or re.match(r"^(c|clip|kill)\b", low) or (re.match(r"^(\w+)\s+", t) and t.split()[0].lower() in WEB):
            return
        try:
            if looks_units(t) and not looks_math(t):
                expr = t.lstrip("=").strip()
                r = ""
                m = re.match(r"^(.+?)\s+(?:to|in|as)\s+([^\s]+)$", expr, re.I)
                if m and not re.search(r"celsius|fahrenheit|kelvin|°|^[cfk]$|^deg", m.group(2), re.I):
                    # ratio trick → one clean decimal number instead of "3 mi + 188 yd + …"
                    n = subprocess.run(["qalc", "-t", f"({m.group(1)})/(1 {m.group(2)})"], capture_output=True, text=True, timeout=4).stdout.strip()
                    if re.fullmatch(r"-?[\d.,]+(E-?\d+)?", n):
                        r = f"{n} {m.group(2)}"
                if not r:
                    r = subprocess.run(["qalc", "-t", expr], capture_output=True, text=True, timeout=4).stdout.strip().splitlines()[-1:] or [""]
                    r = r[0] if isinstance(r, list) else r
                if r and "error" not in r.lower() and r.lower() != expr.lower():
                    extra.append(self._item("calc", r, f"= {expr}", "accessories-calculator", {"type": "copy", "text": r}, "Calculator", 99,
                                            preview={"type": "calc", "expr": expr, "value": r}))
            if low in ("wifi", "wi-fi", "wireless", "network", "networks"):
                for n in sorted(json.loads(self.sys.wifiList()), key=lambda n: (not n["active"], -n["signal"]))[:8]:
                    extra.append(self._item("wifi", n["ssid"], ("connected  ·  " if n["active"] else "") + f"signal {n['signal']}%" + ("  ·  🔒" if n["secure"] else ""),
                                            "network-wireless-connected-100" if n["active"] else "network-wireless", {"type": "wifiConnect", "ssid": n["ssid"]}, "Wi-Fi", 90 if n["active"] else 80 + n["signal"] / 10))
            if low in ("bt", "bluetooth", "devices", "headphones", "earbuds"):
                for d in json.loads(self.sys.btDevices()):
                    extra.append(self._item("bt", d["name"], "connected — Enter to disconnect" if d["connected"] else "paired — Enter to connect",
                                            "preferences-system-bluetooth", {"type": "btConnect", "mac": d["mac"], "on": not d["connected"]}, "Bluetooth", 85))
            decisive = any(i["group"] in ("Calculator", "Control", "Capture", "Command", "Toolbox", "Schedule") and i["score"] >= 96 for i in fast + extra)
            if not decisive:
                extra += self.x.slow(t, low)
            if len(t) >= 3 and not decisive:
                extra += self._notes_content(low, {i["title"] for i in fast if i["kind"] == "note"})
                extra += self._files(t)
        except Exception:
            pass
        if gen != self.gen:
            return
        items = self._rank(fast + extra)
        if not any(i["group"] == "Capture" for i in items):
            items.append(self._web(t))
            items.append(self.x.fallback(t))
        self.results.emit(gen, json.dumps(items))

    def _notes_content(self, low, already):
        out = []
        r = subprocess.run(["grep", "-ril", "--include=*.md", "--", low, self.pim_notes_dir()], capture_output=True, text=True, timeout=2)
        for p in r.stdout.splitlines()[:6]:
            name = os.path.basename(p)[:-3]
            if name in already:
                continue
            line = ""
            try:
                for l in open(p, errors="replace"):
                    if low in l.lower():
                        line = l.strip()[:120]; break
            except OSError:
                pass
            out.append(self._item("note", name, "…" + line, "text-markdown", {"type": "note", "name": name}, "Notes", 50,
                                  key="note:" + name, preview={"type": "note", "name": name}))
        return out

    def pim_notes_dir(self):
        return os.path.expanduser("~/Notes")

    def _files(self, t):
        out = []
        r = subprocess.run(["baloosearch6", "-l", "40", t], capture_output=True, text=True, timeout=3)
        tl = t.lower()
        content_only = 0
        for p in r.stdout.splitlines():
            p = p.strip()
            if not p or "/." in p.replace(HOME, "") or p.startswith(self.pim_notes_dir() + "/") or not os.path.exists(p):
                continue
            name = os.path.basename(p)
            isdir = os.path.isdir(p)
            s = score(tl, name)
            if not s:                                          # matched inside the file, not its name
                if len(tl) < 4 or content_only >= 4:
                    continue
                content_only += 1
                s = 20
            s = s * 0.85 + self.boost("file:" + p)
            out.append(self._file_item(p, s, isdir))
        out.sort(key=lambda i: -i["score"])
        return out[:14]

    def _file_item(self, p, s, isdir=None):
        isdir = os.path.isdir(p) if isdir is None else isdir
        name = os.path.basename(p.rstrip("/")) or p
        return self._item("folder" if isdir else "file", name, os.path.dirname(p).replace(HOME, "~"),
                          "folder" if isdir else "mime:" + p, {"type": "open", "path": p}, "Folders" if isdir else "Files", s,
                          key="file:" + p, alt={"label": "Show in folder", "type": "reveal", "path": p},
                          preview={"type": "file", "path": p})

    def _paths(self, t):
        path = os.path.expanduser(t)
        if os.path.isdir(path) and t.endswith("/"):
            base, part = path, ""
        else:
            base, part = os.path.dirname(path) or "/", os.path.basename(path)
        out = []
        try:
            names = sorted(os.listdir(base), key=lambda n: (not os.path.isdir(os.path.join(base, n)), n.lower()))
        except OSError:
            names = []
        if os.path.exists(path) and not t.endswith("/"):
            out.append(self._file_item(path, 100))
        for n in names:
            if n.startswith(".") and not part.startswith("."):
                continue
            if part and not n.lower().startswith(part.lower()):
                continue
            full = os.path.join(base, n)
            it = self._file_item(full, 80)
            it["complete"] = (t[: len(t) - len(part)] if part else t) + n + ("/" if os.path.isdir(full) else "")
            out.append(it)
            if len(out) >= 40:
                break
        return out

    def _clip(self, q):
        out = []
        for i, s in enumerate(json.loads(self.sys.clipboard())):
            if q and q.lower() not in s.lower():
                continue
            one = " ".join(s.split())
            out.append(self._item("clip", one[:140], f"{len(s)} chars" if len(s) > 140 else "clipboard", "edit-paste",
                                  {"type": "copy", "text": s}, "Clipboard", 90 - i * 0.1, key=f"clip:{i}",
                                  preview={"type": "text", "text": s[:4000]}))
            if len(out) >= 40:
                break
        return out

    def _emoji(self, q):
        if self.emoji is None:
            self.emoji = emoji_table()
        out = []
        ql = q.lower()
        for ch, name in self.emoji:
            s = score(ql, name)
            if s >= 55:
                out.append(self._item("emoji", f"{ch}   {name}", "Enter copies it", "emoji:" + ch, {"type": "copy", "text": ch}, "Emoji", s))
        out.sort(key=lambda x: -x["score"])
        return out[:40]

    def _procs(self, q):
        out = []
        for p in json.loads(self.sys.procs("mem")):
            if q and q not in p["name"].lower() and q not in p["cmd"].lower():
                continue
            out.append(self._item("proc", f"{p['name']}", f"pid {p['pid']}  ·  {p['memH']}  ·  cpu {p['cpu']}%  ·  Enter to stop, Shift+Enter to force-kill",
                                  "process-stop", {"type": "kill", "pid": p["pid"], "force": False}, "Processes", 80, confirm=True,
                                  alt={"label": "Force kill", "type": "kill", "pid": p["pid"], "force": True}, key=f"proc:{p['pid']}"))
            if len(out) >= 25:
                break
        return out

    # ── run ──
    @Slot(str, bool, result=str)
    def run(self, item_json, alt):
        return self.runMode(item_json, "alt" if alt else "")

    @Slot(str, str, result=str)
    def runMode(self, item_json, mode):
        """Run an item (mode '', 'alt' or 'ctrl'). Returns hide | keep | clear | wait | requery | fill:<text>."""
        it = json.loads(item_json)
        a = it.get(mode) if mode in ("alt", "ctrl") and it.get(mode) else it.get("action", {})
        typ = a.get("type")
        self.bump(it.get("key", ""))
        if not str(it.get("key", "")).startswith(("sug:", "feat:", "help:")):
            try:
                features.mark_text(getattr(self, "_last_text", ""))
                k = str(it.get("key", ""))
                if k.startswith("app:"):
                    features.mark("apps")
                elif k.startswith("file:"):
                    features.mark("files")
            except Exception:
                pass
        s = self.sys
        r = self.x.run(a, it)
        if r is not None:
            return r
        if typ == "app":
            if a.get("kcm") and a.get("exec"):
                spawn(*shlex.split(re.sub(r"%\w", "", a["exec"])))
            else:
                spawn("gio", "launch", a["path"])
            return "hide"
        if typ in ("open", "url"):
            s.open(a.get("path") or a.get("url")); return "hide"
        if typ == "reveal":
            s.reveal(a["path"]); return "hide"
        if typ == "copy":
            s.copy(a["text"]); self.toast.emit("⧉  copied" + (f": {a['text'][:40]}" if len(a["text"]) < 60 and "\n" not in a["text"] else "")); return "keep"
        if typ == "power":
            s.power(a["arg"]); return "hide"
        bg = lambda fn: threading.Thread(target=fn, daemon=True).start()
        if typ == "toggle":
            s.toggleAsync(a["arg"]); return "keep"
        if typ == "setToggle":
            def st():
                cur = json.loads(s.toggles()).get(a["name"])
                if bool(cur) != a["on"]:
                    self.toast.emit(s.toggle(a["name"]))
                else:
                    self.toast.emit(f"{a['name']} is already {'on' if a['on'] else 'off'}")
                s.pollAsync()
            bg(st); return "keep"
        if typ == "media":
            s.mediaAsync(a["arg"]); return "keep"
        if typ == "volume":
            s.setVolumeAsync(a["value"]); self.toast.emit(f"Volume {a['value']}%"); return "keep"
        if typ == "brightness":
            s.setBrightnessAsync(a["value"]); self.toast.emit(f"Brightness {a['value']}%"); return "keep"
        if typ == "spawn":
            spawn(*a["arg"]); return "hide"
        if typ == "terminal":
            s.terminal(a.get("cmd") or a.get("arg") or ""); return "hide"
        if typ == "view":
            self.viewRequest.emit(a["arg"]); return "clear"
        if typ == "clearclip":
            s.clearClipboard(); self.toast.emit("Clipboard history cleared"); return "keep"
        if typ == "quit":
            from PySide6.QtWidgets import QApplication  # noqa
            from PySide6.QtGui import QGuiApplication
            QGuiApplication.quit(); return "hide"
        if typ == "capture":
            res = self.pim.capture(a["text"])
            if res.startswith("note:"):
                self.viewRequest.emit("note:" + res[5:]); return "clear"
            self.toast.emit(res); return "clear"
        if typ == "toggleTask":
            self.pim.toggleTask(a["id"]); self.toast.emit("✓  task updated"); return "keep"
        if typ == "note":
            self.viewRequest.emit("note:" + a["name"]); return "clear"
        if typ == "snippet":
            from pim import expand_snippet
            txt = a.get("text", "")
            if "{clipboard}" in txt:                           # reading the clipboard blocks → worker thread
                def cp():
                    s.copy(expand_snippet(txt, s.clip_text)); self.pim.useSnippet(a["id"])
                threading.Thread(target=cp, daemon=True).start()
            else:
                s.copy(expand_snippet(txt))
                threading.Thread(target=self.pim.useSnippet, args=(a["id"],), daemon=True).start()
            self.toast.emit("⧉  copied — paste with Ctrl+V"); return "hide"
        if typ == "addSnippet":
            self.pim.addSnippet(a["name"], a["text"]); self.toast.emit(f"✓  snippet “{a['name']}” saved"); return "clear"
        if typ == "kill":
            self.toast.emit(s.kill(a["pid"], a.get("force", False))); return "requery"
        if typ == "wifiConnect":
            self.toast.emit(f"connecting to {a['ssid']}…")
            threading.Thread(target=lambda: self.toast.emit(s.wifi_connect(a["ssid"])), daemon=True).start(); return "keep"
        if typ == "btConnect":
            self.toast.emit("connecting…" if a["on"] else "disconnecting…")
            threading.Thread(target=lambda: self.toast.emit(s.bt_connect(a["mac"], a["on"])), daemon=True).start(); return "keep"
        if typ == "shell":
            threading.Thread(target=self._shell, args=(a["cmd"],), daemon=True).start(); return "keep"
        return "keep"

    def _shell(self, cmd):
        self.output.emit(f"$ {cmd}", "running…")
        try:
            r = subprocess.run(["bash", "-lc", cmd], capture_output=True, text=True, timeout=30, cwd=HOME, stdin=subprocess.DEVNULL)
            txt = (r.stdout + (("\n" + r.stderr) if r.stderr else "")).strip() or "(no output)"
            self.output.emit(f"$ {cmd}   ·   exit {r.returncode}", txt[-20000:])
        except subprocess.TimeoutExpired:
            self.output.emit(f"$ {cmd}", "stopped after 30 s — use Shift+Enter to run long commands in the terminal")

    @Slot(str, result=int)
    def previewAsync(self, item_json):
        """preview() off the UI thread (project previews run git); answers via previewData(token, json)."""
        self._pv_token = getattr(self, "_pv_token", 0) + 1
        tok = self._pv_token

        def go():
            try:
                r = self.preview(item_json)
            except Exception:
                r = "{}"
            if tok == self._pv_token:
                self.previewData.emit(tok, r)
        threading.Thread(target=go, daemon=True).start()
        return tok

    @Slot(str, result=str)
    def preview(self, item_json):
        """Details for the side panel."""
        it = json.loads(item_json)
        p = it.get("preview") or {}
        r = self.x.preview(p)
        if r is not None:
            return json.dumps(r)
        if p.get("type") == "file":
            path = p["path"]
            try:
                st = os.stat(path)
                info = {"path": path.replace(HOME, "~"), "size": "", "modified": time.strftime("%d %b %Y  %H:%M", time.localtime(st.st_mtime))}
                if os.path.isdir(path):
                    try:
                        info["size"] = f"{len(os.listdir(path))} items"
                    except OSError:
                        pass
                else:
                    from system import human_bytes
                    info["size"] = human_bytes(st.st_size)
                ext = os.path.splitext(path)[1].lower()
                info["image"] = "file://" + urllib.parse.quote(path) if ext in (".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp", ".svg") else ""
                if not info["image"] and not os.path.isdir(path) and st.st_size < 2_000_000 and ext in (
                        ".txt", ".md", ".py", ".js", ".ts", ".json", ".sh", ".conf", ".ini", ".toml", ".yml", ".yaml", ".css", ".html", ".qml", ".php", ".log", ".csv", ".c", ".h", ".rs", ".go", ""):
                    try:
                        with open(path, errors="replace") as f:
                            info["text"] = f.read(3000)
                    except OSError:
                        pass
                return json.dumps(info)
            except OSError:
                return "{}"
        if p.get("type") == "note":
            return json.dumps({"text": self.pim.readNote(p["name"])[:4000]})
        if p.get("type") == "text":
            return json.dumps({"text": p["text"]})
        return "{}"
