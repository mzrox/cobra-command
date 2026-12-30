"""Journal and habits. (context property `journal`)

Journal: one markdown file per day  ~/.local/share/hud-pim/journal/<YYYY-MM-DD>.md  + journal/meta.json {date: {mood, tags}}.
Habits:  ~/.local/share/hud-pim/habits.json  {"habits": [{id, name, target, done: [dates], created}]}.
Private: entry text is never logged or printed. Dev override: HUD_JOURNAL_DATA=/some/dir replaces ~/.local/share/hud-pim.
Weekly review: fast local model, no tools, own LocalAI instance (doesn't cancel other AI jobs), streamed via reviewText.
"""
import datetime as dt, json, os, re, threading, time, urllib.request, uuid

from PySide6.QtCore import QObject, Signal, Slot

import vault

DATA = os.environ.get("HUD_JOURNAL_DATA") or os.path.expanduser("~/.local/share/hud-pim")
JDIR = f"{DATA}/journal"
META = f"{JDIR}/meta.json"
HABITS = f"{DATA}/habits.json"
DATE_RX = re.compile(r"^\d{4}-\d\d-\d\d$")
MOODS = ["", "awful", "low", "okay", "good", "great"]


def _read_json(path, default):
    return vault.load_json(path, default)                 # entries, meta and habits are encrypted at rest (vault.py)


def _write_atomic(path, data, text=False):
    if text:
        vault.write_text(path, data)
    else:
        vault.save_json(path, data)


def today():
    return dt.date.today().isoformat()


def wrapup_text(mat):
    """Today's wrap-up as markdown, built only from day_material() — no model, so nothing can be made up."""
    m = dict(mat)
    out = []
    done = m.get("Tasks finished", []) + m.get("Client jobs finished", []) + m.get("Code commits", [])
    if done:
        out.append("**Done**\n" + "\n".join(f"- {x}" for x in done))
    wip = [re.sub(r" — notes: .*$", "", x) for x in m.get("Client jobs worked on", [])]
    if wip:
        out.append("**Still going**\n" + "\n".join(f"- {x}" for x in wip))
    if m.get("Time tracked"):
        t = m["Time tracked"]
        out.append("**Time**\n" + t[0].replace("total", "Tracked") + (" · " + ", ".join(t[1:]) if t[1:] else ""))
    if m.get("Calls"):
        out.append("**Calls**\n" + "\n".join(f"- {re.split(r'(?<=[.!?])\s', x)[0]}" for x in m["Calls"]))
    return "\n\n".join(out)


def drop_empty(md):
    """Remove markdown headings that have nothing under them (small models like to print every section)."""
    lines, out = (md or "").splitlines(), []
    for i, l in enumerate(lines):
        if re.fullmatch(r"\s*(\*\*[^*]+\*\*:?|#+ .+)\s*", l):
            nxt = next((x for x in lines[i + 1:] if x.strip()), "")
            if not nxt or re.fullmatch(r"\s*(\*\*[^*]+\*\*:?|#+ .+)\s*", nxt):
                continue
        out.append(l)
    return "\n".join(out).strip()


class Journal(QObject):
    changed = Signal()                   # habits or journal meta changed
    toast = Signal(str)
    searchReady = Signal(str)            # JSON [{date, label, snippet, mood}]
    reviewText = Signal(str)             # streamed partial review
    reviewDone = Signal(str)             # final text ('!  …' on failure)
    aiState = Signal(bool, str)          # ollama reachable?, hint
    openRequest = Signal(str)            # launcher: "journal" | "habits"

    def __init__(self, x):
        super().__init__()
        self.x = x                  # Extras: x.sys (System), x.ai (LocalAI), x.cfg (config dict), x.brain, x.ctx (all backends)
        self._lock = threading.Lock()
        self._reviewing = False
        self._ai = None
        os.makedirs(JDIR, exist_ok=True)

    # ── journal entries ──────────────────────────────────────────────────
    def _meta(self):
        return _read_json(META, {})

    @staticmethod
    def _path(date):
        return f"{JDIR}/{date}.md"

    def read(self, date):
        try:
            return vault.read_text(self._path(date))
        except Exception:                                  # missing, or vault locked
            return ""

    @Slot(result=str)
    def today(self):
        return today()

    @Slot(str, result=str)
    def day(self, date):
        if not DATE_RX.match(date or ""):
            date = today()
        m = self._meta().get(date, {})
        d = dt.date.fromisoformat(date)
        return json.dumps({"date": date, "text": self.read(date), "mood": int(m.get("mood", 0) or 0), "tags": m.get("tags", []),
                           "label": d.strftime("%a %d %b %Y"), "isToday": date == today()})

    @Slot(str, str)
    def write(self, date, text):
        if not DATE_RX.match(date or ""):
            return
        with self._lock:
            p = self._path(date)
            if text.strip():
                _write_atomic(p, text if text.endswith("\n") else text + "\n", text=True)
            elif os.path.exists(p):
                os.remove(p)
        self.changed.emit()

    def _set_meta(self, date, **kv):
        with self._lock:
            meta = self._meta()
            m = {**meta.get(date, {}), **kv}
            m = {k: v for k, v in m.items() if v not in (0, "", [], None)}
            if m:
                meta[date] = m
            else:
                meta.pop(date, None)
            _write_atomic(META, meta)
        self.changed.emit()

    @Slot(str, int)
    def setMood(self, date, mood):
        if DATE_RX.match(date or "") and 0 <= mood <= 5:
            self._set_meta(date, mood=mood)

    @Slot(str, str)
    def setTags(self, date, tags):
        if not DATE_RX.match(date or ""):
            return
        out = []
        for t in re.split(r"[,\s]+", tags):
            t = t.strip().lstrip("#").lower()
            if t and t not in out:
                out.append(t[:32])
        self._set_meta(date, tags=out[:12])

    def append(self, text, date=None):
        """Launcher `j <text>`: a timestamped line at the end of today's entry."""
        date = date or today()
        with self._lock:
            cur = self.read(date)
            line = f"- {dt.datetime.now().strftime('%H:%M')} · {text.strip()}\n"
            if cur and not cur.endswith("\n"):
                cur += "\n"
            _write_atomic(self._path(date), cur + line, text=True)
        self.changed.emit()

    @Slot(int, result=str)
    def strip(self, days):
        """The last `days` days, oldest first: has an entry? mood colour index."""
        try:
            have = {n[:-3] for n in os.listdir(JDIR) if n.endswith(".md")}
        except OSError:
            have = set()
        meta, t = self._meta(), dt.date.today()
        out = []
        for i in range(days - 1, -1, -1):
            d = t - dt.timedelta(days=i)
            k = d.isoformat()
            out.append({"date": k, "d": d.day, "dow": d.strftime("%a")[:2], "has": k in have,
                        "mood": int(meta.get(k, {}).get("mood", 0) or 0), "month": d.strftime("%b") if d.day == 1 or i == days - 1 else ""})
        return json.dumps(out)

    @Slot(result=str)
    def stats(self):
        try:
            n = sum(1 for x in os.listdir(JDIR) if x.endswith(".md"))
        except OSError:
            n = 0
        t, streak = dt.date.today(), 0
        d = t if os.path.exists(self._path(t.isoformat())) else t - dt.timedelta(days=1)
        while os.path.exists(self._path(d.isoformat())):
            streak += 1
            d -= dt.timedelta(days=1)
        return json.dumps({"entries": n, "streak": streak})

    @Slot(str)
    def searchAsync(self, q):
        q = q.strip().lower()
        self._sgen = getattr(self, "_sgen", 0) + 1
        gen = self._sgen

        def go():
            out = []                                       # empty query: the most recent entries
            meta = self._meta()
            tagq = q.lstrip("#")
            try:
                names = sorted((n for n in os.listdir(JDIR) if n.endswith(".md")), reverse=True)
            except OSError:
                names = []
            for n in names:
                date = n[:-3]
                if not DATE_RX.match(date):
                    continue
                txt = self.read(date)
                tags = meta.get(date, {}).get("tags", [])
                low = txt.lower()
                i = low.find(q) if q else -1
                if q and i < 0 and tagq not in tags:
                    continue
                txt = re.sub(r"(?m)^#+\s*", "", txt)
                i = txt.lower().find(q) if q else -1
                if i >= 0:
                    a = max(0, i - 40)
                    snip = ("…" if a else "") + " ".join(txt[a:i + len(q) + 80].split())
                else:
                    snip = " ".join(txt.split())[:140]
                out.append({"date": date, "label": dt.date.fromisoformat(date).strftime("%a %d %b %Y"), "snippet": snip,
                            "mood": int(meta.get(date, {}).get("mood", 0) or 0), "tags": " ".join("#" + t for t in tags)})
                if len(out) >= (60 if q else 30):
                    break
            if gen == self._sgen:
                self.searchReady.emit(json.dumps(out))
        threading.Thread(target=go, daemon=True).start()

    # ── habits ───────────────────────────────────────────────────────────
    def _habits(self):
        return _read_json(HABITS, {"habits": []}).get("habits", [])

    def _save_habits(self, hs):
        with self._lock:
            _write_atomic(HABITS, {"habits": hs})
        self.changed.emit()

    @staticmethod
    def _stats(h, t=None):
        t = t or dt.date.today()
        done = set(h.get("done", []))
        streak, d = 0, t if t.isoformat() in done else t - dt.timedelta(days=1)
        while d.isoformat() in done:
            streak += 1
            d -= dt.timedelta(days=1)
        last7 = [{"date": (t - dt.timedelta(days=i)).isoformat(), "dow": (t - dt.timedelta(days=i)).strftime("%a")[:2],
                  "on": (t - dt.timedelta(days=i)).isoformat() in done} for i in range(6, -1, -1)]
        target = max(1, min(7, int(h.get("target", 7) or 7)))
        first = t.replace(day=1)
        created = dt.date.fromisoformat(min([h.get("created", first.isoformat())[:10]] + sorted(done)[:1]))   # back-filled days count too
        start = max(first, min(created, t))
        days = (t - start).days + 1
        month_done = sum(1 for x in done if x[:7] == t.isoformat()[:7])
        want = max(1, round(target * days / 7))
        week_start = t - dt.timedelta(days=t.weekday())
        week = sum(1 for x in done if week_start.isoformat() <= x <= t.isoformat())
        return {"id": h["id"], "name": h["name"], "target": target, "today": t.isoformat() in done, "streak": streak,
                "last7": last7, "month": min(100, round(100 * month_done / want)), "week": week, "total": len(done)}

    @Slot(result=str)
    def habits(self):
        t = dt.date.today()
        return json.dumps([self._stats(h, t) for h in self._habits()])

    @Slot(str, int, result=str)
    def addHabit(self, name, target):
        name = " ".join(name.split())[:60]
        if not name:
            return ""
        hs = self._habits()
        h = {"id": uuid.uuid4().hex[:8], "name": name, "target": max(1, min(7, target)), "done": [], "created": today()}
        hs.append(h)
        self._save_habits(hs)
        return h["id"]

    @Slot(str)
    def deleteHabit(self, hid):
        self._save_habits([h for h in self._habits() if h["id"] != hid])

    @Slot(str, str)
    def renameHabit(self, hid, name):
        name = " ".join(name.split())[:60]
        hs = self._habits()
        for h in hs:
            if h["id"] == hid and name:
                h["name"] = name
        self._save_habits(hs)

    @Slot(str, int)
    def setTarget(self, hid, target):
        hs = self._habits()
        for h in hs:
            if h["id"] == hid:
                h["target"] = max(1, min(7, target))
        self._save_habits(hs)

    @Slot(str, str)
    def toggleHabit(self, hid, date):
        date = date if DATE_RX.match(date or "") else today()
        hs = self._habits()
        for h in hs:
            if h["id"] == hid:
                done = set(h.get("done", []))
                done.symmetric_difference_update({date})
                h["done"] = sorted(done)[-800:]
        self._save_habits(hs)

    def find_habit(self, name):
        low = name.strip().lower()
        hs = self._habits()
        return next((h for h in hs if h["name"].lower() == low), None) or \
            next((h for h in hs if h["name"].lower().startswith(low)), None) or \
            next((h for h in hs if low in h["name"].lower()), None)

    def check_habit(self, name):
        """Launcher `habit <name>`: mark it done today (never un-checks). Returns a toast."""
        h = self.find_habit(name)
        if not h:
            return f"!  no habit “{name.strip()}” — add it in Organize → Habits"
        if today() in h.get("done", []):
            return f"✓  {h['name']} already done today"
        self.toggleHabit(h["id"], today())
        s = self._stats(next(x for x in self._habits() if x["id"] == h["id"]))
        return f"✓  {h['name']} — {s['streak']} day streak"

    # ── weekly review (fast local model, no tools) ───────────────────────
    def _llm(self):
        if self._ai is None:
            from localai import LocalAI
            self._ai = LocalAI(self.x.cfg)                 # own instance: a new review never cancels other AI work (and vice versa)
        return self._ai

    def fast_model(self):
        cfg = self.x.cfg
        return cfg.get("fast_model", "huihui_ai/qwen3.5-abliterated:2B-q8_0") or cfg.get("chat_model") or cfg.get("ai_model", "qwen3.5:2b")

    def _reachable(self):
        try:
            with urllib.request.urlopen(self._llm().url + "/api/tags", timeout=1.5) as r:
                return r.status == 200
        except Exception:
            return False

    @Slot()
    def aiCheckAsync(self):
        def go():
            ok = self._reachable()
            self.aiState.emit(ok, "" if ok else "local AI is off — start it:  sudo systemctl enable --now ollama")
        threading.Thread(target=go, daemon=True).start()

    def week_material(self):
        t = dt.date.today()
        meta, parts = self._meta(), []
        for i in range(6, -1, -1):
            d = t - dt.timedelta(days=i)
            k = d.isoformat()
            txt = self.read(k).strip()
            m = meta.get(k, {})
            mood = MOODS[int(m.get("mood", 0) or 0)]
            if not txt and not mood:
                continue
            head = d.strftime("%A %d %b") + (f" — mood: {mood}" if mood else "") + (f" — tags: {', '.join(m['tags'])}" if m.get("tags") else "")
            parts.append(f"### {head}\n{txt[:1800]}")
        hab = []
        for h in self._habits():
            s = self._stats(h, t)
            hab.append(f"- {s['name']}: {sum(1 for x in s['last7'] if x['on'])}/7 days (target {s['target']}/week), streak {s['streak']}")
        done = []
        try:
            from pim import pim as hp
            since = (t - dt.timedelta(days=6)).isoformat()
            done = [f"- {x['title']}" for x in hp.load(hp.TASKS) if x.get("done") and (x.get("doneAt") or "")[:10] >= since][:40]
        except Exception:
            pass
        return parts, hab, done

    @Slot()
    def reviewAsync(self):
        if self._reviewing:
            return
        self._reviewing, self._kind = True, "week"

        def go():
            try:
                if not self._reachable():
                    self.reviewDone.emit("!  Local AI isn't running — start it:  sudo systemctl enable --now ollama")
                    return
                parts, hab, done = self.week_material()
                if not parts and not hab and not done:
                    self.reviewDone.emit("!  Nothing to review yet — write a few journal entries or check some habits first.")
                    return
                body = ("## Journal (last 7 days)\n" + ("\n\n".join(parts) or "(no entries)") +
                        "\n\n## Habits\n" + ("\n".join(hab) or "(none)") +
                        "\n\n## Tasks completed\n" + ("\n".join(done) or "(none)"))
                msgs = [{"role": "system", "content":
                         "You write a short, warm, honest weekly review for the user from their own private journal, habit stats and "
                         "completed tasks. Write in second person (\"you\"). Use markdown with exactly these sections: "
                         "**Highlights**, **Mood & energy**, **Habits**, **Wins**, **Next week** (2-3 concrete, kind suggestions). "
                         "Bullet points, under 220 words total. Only use facts from the material; never invent events."},
                        {"role": "user", "content": body[:14000]}]
                model = self.fast_model()
                self.reviewText.emit("thinking about your week…")
                clean = lambda s: re.sub(r"<think>.*?(</think>|$)", "", s, flags=re.S).strip()
                full = self._llm().chat(msgs, lambda s: self.reviewText.emit(clean(s) or "…"), max_tokens=600, temperature=0.4, model=model)
                self.reviewDone.emit(clean(full) or "!  The model returned nothing — try again.")
            except Exception as e:
                self.reviewDone.emit(f"!  {e.__class__.__name__}")
            finally:
                self._reviewing = False
        threading.Thread(target=go, daemon=True).start()

    # ── end-of-day wrap-up (fast local model, no tools) ──────────────────
    def day_material(self):
        """Today, from what COBRA already knows: tasks done, client jobs finished / worked on, git commits, tracked time,
        calls, payments. Returns a list of (heading, lines)."""
        ctx = getattr(self.x, "ctx", None) or {}
        today = dt.date.today().isoformat()
        t0 = time.mktime(dt.date.today().timetuple())
        out = []
        try:
            from pim import pim as hp
            done = [x["title"] for x in hp.load(hp.TASKS) if x.get("done") and (x.get("doneAt") or "")[:10] == today]
            out.append(("Tasks finished", done[:30]))
        except Exception:
            pass
        cl = ctx.get("clients")
        if cl is not None and cl.ready():
            fin, wip = [], []
            with cl._lock:
                for c in (cl._d or {}).get("clients", []):
                    for j in c["jobs"]:
                        if j["status"] == "done" and (j.get("done_at") or 0) >= t0:
                            fin.append(f"{c['name']}: {j['title']}" + (f" (by {j['who']})" if j.get("who") else ""))
                        elif (j.get("updated") or 0) >= t0 and j["status"] != "done":
                            st = {"todo": "to do", "doing": "working on it", "waiting": "waiting on them"}.get(j["status"], j["status"])
                            wip.append(f"{c['name']}: {j['title']} ({st})" + (f" — notes: {j['work'].strip()[-240:]}" if j["work"].strip() else ""))
            out += [("Client jobs finished", fin), ("Client jobs worked on", wip[:15])]
        commits = []
        proj = ctx.get("proj")
        if proj is not None:
            import subprocess
            me = subprocess.run(["git", "config", "--global", "user.email"], capture_output=True, text=True).stdout.strip()
            for p in proj.paths()[:80]:
                try:
                    r = subprocess.run(["git", "-C", p, "log", "--since=midnight", "--no-merges", "--pretty=%s"] + ([f"--author={me}"] if me else []),
                                       capture_output=True, text=True, timeout=4)
                except Exception:
                    continue
                msgs = [m for m in r.stdout.splitlines() if m.strip() and not re.match(r"^save \d{4}-\d\d-\d\d \d\d:\d\d$", m.strip())]   # not the dotfiles autosaves
                if msgs:
                    commits.append(f"{os.path.basename(p.rstrip('/'))}: " + "; ".join(msgs[:8]))
        out.append(("Code commits", commits))
        tt = ctx.get("tt")
        if tt is not None:
            try:
                from timetrack import fmt_dur
                tot, items = tt.summary()
                if tot >= 600:
                    out.append(("Time tracked", [f"total {fmt_dur(tot)}"] + [f"{n}: {fmt_dur(s)}" + (f" (client {c})" if c else "") for n, _, s, c in items[:8]]))
            except Exception:
                pass
        calls = ctx.get("calls")
        if calls is not None:
            try:
                cs = [c for c in calls.all_records() if c.get("started", 0) >= t0]
                out.append(("Calls", [f"{c.get('title') or 'Call'}: {c.get('summary', '')[:300]}" for c in cs]))
            except Exception:
                pass
        return [(h, l) for h, l in out if l]

    @Slot()
    def wrapupAsync(self):
        if self._reviewing:
            return
        self._reviewing, self._kind = True, "day"

        def go():
            try:
                mat = self.day_material()
                if not mat:
                    self.reviewDone.emit("!  Nothing to wrap up yet today: no finished tasks, jobs, commits, tracked time or calls.")
                    return
                self.reviewDone.emit(wrapup_text(mat))          # straight from your data; no model, so nothing is made up
            except Exception as e:
                self.reviewDone.emit(f"!  {e.__class__.__name__}")
            finally:
                self._reviewing = False
        threading.Thread(target=go, daemon=True).start()

    @Slot(result=bool)
    def reviewing(self):
        return self._reviewing

    @Slot(str)
    def saveReview(self, text):
        if not text.strip() or text.startswith("!"):
            return
        date = today()
        with self._lock:
            cur = self.read(date)
            if cur and not cur.endswith("\n"):
                cur += "\n"
            head = f"Day wrap-up · {time.strftime('%H:%M')}" if getattr(self, "_kind", "week") == "day" else f"Week review · {dt.date.today().strftime('%d %b %Y')}"
            block = f"{'' if not cur else chr(10)}## {head}\n\n{text.strip()}\n"
            _write_atomic(self._path(date), cur + block, text=True)
        self.changed.emit()
        self.toast.emit("✓  saved to today's journal")

    @Slot(result=str)
    def devStart(self):
        """Dev only: HUD_JOURNAL_START=journal|habits opens that Organize page on start (offscreen renders)."""
        return os.environ.get("HUD_JOURNAL_START", "")

    @Slot(str)
    def requestOpen(self, page):
        self.openRequest.emit(page)
