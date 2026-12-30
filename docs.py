"""ME tab backend (context property `docs`): encrypted document locker · CV slot · about-me · portfolio.

Storage   DIR (default ~/.local/share/cobra-docs, mode 700; env HUD_DOCS_DIR; test instances default to <AI_DIR>-docs)
            files/<random id>   each document, AES-256-GCM with the vault data key (vault.write_bytes encrypt_=True)
            cache/<random id>   its thumbnail (PNG, encrypted the same way; images + PDF page 1 only)
            index.enc           encrypted JSON: [{id, title, category, filename, mime, size, added, expiry, notes, tags, …}]
            about.enc           encrypted "About me" text
          Nothing on disk names a document; the files stay encrypted even if the vault's switch for chats is off.
Open      decrypts ONE copy to $XDG_RUNTIME_DIR/cobra-docs-open/<random>/<name> (tmpfs, 700) and xdg-opens it; those copies
          are removed after 10 minutes, on lock-free quit and at the next start. Copy = the same kind of temp copy put on the
          clipboard as a file (Dolphin, chats, email; pictures also as the picture), removed after an hour or on quit.
Add       the Documents page MOVES files in: the original is deleted once the encrypted copy reads back identical
          (CV / portfolio adds still copy). A file already in the locker is just removed from where it was.
Lock      if the Brain PIN is set the locker asks for it (unlock() checks it off the UI thread); lock() drops the decrypted
          index + thumbnails from memory. The view locks on hide and after 10 minutes without a docs.* call.
Threads   every decrypt/encrypt/subprocess runs in one worker (self._pool); QML only reads in-memory JSON and gets `changed`.
"""
import base64, concurrent.futures, datetime as dt, glob, hashlib, json, mimetypes, os, re, secrets, shutil, subprocess, threading, time

from PySide6.QtCore import QCoreApplication, QMimeData, QObject, QTimer, QUrl, Property, Signal, Slot
from PySide6.QtGui import QGuiApplication, QImage

import vault

HOME = vault.HOME
DIR = os.environ.get("HUD_DOCS_DIR") or (os.path.abspath(vault.AI_DIR).rstrip("/") + "-docs" if vault.TEST
                                         else f"{HOME}/.local/share/cobra-docs")
FILES, CACHE = f"{DIR}/files", f"{DIR}/cache"
INDEX, ABOUT = f"{DIR}/index.enc", f"{DIR}/about.enc"
OPEN_ROOT = os.environ.get("HUD_DOCS_OPEN_DIR") or os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/cobra-{os.getuid()}",
                                                                 "cobra-docs-open")
PORTFOLIO = f"{vault.PIM_DIR}/portfolio.json"     # {"featured": [paths], "hidden": [paths]} — plain, no personal data
DRY = bool(os.environ.get("HUD_DOCS_DRY"))        # tests: never launch xdg-open / wl-copy / dolphin / gio
OPEN_TTL = 600
COPY_TTL = 3600
IDLE_LOCK = 600
MAX_SIZE = 300 << 20
THUMB = 360

# key, label, nerd-font glyph, filename words that suggest it
CATEGORIES = [
    ("identity", "Identity", 0xF05D2, r"passport|cnic|nicop|\bid\b|id[ _-]?card|identity|licen[cs]e|driving|nadra|birth|domicile|b[ _-]?form"),
    ("work", "Work", 0xF00D6, r"\bcv\b|resume|résumé|contract|offer|experience|appointment|employment|salary|payslip|reference|recommendation|portfolio|\bnda\b"),
    ("education", "Education", 0xF0474, r"degree|transcript|certificate|diploma|marksheet|mark[ _-]?sheet|result|bachelor|master|matric|\binter\b|\bh?ssc\b|\bbs[cs]?\b|\bmsc?\b|university|college|school|course"),
    ("finance", "Finance", 0xF0070, r"bank|statement|\btax|\bfbr\b|\bntn\b|invoice|receipt|cheque|loan|iban|account"),
    ("health", "Health", 0xF05F6, r"medical|health|vaccin|covid|prescription|\blab\b|blood|insurance"),
    ("travel", "Travel", 0xF001D, r"visa|ticket|boarding|itinerary|booking|flight|hotel|travel|evisa"),
    ("other", "Other", 0xF0214, r""),
]
CAT = {k: (label, glyph) for k, label, glyph, _ in CATEGORIES}
ORDER = ["identity", "education", "work", "finance", "health", "travel", "other"]   # display order (CATEGORIES order = match priority)


def guess_category(name):
    n = os.path.splitext(os.path.basename(name))[0].lower().replace("_", " ").replace("-", " ")
    for k, _, _, pat in CATEGORIES:
        if pat and re.search(pat, n):
            return k
    return "other"


def nice_title(name):
    t = os.path.splitext(os.path.basename(name))[0]
    t = re.sub(r"[_]+|(?<=[a-z])-(?=[a-z])", " ", t).strip()
    t = re.sub(r"\s+", " ", t)
    return (t[:1].upper() + t[1:]) if t else "Document"


def guess_mime(name, data=b""):
    if data.startswith(b"%PDF"):
        return "application/pdf"
    if data.startswith(b"\x89PNG"):
        return "image/png"
    if data[:3] == b"\xff\xd8\xff":
        return "image/jpeg"
    return mimetypes.guess_type(name)[0] or "application/octet-stream"


def kind_of(mime, name=""):
    e = os.path.splitext(name)[1].lower()
    if mime == "application/pdf":
        return "pdf"
    if mime.startswith("image/"):
        return "image"
    if e in (".doc", ".docx", ".odt", ".rtf") or "word" in mime or "opendocument.text" in mime:
        return "doc"
    if e in (".xls", ".xlsx", ".ods", ".csv") or "sheet" in mime:
        return "sheet"
    if mime.startswith("text/"):
        return "text"
    return "file"


def human(n):
    for u in ("B", "KB", "MB", "GB"):
        if n < 1024 or u == "GB":
            return f"{n:.0f} {u}" if u == "B" else f"{n:.1f} {u}"
        n /= 1024


def safe_name(name):
    n = os.path.basename(name or "").replace("/", "_").strip() or "document"
    n = re.sub(r"[\x00-\x1f]", "", n)
    return n[:150]


def _mkdir(p):
    os.makedirs(p, mode=0o700, exist_ok=True)
    try:
        os.chmod(p, 0o700)
    except OSError:
        pass


def _shred(p):
    """Overwrite with random bytes, then unlink (best effort: copy-on-write filesystems may keep old blocks)."""
    try:
        n = os.path.getsize(p)
        with open(p, "r+b") as f:
            left = n
            while left > 0:
                k = min(left, 1 << 20)
                f.write(os.urandom(k))
                left -= k
            f.flush()
            os.fsync(f.fileno())
    except OSError:
        pass
    try:
        os.remove(p)
    except OSError:
        pass


def _key():
    """The vault data key (setting the vault up on first use, like Settings → Privacy does). None = locked."""
    k = vault.key()
    if k:
        return k
    with vault._lock:
        if vault._load_state() is None and not vault._sample_encrypted():
            vault._setup()
            return vault.key()
    return None


def _days_left(expiry):
    try:
        return (dt.date.fromisoformat(expiry) - dt.date.today()).days
    except (TypeError, ValueError):
        return None


def parse_date(s):
    """'2027-03-01' / '01/03/2027' / '1 Mar 2027' / '' → ISO date or '' (None if it can't be read)."""
    s = (s or "").strip()
    if not s:
        return ""
    for f in ("%Y-%m-%d", "%d/%m/%Y", "%d-%m-%Y", "%d.%m.%Y", "%d %b %Y", "%d %B %Y", "%b %d %Y", "%B %d %Y", "%Y/%m/%d", "%m/%Y"):
        try:
            return dt.datetime.strptime(s.replace(",", ""), f).date().isoformat()
        except ValueError:
            pass
    return None


def make_thumb(data, mime):
    """PNG thumbnail bytes for images / PDF page 1 (done in memory; the PDF goes to pdftocairo through a pipe)."""
    try:
        if mime == "application/pdf" and shutil.which("pdftocairo"):
            r = subprocess.run(["pdftocairo", "-png", "-singlefile", "-f", "1", "-l", "1", "-scale-to", str(THUMB), "-", "-"],
                               input=data, capture_output=True, timeout=40)
            return r.stdout if r.returncode == 0 and r.stdout.startswith(b"\x89PNG") else b""
        if mime.startswith("image/"):
            from PySide6.QtCore import QBuffer, QByteArray, QIODevice, Qt
            from PySide6.QtGui import QImage
            img = QImage()
            if not img.loadFromData(data) or img.isNull():
                return b""
            img = img.scaled(THUMB, THUMB, Qt.KeepAspectRatio, Qt.SmoothTransformation)
            ba = QByteArray()
            buf = QBuffer(ba)
            buf.open(QIODevice.WriteOnly)
            img.save(buf, "PNG")
            buf.close()
            return bytes(ba.data())
    except Exception:
        pass
    return b""


def _launch(*cmd):
    if DRY:
        return
    try:
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    except OSError:
        pass


def _readme_desc(path):
    """One-line project description: package.json / pyproject / Cargo, else the first prose line of the README."""
    def rd(p, n=60_000):
        try:
            with open(os.path.join(path, p), errors="ignore") as f:
                return f.read(n)
        except OSError:
            return ""
    try:
        d = (json.loads(rd("package.json") or "{}").get("description") or "").strip()
        if d:
            return d[:200]
    except Exception:
        pass
    for f in ("pyproject.toml", "Cargo.toml"):
        m = re.search(r'^\s*description\s*=\s*"([^"]+)"', rd(f), re.M)
        if m:
            return m.group(1).strip()[:200]
    for f in ("README.md", "readme.md", "README.MD", "Readme.md", "README.rst", "README.txt", "README"):
        txt = rd(f, 20_000)
        if not txt:
            continue
        txt = re.sub(r"<!--.*?-->", "", txt, flags=re.S)
        for line in txt.splitlines():
            s = line.strip()
            if not s or s.startswith(("#", "!", "[!", "<", "=", "-", "|", "```", ">", "*", "[![", "..")):
                if s.startswith("> ") and len(s) > 12:
                    return re.sub(r"[*_`]", "", s[2:]).strip()[:200]
                continue
            s = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", s)
            s = re.sub(r"[*_`]", "", s).strip()
            if re.match(r"^(\$ |npm |npx |yarn |pnpm |bun |git |cd |pip |python3? |docker |make |sudo |curl |wget )", s):
                continue                                           # a command, not a description
            if len(s) > 12:
                return s[:200]
    return ""


def _chips(path, stack):
    has = lambda *ps: any(glob.glob(os.path.join(path, p)) for p in ps)
    out = [stack] if stack else []
    for label, pats in (("typescript", ("tsconfig.json",)), ("tailwind", ("tailwind.config.*",)), ("docker", ("Dockerfile", "docker-compose.y*ml", "compose.y*ml")),
                        ("python", ("pyproject.toml", "requirements.txt", "setup.py")), ("php", ("composer.json",)), ("rust", ("Cargo.toml",)),
                        ("go", ("go.mod",)), ("qml", ("*.qml", "qml/*.qml"))):
        if label not in out and has(*pats):
            out.append(label)
    return out[:4]


class Docs(QObject):
    changed = Signal()                 # index / lock state changed → QML re-reads list() + meta()
    toast = Signal(str)
    thumbReady = Signal(str)           # doc id: thumb(id) now returns its data: URL
    unlockResult = Signal(bool)
    portfolioReady = Signal()
    aboutReady = Signal(str)
    _sched = Signal(str)               # worker → UI thread: schedule a temp-copy cleanup
    _ui = Signal(object)               # worker → run this callable on the UI thread

    def __init__(self, x):
        super().__init__()
        self.x = x
        self._pool = concurrent.futures.ThreadPoolExecutor(max_workers=1, thread_name_prefix="docs")
        self._thumb_pool = concurrent.futures.ThreadPoolExecutor(max_workers=1, thread_name_prefix="docs-thumb")
        self._lock = threading.RLock()
        self._docs = None              # list of records while loaded (None = not loaded / locked)
        self._about = ""
        self._thumbs = {}              # id → data: URL (memory only, dropped on lock)
        self._thumb_want = set()
        self._unlocked = False         # PIN accepted this session (until lock())
        self._pin, self._pin_t = False, -99.0
        self._loading = False
        self._error = ""
        self._busy = ""
        self._opened = {}              # temp dir → doc id
        self._pf = {"featured": [], "hidden": []}
        self._pf_rows = "[]"
        self._pf_desc = {}             # path → (mtime, desc, chips)
        self._pf_loaded = False
        self._idle = QTimer(self)
        self._idle.setSingleShot(True)
        self._idle.setInterval(IDLE_LOCK * 1000)
        self._idle.timeout.connect(self._idle_lock)
        self._sched.connect(self._schedule_cleanup)
        self._ui.connect(lambda fn: fn())
        app = QCoreApplication.instance()
        if app is not None:
            app.aboutToQuit.connect(self.cleanupOpened)
        self._pool.submit(self._wipe_stale)                     # leftovers from a crash / power cut

    # ── helpers ──────────────────────────────────────────────────────────
    def _brain(self):
        return getattr(self.x, "brain", None) or (getattr(self.x, "ctx", None) or {}).get("ai")

    def _has_pin(self):
        now = time.monotonic()
        if now - self._pin_t > 5:                                   # lock.json is read at most every 5 s
            b = self._brain()
            try:
                self._pin = bool(b and b.hasPin())
            except Exception:
                self._pin = False
            self._pin_t = now
        return self._pin

    def _is_locked(self):
        return self._has_pin() and not self._unlocked

    def _touch(self):
        if self._docs is None and not self._unlocked:
            return
        if threading.current_thread() is threading.main_thread():
            self._idle.start()
        else:
            self._sched.emit("__touch__")

    def _bg(self, fn, busy=""):
        def run():
            try:
                fn()
            except vault.VaultLocked:
                self.toast.emit("!  vault locked — unlock it in Settings → Privacy")
            except Exception as e:
                self.toast.emit(f"!  {e.__class__.__name__}: {str(e)[:80]}")
            finally:
                if busy:
                    self._busy = ""
                    self.changed.emit()
        if busy:
            self._busy = busy
            self.changed.emit()
        self._pool.submit(run)

    def _find(self, did):
        for d in self._docs or []:
            if d["id"] == did:
                return d
        return None

    def _load_index(self):
        """Worker thread. Reads + decrypts the index and about text."""
        if not _key():
            raise vault.VaultLocked("docs")
        for p in (DIR, FILES, CACHE):
            if os.path.isdir(p):
                _mkdir(p)                                           # keep 700 (e.g. after a restore created them 755)
        if os.path.exists(INDEX):
            data = json.loads(vault.read_bytes(INDEX))
            docs = data.get("docs", []) if isinstance(data, dict) else []
        else:
            docs = []
        about = vault.read_text(ABOUT) if os.path.exists(ABOUT) else ""
        with self._lock:
            self._docs = docs
            self._about = about
        self.aboutReady.emit(about)

    def _save_index(self):
        """Worker thread."""
        _mkdir(DIR)
        with self._lock:
            data = {"v": 1, "docs": list(self._docs or [])}
        vault.save_json(INDEX, data, encrypt_=True)

    def _decrypt(self, d):
        return vault.read_bytes(f"{FILES}/{d['id']}")

    # ── lock / load ──────────────────────────────────────────────────────
    @Slot()
    def activate(self):
        """The ME view came on screen: load the index (unless the PIN gate is closed)."""
        self._error = ""
        if self._is_locked() or self._docs is not None or self._loading:
            self.changed.emit()
            return
        self._loading = True

        def go():
            try:
                self._load_index()
                self._error = ""
            except vault.VaultLocked:
                self._error = "The vault is locked — unlock it in Settings → Privacy (recovery code)."
            except Exception as e:
                self._error = f"Couldn't read the locker index ({e.__class__.__name__})."
            finally:
                self._loading = False
                self._touch_later()
                self.changed.emit()
        self._pool.submit(go)

    def _touch_later(self):
        self._sched.emit("__touch__")                               # timers must start on the UI thread

    @Slot(str)
    def unlock(self, pin):
        """Check the Brain PIN off the UI thread → unlockResult(ok)."""
        def go():
            b = self._brain()
            ok = bool(b) and b.checkPin(pin)
            if ok:
                self._unlocked = True
                self._docs = None
                self.unlockResult.emit(True)
                self._sched.emit("__activate__")
            else:
                self.unlockResult.emit(False)
        self._thumb_pool.submit(go)

    @Slot()
    def lock(self):
        """Forget everything decrypted (index, about text, thumbnails). Temp copies keep their 10-minute timer."""
        self._idle.stop()
        with self._lock:
            had = self._docs is not None or self._unlocked
            self._unlocked = False
            self._docs = None
            self._about = ""
            self._thumbs = {}
            self._thumb_want = set()
        if had:
            self.changed.emit()

    def _idle_lock(self):
        if self._has_pin():
            self.lock()
            self.toast.emit("documents locked (10 min idle)")

    @Slot()
    def touch(self):
        self._touch()

    @Slot(result=str)
    def startSub(self):
        """Dev renders: HUD_ME_SUB=cv|portfolio opens that sub-tab first."""
        return os.environ.get("HUD_ME_SUB", "documents")

    def _get_locked(self):
        return self._is_locked()

    locked = Property(bool, _get_locked, notify=changed)

    @Slot(result=str)
    def meta(self):
        """Small JSON for the view header: lock state, counts, CV + portfolio documents."""
        self._touch()
        docs = self._docs or []
        cats = {}
        for d in docs:
            cats[d.get("category", "other")] = cats.get(d.get("category", "other"), 0) + 1
        cv = sorted([d for d in docs if "cv" in d.get("tags", [])], key=lambda d: -d.get("added", 0))
        pf = sorted([d for d in docs if "portfolio" in d.get("tags", [])], key=lambda d: -d.get("added", 0))
        soon = sum(1 for d in docs if (lambda n: n is not None and n < 90)(_days_left(d.get("expiry"))))
        return json.dumps({"locked": self._is_locked(), "pin": self._has_pin(), "loaded": self._docs is not None,
                           "loading": self._loading, "error": self._error, "busy": self._busy, "total": len(docs), "cats": cats,
                           "expiring": soon, "cv": [self._row(d) for d in cv], "pfDocs": [self._row(d) for d in pf],
                           "categories": [{"key": k, "label": CAT[k][0], "glyph": CAT[k][1]} for k in ORDER]})

    def _row(self, d):
        n = _days_left(d.get("expiry"))
        exp = d.get("expiry") or ""
        k = kind_of(d.get("mime", ""), d.get("filename", ""))
        return {"id": d["id"], "title": d.get("title", ""), "category": d.get("category", "other"),
                "catLabel": CAT.get(d.get("category", "other"), CAT["other"])[0], "filename": d.get("filename", ""),
                "mime": d.get("mime", ""), "kind": k, "ext": (os.path.splitext(d.get("filename", ""))[1][1:] or k).upper()[:5],
                "size": human(d.get("size", 0)), "added": time.strftime("%d %b %Y", time.localtime(d.get("added", 0))),
                "addedTs": d.get("added", 0), "expiry": exp,
                "expiryLabel": dt.date.fromisoformat(exp).strftime("%d %b %Y") if exp and n is not None else "",
                "days": n if n is not None else 99999,
                "expState": "" if n is None else "expired" if n < 0 else "soon" if n < 90 else "ok",
                "notes": d.get("notes", ""), "tags": ", ".join(d.get("tags", [])), "remind": bool(d.get("remind")),
                "thumb": bool(d.get("thumb"))}

    @Slot(str, str, result=str)
    def list(self, query, category):
        """Filtered rows (memory only). category '' = all; query matches title / tags / notes / filename / category."""
        self._touch()
        q = (query or "").strip().lower()
        out = []
        for d in self._docs or []:
            if category and category != "all" and d.get("category") != category:
                continue
            if q:
                hay = " ".join([d.get("title", ""), d.get("notes", ""), " ".join(d.get("tags", [])), d.get("filename", ""),
                                CAT.get(d.get("category", ""), ("",))[0]]).lower()
                if not all(w in hay for w in q.split()):
                    continue
            out.append(self._row(d))
        out.sort(key=lambda r: -r["addedTs"])
        return json.dumps(out)

    def find(self, q, category=""):
        """Launcher use (cmds/me.py): matching rows, or None when locked / not loaded."""
        if self._is_locked() or self._docs is None:
            return None
        return json.loads(self.list(q, category))

    def ensure_loaded(self):
        """Launcher worker thread: load the index if no PIN gate is closed. True when rows are available."""
        if self._docs is not None:
            return True
        if self._is_locked():
            return False
        try:
            self._load_index()
            self._sched.emit("__touch__")
            return True
        except Exception:
            return False

    # ── thumbnails ───────────────────────────────────────────────────────
    @Slot(str, result=str)
    def thumb(self, did):
        """data: URL of the thumbnail if decrypted already; otherwise '' and thumbReady(did) follows."""
        u = self._thumbs.get(did)
        if u is not None:
            return u
        d = self._find(did)
        if not d or not d.get("thumb") or did in self._thumb_want:
            return ""
        self._thumb_want.add(did)

        def go():
            try:
                if self._docs is None:
                    return
                cp = f"{CACHE}/{did}"
                if not os.path.exists(cp):                          # e.g. restored from a backup (thumbnails aren't backed up)
                    tb = make_thumb(self._decrypt(d), d.get("mime", ""))
                    if not tb:
                        raise FileNotFoundError(cp)
                    _mkdir(CACHE)
                    vault.write_bytes(cp, tb, encrypt_=True)
                b = vault.read_bytes(cp)
                url = "data:image/png;base64," + base64.b64encode(b).decode()
            except Exception:
                url = ""
            with self._lock:
                if self._docs is not None:
                    self._thumbs[did] = url
            self.thumbReady.emit(did)
        self._thumb_pool.submit(go)
        return ""

    # ── add ──────────────────────────────────────────────────────────────
    def _gone(self, p, data, did):
        """Move-in: delete the original only if the encrypted copy reads back identical. True = removed."""
        try:
            if vault.read_bytes(f"{FILES}/{did}") != data:
                return False
            os.remove(p)
            return True
        except Exception:
            return False

    def _add_one(self, path, tag="", category="", move=False):
        """Worker thread. Returns the new record, or a string why it was skipped. move: delete the original after a
        verified encrypted copy (the record gets a transient "_kept" flag when that failed)."""
        p = os.path.expanduser(path.replace("file://", ""))
        if "%" in p:
            import urllib.parse
            p = urllib.parse.unquote(p)
        if not os.path.isfile(p):
            return f"not a file: {os.path.basename(p)}"
        if os.path.getsize(p) > MAX_SIZE:
            return f"too big (> {MAX_SIZE >> 20} MB): {os.path.basename(p)}"
        with open(p, "rb") as f:
            data = f.read()
        sha = hashlib.sha256(data).hexdigest()
        with self._lock:
            dup = next((d for d in self._docs or [] if d.get("sha") == sha), None)
        if dup:
            if move:                                              # already safe in the locker → just drop the duplicate
                gone = self._gone(p, data, dup["id"])
                return f"already in the locker: {dup.get('title')}" + (" · removed the duplicate" if gone else " · original kept")
            if tag and tag not in dup.get("tags", []):
                dup["tags"] = dup.get("tags", []) + [tag]
                dup["added"] = time.time() if tag == "cv" else dup.get("added", 0)
                return dup
            return f"already in the locker: {dup.get('title')}"
        name = os.path.basename(p)
        mime = guess_mime(name, data)
        did = secrets.token_hex(10)
        _mkdir(DIR)
        _mkdir(FILES)
        vault.write_bytes(f"{FILES}/{did}", data, encrypt_=True)
        tb = make_thumb(data, mime)
        if tb:
            _mkdir(CACHE)
            vault.write_bytes(f"{CACHE}/{did}", tb, encrypt_=True)
        rec = {"id": did, "title": nice_title(name), "category": category or guess_category(name), "filename": name, "mime": mime,
               "size": len(data), "added": time.time(), "expiry": "", "notes": "", "tags": [tag] if tag else [], "remind": False,
               "thumb": bool(tb), "sha": sha}
        with self._lock:
            self._docs.append(rec)
        if move and not self._gone(p, data, did):
            rec["_kept"] = True
        return rec


    @Slot(str, bool, str, str)
    def addPaths(self, paths_json, move, tag, category):
        """Add files (JSON list of paths or file:// URLs). move: delete originals after a verified encrypted copy.
        tag: '' | 'cv' | 'portfolio'."""
        try:
            paths = [str(p) for p in json.loads(paths_json) if p]
        except Exception:
            paths = []
        if not paths:
            return
        if self._is_locked():
            self.toast.emit("!  unlock the locker first")
            return

        def go():
            if self._docs is None:
                self._load_index()
            added, skipped = [], []
            for p in paths:
                r = self._add_one(p, tag, category, move)
                (added if isinstance(r, dict) else skipped).append(r)
            kept = sum(1 for r in added if r.pop("_kept", False))
            if added:
                self._save_index()
            self.changed.emit()
            if added:
                what = "CV" if tag == "cv" else "portfolio document" if tag == "portfolio" else \
                       (added[0]["title"] if len(added) == 1 else f"{len(added)} documents")
                verb = "moved" if move else "added"
                self.toast.emit(f"🔒  {verb} {what} into the locker (encrypted)" + (f" · {len(skipped)} skipped" if skipped else "")
                                + ((f" · {kept} original{'s' if kept != 1 else ''} couldn't be removed" if kept else " · originals removed") if move else ""))
            elif skipped:
                self.toast.emit("!  " + skipped[0])
        self._bg(go, "adding")

    @Slot(bool, str, str)
    def pickAdd(self, move, tag, category):
        """zenity multi-file picker (via the portal) → addPaths."""
        def go():
            args = ["zenity", "--file-selection", "--separator=\n", f"--filename={HOME}/"]
            if tag == "cv":
                args += ["--title=Choose your CV", "--file-filter=CV (PDF, Word) | *.pdf *.PDF *.docx *.doc *.odt", "--file-filter=All files | *"]
            else:
                args += ["--multiple", "--title=" + ("Move documents into the encrypted locker" if move else "Add documents to the encrypted locker")]
            r = subprocess.run(args, capture_output=True, text=True, env={**os.environ, "GTK_USE_PORTAL": "1"})
            paths = [p for p in r.stdout.strip().splitlines() if p]
            if paths:
                self.addPaths(json.dumps(paths), move, tag, category)
        threading.Thread(target=go, daemon=True).start()

    # ── actions on one document ──────────────────────────────────────────
    def _temp_copy(self, d, ttl=OPEN_TTL, data=None):
        """Worker thread: decrypt to tmpfs. Returns the path."""
        data = self._decrypt(d) if data is None else data
        _mkdir(OPEN_ROOT)
        sub = os.path.join(OPEN_ROOT, secrets.token_hex(8))
        _mkdir(sub)
        p = os.path.join(sub, safe_name(d.get("filename") or d.get("title")))
        fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        with self._lock:
            self._opened[sub] = d["id"]
        if ttl == OPEN_TTL:
            self._sched.emit(sub)
        else:
            self._ui.emit(lambda: QTimer.singleShot(ttl * 1000, self, lambda: self._pool.submit(self._remove_copy, sub)))
        return p

    def _existing_copy(self, did):
        with self._lock:
            for sub, i in self._opened.items():
                if i == did:
                    for n in os.listdir(sub) if os.path.isdir(sub) else []:
                        return os.path.join(sub, n)
        return ""

    def _with_doc(self, did, fn, busy=""):
        self._touch()
        if self._is_locked():
            self.toast.emit("!  locked")
            return
        d = self._find(did)
        if not d:
            self.toast.emit("!  document not found")
            return
        self._bg(lambda: fn(d), busy)

    @Slot(str)
    def open(self, did):
        def go(d):
            p = self._temp_copy(d)
            _launch("xdg-open", p)
            self.toast.emit(f"opened {d['title']} · the decrypted copy is removed in 10 min")
        self._with_doc(did, go)

    def open_path(self, did):
        """Tests / launcher: decrypt + return the temp path without launching anything."""
        d = self._find(did)
        return self._temp_copy(d) if d else ""

    @Slot(str)
    def reveal(self, did):
        def go(d):
            p = self._existing_copy(d["id"]) or self._temp_copy(d)
            _launch("dolphin", "--select", p)
            self.toast.emit("showing the temporary decrypted copy (removed in 10 min)")
        self._with_doc(did, go)

    @Slot(str)
    def copyFile(self, did):
        """Put the document on the clipboard as a file (Dolphin, chats, email) and, for pictures, as the picture too."""
        def go(d):
            data = self._decrypt(d)
            p = self._temp_copy(d, COPY_TTL, data)

            def ui():
                md = QMimeData()
                url = QUrl.fromLocalFile(p)
                md.setUrls([url])
                md.setData("x-special/gnome-copied-files", b"copy\n" + url.toEncoded())
                if (d.get("mime") or "").startswith("image/"):
                    img = QImage.fromData(data)
                    if not img.isNull():
                        md.setImageData(img)
                QGuiApplication.clipboard().setMimeData(md)
                self.toast.emit(f"copied {d['title']} · paste it anywhere in the next hour")
            self._ui.emit(ui)
        self._with_doc(did, go)

    @Slot(str)
    def saveAs(self, did):
        def go(d):
            start = os.path.join(HOME, "Downloads" if os.path.isdir(os.path.join(HOME, "Downloads")) else "", safe_name(d.get("filename")))
            r = subprocess.run(["zenity", "--file-selection", "--save", "--confirm-overwrite", "--title=Save a decrypted copy as…",
                                f"--filename={start}"], capture_output=True, text=True, env={**os.environ, "GTK_USE_PORTAL": "1"})
            dest = r.stdout.strip()
            if not dest:
                return
            self.save_to(d["id"], dest)
            self.toast.emit(f"saved a copy to {dest.replace(HOME, '~', 1)}")
        self._with_doc(did, go)

    def save_to(self, did, dest):
        """Worker/test: write the decrypted bytes to dest (0600)."""
        d = self._find(did)
        data = self._decrypt(d)
        tmp = dest + ".part"
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.replace(tmp, dest)

    @Slot(str, str)
    def update(self, did, fields_json):
        """Edit title / category / expiry / notes / tags / remind (JSON)."""
        try:
            f = json.loads(fields_json)
        except Exception:
            return

        def go(d):
            if "expiry" in f:
                e = parse_date(f["expiry"])
                if e is None:
                    self.toast.emit("!  expiry date: use YYYY-MM-DD (or DD/MM/YYYY)")
                    return
                d["expiry"] = e
            if f.get("title", "").strip():
                d["title"] = f["title"].strip()[:160]
            if f.get("category") in CAT:
                d["category"] = f["category"]
            if "notes" in f:
                d["notes"] = str(f["notes"])[:4000]
            if "tags" in f:
                tags = f["tags"] if isinstance(f["tags"], list) else str(f["tags"]).split(",")
                keep = [t for t in d.get("tags", []) if t in ("cv", "portfolio")]
                d["tags"] = list(dict.fromkeys(keep + [t.strip().lower() for t in tags if t.strip()]))[:20]
            if "remind" in f:
                d["remind"] = bool(f["remind"])
            msg = "saved"
            if d.get("remind") and d.get("expiry") and d.get("reminded") != d["expiry"]:
                r = self._make_reminder(d)
                if r:
                    d["reminded"] = d["expiry"]
                    msg = "saved · reminder set: " + r
            self._save_index()
            self.changed.emit()
            self.toast.emit(msg)
        self._with_doc(did, go)

    def _make_reminder(self, d):
        """pim reminder 30 days before expiry (tomorrow 9am if that's already past)."""
        exp = dt.date.fromisoformat(d["expiry"])
        when = exp - dt.timedelta(days=30)
        if when <= dt.date.today():
            when = dt.date.today() + dt.timedelta(days=1)
        if exp < dt.date.today():
            return ""
        pim = (getattr(self.x, "ctx", None) or {}).get("pim")
        if pim is None:
            return ""
        r = pim.capture(f"r {when.isoformat()} 9am {d['title']} expires {exp.strftime('%d %b %Y')}")
        return "" if not r or r.startswith("!") else r

    @Slot(str)
    def delete(self, did):
        def go(d):
            with self._lock:
                self._docs = [x for x in self._docs if x["id"] != d["id"]]
                self._thumbs.pop(d["id"], None)
            self._save_index()
            _shred(f"{FILES}/{d['id']}")
            _shred(f"{CACHE}/{d['id']}")
            with self._lock:
                subs = [s for s, i in self._opened.items() if i == d["id"]]
            for s in subs:
                self._remove_copy(s)
            self.changed.emit()
            self.toast.emit(f"deleted {d['title']}")
        self._with_doc(did, go)

    @Slot(str, str)
    def setTag(self, did, tag):
        """Add tag (e.g. 'cv' / 'portfolio') to an existing document; '-tag' removes it."""
        def go(d):
            t = tag.lstrip("-")
            tags = [x for x in d.get("tags", []) if x != t]
            if not tag.startswith("-"):
                tags.append(t)
                if t == "cv":
                    d["added"] = time.time()      # the newest CV is the current one
            d["tags"] = tags
            self._save_index()
            self.changed.emit()
        self._with_doc(did, go)

    # ── about me ─────────────────────────────────────────────────────────
    @Slot(result=str)
    def about(self):
        return self._about if self._docs is not None else ""

    @Slot(str)
    def saveAbout(self, text):
        self._touch()
        if self._is_locked() or self._docs is None:
            return
        self._about = text

        def go():
            _mkdir(DIR)
            vault.write_bytes(ABOUT, text.encode("utf-8"), encrypt_=True)
        self._bg(go)

    def about_text(self):
        """AI / launcher: the About-me text if the locker is open (never loads it behind a PIN)."""
        return self._about if self._docs is not None else ""

    # ── temp copies ──────────────────────────────────────────────────────
    def _schedule_cleanup(self, sub):
        if sub == "__touch__":
            self._touch()
            return
        if sub == "__activate__":
            self.activate()
            return
        QTimer.singleShot(OPEN_TTL * 1000, self, lambda s=sub: self._pool.submit(self._remove_copy, s))

    def _remove_copy(self, sub):
        if os.path.realpath(sub).startswith(os.path.realpath(OPEN_ROOT) + os.sep):
            for p in glob.glob(os.path.join(glob.escape(sub), "*")):
                _shred(p)
            shutil.rmtree(sub, ignore_errors=True)
        with self._lock:
            self._opened.pop(sub, None)

    def _wipe_stale(self):
        if os.path.isdir(OPEN_ROOT):
            for sub in glob.glob(os.path.join(glob.escape(OPEN_ROOT), "*")):
                if sub not in self._opened:
                    self._remove_copy(sub)

    @Slot()
    def cleanupOpened(self):
        """App quit: remove every decrypted temp copy now."""
        with self._lock:
            subs = list(self._opened)
        for s in subs:
            self._remove_copy(s)
        try:
            os.rmdir(OPEN_ROOT)
        except OSError:
            pass

    # ── portfolio (projects from proj + featured/hidden) ─────────────────
    def _proj(self):
        return (getattr(self.x, "ctx", None) or {}).get("proj")

    def _pf_load(self):
        try:
            with open(PORTFOLIO) as f:
                d = json.load(f)
            self._pf = {"featured": list(d.get("featured", [])), "hidden": list(d.get("hidden", []))}
        except Exception:
            self._pf = {"featured": [], "hidden": []}
        self._pf_loaded = True

    def _pf_save(self):
        os.makedirs(os.path.dirname(PORTFOLIO), exist_ok=True)
        tmp = PORTFOLIO + ".tmp"
        with open(tmp, "w") as f:
            json.dump(self._pf, f, indent=1)
        os.replace(tmp, PORTFOLIO)

    @Slot()
    def portfolioAsync(self):
        """Build the portfolio rows (README/package.json descriptions read in the worker) → portfolioReady."""
        pr = self._proj()
        if pr is None:
            return
        raw = pr.list()
        if raw == "[]":
            pr.refresh()                              # first visit: proj scans + reads git info (its own thread pool)

        def go():
            if not self._pf_loaded:
                self._pf_load()
            self._pf_rebuild(json.loads(raw))
        self._thumb_pool.submit(go)

    def _pf_rebuild(self, rows=None):
        if rows is None:
            pr = self._proj()
            rows = json.loads(pr.list()) if pr else []
        out = []
        for r in rows:
            p = r["path"]
            try:
                mt = max(os.path.getmtime(os.path.join(p, f)) for f in (".", "README.md", "package.json") if os.path.exists(os.path.join(p, f)))
            except ValueError:
                mt = 0
            c = self._pf_desc.get(p)
            if not c or c[0] != mt:
                c = (mt, _readme_desc(p), _chips(p, r.get("stack", "")))
                self._pf_desc[p] = c
            out.append({"path": p, "name": r["name"], "desc": c[1], "chips": ", ".join(c[2]), "github": r.get("github", ""),
                        "remote": r.get("remote", ""), "msg": r.get("msg", ""), "rel": r.get("rel", ""), "act": r.get("act", 0),
                        "featured": p in self._pf["featured"], "hidden": p in self._pf["hidden"]})
        out.sort(key=lambda r: (not r["featured"], -r["act"]))
        self._pf_rows = json.dumps(out)
        self.portfolioReady.emit()

    @Slot(result=str)
    def portfolio(self):
        return self._pf_rows

    def _pf_toggle(self, key, path):
        lst = self._pf[key]
        if path in lst:
            lst.remove(path)
        else:
            lst.append(path)
        rows = json.loads(self._pf_rows)
        for r in rows:
            if r["path"] == path:
                r["featured" if key == "featured" else "hidden"] = path in lst
        self._pf_rows = json.dumps(rows)
        self.portfolioReady.emit()
        self._thumb_pool.submit(self._pf_save)

    @Slot(str)
    def toggleFeatured(self, path):
        if not self._pf_loaded:
            self._pf_load()
        self._pf_toggle("featured", path)

    @Slot(str)
    def toggleHidden(self, path):
        if not self._pf_loaded:
            self._pf_load()
        self._pf_toggle("hidden", path)

    @Slot(str)
    def openUrl(self, url):
        if url.startswith(("https://", "http://")):
            _launch("xdg-open", url)
