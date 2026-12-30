"""Morning briefing card + the Home layout store. (context property `brief`)

Briefing: greeting, date, weather (wttr.in, cached 30 min), today's tasks/reminders (pim), focus minutes (focus.json, read-only),
system health, pending updates (if `care` exposes them), an optional one-line AI summary from the fast local model (once per morning).
Everything is gathered off the UI thread; QML reads the last snapshot with data() after `changed`.

Home layout: config key `home_layout` = {"cols": [[{"id", "h"}...] x3], "hidden": [ids]}; h > 0 = fixed height (px), 0 = fill.
"""
import datetime as dt
import json, os, re, threading, time, urllib.parse

from PySide6.QtCore import QObject, QTimer, Signal, Slot

import extras

PIM = os.path.expanduser("~/.local/share/hud-pim")
FILE = f"{PIM}/briefing.json"
FOCUS = f"{PIM}/focus.json"

CARDS = ["nowplaying", "quick", "today", "launch", "system", "focus", "recent", "power", "briefing", "phone"]
DEFAULT = {"cols": [[{"id": "nowplaying", "h": 196}, {"id": "quick", "h": 0}],
                    [{"id": "briefing", "h": 140}, {"id": "today", "h": 0}, {"id": "launch", "h": 214}],
                    [{"id": "system", "h": 250}, {"id": "focus", "h": 132}, {"id": "recent", "h": 0}, {"id": "power", "h": 62}]],
           "hidden": ["phone"]}
PHONE_DEFAULT = {"id": "phone", "h": 150}          # shown by default (column 1, under Now Playing) once a phone is paired

WX_TTL = 30 * 60


def normalize(lay):
    """Every known card exactly once (in a column or hidden); unknown ids dropped; new cards land in hidden."""
    seen, cols = set(), [[], [], []]
    src = lay.get("cols") if isinstance(lay, dict) else None
    for ci in range(3):
        col = src[ci] if isinstance(src, list) and ci < len(src) and isinstance(src[ci], list) else []
        for e in col:
            cid = e.get("id") if isinstance(e, dict) else e
            if cid in CARDS and cid not in seen:
                try:
                    h = max(0, min(1200, int((e.get("h", 0) if isinstance(e, dict) else 0) or 0)))
                except (TypeError, ValueError):
                    h = 0
                cols[ci].append({"id": cid, "h": h})
                seen.add(cid)
    hidden = [c for c in CARDS if c not in seen]
    return {"cols": cols, "hidden": hidden}


def _load(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except Exception:
        return default


WX_GLYPHS = [("thunder", 0xF0593), ("snow", 0xF0598), ("sleet", 0xF0598), ("blizzard", 0xF0598), ("heavy rain", 0xF0596),
             ("torrential", 0xF0596), ("rain", 0xF0597), ("drizzle", 0xF0597), ("shower", 0xF0597), ("fog", 0xF0591),
             ("mist", 0xF0591), ("haze", 0xF0591), ("partly", 0xF0595), ("cloud", 0xF0590), ("overcast", 0xF0590),
             ("clear", 0xF0599), ("sunny", 0xF0599)]


class Briefing(QObject):
    changed = Signal()
    toast = Signal(str)
    layoutChanged = Signal()
    editRequested = Signal()
    _gathered = Signal(str)

    def __init__(self, x):
        super().__init__()
        self.x = x                  # Extras: x.sys (System), x.ai (LocalAI), x.cfg (config dict), x.brain, x.ctx (all backends)
        self._lock = threading.Lock()
        self._st = _load(FILE, {})              # {"wx": {...}, "ai": {"day", "text"}, "shown_day"}
        self._data = "{}"
        self._last = 0.0
        self._busy = False
        self._again = False
        self._wx_busy = False
        self._ai_busy = False
        self._ai_try = 0.0
        self._phone_paired = False
        self._gathered.connect(self._on_gathered)
        QTimer.singleShot(0, self._wire)        # x.ctx is assigned after every backend is built

    # ── plumbing ──────────────────────────────────────────────────────────
    def _ctx(self, name):
        return (getattr(self.x, "ctx", None) or {}).get(name)

    def _wire(self):
        ph = self._ctx("phone")
        if ph is not None and hasattr(ph, "changed"):
            ph.changed.connect(self._phone_changed)

    def _phone_changed(self):
        ph = self._ctx("phone")
        paired = bool(getattr(ph, "paired", lambda: False)()) if ph is not None else False
        if self._phone_paired and not paired:
            return                       # latch: a failed/slow phone check must never make the card vanish and the column jump
        if paired != self._phone_paired:
            self._phone_paired = paired
            if not self.isCustom():
                self.layoutChanged.emit()

    def _save(self):
        with self._lock:
            os.makedirs(PIM, exist_ok=True)
            tmp = f"{FILE}.{threading.get_ident()}.tmp"
            with open(tmp, "w") as f:
                json.dump(self._st, f)
            os.replace(tmp, FILE)

    def _save_bg(self):
        threading.Thread(target=self._save, daemon=True).start()

    # ── Home layout ───────────────────────────────────────────────────────
    def _default(self):
        lay = json.loads(json.dumps(DEFAULT))
        if self._phone_paired:
            lay["cols"][0].insert(1, dict(PHONE_DEFAULT))
            lay["hidden"].remove("phone")
        return lay

    @Slot(result=bool)
    def isCustom(self):
        return isinstance(self.x.cfg.get("home_layout"), dict)

    @Slot(result=str)
    def layout(self):
        saved = self.x.cfg.get("home_layout")
        return json.dumps(normalize(saved) if isinstance(saved, dict) else self._default())

    @Slot(result=str)
    def defaultLayout(self):
        return json.dumps(self._default())

    @Slot(str)
    def saveLayout(self, js):
        try:
            lay = normalize(json.loads(js))
        except Exception:
            return
        if lay == self._default():               # identical to the default → stay "default" (phone can still auto-appear)
            self.x.cfg.pop("home_layout", None)
        else:
            self.x.cfg["home_layout"] = lay
        extras.save_json(extras.CONFIG, self.x.cfg)
        self.layoutChanged.emit()

    @Slot()
    def resetLayout(self):
        self.x.cfg.pop("home_layout", None)
        extras.save_json(extras.CONFIG, self.x.cfg)
        self.layoutChanged.emit()

    @Slot()
    def requestEdit(self):
        self.editRequested.emit()

    # ── briefing data ─────────────────────────────────────────────────────
    @Slot(result=str)
    def data(self):
        return self._data

    @Slot()
    def refresh(self):
        """Re-gather (throttled to every 5 s); weather refetches only when older than 30 min."""
        if self._busy or time.time() - self._last < 5:
            return
        self._busy = True
        self._last = time.time()
        threading.Thread(target=self._gather_bg, daemon=True).start()
        self._weather()

    @Slot()
    def refreshNow(self):
        self._last = 0
        self.refresh()

    def _gather_bg(self):
        while True:
            self._again = False
            try:
                d = self.gather()
            except Exception as e:                # never leave the card stuck
                d = {"greeting": "Hello", "date": dt.date.today().strftime("%A %-d %B"), "error": e.__class__.__name__, "lines": []}
            if not self._again:
                break
        self._busy = False
        self._gathered.emit(json.dumps(d))

    def _regather(self):
        """From a worker thread: new weather/AI arrived → gather again (or ask the running gather to repeat)."""
        self._last = time.time()
        if self._busy:
            self._again = True
            return
        self._busy = True
        self._gather_bg()

    def _on_gathered(self, js):
        if js != self._data:
            self._data = js
            self.changed.emit()
        self._maybe_ai(json.loads(js))

    def gather(self):
        """Snapshot dict (blocking, cheap: local files + psutil). Call from a worker thread."""
        now = dt.datetime.now()
        today = now.date().isoformat()
        h = now.hour
        greet = "Up late" if h < 5 else "Good morning" if h < 12 else "Good afternoon" if h < 18 else "Good evening"
        name = ""
        try:
            name = (getattr(self.x.brain, "b", None) or {}).get("user_name", "") or ""
        except Exception:
            pass
        d = {"greeting": greet + (f", {name.split()[0]}" if name.strip() else ""), "morning": h < 12,
             "date": now.strftime("%A %-d %B"), "day": today}

        # tasks + reminders (pim reads small JSON files)
        overdue, due, firsts, rem = 0, 0, [], None
        pim = self._ctx("pim")
        if pim is not None:
            try:
                for t in json.loads(pim.tasks()):
                    if t.get("done"):
                        continue
                    if t.get("section") == "overdue":
                        overdue += 1
                    elif t.get("section") == "today":
                        due += 1
                    else:
                        continue
                    if len(firsts) < 3:
                        firsts.append(t.get("title", ""))
                up = json.loads(pim.reminders()).get("up", [])
                if up:
                    rem = {"title": up[0].get("title", ""), "left": up[0].get("left", ""), "when": up[0].get("when", "")}
                d["remToday"] = sum(1 for r in up if str(r.get("at", ""))[:10] == today)
            except Exception:
                pass
        d.update({"overdue": overdue, "due": due, "tasks": firsts, "rem": rem})

        # focus minutes (focus.json belongs to focus.py: read-only)
        days = _load(FOCUS, {}).get("days", {})
        yday = (now.date() - dt.timedelta(days=1)).isoformat()
        d["focusToday"] = int(days.get(today, {}).get("min", 0))
        d["focusYesterday"] = int(days.get(yday, {}).get("min", 0))

        # system health
        health, warn = [], False
        try:
            import psutil
            bat = psutil.sensors_battery()
            if bat:
                health.append(f"battery {round(bat.percent)}%" + (" ⚡" if bat.power_plugged else ""))
                warn |= bat.percent < 20 and not bat.power_plugged
            du = psutil.disk_usage(os.path.expanduser("~"))
            health.append(f"disk {round(du.percent)}%")
            warn |= du.percent >= 90
        except Exception:
            pass
        d["health"] = " · ".join(health)
        d["healthWarn"] = warn

        # pending updates — only if the care backend exposes them
        d["updates"] = self._updates()

        wx = self._st.get("wx") or {}
        d["wx"] = wx if wx.get("text") else None
        ai = self._st.get("ai") or {}
        d["ai"] = ai.get("text", "") if ai.get("day") == today else ""
        d["canSpeak"] = self.canSpeak()
        d["lines"] = self._lines(d)
        return d

    def _updates(self):
        care = self._ctx("care")
        if care is None:
            return -1
        for attr in ("pending", "pendingUpdates", "updatesCount", "updateCount"):
            v = getattr(care, attr, None)
            if v is None:
                continue
            try:
                if callable(v):
                    v = v()
                if isinstance(v, str):
                    v = v.strip()
                    v = json.loads(v) if v[:1] in "[{" else int(v or 0)
                if isinstance(v, dict):
                    v = v.get("count", v.get("updates", v.get("total", -1)))
                if isinstance(v, list):
                    v = len(v)
                return int(v)
            except Exception:
                continue
        return -1

    # ── weather (wttr.in, cached 30 min) ──────────────────────────────────
    def _weather(self):
        wx = self._st.get("wx") or {}
        city = self.x.cfg.get("weather_city", "")
        if self._wx_busy or (time.time() - wx.get("t", 0) < WX_TTL and wx.get("city", "") == city):
            return
        self._wx_busy = True

        def go():
            try:
                j = json.loads(self.x._get(f"https://wttr.in/{urllib.parse.quote(city)}?format=j1", timeout=8))
                cur = j["current_condition"][0]
                desc = cur["weatherDesc"][0]["value"].strip()
                day = (j.get("weather") or [{}])[0]
                rain = max([int(hh.get("chanceofrain", 0)) for hh in day.get("hourly", [])] or [0])
                low = desc.lower()
                glyph = next((g for k, g in WX_GLYPHS if k in low), 0xF0595)
                area = (j.get("nearest_area") or [{}])[0].get("areaName") or [{}]
                self._st["wx"] = {"t": time.time(), "city": city, "temp": cur["temp_C"], "desc": desc, "glyph": glyph,
                                  "min": day.get("mintempC", ""), "max": day.get("maxtempC", ""), "rain": rain,
                                  "place": area[0].get("value", ""), "text": f"{cur['temp_C']}° {desc.lower()}"}
                self._save()
            except Exception:
                old = self._st.get("wx") or {}             # keep the stale value; retry in 5 min
                old["t"] = time.time() - WX_TTL + 300
                self._st["wx"] = old
            finally:
                self._wx_busy = False
            self._regather()
        threading.Thread(target=go, daemon=True).start()

    # ── AI one-liner (fast local model, once per morning, background) ─────
    def _maybe_ai(self, d):
        if self._ai_busy or not d.get("morning") or d.get("ai") or time.time() - self._ai_try < 15 * 60:
            return
        if self.x.cfg.get("briefing_ai") is False:
            return
        self._ai_busy = True
        self._ai_try = time.time()

        def go():
            try:
                from localai import LocalAI
                ai = LocalAI(self.x.cfg)                    # own instance: never cancels a chat the user is running
                try:
                    import urllib.request
                    urllib.request.urlopen(ai.url + "/api/tags", timeout=1.5).read()
                    loaded = json.loads(urllib.request.urlopen(ai.url + "/api/ps", timeout=1.5).read()).get("models", [])
                    if not any(m.get("name") == self.x.fast_model for m in loaded):
                        return                              # never load a 2.5 GB model just for the greeting line
                except Exception:
                    return                                  # Ollama is off: skip quietly
                facts = "; ".join(self._lines(d, ai_line=False))
                msgs = [{"role": "system", "content": "You look ahead at someone's day and write ONE short, warm, practical sentence "
                                                      "(max 22 words) about what is coming up and what to focus on. Use only the facts "
                                                      "given, never invent anything, nothing has been done yet. No greeting, no emoji."},
                        {"role": "user", "content": f"Facts: {facts}\nStart with exactly 'Your day:'"}]
                out = ai.chat(msgs, max_tokens=70, temperature=0.4, model=self.x.fast_model) or ""
                out = re.sub(r"<think>.*?</think>", "", out, flags=re.S).strip().strip('"').splitlines()
                line = next((l.strip() for l in out if l.strip()), "")
                if not line or line.startswith("!"):
                    return
                if not line.lower().startswith("your day"):
                    line = "Your day: " + line[0].lower() + line[1:]
                self._st["ai"] = {"day": d.get("day"), "text": line[:160]}
                self._save()
                self._regather()
            except Exception:
                pass
            finally:
                self._ai_busy = False
        threading.Thread(target=go, daemon=True).start()

    # ── text forms ────────────────────────────────────────────────────────
    @staticmethod
    def _hm(m):
        return f"{m // 60}h {m % 60}m" if m >= 60 else f"{m}m"

    def _lines(self, d, ai_line=True):
        out = [f"{d['greeting']} · {d['date']}"]
        wx = d.get("wx")
        if wx:
            out.append(f"{wx['temp']}°C {wx['desc'].lower()}" + (f" · {wx['min']}–{wx['max']}°" if wx.get("min") != "" else "")
                       + (f" · rain {wx['rain']}%" if wx.get("rain") else ""))
        n = d.get("due", 0) + d.get("overdue", 0)
        if n:
            t = f"{d['due']} due today" + (f", {d['overdue']} overdue" if d.get("overdue") else "")
            out.append(t + (": " + ", ".join(d["tasks"]) if d.get("tasks") else ""))
        else:
            out.append("no tasks due today")
        if d.get("rem"):
            out.append(f"next reminder: {d['rem']['title']} ({d['rem']['when'] or d['rem']['left']})")
        f = []
        if d.get("focusToday"):
            f.append(f"{self._hm(d['focusToday'])} today")
        if d.get("focusYesterday"):
            f.append(f"{self._hm(d['focusYesterday'])} yesterday")
        if f:
            out.append("focus " + " · ".join(f))
        sysl = d.get("health", "")
        if d.get("updates", -1) > 0:
            sysl += (" · " if sysl else "") + f"{d['updates']} updates pending"
        if sysl:
            out.append(sysl)
        if ai_line and d.get("ai"):
            out.append(d["ai"])
        return out

    def speech(self, d=None):
        d = d or json.loads(self._data or "{}")
        if not d.get("greeting"):
            return ""
        parts = [f"{d['greeting']}. It's {d['date']}."]
        wx = d.get("wx")
        if wx:
            parts.append(f"It's {wx['temp']} degrees and {wx['desc'].lower()}" + (f", with a {wx['rain']} percent chance of rain." if wx.get("rain") else "."))
        n = d.get("due", 0) + d.get("overdue", 0)
        if n:
            s = f"You have {n} task{'s' if n != 1 else ''} for today"
            if d.get("overdue"):
                s += f", {d['overdue']} of them overdue"
            parts.append(s + (": " + ", ".join(d["tasks"]) + "." if d.get("tasks") else "."))
        else:
            parts.append("Nothing is due today.")
        if d.get("rem"):
            parts.append(f"Next reminder: {d['rem']['title']}, {d['rem']['when'] or d['rem']['left']}.")
        if d.get("focusYesterday"):
            parts.append(f"You focused for {d['focusYesterday']} minutes yesterday.")
        if d.get("updates", -1) > 0:
            parts.append(f"{d['updates']} updates are waiting.")
        if d.get("ai"):
            parts.append(d["ai"])
        return " ".join(parts)

    # ── speaking ──────────────────────────────────────────────────────────
    @Slot(result=bool)
    def canSpeak(self):
        v = self._ctx("voice")
        return v is not None and callable(getattr(v, "speak", None))

    @Slot()
    def speak(self):
        v = self._ctx("voice")
        text = self.speech()
        if not text or v is None or not callable(getattr(v, "speak", None)):
            self.toast.emit("voice isn't available")
            return
        try:
            v.speak(text)
        except Exception as e:
            self.toast.emit(f"! couldn't speak ({e.__class__.__name__})")

    # ── morning highlight ─────────────────────────────────────────────────
    @Slot(result=bool)
    def morningCheck(self):
        """True once per day: the first time Home is shown before 12:00."""
        now = dt.datetime.now()
        today = now.date().isoformat()
        if now.hour >= 12 or self._st.get("shown_day") == today:
            return False
        self._st["shown_day"] = today
        self._save_bg()
        return True
