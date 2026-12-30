"""Clients: client work cockpit (context property `clients`, sidebar → Clients).

One record per client / project / personal account set: logins · jobs (status, what they asked, steps, what I did) · messages · files · notes.
A file can belong to one job (`job`: its id); the client's Files block shows them all. Deleting a job keeps its files on the client.
Adding files from disk MOVES them in: once the encrypted copy reads back identical, the original is deleted (user's wish: no duplicates).
"Save a copy" writes a plain copy back out; "Copy" puts the file on the clipboard (paste into Dolphin, a chat, an email; images also as a picture).
Storage   DIR (default ~/.local/share/cobra-clients, 700; env HUD_CLIENTS_DIR; test instances default to <AI_DIR>-clients)
            clients.enc     everything as JSON, AES-256-GCM with the vault data key (always encrypted, whatever the chats switch says)
            files/<id>      attached images/files, encrypted the same way;  cache/<id>  encrypted thumbnails (regenerated on demand)
Secrets   list()/get() never contain passwords or sealed notes — QML gets `has: true` and asks reveal()/copySecret() for one at a time.
          With a Brain PIN set those need it (unlock(), forgotten after 10 idle minutes). Copies go to the clipboard as "sensitive"
          (Klipper keeps no history) and are withdrawn after 45 s. The launcher and the AI only ever see names, jobs and notes.
Threads   disk / crypto / subprocess work runs in one worker; mutations edit memory under a lock, emit `changed`, then save in order.
Other programs (cobra-link, for Claude Duet: jobs only) may change clients.enc: writes take DIR/.lock and the app
reloads when the file changes under it (inotify on DIR, no polling).
Deleted clients sit in "trash" for 30 days (restore from the undo toast/menu). Nothing runs in the background.
"""
import base64, concurrent.futures, contextlib, datetime as dt, fcntl, glob, hashlib, json, os, re, secrets, shutil, subprocess, threading, time, urllib.parse

from PySide6.QtCore import QCoreApplication, QFileSystemWatcher, QMimeData, QObject, QTimer, QUrl, Property, Signal, Slot
from PySide6.QtGui import QGuiApplication, QImage

import vault
from docs import _key, _launch, _mkdir, _shred, guess_mime, human, kind_of, make_thumb, parse_date, safe_name

HOME = vault.HOME
DIR = os.environ.get("HUD_CLIENTS_DIR") or (os.path.abspath(vault.AI_DIR).rstrip("/") + "-clients" if vault.TEST
                                            else f"{HOME}/.local/share/cobra-clients")
DATA, FILES, CACHE = f"{DIR}/clients.enc", f"{DIR}/files", f"{DIR}/cache"
OPEN_ROOT = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/cobra-{os.getuid()}", "cobra-clients-open" + ("-test" if vault.TEST else ""))
DRY = bool(os.environ.get("HUD_DOCS_DRY"))
STATUSES = ["todo", "doing", "waiting", "done"]
LABEL = {"todo": "To do", "doing": "Working", "waiting": "Waiting on them", "done": "Done"}
KINDS = ["client", "project", "personal"]
CLIP_TTL, IDLE_LOCK, OPEN_TTL, TRASH_DAYS, MAX_SIZE = 45, 600, 600, 30, 100 << 20
COPY_TTL = 3600                       # a copied file stays pasteable this long (plain temp copy, wiped after / on quit)


def _mtime():
    try:
        return os.stat(DATA).st_mtime_ns
    except OSError:
        return 0


@contextlib.contextmanager
def flock():
    """Cross-process lock for read-modify-write of clients.enc."""
    _mkdir(DIR)
    with open(f"{DIR}/.lock", "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(lk, fcntl.LOCK_UN)


def nid():
    return secrets.token_hex(6)


def new_client(name, kind="client", **kw):
    now = time.time()
    return {"id": nid(), "name": name, "kind": kind, "status": "active", "site": "", "contact": "", "email": "", "phone": "", "project": "",
            "created": now, "updated": now, "logins": [], "jobs": [], "messages": [], "files": [], "notes": [], **kw}


def new_job(title, status="todo", **kw):
    now = time.time()
    return {"id": nid(), "title": title, "status": status, "due": "", "who": "", "ask": "", "work": "", "steps": [], "created": now, "updated": now,
            "done_at": now if status == "done" else 0, **kw}


def norm(url):
    u = (url or "").strip()
    return u if not u or "://" in u else "https://" + u


def host(url):
    h = urllib.parse.urlsplit(norm(url)).netloc.lower()
    return h[4:] if h.startswith("www.") else h


COMMON_PW = set("""123456 123456789 12345678 password qwerty 12345 1234567 111111 1234567890 123123 abc123 1234 password1 iloveyou
1q2w3e4r 000000 qwerty123 zaq12wsx dragon sunshine princess letmein 654321 monkey 27653 1qaz2wsx 123321 qwertyuiop superman asdfghjkl
welcome admin admin123 root toor pakistan pakistan123 lahore karachi islamabad passw0rd p@ssw0rd p@ssword qwerty1 football baseball
master hello freedom whatever trustno1 starwars 112233 696969 shadow michael jennifer 666666 121212 mustang access batman login
welcome1 test test123 guest changeme default secret 987654321 7777777 88888888 asdf1234 Aa123456 a123456 abcd1234 india123""".split())


def pw_strength(pw, near=()):
    """(estimated bits, [plain-language problems]). Conservative: patterns cut the estimate hard."""
    import math
    why, low = [], pw.lower()
    if low in {c.lower() for c in COMMON_PW} or re.sub(r"[\d!@#$%^&*.]+$", "", low) in {c.lower() for c in COMMON_PW if c.isalpha()}:
        why.append("a very common password")
    pool = sum(n for ok, n in ((re.search(r"[a-z]", pw), 26), (re.search(r"[A-Z]", pw), 26), (re.search(r"\d", pw), 10),
                                (re.search(r"[^A-Za-z0-9]", pw), 33)) if ok)
    eff = len(pw)
    for m in re.finditer(r"(.)\1{2,}", pw):                 # "aaaa" counts as about two characters
        eff -= len(m.group(0)) - 2
    for seq in ("abcdefghijklmnopqrstuvwxyz", "0123456789", "qwertyuiop", "asdfghjkl", "zxcvbnm"):
        for k in range(len(seq) - 3):
            if seq[k:k + 4] in low:
                eff -= 2
                if "has a sequence like abcd or 1234" not in why:
                    why.append("has a sequence like abcd or 1234")
    if re.search(r"(19[5-9]\d|20[0-3]\d)", pw):
        eff -= 2
        why.append("has a year in it")
    words = {x for n in near for x in re.split(r"[^a-z0-9]+", (n or "").lower().split("@")[0]) if len(x) >= 4}
    hit = max((w for w in words if w in low), key=len, default="")
    if hit:
        eff -= len(hit) - 1
        why.append("contains the name or username")
    bits = max(0.0, eff) * math.log2(pool or 1)
    if len(pw) < 10:
        why.append(f"short ({len(pw)} characters)")
    if pool <= 36 and len(pw) < 14:
        why.append("only letters or numbers")
    if "a very common password" in why:
        bits = min(bits, 10)
    return round(bits), why


def sites_of(c):
    """A client's websites, main one first. `site` always mirrors the first (older entries only have that)."""
    return c.get("sites") or ([c["site"]] if c["site"] else [])


def site_names(urls):
    """Short names for showing: the host, with its path only when two sites share a host."""
    hs = [host(u) for u in urls]
    return [h + urllib.parse.urlsplit(u).path.rstrip("/") if hs.count(h) > 1 else h for h, u in zip(hs, urls)]


def due_at(iso):
    """Stored deadline ('2026-12-11' or '2026-12-11T15:00') → (moment it is late, has a time) or (None, False)."""
    try:
        d = dt.datetime.fromisoformat(iso)
    except (ValueError, TypeError):
        return None, False
    return (d, True) if "T" in iso else (d + dt.timedelta(days=1), False)


def due_key(iso):
    """Sorts deadlines: a day without a time counts as the end of that day, no deadline comes last."""
    return (iso if "T" in iso else iso + "T99") if iso else "9999"


def due_label(iso):
    at, timed = due_at(iso)
    if not at:
        return "", 0
    now = dt.datetime.now()
    d = dt.date.fromisoformat(iso[:10])
    n = (d - now.date()).days
    late = at <= now
    if late and n == 0:
        m = int((now - at).total_seconds() // 60)
        return (f"{m // 60} h late" if m >= 60 else f"{m} min late" if m else "due now"), -1
    txt = "today" if n == 0 else "tomorrow" if n == 1 else "yesterday" if n == -1 else f"{-n} d late" if n < 0 else d.strftime("%a") if n < 7 else d.strftime("%d %b")
    return txt + (f" {iso[11:16]}" if timed and not late else ""), (-1 if late else 1 if n <= 1 else 0)


def due_full(iso):
    """'Fri 11 Dec, 15:00' for the job page."""
    at, timed = due_at(iso)
    if not at:
        return ""
    d = dt.date.fromisoformat(iso[:10])
    return f"{d:%a} {d.day} {d:%b}" + (f" {d.year}" if d.year != dt.date.today().year else "") + (f", {iso[11:16]}" if timed else "")


_MON = r"(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"
_DAY = (r"(?:today|tonight|tomorrow|tmr|in \d+ ?(?:d|days?|w|weeks?)|\d+d|(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?|\d{4}-\d\d-\d\d"
        rf"|\d{{1,2}}(?:st|nd|rd|th)? {_MON}(?: \d{{4}})?|{_MON} \d{{1,2}}(?:st|nd|rd|th)?)")
_TIME = r"(?:\d{1,2}(?::\d\d)? ?(?:am|pm)|\d{1,2}:\d\d|noon)"
_WHEN = re.compile(rf"(?i)(?:(?:by|on|due) )?(?:{_DAY}(?: (?:at |by )?{_TIME})?|{_TIME} (?:on )?{_DAY})|(?:by|due|due at) {_TIME}")


def parse_time(s):
    """'3pm' | '15:00' | '2:30 pm' | 'noon' → 'HH:MM', '' when it isn't a time."""
    s = re.sub(r"^at\s+", "", (s or "").strip().lower())
    if s == "noon":
        return "12:00"
    m = re.fullmatch(r"(\d{1,2})(?::(\d\d))?\s*(am|pm)?", s)
    if not m or not (m[2] or m[3]):
        return ""
    h, mi = int(m[1]), int(m[2] or 0)
    if m[3] and not 1 <= h <= 12:
        return ""
    h = h % 12 + (12 if m[3] == "pm" else 0) if m[3] else h
    return f"{h:02d}:{mi:02d}" if h < 24 and mi < 60 else ""


def parse_day(s):
    """today | tomorrow | fri | 3d | 20 jan | jan 20 | 2027-01-20 | 12/3/2027 → ISO date, None when unreadable."""
    today = dt.date.today()
    days = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    if s in ("today", "tonight"):
        return today.isoformat()
    if s in ("tomorrow", "tmr", "tom"):
        return (today + dt.timedelta(days=1)).isoformat()
    m = re.fullmatch(r"(?:in )?(\d{1,3})\s*(d|days?|w|weeks?)", s)
    if m:
        return (today + dt.timedelta(days=int(m[1]) * (7 if m[2][0] == "w" else 1))).isoformat()
    if s[:3] in days and re.fullmatch(r"(mon|tues?|wed(nes)?|thu(rs)?|fri|sat(ur)?|sun)(day)?", s):
        return (today + dt.timedelta(days=((days.index(s[:3]) - today.weekday() - 1) % 7) + 1)).isoformat()
    m = re.fullmatch(rf"(\d{{1,2}})(?:st|nd|rd|th)? ({_MON})", s) or re.fullmatch(rf"({_MON}) (\d{{1,2}})(?:st|nd|rd|th)?", s)
    if m:                                                                    # no year: the next time that day comes round
        n, mon = (m[1], m[2]) if m[1].isdigit() else (m[2], m[1])
        for y in range(today.year, today.year + 9):
            try:
                d = dt.datetime.strptime(f"{n} {mon[:3]} {y}", "%d %b %Y").date()
            except ValueError:
                continue
            if d >= today:
                return d.isoformat()
        return None
    return parse_date(re.sub(r"(?<=\d)(st|nd|rd|th)\b", "", s)) or None


def parse_due(s):
    """'' | a day | a time | both, in either order ('fri 3pm', '15:00 tomorrow', '2027-01-20T09:30') → ISO date or minute, '' or None when unreadable."""
    s = re.sub(r"^(by|on|due)\s+", "", re.sub(r"\s+", " ", (s or "").strip().lower()))
    if not s:
        return ""
    s = re.sub(r"^(\d{4}-\d\d-\d\d)t(?=\d)", r"\1 ", s)
    tm, m = "", re.search(rf"(?:^| )(?:(?:at|by) )?({_TIME})$", s)
    if m:
        s, tm = s[:m.start()], parse_time(m[1])
    else:
        m = re.match(rf"(?:at )?({_TIME}) (?:on )?", s)
        if m:
            s, tm = s[m.end():], parse_time(m[1])
    if m and not tm:
        return None
    if tm and not s:                                                         # only a time: the next time it is that late
        now = dt.datetime.now()
        return f"{now.date() if tm > now.strftime('%H:%M') else now.date() + dt.timedelta(days=1)}T{tm}"
    d = parse_day(s)
    return None if not d else f"{d}T{tm}" if tm else d


def split_due(text):
    """'Fix search fri 3pm' → ('Fix search', '2026-12-11T15:00'). A time on its own only counts after by/due, so 'Open at 9am' stays a title."""
    w = text.split()
    for k in range(min(6, len(w) - 1), 0, -1):
        tail = " ".join(w[-k:])
        if _WHEN.fullmatch(tail):
            iso = parse_due(re.sub(r"(?i)^due at ", "", tail))
            if iso:
                return re.sub(r"(?i)\s+(by|on|due)$", "", " ".join(w[:-k])), iso
    return text, ""


class Clients(QObject):
    changed = Signal()
    toast = Signal(str)
    thumbReady = Signal(str)
    unlockResult = Signal(bool)
    openRequested = Signal()                 # launcher: PageClients takes takePending() and shows that client
    draft = Signal(str, str, bool)           # job id, text so far, finished
    added = Signal(str)                      # id of a client that was just created
    _ui = Signal(object)                     # worker → run this callable on the UI thread
    shotReady = Signal()                     # Meta+Shift+J screenshot captured → app opens the palette to pick its job

    def __init__(self, x):
        super().__init__()
        self.x = x
        self._pool = concurrent.futures.ThreadPoolExecutor(max_workers=1, thread_name_prefix="clients")
        self._aux = concurrent.futures.ThreadPoolExecutor(max_workers=2, thread_name_prefix="clients-aux")
        self._lock = threading.RLock()
        self._d = None                       # {"v", "clients", "trash"} once loaded
        self._err = ""
        self._mt, self._writing = 0, 0       # file mtime we last read/wrote · saves still queued
        self._thumbs, self._want = {}, set()
        self._ok = False                     # PIN accepted this session
        self._pin, self._pin_t = False, -99.0
        self._pending = ""
        self._pend_item = ""
        self._clip = None
        self._opened = set()
        self._drafting = ""
        self._idle = QTimer(self)
        self._idle.setSingleShot(True)
        self._idle.setInterval(IDLE_LOCK * 1000)
        self._idle.timeout.connect(self.lock)
        self._ui.connect(lambda fn: fn())
        app = QCoreApplication.instance()
        if app is not None:
            app.aboutToQuit.connect(self._quit)
            _mkdir(DIR)
            self._w = QFileSystemWatcher([DIR])                # changed by another program → reload
            self._w.directoryChanged.connect(self._outside)
        self._pool.submit(self._wipe)
        self._pool.submit(self._load)

    # ── load / save ──────────────────────────────────────────────────────
    def _load(self, force=False):
        if self._d is not None and not force:
            return
        try:
            if not _key():
                raise vault.VaultLocked("clients")
            mt = _mtime()
            d = json.loads(vault.read_bytes(DATA)) if os.path.exists(DATA) else {}
            cut = time.time() - TRASH_DAYS * 86400
            gone = [c for c in d.get("trash", []) if c.get("deleted", 0) < cut]
            d = {"v": 1, "clients": d.get("clients", []), "trash": [c for c in d.get("trash", []) if c not in gone],
                 "ui": d.get("ui", {})}
            with self._lock:
                self._d, self._err, self._mt = d, "", mt
            for c in gone:
                for f in c["files"]:
                    _shred(f"{FILES}/{f['id']}"); _shred(f"{CACHE}/{f['id']}")
            if gone:
                self._save()
        except vault.VaultLocked:
            self._err = "The vault is locked. Unlock it in Settings → Privacy with your recovery code."
        except Exception as e:
            self._err = f"Couldn't read your clients ({e.__class__.__name__}). Nothing was changed."
        self.changed.emit()

    def _save(self):
        """Any thread. Snapshot now, encrypt + write in the worker (order preserved)."""
        with self._lock:
            if self._d is None:
                return
            blob = json.dumps(self._d, ensure_ascii=False).encode()
            self._writing += 1

        def go():
            try:
                with flock():
                    vault.write_bytes(DATA, blob, encrypt_=True)
                    self._mt = _mtime()
            except Exception as e:
                self.toast.emit(f"!  couldn't save clients: {e.__class__.__name__}")
            finally:
                with self._lock:
                    self._writing -= 1
        self._pool.submit(go)

    def _outside(self, *_):
        if self._d is not None and not self._writing and _mtime() != self._mt:
            self._pool.submit(self._fresh)

    def _fresh(self):
        """Pick up edits another program made since we last read the file (skipped while our own saves are queued)."""
        with self._lock:
            if self._d is not None and not self._writing and _mtime() != self._mt:
                self._load(True)

    def _c(self, cid):
        self._fresh()
        return next((c for c in (self._d or {}).get("clients", []) if c["id"] == cid), None)

    @staticmethod
    def _in(c, key, i):
        return next((r for r in (c or {}).get(key, []) if r["id"] == i), None)

    def _touch(self, c, quiet=False):
        c["updated"] = time.time()
        self._save()
        if not quiet:
            self.changed.emit()

    @Slot()
    def activate(self):
        if self._d is None:
            self._pool.submit(self._load)
        else:
            self._outside()

    @Slot(result=bool)
    def ready(self):
        return self._d is not None

    @staticmethod
    def _scope(c):
        """Real clients live on the Clients page; your own accounts, notes and projects live in Me."""
        return "client" if c["kind"] == "client" else "mine"

    @Slot(str, result=str)
    def scopeOf(self, cid):
        c = self._c(cid)
        return self._scope(c) if c else ""

    @Slot(str, result=str)
    def meta(self, scope="client"):
        cs = [c for c in (self._d or {}).get("clients", []) if self._scope(c) == scope]
        jobs = [j for c in cs for j in c["jobs"] if j["status"] != "done"]
        return json.dumps({"loaded": self._d is not None, "error": self._err, "total": len(cs), "open": len(jobs),
                           "doing": sum(j["status"] == "doing" for j in jobs), "waiting": sum(j["status"] == "waiting" for j in jobs),
                           "late": sum(due_label(j["due"])[1] < 0 for j in jobs), "trash": len((self._d or {}).get("trash", [])),
                           "secure": self._secure(), "pin": self._has_pin()})

    # ── PIN gate (secrets only) ──────────────────────────────────────────
    def _has_pin(self):
        now = time.monotonic()
        if now - self._pin_t > 5:
            b = (getattr(self.x, "ctx", None) or {}).get("ai") or getattr(self.x, "brain", None)
            try:
                self._pin = bool(b and b.hasPin())
            except Exception:
                self._pin = False
            self._pin_t = now
        return self._pin

    def _secure(self):
        """True = secrets may be shown/copied right now."""
        return not self._has_pin() or self._ok

    secure = Property(bool, lambda self: self._secure(), notify=changed)

    @Slot(str)
    def unlock(self, pin):
        def go():
            b = (getattr(self.x, "ctx", None) or {}).get("ai") or getattr(self.x, "brain", None)
            ok = bool(b) and b.checkPin(pin)

            def ui():
                self._ok = ok
                if ok:
                    self._idle.start()
                    self.changed.emit()
                self.unlockResult.emit(ok)
            self._ui.emit(ui)
        self._aux.submit(go)

    @Slot()
    def lock(self):
        if self._ok:
            self._ok = False
            self.changed.emit()

    def _guard(self):
        if not self._secure():
            self.toast.emit("!  locked — enter your PIN first")
            return False
        if self._ok:
            self._idle.start()
        return True

    # ── reading ──────────────────────────────────────────────────────────
    @staticmethod
    def _hay(c):
        parts = [c["name"], *sites_of(c), c["contact"], c["email"], c["phone"]]
        parts += [f"{l['label']} {l['url']} {l['user']}" for l in c["logins"]]
        parts += [f"{j['title']} {j.get('who', '')} {j['ask']} {j['work']} " + " ".join(s["t"] for s in j["steps"]) for j in c["jobs"]]
        parts += [f"{m['title']} {m['text']}" for m in c["messages"]] + [f["name"] for f in c["files"]]
        parts += [n["title"] + ("" if n.get("sealed") else " " + n["text"]) for n in c["notes"]]
        return "\n".join(parts)

    def _row(self, c, hit=""):
        op = [j for j in c["jobs"] if j["status"] != "done"]
        op.sort(key=lambda j: (due_label(j["due"])[1] >= 0, ["doing", "todo", "waiting"].index(j["status"]), due_key(j["due"]), -j["updated"]))
        late = sum(due_label(j["due"])[1] < 0 for j in op)
        group = "archived" if c["status"] == "archived" else c["kind"]
        sub = hit or (f"{op[0]['title']}" if op else "No open jobs" if c["kind"] != "personal" else f"{len(c['logins'])} login{'' if len(c['logins']) == 1 else 's'}")
        done = max((j for j in c["jobs"] if j["status"] == "done"), key=lambda j: j["done_at"] or 0, default=None)
        words = re.findall(r"[A-Za-z0-9]+", c["name"])
        mono = ((words[0][0] + (words[1][0] if len(words) > 1 else words[0][1:2])) if words else "?").upper()
        return {"id": c["id"], "name": c["name"], "kind": c["kind"], "status": c["status"], "group": group, "open": len(op), "late": late,
                "doing": sum(j["status"] == "doing" for j in op), "waiting": sum(j["status"] == "waiting" for j in op), "sub": sub,
                "mono": mono, "host": host(c["site"]), "sites": "\n".join(sites_of(c)), "siteNames": "\n".join(site_names(sites_of(c))), "hit": bool(hit), "next": op[0]["title"] if op else "", "nextStatus": op[0]["status"] if op else "",
                "last": done["title"] if done else "", "lastWhen": dt.date.fromtimestamp(done["done_at"]).strftime("%b %Y") if done and done["done_at"] else "",
                "logins": len(c["logins"]), "notes": len(c["notes"]),
                "nextDue": due_label(op[0]["due"])[0] if op else "", "nextTone": due_label(op[0]["due"])[1] if op else 0,
                "nextWho": op[0].get("who", "") if op else ""}

    GROUPS = ["client", "personal", "project", "archived"]

    def rows(self, q="", scope=""):
        q = q.strip().lower()
        out = []
        with self._lock:
            for c in (self._d or {}).get("clients", []):
                if scope and self._scope(c) != scope:
                    continue
                hit = ""
                if q and q not in c["name"].lower():
                    h = self._hay(c)
                    i = h.lower().find(q)
                    if i < 0:
                        continue
                    s = max(h.rfind("\n", 0, i) + 1, i - 24)
                    hit = re.sub(r"\s+", " ", h[s:i + 60]).strip()
                out.append((c["updated"], self._row(c, hit)))
        out.sort(key=lambda r: (self.GROUPS.index(r[1]["group"]), not r[1]["open"], r[1]["name"].lower()))      # open work first, then A–Z
        return [r for _, r in out]

    @Slot(str, str, result=str)
    def list(self, q, scope):
        return json.dumps(self.rows(q, scope))

    @Slot(str, str, result=str)
    def find(self, q, scope=""):
        """Search everything → the things themselves (login, job, note…), not just the client they sit in. Never looks inside secrets or sealed notes."""
        q = q.strip().lower()
        words = q.split()
        if not words:
            return "[]"
        out = []

        def add(c, typ, i, title, sub, text, base, **kw):
            full = f"{title}\n{c['name']}\n{text}".lower()
            ws = [w for w in words if typ != "login" or w not in ("login", "logins", "password")]        # "harbor password" → Harbor's logins
            if all(w in full for w in ws):
                tl = title.lower()
                score = base + (40 if tl.startswith(q) else 30 if q in tl else 15 if all(w in f"{tl} {c['name'].lower()}" for w in words) else 0)
                if not sub:                                                  # matched inside the text: show where
                    k = text.lower().find(words[0])
                    s = max(0, k - 24)
                    sub = re.sub(r"\s+", " ", text[s:s + 90]).strip()
                out.append((score, {"key": f"{typ}:{c['id']}:{i}", "type": typ, "cid": c["id"], "id": i, "title": title, "client": c["name"], "sub": sub,
                                    "user": "", "url": "", "has": False, "status": "", "dueLabel": "", "dueTone": 0, **kw}))
        with self._lock:
            for c in (self._d or {}).get("clients", []):
                if scope and self._scope(c) != scope:
                    continue
                sites = " ".join(sites_of(c))
                if all(w in f"{c['name']} {sites} {c['contact']} {c['email']} {c['phone']}".lower() for w in words):
                    add(c, "client", "", c["name"], "  ·  ".join(b for b in (*(site_names(sites_of(c))), c["contact"], c["email"]) if b) or "No details yet",
                        f"{sites} {c['contact']} {c['email']} {c['phone']}", 50)
                for l in c["logins"]:
                    add(c, "login", l["id"], l["label"], l["user"] or l["url"] or "Password only", f"{l['url']} {l['user']}", 20,
                        user=l["user"], url=l["url"], has=bool(l["secret"]))
                for j in c["jobs"]:
                    r = self._job_row(c, j)
                    who = r["who"]
                    add(c, "job", j["id"], j["title"], f"{who} is doing it" if who and any(w in who.lower() for w in words) else "", f"{who} {j['ask']} {j['work']} " + " ".join(s["t"] for s in j["steps"]), 5 if j["status"] == "done" else 15,
                        status=j["status"], dueLabel=r["dueLabel"], dueTone=r["dueTone"])
                for n in c["notes"]:
                    add(c, "note", n["id"], n["title"], "", "" if n.get("sealed") else n["text"], 8)
                for m in c["messages"]:
                    add(c, "message", m["id"], m["title"], "", m["text"], 6)
                for f in c["files"]:
                    add(c, "file", f["id"], f["name"], human(f["size"]), "", 7)
        out.sort(key=lambda r: -r[0])
        return json.dumps([r for _, r in out[:60]])

    # ── one box: type or paste anything ──────────────────────────────────
    _SECRET = re.compile(r"(?im)^\s*(?:pass(?:word|wd|code)?|pw|pwd|pin)\s*[:=\-]\s*(\S.*?)\s*$")
    _USER = re.compile(r"(?im)^\s*(?:user(?:[ _-]?name)?|e-?mail|login|id)\s*[:=\-]\s*(\S.*?)\s*$")
    _URL = re.compile(r"(?i)(?:https?://\S+|(?<![@\w.])(?:[\w-]+\.)+[a-z]{2,}/\S*)")
    _MAIL = re.compile(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+")

    @classmethod
    def parse_login(cls, text):
        text = text.strip()
        sec, usr = cls._SECRET.search(text), cls._USER.search(text)
        url = cls._URL.search(text) or re.search(r"(?m)^\s*(ssh \S.*)$", text)
        link = (url.group(0).strip() if url else "").rstrip(").,;")
        hst = re.search(r"(?im)^\s*(?:host|server|url|site|website)\s*[:=]\s*(\S+)\s*$", text)
        link = link or (hst.group(1) if hst else "")
        user = usr.group(1) if usr and not cls._URL.fullmatch(usr.group(1)) else ""
        if not user and (m := cls._MAIL.search(text)):
            user = m.group(0)
        left = [x.strip() for x in text.splitlines() if x.strip()]
        left = [x for x in left if not (cls._SECRET.match(x) or cls._USER.match(x) or x == user or (link and link in x and len(x) < len(link) + 8))]
        label = next((x.rstrip(":") for x in left if len(x) <= 60), "")
        secret = sec.group(1) if sec else ""
        if not secret and not user and len(bare := [x for x in left if " " not in x and x != label]) == 2:
            user, secret = bare
        if not secret and user and len(left) >= 1 and (bare := [x for x in left if " " not in x and x != label]):
            secret = bare[0]                                                 # name / user / password on separate lines
        note = " · ".join(x for x in left if x.rstrip(":") not in (label, secret) and x not in (secret, user))
        if link.startswith("ssh "):
            label = "SSH" if label == link or not label else label
            user = ""
        if not label and link:
            h = host(link)
            label = "WordPress" if "wp-admin" in link or "wp-login" in link else h
        return {"label": label, "url": link, "user": user, "secret": secret, "note": note[:500]}

    @Slot(str, result=str)
    def guess(self, text):
        """What is this? → job | login | note"""
        s = text.strip()
        if self._SECRET.search(s) or re.match(r"ssh \S+@\S+$", s) or (self._URL.fullmatch(s) and "\n" not in s) or \
                (self._URL.search(s) and (self._USER.search(s) or self._MAIL.search(s)) and len(s) < 300 and not re.match(r"(?i)(hi|hello|hey)\b", s)):
            return "login"
        ls = [x.strip() for x in s.splitlines() if x.strip()]
        if 2 <= len(ls) <= 5 and all(len(x) < 60 and len(x.split()) <= 3 for x in ls) and (any(self._MAIL.fullmatch(x) for x in ls) or len(ls) > 2 and any(self._URL.fullmatch(x) for x in ls)):
            return "login"                                                   # name / email / password on separate lines
        if re.match(r"(?i)note:|```|[{<]|(def|function|const|select|import) ", s):
            return "note"
        return "job"

    @Slot(str, str, result=str)
    def preview(self, kind, text):
        """One line saying what will be saved."""
        s = text.strip()
        if kind == "login":
            l = self.parse_login(s)
            return "  ·  ".join(b for b in (l["label"] or "Login", l["user"], "password found" if l["secret"] else "no password found") if b)
        if kind == "job":
            first = s.partition("\n")[0].strip()
            bits = self.jobBits(first)
            if len(first) > 110 or "\n" in s:
                return "Keeps the full text as the client's request" + (f"  ·  {bits}" if bits and len(first) <= 110 else "")
            return bits[:1].upper() + bits[1:] if bits else "Add a deadline or a person:  fri 3pm @ali"
        return "Saved as a message you sent" if kind == "message" else "Saved as a note"

    @Slot(str, str, str, result=str)
    def capture(self, cid, kind, text):
        s = text.strip()
        if not s or not self._c(cid):
            return ""
        if kind == "login":
            self.saveLogin(cid, json.dumps(self.parse_login(s)))
            self.toast.emit("login saved")
            c = self._c(cid)
            return c["logins"][-1]["id"]
        if kind == "note":
            s = re.sub(r"(?i)^note:\s*", "", s)
            first = s.partition("\n")[0].strip()
            return self.saveNote(cid, "", first[:60].strip(), s)
        if kind == "message":
            return self.saveMessage(cid, "", "", s)
        return self.addJob(cid, s)

    @Slot(str, result=str)
    def whoFor(self, text):
        """'harbor: fix menu fri' → {id, name, text} of the best matching client."""
        who, sep, rest = text.partition(":")
        w = who.strip().lower()
        if not sep or not w or self._d is None:
            return "{}"
        cs = [c for c in self._d["clients"] if w in c["name"].lower() and c["kind"] == "client"]
        cs.sort(key=lambda c: (not c["name"].lower().startswith(w), c["status"] == "archived", -c["updated"]))
        return json.dumps({"id": cs[0]["id"], "name": cs[0]["name"], "text": rest.strip()}) if cs else "{}"

    @Slot(result=bool)
    def clipHasImage(self):
        app = QCoreApplication.instance()
        md = app.clipboard().mimeData() if app is not None and hasattr(app, "clipboard") else None
        return bool(md and md.hasImage() and not md.hasText())

    # ── the page remembers how you arranged it ───────────────────────────
    PANELS = ["jobs", "messages", "logins", "notes", "files"]

    @Slot(str, result=str)
    def ui(self, scope="client"):
        u = (self._d or {}).get("ui", {})
        a, b = (["logins", "notes"], ["jobs", "files"]) if scope == "mine" else (["jobs", "messages"], ["logins", "notes", "files"])
        if scope == "mine":                                                  # your own accounts are arranged separately from clients
            u = u.get("mine", {})
        main = [k for k in u.get("main", a) if k in self.PANELS]
        side = [k for k in u.get("side", b) if k in self.PANELS and k not in main]
        side += [k for k in self.PANELS if k not in main + side]
        return json.dumps({"main": main, "side": side, "closed": [k for k in u.get("closed", ["messages", "files"] + ([] if scope == "mine" else ["notes"])) if k in self.PANELS],
                           "board": bool(u.get("board"))})

    @Slot(str, str)
    def setUi(self, fields, scope="client"):
        if self._d is not None:
            with self._lock:
                u = self._d.setdefault("ui", {})
                (u.setdefault("mine", {}) if scope == "mine" else u).update(json.loads(fields))
            self._save()

    # ── who does it ──────────────────────────────────────────────────────
    def _people(self):
        """Everyone who was ever given a job, latest first. There is no list to look after: a name lives as long as a job has it."""
        seen = {}
        for c in (self._d or {}).get("clients", []):
            for j in c["jobs"]:
                if j.get("who"):
                    seen[j["who"]] = max(seen.get(j["who"], 0), j["updated"])
        return sorted(seen, key=lambda n: -seen[n])

    @Slot(str, result=str)
    def clock(self, text):
        return parse_time(text)

    @Slot(result=str)
    def people(self):
        with self._lock:
            return json.dumps(self._people())

    def _name(self, who, guess=False):
        """Typed name → stored name: '' is you, a known person keeps one spelling, `guess` also takes the start of a name."""
        n = re.sub(r"\s+", " ", str(who or "")).strip(" @.,;:")[:40].strip()
        low = n.lower()
        if low in ("", "me", "myself"):
            return ""
        ps = self._people()
        hit = [p for p in ps if p.lower() == low] or ([p for p in ps if p.lower().startswith(low)] if guess else [])
        return hit[0] if hit else n.title() if n.islower() else n

    def _split(self, line):
        """'Fix menu fri 3pm @ali' → (title, due, who). @name and the deadline are read at the end only, in any order."""
        t, who, due = line.strip(), "", ""
        for _ in range(2):
            m = None if who else re.search(r"(?<=\S)\s+(?:for\s+)?@([^\s@]+)$", t)
            if m:
                t, who = t[:m.start()].strip(), m[1]
            if not due:
                t, due = split_due(t)
        return t, due, self._name(who, True)

    @Slot(str, result=str)
    def jobBits(self, text):
        """What was understood besides the title: 'due Fri 15:00  ·  for Ali' ('' = nothing)."""
        _, due, who = self._split(text.strip().partition("\n")[0])
        return "  ·  ".join(b for b in (f"due {due_label(due)[0]}" if due else "", f"for {who}" + ("" if who in self._people() else " (new)") if who else "") if b)

    def _job_row(self, c, j):
        lab, tone = due_label(j["due"]) if j["status"] != "done" else ("", 0)
        n = len(j["steps"])
        return {"id": j["id"], "cid": c["id"], "client": c["name"], "title": j["title"], "status": j["status"], "label": LABEL[j["status"]],
                "due": j["due"], "dueKey": due_key(j["due"]), "dueFull": due_full(j["due"]), "dueLabel": lab, "dueTone": tone, "who": j.get("who", ""), "steps": n, "stepsDone": sum(s["done"] for s in j["steps"]),
                "files": sum(f.get("job") == j["id"] for f in c["files"]),
                "doneAt": dt.date.fromtimestamp(j["done_at"]).strftime("%d %b %Y") if j.get("done_at") else ""}

    @Slot(str, result=str)
    def get(self, cid):
        with self._lock:
            c = self._c(cid)
            if not c:
                return "{}"
            h = host(c["site"])
            jobs = sorted(c["jobs"], key=lambda j: (j["status"] == "done", j["status"] == "done" or due_label(j["due"])[1] >= 0, ["doing", "todo", "waiting", "done"].index(j["status"]),
                                                    due_key(j["due"]), -(j["done_at"] or j["created"])))
            return json.dumps({
                **{k: c[k] for k in ("id", "name", "kind", "status", "site", "contact", "email", "phone", "project")}, "host": h,
                "sites": [{"url": u, "name": n} for u, n in zip(sites_of(c), site_names(sites_of(c)))],
                "projectName": os.path.basename(c["project"].rstrip("/")) if c["project"] else "",
                "logins": [{"id": l["id"], "label": l["label"], "url": l["url"], "user": l["user"], "note": l["note"], "has": bool(l["secret"]),
                            "host": l["url"] if l["url"].startswith("ssh ") else host(l["url"])} for l in c["logins"]],
                "jobs": [self._job_row(c, j) for j in jobs],
                "messages": [{"id": m["id"], "title": m["title"], "text": m["text"], "when": dt.date.fromtimestamp(m["ts"]).strftime("%d %b %Y")}
                             for m in sorted(c["messages"], key=lambda m: -m["ts"])],
                "files": [{"id": f["id"], "name": f["name"], "size": human(f["size"]), "kind": kind_of(f["mime"], f["name"]), "thumb": f["thumb"],
                           "job": f.get("job", ""), "jobTitle": (self._in(c, "jobs", f.get("job")) or {}).get("title", "")}
                          for f in c["files"]],
                "notes": [{"id": n["id"], "title": n["title"], "sealed": bool(n.get("sealed"))} for n in c["notes"]]})

    @Slot(str, str, result=str)
    def job(self, cid, jid):
        with self._lock:
            c = self._c(cid)
            j = self._in(c, "jobs", jid)
            return json.dumps({"who": "", **j, "label": LABEL[j["status"]]} if j else {})

    @Slot(result=str)
    def board(self):
        with self._lock:
            rows = [(j, self._job_row(c, j)) for c in (self._d or {}).get("clients", []) if c["status"] != "archived" and c["kind"] == "client" for j in c["jobs"]]
        rows.sort(key=lambda r: (due_key(r[0]["due"]), -(r[0]["done_at"] or r[0]["updated"])))
        done = sorted([r for r in rows if r[0]["status"] == "done"], key=lambda r: -r[0]["done_at"])
        return json.dumps([r[1] for r in rows if r[0]["status"] != "done"] + [r[1] for r in done[:15]])

    @Slot(str, result=str)
    def extras(self, cid):
        """Live facts from the other tabs: hours tracked (timetrack client mapping) + uptime of the client's websites."""
        c = self._c(cid)
        if not c:
            return "{}"
        ctx = getattr(self.x, "ctx", None) or {}
        out = {"week": "", "site": "", "siteUrl": "", "siteName": "", "siteMs": -1, "ssl": -9999, "monitored": False}
        tt = ctx.get("tt")
        if tt is not None:
            try:
                names = {p for p, cl in tt.conf["clients"].items() if cl.lower() == c["name"].lower()}
                if c["project"]:
                    names.add(os.path.basename(c["project"].rstrip("/")))
                sec = sum(v[0] for n, v in tt._agg(tt._today_segs())["by"].items() if n in names)
                cut = (dt.date.today() - dt.timedelta(days=6)).isoformat()
                sec += sum(v[0] for day, a in tt._days.items() if day >= cut for n, v in a["by"].items() if n in names)
                if sec >= 60:
                    out["week"] = f"{int(sec // 3600)}h {int(sec % 3600 // 60):02d}m" if sec >= 3600 else f"{int(sec // 60)}m"
            except Exception:
                pass
        st = ctx.get("sites")
        if st is not None and c["site"]:
            mine = {host(u) for u in sites_of(c)}
            for r in json.loads(st.list()):
                if host(r["url"]) in mine and (not out["monitored"] or r["state"] == "down"):      # one that is down is the one to show
                    out.update(monitored=True, site=r["state"], siteMs=r["ms"], ssl=r["ssl"], siteUrl=r["url"], siteName=host(r["url"]))
                    if r["state"] == "down":
                        break
        return json.dumps(out)

    # ── clients ──────────────────────────────────────────────────────────
    @Slot(str, str, result=str)
    def add(self, name, kind):
        name = name.strip()[:80]
        if self._d is None or not name:
            return ""
        c = new_client(name, kind if kind in KINDS else "client")
        if re.fullmatch(r"(https?://)?[\w-]+(\.[\w-]+)+(/\S*)?", name):      # typed a website: name it after the host
            c["site"], c["name"] = norm(name), host(name)
        with self._lock:
            self._d["clients"].append(c)
        self._touch(c)
        self.added.emit(c["id"])
        return c["id"]

    @Slot(str, str)
    def update(self, cid, fields):
        c = self._c(cid)
        if not c:
            return
        f = json.loads(fields)
        with self._lock:
            for k in ("name", "contact", "email", "phone", "project"):
                if k in f and (k != "name" or f[k].strip()):
                    c[k] = str(f[k]).strip()[:300]
            if "sites" in f or "site" in f:
                us = f["sites"] if "sites" in f else [f["site"], *sites_of(c)[1:]]
                c["sites"] = list(dict.fromkeys(norm(str(u).strip()[:300]) for u in us if str(u).strip()))[:30]
                c["site"] = c["sites"][0] if c["sites"] else ""
            if f.get("kind") in KINDS and f["kind"] != c["kind"]:
                was, c["kind"] = self._scope(c), f["kind"]
                if was != self._scope(c):
                    self.toast.emit(f"{c['name']} moved to " + ("Clients" if was == "mine" else "Me → Accounts & projects"))
            if f.get("status") in ("active", "archived"):
                c["status"] = f["status"]
        if f.get("project"):
            tt = (getattr(self.x, "ctx", None) or {}).get("tt")
            if tt is not None:
                tt.setClient(os.path.basename(f["project"].rstrip("/")), c["name"])       # tracked hours count for this client
        self._touch(c)

    @Slot(str)
    def remove(self, cid):
        c = self._c(cid)
        if c:
            with self._lock:
                self._d["clients"].remove(c)
                c["deleted"] = time.time()
                self._d["trash"].append(c)
            self._save()
            self.changed.emit()
            self.toast.emit(f"{c['name']} deleted — kept for {TRASH_DAYS} days, restore it from the right-click menu")

    @Slot()
    def restoreLast(self):
        if self._d and self._d["trash"]:
            with self._lock:
                c = self._d["trash"].pop()
                c.pop("deleted", None)
                self._d["clients"].append(c)
            self._touch(c)
            self.added.emit(c["id"])
            self.toast.emit(f"{c['name']} restored")

    # ── jobs ─────────────────────────────────────────────────────────────
    @Slot(str, str, result=str)
    def addJob(self, cid, text):
        c, text = self._c(cid), text.strip()
        if not c or not text:
            return ""
        first, _, rest = text.partition("\n")
        title, due, who = self._split(first)
        if len(title) > 110:                                                 # a pasted client message: short title, whole text as the ask
            who, rest, title = "", text, re.split(r"(?<=[.!?])\s", title)[0][:90].rsplit(" ", 1)[0] + "…"
        j = new_job(title, due=due, who=who, ask=rest.strip())
        with self._lock:
            c["jobs"].append(j)
            if c["status"] == "archived":
                c["status"] = "active"
        self._touch(c)
        return j["id"]

    @Slot(str, str, str, result=bool)
    def updateJob(self, cid, jid, fields):
        c = self._c(cid)
        j = self._in(c, "jobs", jid)
        if not j:
            return False
        f = json.loads(fields)
        ok = True
        with self._lock:
            for k, n in (("title", 200), ("ask", 40000), ("work", 40000)):
                if k in f and (k != "title" or f[k].strip()):
                    j[k] = str(f[k])[:n].strip() if k == "title" else str(f[k])[:n]
            if "due" in f:
                d = parse_due(f["due"])
                if d is None:
                    ok = False
                else:
                    j["due"] = d
            if "who" in f:
                j["who"] = self._name(f["who"])
            j["updated"] = time.time()
        if not ok:
            self.toast.emit("!  try “fri 3pm”, “tomorrow”, “3d” or “20 jan 14:30”")
        self._touch(c, quiet=not ({"title", "due", "who"} & set(f)))
        return ok

    @Slot(str, str, str)
    def setStatus(self, cid, jid, status):
        c = self._c(cid)
        j = self._in(c, "jobs", jid)
        if j and status in STATUSES and j["status"] != status:
            with self._lock:
                j["status"], j["updated"] = status, time.time()
                j["done_at"] = time.time() if status == "done" else 0
                j["waiting_at"] = time.time() if status == "waiting" else 0
            self._touch(c)

    # ── screenshot straight into a job (Meta+Shift+J) ────────────────────
    def _shot_dir(self):
        d = os.environ.get("HUD_SHOT_TMP") or os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/cobra-{os.getuid()}", "cobra-shot")
        os.makedirs(d, mode=0o700, exist_ok=True)
        return d

    @Slot()
    def shotJob(self):
        """Hotkey: pick a region (Spectacle) → kept in a private temp folder → COBRA asks which job it belongs to."""
        if getattr(self, "_shooting", False):
            return
        self._shooting = True
        self.dropShot()
        p = os.path.join(self._shot_dir(), f"shot-{secrets.token_hex(6)}.png")

        def go():
            try:
                subprocess.run(["spectacle", "-r", "-b", "-n", "-o", p], timeout=300, stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except Exception:
                pass
            finally:
                self._shooting = False
            if os.path.exists(p) and os.path.getsize(p) > 0:
                self._ui.emit(lambda: self._shot_ready(p))
            else:
                try:
                    os.remove(p)
                except OSError:
                    pass
        threading.Thread(target=go, daemon=True).start()

    def _shot_ready(self, p):
        self._shot = p
        QTimer.singleShot(15 * 60 * 1000, self, lambda: self._shot == p and self.dropShot())     # never left lying around
        app = QCoreApplication.instance()
        if app is not None and not getattr(self, "_shot_hooked", False):
            app.aboutToQuit.connect(self.dropShot)
            self._shot_hooked = True
        if not self.ready():
            self.activate()
        self.shotReady.emit()

    def set_shot(self, p):
        """Tests: pretend this file was just captured."""
        self._shot_ready(p)

    @Slot(result=bool)
    def hasShot(self):
        return bool(getattr(self, "_shot", "")) and os.path.exists(self._shot)

    @Slot()
    def dropShot(self):
        p, self._shot = getattr(self, "_shot", ""), ""
        if p:
            try:
                os.remove(p)
            except OSError:
                pass

    @Slot(str, str)
    def attachShot(self, cid, jid):
        """Encrypt the waiting screenshot into this client (and job); the temp file is deleted once the copy checks out."""
        c, p = self._c(cid), getattr(self, "_shot", "")
        if not c or not p or not os.path.exists(p):
            self.toast.emit("!  no screenshot waiting")
            return
        self._shot = ""
        j = self._in(c, "jobs", jid) if jid else None
        name = time.strftime("Screenshot %Y-%m-%d %H.%M.%S.png")

        def go():
            with open(p, "rb") as f:
                data = f.read()
            rec = self.store_file(c, name, data, jid if j else "")
            if vault.read_bytes(f"{FILES}/{rec['id']}") == data:
                os.remove(p)
            self._touch(c)
            self.toast.emit(f"screenshot added to {j['title'] if j else c['name']}")
        self._bg(go)

    # ── password health (offline) ────────────────────────────────────────
    @Slot(result=str)
    def passwordHealth(self):
        """Weak / reused / same-as-name passwords across every login (clients and Me). Behind the Brain PIN like reveal().
        Returns labels and problems only, never a password. Nothing leaves the laptop (no breach lookups)."""
        if not self._guard():
            return json.dumps({"locked": True})
        rows, by_hash = [], {}
        with self._lock:
            for c in (self._d or {}).get("clients", []):
                for l in c["logins"]:
                    sec = l.get("secret") or ""
                    if not sec:
                        continue
                    h = hashlib.sha256(sec.encode()).hexdigest()
                    by_hash.setdefault(h, []).append(l["id"])
                    bits, why = pw_strength(sec, [c["name"], l.get("user", ""), l.get("label", ""), host(l.get("url", ""))])
                    rows.append({"cid": c["id"], "client": c["name"], "mine": self._scope(c) == "mine", "lid": l["id"],
                                 "label": l["label"] or host(l.get("url", "")) or "Login", "user": l.get("user", ""),
                                 "bits": bits, "why": why, "h": h})
        for r in rows:
            n = len(by_hash[r.pop("h")])
            issues = list(r["why"])
            if n > 1:
                issues.insert(0, f"used for {n} logins")
            r["issues"] = issues
            r["level"] = "bad" if (n > 1 or r["bits"] < 45 or "a very common password" in r["why"]) else "ok" if r["bits"] < 65 else "good"
            del r["why"]
        rows.sort(key=lambda r: (["bad", "ok", "good"].index(r["level"]), r["bits"]))
        reused = sum(1 for v in by_hash.values() if len(v) > 1)
        return json.dumps({"locked": False, "total": len(rows), "bad": sum(r["level"] == "bad" for r in rows),
                           "ok": sum(r["level"] == "ok" for r in rows), "good": sum(r["level"] == "good" for r in rows),
                           "reusedGroups": reused, "rows": rows})

    # ── weekly report ────────────────────────────────────────────────────
    def _week(self, c, since):
        done = [j for j in c["jobs"] if j["status"] == "done" and (j.get("done_at") or 0) >= since]
        doing = [j for j in c["jobs"] if j["status"] == "doing"]
        waiting = [j for j in c["jobs"] if j["status"] == "waiting"]
        return done, doing, waiting

    @Slot(result=str)
    def clientNames(self):
        """Active clients, most recently worked on first (pickers)."""
        with self._lock:
            cs = [c for c in (self._d or {}).get("clients", []) if self._scope(c) == "client" and c.get("status") != "archived"]
        cs.sort(key=lambda c: -c["updated"])
        return json.dumps([{"id": c["id"], "name": c["name"]} for c in cs])

    @Slot(result=str)
    def reportClients(self):
        """Clients with something to report for the last 7 days (finished, in progress or waiting)."""
        since, out = time.time() - 7 * 86400, []
        with self._lock:
            for c in (self._d or {}).get("clients", []):
                if self._scope(c) == "client":
                    done, doing, waiting = self._week(c, since)
                    if done or doing or waiting:
                        out.append({"id": c["id"], "name": c["name"], "done": len(done), "doing": len(doing), "waiting": len(waiting)})
        out.sort(key=lambda r: (-r["done"], r["name"].lower()))
        return json.dumps(out)

    @Slot(str, result=str)
    def weekReport(self, cid):
        """Plain-text summary of the last 7 days: every client ('' — for your boss) or one client (to send them)."""
        now = dt.date.today()
        start = now - dt.timedelta(days=6)
        span = (f"{start.day}–{now.strftime('%d %b %Y')}" if start.month == now.month
                else f"{start.strftime('%d %b')} – {now.strftime('%d %b %Y')}")
        since = time.time() - 7 * 86400
        one = bool(cid)
        parts = []
        with self._lock:
            cs = [c for c in (self._d or {}).get("clients", []) if (c["id"] == cid if one else self._scope(c) == "client")]
            for c in sorted(cs, key=lambda c: c["name"].lower()):
                done, doing, waiting = self._week(c, since)
                if not (done or doing or waiting):
                    continue
                who = lambda j: f" ({j['who']})" if j.get("who") and not one else ""
                due = lambda j: f" · due {due_full(j['due'])}" if j.get("due") and due_full(j["due"]) else ""
                lines = [] if one else [c["name"]]
                pad = "" if one else "  "
                if done:
                    lines += [f"{pad}Done", *[f"{pad}• {j['title']}{who(j)}" for j in done]]
                if doing:
                    lines += [f"{pad}In progress", *[f"{pad}• {j['title']}{who(j)}{due(j)}" for j in doing]]
                if waiting:
                    lines += [f"{pad}Waiting on {'you' if one else 'them'}", *[f"{pad}• {j['title']}{who(j)}" for j in waiting]]
                parts.append("\n".join(lines))
        if one:
            head = f"Hi, here's this week's update ({span}):"
            return head + "\n\n" + (parts[0] if parts else "Nothing new this week.") + "\n"
        return f"Weekly update · {span}\n\n" + ("\n\n".join(parts) if parts else "Nothing finished or in progress this week.") + "\n"

    # ── waiting on the client ────────────────────────────────────────────
    @Slot(int, result=str)
    def waiting(self, days):
        """Client jobs on "Waiting on them" for `days`+ days (Home shows them when you open COBRA). Memory only."""
        now, out = time.time(), []
        with self._lock:
            for c in (self._d or {}).get("clients", []):
                if self._scope(c) != "client" or c.get("status") == "archived":
                    continue
                for j in c["jobs"]:
                    if j["status"] == "waiting":
                        n = int((now - (j.get("waiting_at") or j["updated"])) // 86400)
                        if n >= days:
                            out.append({"cid": c["id"], "jid": j["id"], "client": c["name"], "title": j["title"], "days": n})
        out.sort(key=lambda r: -r["days"])
        return json.dumps(out)

    @Slot(str, str)
    def followUp(self, cid, jid):
        """Copy a short, polite follow-up for this job and restart its waiting clock."""
        c = self._c(cid)
        j = self._in(c, "jobs", jid)
        if not j:
            return
        first = (c["contact"].split() or [""])[0]
        text = f"Hi {first or 'there'}, just checking in on “{j['title']}”. Is there anything you need from me to move it forward?"
        self.x.sys.copy(text)
        with self._lock:
            j["waiting_at"] = time.time()
        self._touch(c, quiet=True)
        self.toast.emit(f"follow-up copied · paste it to {c['name']}")

    # ── hand-over sheet ──────────────────────────────────────────────────
    def handover_html(self, c, j, imgs, by):
        from pdfdoc import esc, INK, INK2, INK3, LINE
        when = dt.date.fromtimestamp(j["done_at"] or time.time()).strftime("%d %B %Y")
        sec = lambda title, body: (f'<p class="mut" style="margin-top:28px; margin-bottom:6px">{title}</p>'
                                   f'<p style="color:{INK}; line-height:140%">{body}</p>') if body else ""
        steps = "<br>".join(("✓  " if s["done"] else "○  ") + esc(s["t"]) for s in j["steps"])
        files = [f for f in c["files"] if f.get("job") == j["id"]]
        names = "<br>".join(esc(f["name"]) for f in files if f["id"] not in imgs)
        pics = "".join(f'<p style="margin-top:14px"><img src="img:{fid}" width="{min(640, w)}"></p>'
                       f'<p class="mut" style="font-size:8pt">{esc(n)}</p>' for fid, (n, w) in imgs.items())
        status = "Done" if j["status"] == "done" else LABEL[j["status"]]
        return f"""
<table width="100%" cellspacing="0" cellpadding="0"><tr>
  <td width="65%"><span class="mut">Hand-over for</span><br><span style="font-size:17pt; font-weight:600; color:{INK}">{esc(c["name"])}</span></td>
  <td width="35%" align="right"><span class="mut">{esc(when)}</span><br><span class="sub">{esc(by)}</span></td>
</tr></table>
<p style="margin-top:30px; font-size:14pt; font-weight:600; color:{INK}">{esc(j["title"])}</p>
<p class="sub" style="margin-top:2px">Status: {esc(status)}</p>
<table width="100%" cellspacing="0" cellpadding="0" style="margin-top:14px"><tr><td style="border-bottom:1px solid {LINE}"></td></tr></table>
{sec("What you asked for", esc(j["ask"].strip()))}
{sec("What was done", esc(j["work"].strip()))}
{sec("Steps", steps)}
{sec("Files", names)}
{'<p class="mut" style="page-break-before:always; margin-bottom:6px">Screenshots</p>' if pics else ""}{pics}
"""

    @Slot(str, str)
    def handover(self, cid, jid):
        """One-page summary of a job for the client (asked, done, steps, screenshots) → PDF opened + copied."""
        c = self._c(cid)
        j = self._in(c, "jobs", jid)
        if not j:
            return
        pay = (getattr(self.x, "ctx", None) or {}).get("pay")
        by = json.loads(pay.invoiceProfile()).get("name", "") if pay is not None and pay.ready() else ""
        shots = [f for f in c["files"] if f.get("job") == jid and f["mime"].startswith("image/")][:8]

        def go():
            data = {f["id"]: vault.read_bytes(f"{FILES}/{f['id']}") for f in shots}

            def ui():
                import pdfdoc
                imgs, raw = {}, {}
                for f in shots:
                    im = QImage.fromData(data[f["id"]])
                    if not im.isNull():
                        imgs[f["id"]] = (f["name"], im.width())
                        raw[f["id"]] = data[f["id"]]
                pdf = pdfdoc.render(self.handover_html(c, j, imgs, by), raw, title=f"{c['name']} · {j['title']}")
                pdfdoc.deliver(self, f"{c['name']} - {j['title']}", pdf, self.toast, "hand-over sheet")
            self._ui.emit(ui)
        self._bg(go)

    @Slot(str, str)
    def deleteJob(self, cid, jid):
        c = self._c(cid)
        with self._lock:
            for f in (c or {}).get("files", []):
                if f.get("job") == jid:
                    f.pop("job")                                  # its files stay with the client
        self._del(cid, "jobs", jid)

    def _del(self, cid, key, i):
        c = self._c(cid)
        r = self._in(c, key, i)
        if r:
            with self._lock:
                c[key].remove(r)
            self._touch(c)
        return r

    @Slot(str, str, str)
    def saveSteps(self, cid, jid, steps):
        c = self._c(cid)
        j = self._in(c, "jobs", jid)
        if j:
            with self._lock:
                j["steps"] = [{"t": str(s["t"]).strip()[:300], "done": bool(s["done"])} for s in json.loads(steps) if str(s["t"]).strip()]
                j["updated"] = time.time()
            self._touch(c)

    @Slot(str, str)
    def toPlanner(self, cid, jid):
        c = self._c(cid)
        j = self._in(c, "jobs", jid)
        pim = (getattr(self.x, "ctx", None) or {}).get("pim")
        if j and pim is not None:
            tag = re.sub(r"[^a-z0-9]+", "-", c["name"].lower()).strip("-")
            title = re.sub(r"\s+", " ", j["title"])
            r = pim.capture(f"t {title} {j['due'].replace('T', ' ')} +{tag}".replace("  ", " "))
            self.toast.emit(r if str(r).startswith("!") else "added to Planner" + (f" · due {due_full(j['due'])}" if j["due"] else ""))

    # ── AI: write the update for the client ──────────────────────────────
    @Slot(str, str)
    def writeUpdate(self, cid, jid):
        """Draft the 'here's what I did' message from the job. Local model only; logins are never part of the prompt."""
        c = self._c(cid)
        j = self._in(c, "jobs", jid)
        if not j or self._drafting:
            return
        self._drafting = jid
        steps = "\n".join(f"- [{'done' if s['done'] else 'not done yet'}] {s['t']}" for s in j["steps"])
        facts = f"Job: {j['title']}\nStatus: {LABEL[j['status']]}\n"
        facts += f"\nWhat the client asked for:\n{j['ask'][:3500]}\n" if j["ask"].strip() else ""
        facts += f"\nSteps:\n{steps[:2000]}\n" if steps else ""
        facts += f"\nMy notes on what I did:\n{j['work'][:3500]}\n" if j["work"].strip() else ""
        who = (c["contact"].split() or [""])[0]
        msgs = [{"role": "system", "content": "You write short, friendly, professional update messages from a freelance web developer to a client. "
                 "Plain words, no jargon, no subject line, no headings. Use only the facts given: never invent work, links, dates, prices or promises. "
                 "Say what is finished, then anything still open or needed from the client. 40 to 130 words. Output only the message."},
                {"role": "user", "content": f"Write the update. Start with \"Hi{' ' + who if who else ''},\" and end with \"Thanks,\".\n\n{facts}"}]

        def go():
            try:
                ai, clean = self.x.ai, self.x._clean_text
                cb = lambda s: None if s.startswith("!") else self.draft.emit(jid, clean(s, ""), False)
                full = ai.chat(msgs, cb, max_tokens=400, temperature=0.3, model=self.x.chat_model)
                self.draft.emit(jid, full if full.startswith("!") else clean(full, ""), True)
            except Exception as e:
                self.draft.emit(jid, f"!  {e.__class__.__name__}: {str(e)[:100]}", True)
            finally:
                self._drafting = ""
        self._aux.submit(go)

    # ── messages ─────────────────────────────────────────────────────────
    @Slot(str, str, str, str, result=str)
    def saveMessage(self, cid, mid, title, text):
        c = self._c(cid)
        if not c or not (text.strip() or title.strip()):
            return ""
        m = self._in(c, "messages", mid)
        title = title.strip()[:120] or re.sub(r"\s+", " ", re.sub(r"^(hi|hello|hey)\b[^\n]*\n+", "", text.strip(), flags=re.I))[:60]
        with self._lock:
            if m:
                m.update(title=title, text=text[:40000])
            else:
                m = {"id": nid(), "title": title, "text": text[:40000], "ts": time.time()}
                c["messages"].append(m)
        self._touch(c)
        return m["id"]

    @Slot(str, str)
    def deleteMessage(self, cid, mid):
        self._del(cid, "messages", mid)

    @Slot(str, str)
    def copyText(self, text, what):
        self.x.sys.copy(text) if hasattr(self.x.sys, "copy") else subprocess.Popen(["wl-copy"], stdin=subprocess.PIPE).communicate(text.encode())
        self.toast.emit(f"{what} copied")

    # ── logins ───────────────────────────────────────────────────────────
    @Slot(str, str)
    def saveLogin(self, cid, fields):
        """fields: {id?, label, url, user, note, secret?}; a missing secret keeps the stored one."""
        c = self._c(cid)
        if not c:
            return
        f = json.loads(fields)
        l = self._in(c, "logins", f.get("id", ""))
        with self._lock:
            if not l:
                l = {"id": nid(), "label": "", "url": "", "user": "", "secret": "", "note": ""}
                c["logins"].append(l)
            for k in ("label", "url", "user", "note"):
                if k in f:
                    l[k] = str(f[k]).strip()[:2000]
            if f.get("secret") is not None:
                l["secret"] = str(f["secret"])[:8000]
            l["label"] = l["label"] or host(l["url"]) or "Login"
        self._touch(c)

    @Slot(str, str)
    def deleteLogin(self, cid, lid):
        self._del(cid, "logins", lid)

    @Slot(str, str, result=str)
    def reveal(self, cid, lid):
        l = self._in(self._c(cid), "logins", lid)
        return l["secret"] if l and self._guard() else ""

    @Slot(str, str)
    def copySecret(self, cid, lid):
        l = self._in(self._c(cid), "logins", lid)
        if l and self._guard():
            self._copy_sensitive(l["secret"])
            self.toast.emit(f"password copied · clears in {CLIP_TTL} s")

    def _copy_sensitive(self, text):
        """wl-copy owns the clipboard while it runs: ending it after 45 s withdraws the password (a newer copy already replaced it)."""
        if DRY:
            return
        old, self._clip = self._clip, None
        p = subprocess.Popen(["wl-copy", "--sensitive", "--foreground", "--type", "text/plain"], stdin=subprocess.PIPE,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        p.stdin.write(text.encode())
        p.stdin.close()
        self._clip = p
        if old is not None and old.poll() is None:
            old.terminate()
        QTimer.singleShot(CLIP_TTL * 1000, self, lambda: self._end_clip(p))

    @staticmethod
    def _end_clip(p):
        if p.poll() is None:
            p.terminate()
        try:
            p.wait(1)
        except subprocess.TimeoutExpired:
            p.kill()

    @Slot(str, str)
    def openLogin(self, cid, lid):
        """Open the login page and copy the username, ready to paste; the password is one click away."""
        l = self._in(self._c(cid), "logins", lid)
        if not l:
            return
        if l["url"].startswith("ssh "):
            self.copyText(l["url"], "ssh command")
            return
        if l["user"]:
            self.copyText(l["user"], "username")
        if l["url"]:
            _launch("xdg-open", norm(l["url"]))

    @Slot(str)
    def openUrl(self, url):
        if url:
            _launch("xdg-open", url if url.startswith("mailto:") else norm(url))

    # ── notes ────────────────────────────────────────────────────────────
    @Slot(str, str, result=str)
    def note(self, cid, i):
        n = self._in(self._c(cid), "notes", i)
        if not n or (n.get("sealed") and not self._secure()):
            return ""
        return n["text"]

    @Slot(str, str, str, str, result=str)
    def saveNote(self, cid, i, title, text):
        c = self._c(cid)
        if not c:
            return ""
        n = self._in(c, "notes", i)
        new = n is None
        with self._lock:
            if new:
                n = {"id": nid(), "title": title.strip() or "New note", "text": text}
                c["notes"].append(n)
            else:
                new = bool(title.strip()) and title.strip() != n["title"]
                n["title"], n["text"] = title.strip()[:120] or n["title"], text[:400000]
        self._touch(c, quiet=not new)
        return n["id"]

    @Slot(str, str)
    def deleteNote(self, cid, i):
        self._del(cid, "notes", i)

    # ── files ────────────────────────────────────────────────────────────
    def store_file(self, c, name, data, jid=""):
        """Worker: encrypt + attach (to job `jid` when given). Returns the record."""
        mime = guess_mime(name, data)
        fid = secrets.token_hex(10)
        _mkdir(DIR); _mkdir(FILES)
        vault.write_bytes(f"{FILES}/{fid}", data, encrypt_=True)
        tb = make_thumb(data, mime)
        if tb:
            _mkdir(CACHE)
            vault.write_bytes(f"{CACHE}/{fid}", tb, encrypt_=True)
        f = {"id": fid, "name": safe_name(name), "mime": mime, "size": len(data), "added": time.time(), "thumb": bool(tb)}
        if jid and self._in(c, "jobs", jid):
            f["job"] = jid
        with self._lock:
            c["files"].append(f)
        return f

    @Slot(str, str)
    def addFiles(self, cid, paths_json):
        self.addJobFiles(cid, "", paths_json)

    @Slot(str, str, str)
    def addJobFiles(self, cid, jid, paths_json):
        """Files from disk → this client ('' job) or one of its jobs. Moved in: the original is deleted once the encrypted copy checks out."""
        paths = [urllib.parse.unquote(p[7:]) if p.startswith("file://") else p for p in json.loads(paths_json)]

        def go():
            c, n, kept = self._c(cid), 0, 0
            for p in paths if c else []:
                if not os.path.isfile(p):
                    self.toast.emit(f"!  not a file: {os.path.basename(p)}")
                elif os.path.getsize(p) > MAX_SIZE:
                    self.toast.emit(f"!  over {MAX_SIZE >> 20} MB: {os.path.basename(p)}")
                else:
                    with open(p, "rb") as f:
                        data = f.read()
                    r = self.store_file(c, os.path.basename(p), data, jid)
                    n += 1
                    try:
                        if vault.read_bytes(f"{FILES}/{r['id']}") != data:
                            raise ValueError("check failed")
                        os.remove(p)
                    except Exception:
                        kept += 1
            if n:
                self._touch(c)
                self.toast.emit(f"{n} file{'s' if n > 1 else ''} moved into {'the job' if jid else 'this client'}, encrypted"
                                + (f" · {kept} original{'s' if kept > 1 else ''} couldn't be removed" if kept else " · originals removed"))
        self._bg(go)

    def _bg(self, fn):
        def run():
            try:
                fn()
            except Exception as e:
                self.toast.emit(f"!  {e.__class__.__name__}: {str(e)[:80]}")
        self._pool.submit(run)

    @Slot(str)
    def pickFiles(self, cid):
        self.pickJobFiles(cid, "")

    @Slot(str, str)
    def pickJobFiles(self, cid, jid):
        def go():
            r = subprocess.run(["zenity", "--file-selection", "--multiple", "--separator=\n", f"--title=Add files to this {'job' if jid else 'client'}",
                                f"--filename={HOME}/"], capture_output=True, text=True, env={**os.environ, "GTK_USE_PORTAL": "1"})
            p = [p for p in r.stdout.strip().splitlines() if p]
            if p:
                self.addJobFiles(cid, jid, json.dumps(p))
        threading.Thread(target=go, daemon=True).start()

    def _plain(self, fid, name):
        """Worker: decrypt to a private temp folder that is wiped later. Returns the path."""
        data = vault.read_bytes(f"{FILES}/{fid}")
        _mkdir(OPEN_ROOT)
        sub = os.path.join(OPEN_ROOT, secrets.token_hex(8))
        _mkdir(sub)
        p = os.path.join(sub, safe_name(name))
        with os.fdopen(os.open(p, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as h:
            h.write(data)
        self._opened.add(sub)
        return sub, p, data

    @Slot(str, str)
    def copyFile(self, cid, fid):
        """Put the file on the clipboard, as a file (Dolphin, chats, email) and, for pictures, as the picture too."""
        f = self._in(self._c(cid), "files", fid)

        def go():
            sub, p, data = self._plain(fid, f["name"])

            def ui():
                md = QMimeData()
                url = QUrl.fromLocalFile(p)
                md.setUrls([url])
                md.setData("x-special/gnome-copied-files", b"copy\n" + url.toEncoded())
                if f["mime"].startswith("image/"):
                    img = QImage.fromData(data)
                    if not img.isNull():
                        md.setImageData(img)
                QGuiApplication.clipboard().setMimeData(md)
                QTimer.singleShot(COPY_TTL * 1000, self, lambda: self._pool.submit(self._drop, sub))
                self.toast.emit(f"copied {f['name']} · paste it anywhere in the next hour")
            self._ui.emit(ui)
        if f:
            self._bg(go)

    @Slot(str, str)
    def saveFileCopy(self, cid, fid):
        """A plain copy of an encrypted client file, wherever the user picks."""
        f = self._in(self._c(cid), "files", fid)
        if not f:
            return

        def go():
            r = subprocess.run(["zenity", "--file-selection", "--save", "--confirm-overwrite", "--title=Save a copy",
                                f"--filename={HOME}/Downloads/{safe_name(f['name'])}"], capture_output=True, text=True,
                               env={**os.environ, "GTK_USE_PORTAL": "1"})
            dst = r.stdout.strip()
            if not dst:
                return

            def write():
                data = vault.read_bytes(f"{FILES}/{fid}")
                tmp = f"{dst}.cobra-tmp"
                with open(tmp, "wb") as h:
                    h.write(data)
                os.replace(tmp, dst)
                self.toast.emit(f"saved a copy: {os.path.basename(dst)}")
            self._bg(write)
        threading.Thread(target=go, daemon=True).start()

    @Slot(str)
    def pasteImage(self, cid):
        self.pasteJobImage(cid, "")

    @Slot(str, str)
    def pasteJobImage(self, cid, jid):
        def go():
            r = subprocess.run(["wl-paste", "-t", "image/png"], capture_output=True, timeout=5)
            if r.returncode or not r.stdout.startswith(b"\x89PNG"):
                self.toast.emit("!  no image on the clipboard — take a screenshot first")
                return
            c = self._c(cid)
            self.store_file(c, time.strftime("Screenshot %d %b %H.%M.png"), r.stdout, jid)
            self._touch(c)
        self._bg(go)

    @Slot(str, str)
    def openFile(self, cid, fid):
        f = self._in(self._c(cid), "files", fid)

        def go():
            data = vault.read_bytes(f"{FILES}/{fid}")
            _mkdir(OPEN_ROOT)
            sub = os.path.join(OPEN_ROOT, secrets.token_hex(8))
            _mkdir(sub)
            p = os.path.join(sub, safe_name(f["name"]))
            with os.fdopen(os.open(p, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as h:
                h.write(data)
            self._opened.add(sub)
            _launch("xdg-open", p)
            self._ui.emit(lambda: QTimer.singleShot(OPEN_TTL * 1000, self, lambda: self._pool.submit(self._drop, sub)))
        if f:
            self._bg(go)

    @Slot(str, str)
    def deleteFile(self, cid, fid):
        if self._del(cid, "files", fid):
            self._thumbs.pop(fid, None)
            self._pool.submit(lambda: (_shred(f"{FILES}/{fid}"), _shred(f"{CACHE}/{fid}")))

    def _drop(self, sub):
        for p in glob.glob(os.path.join(glob.escape(sub), "*")):
            _shred(p)
        shutil.rmtree(sub, ignore_errors=True)
        self._opened.discard(sub)

    def _wipe(self):
        for sub in glob.glob(os.path.join(glob.escape(OPEN_ROOT), "*")):
            self._drop(sub)

    def _quit(self):
        for s in list(self._opened):
            self._drop(s)
        if self._clip is not None:
            self._end_clip(self._clip)
        self._pool.shutdown(wait=True)                        # let the last save finish

    @Slot(str, str, result=str)
    def thumb(self, cid, fid):
        if fid in self._thumbs:
            return self._thumbs[fid]
        f = self._in(self._c(cid), "files", fid)
        if not f or not f["thumb"] or fid in self._want:
            return ""
        self._want.add(fid)

        def go():
            url = ""
            try:
                cp = f"{CACHE}/{fid}"
                if not os.path.exists(cp):
                    _mkdir(CACHE)
                    vault.write_bytes(cp, make_thumb(vault.read_bytes(f"{FILES}/{fid}"), f["mime"]), encrypt_=True)
                url = "data:image/png;base64," + base64.b64encode(vault.read_bytes(cp)).decode()
            except Exception:
                pass
            self._thumbs[fid] = url
            self.thumbReady.emit(fid)
        self._aux.submit(go)
        return ""

    # ── other tabs ───────────────────────────────────────────────────────
    @Slot(str)
    def openCode(self, cid):
        c = self._c(cid)
        pj = (getattr(self.x, "ctx", None) or {}).get("proj")
        if c and c["project"] and pj is not None:
            pj.openCode(c["project"])

    @Slot(str)
    def monitor(self, cid):
        c = self._c(cid)
        st = (getattr(self.x, "ctx", None) or {}).get("sites")
        if c and c["site"] and st is not None:
            have, urls, err, n = {host(r["url"]) for r in json.loads(st.list())}, sites_of(c), "", 0
            for s in urls:
                u = urllib.parse.urlsplit(norm(s))
                if host(s) in have:
                    continue
                have.add(host(s))
                e = st.add(f"{u.scheme}://{u.netloc}/", c["name"] if len(urls) == 1 else f"{c['name']} · {host(s)}", "")
                err, n = e or err, n + (not e)
            self.toast.emit(f"!  {err}" if err else f"watching {n} website{'s' if n > 1 else ''} · checking now" if n else "already watching " + ("these" if len(urls) > 1 else "this one"))
            self.changed.emit()

    def show(self, cid):
        """Launcher: open the Clients page on this client ('' = all work)."""
        self._pending, self._pend_item = cid or "board", ""
        self.openRequested.emit()

    def revealItem(self, cid, typ, iid):
        """Launcher: open the client page and then this job / file / note in it."""
        self._pending, self._pend_item = cid, json.dumps({"type": typ, "id": iid})
        self.openRequested.emit()

    @Slot(str, str)
    def openJob(self, cid, jid):
        """Home: open this job on its client page."""
        self.openThing(cid, "job", jid)

    @Slot(str, str, str)
    def openThing(self, cid, typ, iid):
        """Open a job / login / note / file on its client's page (Clients or Me)."""
        self.revealItem(cid, typ, iid)
        self.x.s.viewRequest.emit("me" if self.scopeOf(cid) == "mine" else "clients")

    @Slot(result=str)
    def takePendingItem(self):
        p, self._pend_item = self._pend_item or "{}", ""
        return p

    @Slot(str, result=bool)
    def hasPending(self, scope):
        return bool(self._pending) and (self.scopeOf(self._pending) or "client") == scope

    @Slot(str, result=str)
    def takePending(self, scope):
        if not self.hasPending(scope):
            return ""
        p, self._pending = self._pending, ""
        return p
