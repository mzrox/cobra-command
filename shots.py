"""Screenshot gallery. (context property `shots`)

Folders: Spectacle's save location (~/.config/spectaclerc [ImageSave] imageSaveLocation, default ~/Pictures/Screenshots)
plus ~/Pictures (top level only). Dev override: HUD_SHOTS_DIR=/a:/b replaces both.
Watched with QFileSystemWatcher (no polling); every slow thing (scan, wl-copy, OCR, trash, spectacle) runs in a thread.
"""
import configparser, datetime as dt, json, os, shutil, subprocess, threading, time, urllib.parse

from PySide6.QtCore import QFileSystemWatcher, QObject, QTimer, Signal, Slot

from system import HOME, sh, spawn

EXTS = (".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".avif")
MIME = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp", ".gif": "image/gif",
        ".bmp": "image/bmp", ".avif": "image/avif"}
OCR_HINT = "sudo pacman -S tesseract tesseract-data-eng"


def ago(ts, now=None):
    s = int((now or time.time()) - ts)
    if s < 60:
        return "just now"
    if s < 3600:
        return f"{s // 60}m ago"
    if s < 86400:
        return f"{s // 3600}h ago"
    if s < 86400 * 7:
        return f"{s // 86400}d ago"
    return dt.datetime.fromtimestamp(ts).strftime("%d %b %Y")


class Shots(QObject):
    changed = Signal()
    toast = Signal(str)
    listed = Signal(str)                 # JSON [{path, name, ago, mtime, size}] newest first
    openRequest = Signal()               # launcher: show the Screenshots tab
    _rewatch = Signal()

    def __init__(self, x):
        super().__init__()
        self.x = x                  # Extras: x.sys (System), x.ai (LocalAI), x.cfg (config dict), x.brain, x.ctx (all backends)
        self._json = "[]"
        self._items = []
        self._scanning = False
        self._again = False
        self._tools = {"ocr": False, "ocrHint": OCR_HINT, "annotate": "", "folder": ""}
        self.dirs = self._dirs()
        self._tools["folder"] = self.dirs[0] if self.dirs else ""
        self.w = QFileSystemWatcher([d for d in self.dirs if os.path.isdir(d)])
        self.deb = QTimer(singleShot=True, interval=350)
        self.deb.timeout.connect(self.scanAsync)
        self.w.directoryChanged.connect(lambda *_: self.deb.start())
        self._rewatch.connect(self._watch_new)
        threading.Thread(target=self._detect, daemon=True).start()
        self.scanAsync()

    # ── folders & tools ──────────────────────────────────────────────────
    @staticmethod
    def _dirs():
        env = os.environ.get("HUD_SHOTS_DIR", "").strip()
        if env:
            return [os.path.abspath(os.path.expanduser(d)) for d in env.split(":") if d.strip()]
        save = ""
        try:
            cp = configparser.ConfigParser(interpolation=None, strict=False)
            cp.read(os.path.expanduser("~/.config/spectaclerc"))
            for sec in ("ImageSave", "General", "Save"):
                v = cp.get(sec, "imageSaveLocation", fallback="") or cp.get(sec, "defaultSaveLocation", fallback="")
                if v:
                    save = v
                    break
        except Exception:
            pass
        if save.startswith("file://"):
            save = urllib.parse.unquote(save[7:])
        save = os.path.expanduser(save.rstrip("/")) if save else f"{HOME}/Pictures/Screenshots"
        out = []
        for d in (save, f"{HOME}/Pictures"):
            d = os.path.abspath(d)
            if d not in out:
                out.append(d)
        return out

    def _detect(self):
        langs = sh("tesseract", "--list-langs", timeout=6).split() if shutil.which("tesseract") else []
        ocr = "eng" in langs
        hint = "" if ocr else ("sudo pacman -S tesseract-data-eng" if shutil.which("tesseract") else OCR_HINT)
        ann = next((t for t in ("spectacle", "swappy", "satty", "ksnip") if shutil.which(t)), "")
        self._tools.update({"ocr": ocr, "ocrHint": hint, "annotate": ann})
        self.changed.emit()

    @Slot()
    def _watch_new(self):
        have = set(self.w.directories())
        for d in self.dirs:
            if os.path.isdir(d) and d not in have:
                self.w.addPath(d)

    @Slot(result=str)
    def tools(self):
        return json.dumps(self._tools)

    @Slot(result=str)
    def devStart(self):
        """Dev only: HUD_SHOTS_START=shots|preview opens the gallery on start (offscreen renders without showing clipboard text)."""
        return os.environ.get("HUD_SHOTS_START", "")

    @Slot(result=str)
    def folders(self):
        return json.dumps(self.dirs)

    def _ours(self, path):
        """Only act on image files inside the gallery folders (never anything else)."""
        p = os.path.realpath(path)
        return p.lower().endswith(EXTS) and any(os.path.dirname(p) == os.path.realpath(d) for d in self.dirs) and os.path.isfile(p)

    # ── listing ──────────────────────────────────────────────────────────
    @Slot(result=str)
    def list(self):
        return self._json

    def items(self):
        return list(self._items)

    @Slot()
    def scanAsync(self):
        if self._scanning:
            self._again = True
            return
        self._scanning = True

        def go():
            try:
                while True:
                    self._again = False
                    seen, out = set(), []
                    for d in self.dirs:
                        try:
                            with os.scandir(d) as it:
                                for e in it:
                                    if not e.name.lower().endswith(EXTS) or e.name.startswith("."):
                                        continue
                                    try:
                                        if not e.is_file():
                                            continue
                                        st = e.stat()
                                    except OSError:
                                        continue
                                    rp = os.path.realpath(e.path)
                                    if rp in seen or st.st_size == 0:
                                        continue
                                    seen.add(rp)
                                    out.append((st.st_mtime, e.path, e.name, st.st_size))
                        except OSError:
                            continue
                    out.sort(reverse=True)
                    now = time.time()
                    items = [{"path": p, "name": n, "mtime": int(m), "ago": ago(m, now), "size": s} for m, p, n, s in out[:600]]
                    if not self._again:
                        break
                self._rewatch.emit()                            # a folder that appeared later (first screenshot ever)
                j = json.dumps(items)
                self._items = items
                if j != self._json:
                    self._json = j
                    self.listed.emit(j)
            finally:
                self._scanning = False
        threading.Thread(target=go, daemon=True).start()

    # ── actions (all off the UI thread) ──────────────────────────────────
    def _bg(self, fn):
        threading.Thread(target=fn, daemon=True).start()

    def copy_image(self, path):
        ext = os.path.splitext(path)[1].lower()
        try:
            with open(path, "rb") as f:
                r = subprocess.run(["wl-copy", "--type", MIME.get(ext, "image/png")], stdin=f, timeout=10,
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            return "⧉  image copied" if r.returncode == 0 else "!  wl-copy failed"
        except FileNotFoundError:
            return "!  needs wl-clipboard:  sudo pacman -S wl-clipboard"
        except Exception as e:
            return f"!  {e.__class__.__name__}"

    @Slot(str)
    def copyImage(self, path):
        if not self._ours(path):
            return
        self._bg(lambda: self.toast.emit(self.copy_image(path)))

    @Slot(str)
    def copyText(self, path):
        if not self._ours(path):
            return
        if not self._tools["ocr"]:
            self.toast.emit("!  OCR needs tesseract —  " + (self._tools["ocrHint"] or OCR_HINT))
            return
        self.toast.emit("reading text…")

        def go():
            try:
                txt = subprocess.run(["tesseract", path, "-", "-l", "eng"], capture_output=True, text=True, timeout=60).stdout.strip()
            except Exception:
                txt = ""
            if not txt:
                self.toast.emit("!  no text found")
                return
            self.x.sys.copy(txt)                               # never logged
            self.toast.emit(f"⧉  copied {len(txt.split())} words")
        self._bg(go)

    @Slot(str)
    def annotate(self, path):
        if not self._ours(path):
            return
        t = self._tools["annotate"]
        cmd = {"spectacle": ["spectacle", "-E", path], "swappy": ["swappy", "-f", path], "satty": ["satty", "--filename", path],
               "ksnip": ["ksnip", path]}.get(t)
        spawn(*cmd) if cmd else spawn("xdg-open", path)

    @Slot(str)
    def openFile(self, path):
        if self._ours(path):
            spawn("xdg-open", path)

    @Slot(str)
    def reveal(self, path):
        if not self._ours(path):
            return
        if shutil.which("dolphin"):
            spawn("dolphin", "--select", path)
        else:
            spawn("xdg-open", os.path.dirname(path))

    @Slot()
    def openFolder(self):
        if self.dirs:
            spawn("xdg-open", next((d for d in self.dirs if os.path.isdir(d)), self.dirs[0]))

    @Slot(str)
    def trash(self, path):
        if not self._ours(path):
            return

        def go():
            try:
                r = subprocess.run(["gio", "trash", path], capture_output=True, timeout=10)
                self.toast.emit("moved to trash" if r.returncode == 0 else "!  couldn't trash it")
            except Exception:
                self.toast.emit("!  couldn't trash it")
            self.scanAsync()
        self._bg(go)

    @Slot(str)
    def toAi(self, path):
        """Attach to the AI composer: AIView adds whatever ai.filesPicked delivers (same path as its own file picker)."""
        if not self._ours(path):
            return
        b = self.x.brain or self.x.ctx.get("ai")
        if b is not None and hasattr(b, "filesPicked"):
            b.filesPicked.emit(json.dumps([path]))
        else:
            self.x.sys.copy(path)
            self.toast.emit("path copied — drop it in the AI chat")

    @Slot()
    def take(self):
        """Region screenshot into the screenshot folder. QML hides the window first; we wait for it to be gone."""
        if not shutil.which("spectacle"):
            self.toast.emit("!  needs spectacle:  sudo pacman -S spectacle")
            return
        d = self.dirs[0] if self.dirs else f"{HOME}/Pictures/Screenshots"

        def go():
            time.sleep(0.4)
            os.makedirs(d, exist_ok=True)
            out = os.path.join(d, dt.datetime.now().strftime("Screenshot_%Y%m%d_%H%M%S.png"))
            try:
                subprocess.run(["spectacle", "-r", "-b", "-n", "-o", out], timeout=180,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except Exception:
                pass
            if os.path.exists(out):
                self.toast.emit("📸  saved " + os.path.basename(out))
                self.scanAsync()
        self._bg(go)

    @Slot()
    def requestOpen(self):
        self.openRequest.emit()
