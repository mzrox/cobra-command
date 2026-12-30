"""System care: updates, cleanup, disk usage, downloads tidy, startup manager. (context property `care`)

Everything slow runs in a daemon thread and reports back through a Signal carrying JSON.
Nothing here ever runs sudo: root actions open kitty with the exact command for the user to approve.
"""
import hashlib, json, os, re, shlex, shutil, stat, subprocess, threading, time
import xml.etree.ElementTree as ET

import psutil
from PySide6.QtCore import QObject, QTimer, Property, Signal, Slot

HOME = os.path.expanduser("~")
DATA = os.path.join(HOME, ".local/share/hud-pim")
STATE = os.path.join(DATA, "care.json")                 # updates cache, news cache, known user units
UNDO = os.path.join(DATA, "downloads-undo.json")
SCAN_CACHE = os.path.join(HOME, ".cache/hud-command/care-scan.json")
AI_DIR = os.environ.get("HUD_COMMAND_AI_DIR") or os.path.join(HOME, ".local/share/cobra-ai")
DL = os.path.join(HOME, "Downloads")
MB = 1024 * 1024
DAY = 86400
UPDATE_EVERY = 6 * 3600                    # background update checks: at most every 6 h
SCAN_TTL = 24 * 3600                      # a full $HOME walk is heavy: reuse it for a day (Rescan forces)
NEWS_URL = "https://archlinux.org/feeds/news/"

# autostart / units that belong to the user's own desktop setup → confirm before disabling
PROTECTED = {"hud-command.desktop", "hud-shell-guard.desktop", "hud-effects-check.desktop"}
CORE_AUTOSTART = {"org.kde.plasmashell.desktop", "powerdevil.desktop", "polkit-kde-authentication-agent-1.desktop",
                  "pam_kwallet_init.desktop", "at-spi-dbus-bus.desktop", "kaccess.desktop", "xembedsniproxy.desktop",
                  "gmenudbusmenuproxy.desktop", "org.kde.plasma-fallback-session-restore.desktop",
                  "gnome-keyring-secrets.desktop", "gnome-keyring-pkcs11.desktop", "xdg-user-dirs.desktop"}
CORE_UNITS = ("pipewire", "wireplumber", "gnome-keyring", "p11-kit", "xdg-user-dirs", "dbus")

TYPES = [
    ("Images", "jpg jpeg png gif webp svg bmp tif tiff heic heif avif ico psd xcf raw cr2 nef"),
    ("PDFs", "pdf"),
    ("Documents", "doc docx odt rtf txt md xls xlsx ods csv ppt pptx odp epub pages numbers key"),
    ("Archives", "zip tar gz tgz xz bz2 7z rar zst lz4 tbz2 txz"),
    ("Installers", "appimage deb rpm exe msi dmg iso flatpakref run apk snap"),
    ("Audio", "mp3 wav flac ogg m4a aac opus wma aiff"),
    ("Video", "mp4 mkv webm mov avi m4v wmv flv mpg mpeg"),
    ("Code", "py js mjs ts jsx tsx json html htm css scss php sql xml yml yaml sh toml vue astro svelte ini conf"),
]
EXT = {e: t for t, exts in TYPES for e in exts.split()}
TYPE_NAMES = [t for t, _ in TYPES] + ["Other"]
PARTIAL = (".part", ".crdownload", ".tmp", ".download", ".partial", ".opdownload")


def human(n):
    n = float(n or 0)
    for u in ("B", "K", "M", "G", "T"):
        if abs(n) < 1024 or u == "T":
            return f"{n:.0f}{u}" if u in ("B", "K") else f"{n:.1f}{u}"
        n /= 1024


def run(*cmd, timeout=60):
    """(returncode, stdout, stderr); (-1, '', err) when it can't run."""
    try:
        if cmd and cmd[0] in ("du", "find", "checkupdates", "yay", "flatpak", "pacman") and shutil.which("ionice"):
            cmd = ("ionice", "-c3", "nice", "-n19") + tuple(cmd)        # disk-heavy helpers only get idle time
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
        return p.returncode, p.stdout, p.stderr
    except Exception as e:
        return -1, "", str(e)


def du(path):
    """Disk usage in bytes (C `du`, doesn't hold the GIL; unreadable sub-dirs are skipped)."""
    if not os.path.exists(path):
        return 0
    _, out, _ = run("du", "-sxk", path, timeout=120)
    try:
        return int(out.split()[0]) * 1024
    except Exception:
        return 0


def tilde(p):
    return "~" + p[len(HOME):] if p == HOME or p.startswith(HOME + "/") else p


def ftype(name):
    low = name.lower()
    if low.endswith((".pkg.tar.zst", ".pkg.tar.xz")):
        return "Installers"
    return EXT.get(low.rsplit(".", 1)[-1], "Other") if "." in low else "Other"


def nice_thread():
    """Make this worker thread as polite as possible: lowest CPU priority and idle-only disk I/O."""
    tid = threading.get_native_id()
    try:
        os.setpriority(os.PRIO_PROCESS, tid, 19)
    except Exception:
        pass
    try:                                                    # ioprio_set(IOPRIO_WHO_PROCESS, tid, IOPRIO_CLASS_IDLE)
        import ctypes
        ctypes.CDLL(None, use_errno=True).syscall(251, 1, tid, 3 << 13)
    except Exception:
        pass


class Throttle:
    """Duty-cycle a long scan so it never hogs a core: work `busy` s, then rest `rest` s."""
    def __init__(self, busy=0.012, rest=0.030):
        self.busy, self.rest, self.t = busy, rest, time.monotonic()

    def __call__(self):
        if time.monotonic() - self.t > self.busy:
            time.sleep(self.rest)
            self.t = time.monotonic()


def read_desktop(path):
    """[Desktop Entry] keys of a .desktop file."""
    d, sec = {}, ""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.strip()
                if line.startswith("["):
                    sec = line
                elif sec == "[Desktop Entry]" and "=" in line and not line.startswith("#"):
                    k, v = line.split("=", 1)
                    d.setdefault(k.strip(), v.strip())
    except OSError:
        pass
    return d


def set_desktop_key(text, key, value):
    """Set (or with value None remove) a key inside [Desktop Entry]."""
    lines, out, sec, done = text.splitlines(), [], "", False
    for line in lines:
        s = line.strip()
        if s.startswith("["):
            if sec == "[Desktop Entry]" and not done and value is not None:
                out.append(f"{key}={value}"); done = True
            sec = s
        elif sec == "[Desktop Entry]" and re.match(rf"^{re.escape(key)}\s*=", s):
            if value is not None and not done:
                out.append(f"{key}={value}"); done = True
            continue
        out.append(line)
    if not done and value is not None:
        if "[Desktop Entry]" not in text:
            out.insert(0, "[Desktop Entry]")
        if sec == "[Desktop Entry]" or "[Desktop Entry]" not in text:
            out.append(f"{key}={value}")
        else:                                                   # entry section not last: insert after its header
            i = next(i for i, l in enumerate(out) if l.strip() == "[Desktop Entry]")
            out.insert(i + 1, f"{key}={value}")
    return "\n".join(out) + "\n"


def write_atomic(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


class SysCare(QObject):
    changed = Signal()
    toast = Signal(str)
    updatesReady = Signal(str)        # {checked, checking, repo, aur, flatpak, total, news}
    updateCountChanged = Signal()     # for a tab badge: care.updateCount
    cleanupReady = Signal(str)        # {items, total, scanning}
    mountsReady = Signal(str)         # [{mount, dev, fs, used, total, pct, covers}]
    scanProgress = Signal(str)        # {done, of, dirs, bytes, cur}
    scanReady = Signal(str)           # {ts, root, total, bigFiles}
    downloadsReady = Signal(str)      # tidy analysis
    downloadsPlan = Signal(str)       # {kind: sort|old, items:[...], size}
    startupReady = Signal(str)        # {autostart, units, boot, blame}
    tabRequested = Signal(str)        # launcher → SystemView sub-tab
    pendingTabChanged = Signal()

    def __init__(self, x):
        super().__init__()
        self.x = x                  # Extras: x.sys (System), x.ai (LocalAI), x.cfg (config dict), x.brain, x.ctx (all backends)
        self._lock = threading.Lock()
        self._busy = set()
        self._state = self._load(STATE, {})
        self._upd = self._state.get("updates") or {}
        self._count = int(self._upd.get("total") or 0)
        self._pending = ""
        self._cleanup = None
        self._tree, self._scan_meta = {}, {}
        self._scan_cancel = False
        self._dl = None
        self._plan = {"kind": "", "items": []}
        self._startup = None
        self._timer = QTimer(self)                              # every hour: re-check only when the last check is > 6 h old
        self._timer.setInterval(60 * 60 * 1000)                 # (config bg_updates=false turns background checks off)
        self._timer.timeout.connect(self._auto_check)
        self._timer.start()
        QTimer.singleShot(20 * 60 * 1000, self._auto_check)     # never right at login: give the desktop 20 min first

    def _auto_check(self):
        if self.x.cfg.get("bg_updates", True):
            self.checkUpdates(False)

    # ── plumbing ──────────────────────────────────────────────────────────
    @staticmethod
    def _load(path, default):
        try:
            with open(path) as f:
                return json.load(f)
        except Exception:
            return default

    def _save_state(self):
        with self._lock:
            try:
                write_atomic(STATE, json.dumps(self._state, indent=1))
            except Exception:
                pass

    def _bg(self, name, fn):
        """Run fn in a daemon thread unless a job with that name is already running."""
        with self._lock:
            if name in self._busy:
                return False
            self._busy.add(name)

        def go():
            nice_thread()
            try:
                fn()
            except Exception as e:
                import traceback, sys
                traceback.print_exc(file=sys.stderr)
                self.toast.emit(f"! {name}: {e}")
            finally:
                with self._lock:
                    self._busy.discard(name)
        threading.Thread(target=go, daemon=True).start()
        return True

    def _term(self, cmd, title="COBRA · system care", then=None):
        """Open kitty showing and running `cmd` (the user approves sudo himself). `then` runs after it closes."""
        script = (f"printf '\\033[1;36m$ %s\\033[0m\\n\\n' {shlex.quote(cmd)}; {cmd}; echo; "
                  f"read -rp 'done — press enter to close ' _")
        try:
            if shutil.which("kitty"):
                p = subprocess.Popen(["kitty", "--title", title, "bash", "-lc", script], stdin=subprocess.DEVNULL,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True, cwd=HOME)
            else:
                self.x.sys.terminal(cmd)
                return True
        except Exception as e:
            self.toast.emit(f"! couldn't open a terminal: {e}")
            return False
        if then:
            threading.Thread(target=lambda: (p.wait(), then()), daemon=True).start()
        return True

    # ── launcher → SystemView sub-tab ─────────────────────────────────────
    def _get_pending(self):
        return self._pending

    pendingTab = Property(str, _get_pending, notify=pendingTabChanged)

    @Slot(str)
    def requestTab(self, name):
        self._pending = name
        self.pendingTabChanged.emit()
        self.tabRequested.emit(name)

    @Slot()
    def clearPendingTab(self):
        if self._pending:
            self._pending = ""
            self.pendingTabChanged.emit()

    # ══════════════════════════════════════════════════════════════════════
    #  updates
    # ══════════════════════════════════════════════════════════════════════
    def _get_count(self):
        return self._count

    updateCount = Property(int, _get_count, notify=updateCountChanged)

    @staticmethod
    def _parse_arrow(out):
        rows = []
        for line in out.splitlines():
            m = re.match(r"^(\S+)\s+(\S+)\s+->\s+(\S+)", line.strip())
            if m:
                rows.append({"name": m.group(1), "old": m.group(2), "new": m.group(3), "ignored": "[ignored]" in line.lower()})
        return rows

    def _check_repo(self):
        if not shutil.which("checkupdates"):
            return {"ok": False, "list": [], "hint": "sudo pacman -S pacman-contrib", "err": "checkupdates missing"}
        rc, out, err = run("checkupdates", "--nocolor", timeout=180)
        if rc not in (0, 2):                                   # 2 = no updates
            return {"ok": False, "list": [], "err": (err.strip().splitlines() or ["check failed"])[-1][:140]}
        return {"ok": True, "list": self._parse_arrow(out)}

    def _check_aur(self):
        helper = "yay" if shutil.which("yay") else "paru" if shutil.which("paru") else ""
        if not helper:
            return {"ok": False, "list": [], "hint": "install yay for AUR updates"}
        rc, out, err = run(helper, "-Qua", "--color", "never", timeout=120)
        rows = self._parse_arrow(out)
        if not rows and rc not in (0, 1) and err.strip():
            return {"ok": False, "list": [], "err": err.strip().splitlines()[-1][:140]}
        return {"ok": True, "list": rows, "helper": helper}

    def _check_flatpak(self):
        if not shutil.which("flatpak"):
            return {"ok": False, "list": [], "missing": True}
        _, cur, _ = run("flatpak", "list", "--columns=application,version", timeout=60)
        have = {}
        for line in cur.splitlines():
            p = line.split("\t")
            if p and p[0]:
                have[p[0]] = p[1] if len(p) > 1 else ""
        rc, out, err = run("flatpak", "remote-ls", "--updates", "--columns=application,version,name", timeout=120)
        if rc != 0:
            return {"ok": False, "list": [], "err": (err.strip().splitlines() or ["check failed"])[-1][:140]}
        rows = []
        for line in out.splitlines():
            p = line.split("\t") + ["", ""]
            if p[0]:
                rows.append({"name": p[2] or p[0], "id": p[0], "old": have.get(p[0], "") or "", "new": p[1] or "update", "ignored": False})
        return {"ok": True, "list": rows}

    def _emit_updates(self):
        d = dict(self._upd)
        d["checking"] = "updates" in self._busy
        d["news"] = (self._state.get("news") or {}).get("items", [])
        self.updatesReady.emit(json.dumps(d))

    @Slot(result=str)
    def updates(self):
        d = dict(self._upd)
        d["checking"] = "updates" in self._busy
        d["news"] = (self._state.get("news") or {}).get("items", [])
        return json.dumps(d)

    @Slot(bool)
    def checkUpdates(self, force=False):
        """Background check (repo + AUR + flatpak). force=False skips when the last check is < 6 h old (UPDATE_EVERY)."""
        if not force and time.time() - float(self._upd.get("checked") or 0) < UPDATE_EVERY - 60:
            self._emit_updates()
            self._news(False)
            return

        def go():
            res = {}
            ths = [threading.Thread(target=lambda k=k, f=f: res.__setitem__(k, f()), daemon=True)
                   for k, f in (("repo", self._check_repo), ("aur", self._check_aur), ("flatpak", self._check_flatpak))]
            for t in ths:
                t.start()
            for t in ths:
                t.join()
            total = sum(len([r for r in res[k]["list"] if not r.get("ignored")]) for k in ("repo", "aur", "flatpak"))
            self._upd = {"checked": time.time(), "total": total, **res}
            self._state["updates"] = self._upd
            self._save_state()
            if total != self._count:
                self._count = total
                self.updateCountChanged.emit()
            self._emit_updates()
            self._news(False)
        if self._bg("updates", go):
            self._emit_updates()                                # shows "checking…"

    def _news(self, force):
        n = self._state.get("news") or {}
        if not force and time.time() - float(n.get("ts") or 0) < DAY:
            return

        def go():
            import urllib.request
            req = urllib.request.Request(NEWS_URL, headers={"User-Agent": "COBRA-Command/1.0"})
            with urllib.request.urlopen(req, timeout=15) as r:
                root = ET.fromstring(r.read())
            items = []
            for it in root.iter("item"):
                items.append({"title": (it.findtext("title") or "").strip(), "link": (it.findtext("link") or "").strip(),
                              "date": (it.findtext("pubDate") or "").strip()[5:16]})
                if len(items) >= 3:
                    break
            self._state["news"] = {"ts": time.time(), "items": items}
            self._save_state()
            self._emit_updates()

        def safe():
            try:
                go()
            except Exception:
                pass                                            # offline: keep yesterday's headlines
        self._bg("news", safe)

    @Slot()
    def refreshNews(self):
        self._news(True)

    @Slot()
    def updateAll(self):
        parts = ["sudo pacman -Syu"]
        helper = (self._upd.get("aur") or {}).get("helper") or ("yay" if shutil.which("yay") else "")
        if helper:
            parts.append(f"{helper} -Sua")
        if shutil.which("flatpak"):
            parts.append("flatpak update")
        if self._term(" && ".join(parts), "COBRA · system update", then=lambda: self.checkUpdates(True)):
            self.toast.emit("update opened in kitty — type your password there")

    # ══════════════════════════════════════════════════════════════════════
    #  cleanup
    # ══════════════════════════════════════════════════════════════════════
    def _backups_old(self):
        root = os.path.join(AI_DIR, "backups")
        old, cut = [], time.time() - 30 * DAY
        try:
            for e in os.scandir(root):
                if e.is_dir(follow_symlinks=False) and e.stat(follow_symlinks=False).st_mtime < cut:
                    old.append(e.path)
        except OSError:
            pass
        return old

    def _cleanup_scan(self):
        items = []
        pc = "/var/cache/pacman/pkg"
        pc_size = du(pc)
        try:
            partial = [e.name for e in os.scandir(pc) if e.name.startswith("download-") and e.is_dir(follow_symlinks=False)]
        except OSError:
            partial = []
        extra = f" && sudo rm -rf {pc}/download-*" if partial else ""
        if shutil.which("paccache"):
            _, o1, _ = run("paccache", "-dk2", timeout=60)
            _, o2, _ = run("paccache", "-duk0", timeout=60)
            gain, n = 0, 0
            for o in (o1, o2):
                m = re.search(r"(\d+) candidates \(disk space saved: ([\d.]+) (\w+)\)", o)
                if m:
                    n += int(m.group(1))
                    gain += float(m.group(2)) * {"B": 1, "KiB": 1024, "MiB": MB, "GiB": MB * 1024, "TiB": MB * MB}.get(m.group(3), 1)
            items.append({"id": "pacman", "title": "Pacman package cache", "size": gain, "glyph": 0xF03D7,
                          "desc": f"old package versions — keeps the last 2 of each ({n} files of {human(pc_size)} cache)"
                                  + (f" · {len(partial)} broken downloads" if partial else ""),
                          "act": "clean", "kind": "term", "cmd": f"sudo paccache -rk2 && sudo paccache -ruk0{extra}"})
        else:
            items.append({"id": "pacman", "title": "Pacman package cache", "size": pc_size, "glyph": 0xF03D7,
                          "desc": "downloaded packages · paccache -rk2 needs pacman-contrib", "hint": "sudo pacman -S pacman-contrib",
                          "act": "pacman -Sc", "kind": "term", "cmd": f"sudo pacman -Sc{extra}"})
        for helper in ("yay", "paru"):
            p = os.path.join(HOME, ".cache", helper)
            if os.path.isdir(p):
                has = shutil.which(helper)
                items.append({"id": helper, "title": f"{helper} build cache", "size": du(p), "glyph": 0xF0AB7,
                              "desc": f"AUR sources & builds in ~/.cache/{helper} — safe to clear, rebuilt when needed",
                              "act": "clean" if has else "open", "kind": "term" if has else "open",
                              "cmd": f"{helper} -Sc --aur" if has else "", "path": p})
        uvc = os.path.join(HOME, ".cache/uv")
        if os.path.isdir(uvc) and shutil.which("uv"):
            items.append({"id": "uv", "title": "uv Python cache", "size": du(uvc), "glyph": 0xF0320, "overlap": True,
                          "desc": "downloaded Python wheels — prune drops the ones no venv uses anymore",
                          "act": "prune", "kind": "term", "cmd": "uv cache prune"})
        _, out, _ = run("pacman", "-Qtdq", timeout=20)
        orph = out.split()
        osize = 0
        if orph:
            _, info, _ = run("pacman", "-Qi", *orph, timeout=30)
            for m in re.finditer(r"Installed Size\s*:\s*([\d.]+)\s*(\w+)", info):
                osize += float(m.group(1)) * {"B": 1, "KiB": 1024, "MiB": MB, "GiB": MB * 1024}.get(m.group(2), 1)
        items.append({"id": "orphans", "title": "Orphan packages", "size": osize, "glyph": 0xF03D6,
                      "desc": (f"{len(orph)} packages nothing needs anymore: " + ", ".join(orph[:6]) + (" …" if len(orph) > 6 else ""))
                      if orph else "no orphans — nothing installed without a reason",
                      "act": "remove" if orph else "", "kind": "term", "cmd": "sudo pacman -Rns $(pacman -Qtdq)", "list": orph})
        cache = os.path.join(HOME, ".cache")
        _, out, _ = run("du", "-xk", "-d1", cache, timeout=180)
        subs, ctotal = [], 0
        for line in out.splitlines():
            p = line.split("\t", 1)
            if len(p) == 2 and p[0].isdigit():
                if p[1].rstrip("/") == cache:
                    ctotal = int(p[0]) * 1024
                else:
                    subs.append({"name": os.path.basename(p[1]), "size": int(p[0]) * 1024, "path": p[1]})
        subs.sort(key=lambda s: -s["size"])
        items.append({"id": "cache", "title": "~/.cache (all apps)", "size": ctotal, "glyph": 0xF0249, "overlap": True,
                      "desc": "app caches — " + " · ".join(f"{s['name']} {human(s['size'])}" for s in subs[:5]),
                      "act": "open", "kind": "open", "path": cache,
                      "subs": [{"name": s["name"], "sizeH": human(s["size"]), "path": s["path"]} for s in subs[:8]]})
        tr = os.path.join(HOME, ".local/share/Trash")
        tsize = du(os.path.join(tr, "files"))
        items.append({"id": "trash", "title": "Trash", "size": tsize, "glyph": 0xF0A7A,
                      "desc": "files you deleted — gone for good once emptied", "act": "empty" if tsize else "",
                      "kind": "run", "confirm": True})
        _, out, _ = run("journalctl", "--disk-usage", timeout=20)
        m = re.search(r"take up ([\d.]+)([KMGT]?)", out)
        jsize = float(m.group(1)) * {"": 1, "K": 1024, "M": MB, "G": MB * 1024, "T": MB * MB}[m.group(2)] if m else 0
        items.append({"id": "journal", "title": "System journal", "size": max(0, jsize - 200 * MB), "glyph": 0xF0219,
                      "desc": f"system logs ({human(jsize)}) — vacuum keeps the newest 200 MB", "act": "vacuum" if jsize > 220 * MB else "",
                      "kind": "term", "cmd": "sudo journalctl --vacuum-size=200M"})
        old = self._backups_old()
        bsize = sum(du(p) for p in old)
        items.append({"id": "backups", "title": "Old COBRA AI backups", "size": bsize, "glyph": 0xF0BE1,
                      "desc": f"{len(old)} backup sets older than 30 days in cobra-ai/backups" if old else "no backups older than 30 days",
                      "act": "delete" if old else "", "kind": "run", "confirm": True})
        th = os.path.join(HOME, ".cache/thumbnails")
        items.append({"id": "thumbs", "title": "Thumbnail cache", "size": du(th), "glyph": 0xF02E9, "overlap": True,
                      "desc": "file-manager previews — regenerated when needed", "act": "clear" if os.path.isdir(th) else "",
                      "kind": "run", "confirm": True})
        for it in items:
            it["sizeH"] = human(it["size"])
        total = sum(it["size"] for it in items if not it.get("overlap") and it.get("act") not in ("", "open"))
        self._cleanup = {"items": items, "total": total, "totalH": human(total), "ts": time.time()}
        self.cleanupReady.emit(json.dumps({**self._cleanup, "scanning": False}))

    @Slot(bool)
    def cleanupAsync(self, force=False):
        if self._cleanup and not force and time.time() - self._cleanup["ts"] < 600:
            self.cleanupReady.emit(json.dumps({**self._cleanup, "scanning": False}))
            return
        if self._bg("cleanup", self._cleanup_scan) and self._cleanup:
            self.cleanupReady.emit(json.dumps({**self._cleanup, "scanning": True}))

    @Slot(result=str)
    def cleanupCached(self):
        return json.dumps(self._cleanup or {})

    @Slot(str)
    def cleanAction(self, ident):
        it = next((i for i in (self._cleanup or {}).get("items", []) if i["id"] == ident), None)
        if not it:
            return
        rescan = lambda: self.cleanupAsync(True)
        if it["kind"] == "term" and it.get("cmd"):
            if self._term(it["cmd"], "COBRA · " + it["title"], then=rescan):
                self.toast.emit("opened in kitty — check the command, then confirm there")
        elif it["kind"] == "open":
            self.x.sys.open(it.get("path", ""))
        elif ident == "trash":
            def go():
                rc, _, err = run("gio", "trash", "--empty", timeout=300)
                self.toast.emit("trash emptied" if rc == 0 else f"! {err.strip()[:80]}")
                self._cleanup_scan()
            self._bg("trash", go)
        elif ident == "backups":
            def go():
                old = self._backups_old()
                for p in old:
                    shutil.rmtree(p, ignore_errors=True)
                self.toast.emit(f"removed {len(old)} old backup sets")
                self._cleanup_scan()
            self._bg("backups", go)
        elif ident == "thumbs":
            def go():
                th = os.path.join(HOME, ".cache/thumbnails")
                for e in os.scandir(th):
                    shutil.rmtree(e.path, ignore_errors=True) if e.is_dir(follow_symlinks=False) else os.unlink(e.path)
                self.toast.emit("thumbnail cache cleared")
                self._cleanup_scan()
            self._bg("thumbs", go)

    @Slot(str)
    def openPath(self, path):
        self.x.sys.open(path)

    @Slot(str)
    def reveal(self, path):
        self.x.sys.reveal(path)

    # ══════════════════════════════════════════════════════════════════════
    #  storage
    # ══════════════════════════════════════════════════════════════════════
    @Slot()
    def mountsAsync(self):
        def go():
            seen = {}
            for p in psutil.disk_partitions(all=False):
                if p.fstype in ("squashfs", "iso9660", "overlay") or p.device.startswith("/dev/loop") or p.mountpoint.startswith(("/snap", "/var/lib/docker")):
                    continue
                seen.setdefault(p.device, []).append(p)
            out = []
            for dev, ps in seen.items():
                ps.sort(key=lambda p: len(p.mountpoint))
                try:
                    u = psutil.disk_usage(ps[0].mountpoint)
                except OSError:
                    continue
                out.append({"mount": ps[0].mountpoint, "dev": os.path.basename(dev), "fs": ps[0].fstype, "used": human(u.used),
                            "total": human(u.total), "free": human(u.free), "pct": round(u.percent, 1),
                            "covers": " · ".join(tilde(p.mountpoint) for p in ps[1:4]) + (" …" if len(ps) > 4 else "")})
            out.sort(key=lambda d: (d["mount"] != "/", d["mount"]))
            self.mountsReady.emit(json.dumps(out))
        self._bg("mounts", go)

    def _scan(self):
        root = HOME
        dev = os.stat(root).st_dev
        tree, big, inodes = {}, [], set()
        trash = os.path.join(HOME, ".local/share/Trash")
        prog = {"dirs": 0, "bytes": 0, "t": 0, "cur": "", "done": 0, "of": 1}

        def tick():
            now = time.monotonic()
            if now - prog["t"] > 0.3:
                prog["t"] = now
                self.scanProgress.emit(json.dumps({k: prog[k] for k in ("dirs", "done", "of", "cur")} | {"bytesH": human(prog["bytes"])}))

        slow = Throttle()

        def walk(path, depth):
            if self._scan_cancel:
                raise InterruptedError
            slow()
            total, kids, small, nsmall = 0, [], 0, 0
            try:
                it = os.scandir(path)
            except OSError:
                return 0
            with it:
                for e in it:
                    try:
                        if e.is_symlink():
                            continue
                        s = e.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    if stat.S_ISDIR(s.st_mode):
                        if s.st_dev != dev:
                            continue                            # other filesystem / btrfs subvolume
                        if depth == 0:
                            prog["cur"] = tilde(e.path)
                        sz = walk(e.path, depth + 1) + s.st_blocks * 512
                        if depth == 0:
                            prog["done"] += 1
                        kids.append([e.name, sz, 1])
                    elif stat.S_ISREG(s.st_mode):
                        if s.st_nlink > 1:
                            if s.st_ino in inodes:
                                continue
                            inodes.add(s.st_ino)
                        sz = s.st_blocks * 512
                        prog["bytes"] += sz
                        if sz >= 200 * MB and not path.startswith(trash):
                            big.append({"path": e.path, "name": e.name, "dir": tilde(path), "size": sz, "sizeH": human(sz),
                                        "mtime": int(s.st_mtime)})
                        if sz >= MB:
                            kids.append([e.name, sz, 0])
                        else:
                            small += sz; nsmall += 1
                    else:
                        continue
                    total += sz
            prog["dirs"] += 1
            tick()
            if total >= 16 * MB or depth == 0:
                kids.sort(key=lambda k: -k[1])
                keep, rest = kids[:40], kids[40:]
                restsz = sum(k[1] for k in rest) + small
                tree[path] = {"s": total, "c": keep, "rest": restsz, "nrest": len(rest) + nsmall}
            return total

        try:
            top = [e for e in os.scandir(root)]
            prog["of"] = max(1, sum(1 for e in top if e.is_dir(follow_symlinks=False)))
        except OSError:
            pass
        try:
            total = walk(root, 0)
        except InterruptedError:
            self.scanReady.emit(json.dumps({"cancelled": True}))
            return
        big.sort(key=lambda b: -b["size"])
        self._tree = tree
        self._scan_meta = {"ts": time.time(), "root": root, "total": total, "totalH": human(total), "bigFiles": big[:60]}
        try:
            write_atomic(SCAN_CACHE, json.dumps({"meta": self._scan_meta, "tree": tree}))
        except Exception:
            pass
        self.scanReady.emit(json.dumps(self._scan_meta))

    @Slot(bool)
    def scanAsync(self, force=False):
        """Biggest-folders scan of $HOME (cached 24 h, in memory and on disk)."""
        if not force and self._tree and time.time() - self._scan_meta.get("ts", 0) < SCAN_TTL:
            self.scanReady.emit(json.dumps(self._scan_meta)); return
        if not force and not self._tree:
            def load():
                d = self._load(SCAN_CACHE, {})
                if d.get("tree") and time.time() - d.get("meta", {}).get("ts", 0) < SCAN_TTL:
                    self._tree, self._scan_meta = d["tree"], d["meta"]
                    self.scanReady.emit(json.dumps(self._scan_meta))
                else:
                    self._scan_cancel = False
                    self._scan()
            self._bg("scan", load); return
        self._scan_cancel = False
        self._bg("scan", self._scan)

    @Slot()
    def cancelScan(self):
        self._scan_cancel = True

    @Slot(result=bool)
    def scanning(self):
        return "scan" in self._busy

    @Slot(str, result=str)
    def folder(self, path):
        """Children of a scanned folder (instant: from the in-memory tree)."""
        path = path or HOME
        n = self._tree.get(path)
        if not n:
            return json.dumps({"path": path, "label": tilde(path), "ok": False, "items": []})
        items = []
        for name, sz, isdir in n["c"]:
            p = os.path.join(path, name)
            items.append({"name": name, "path": p, "size": sz, "sizeH": human(sz), "dir": bool(isdir),
                          "drill": bool(isdir) and p in self._tree, "pct": sz / n["s"] if n["s"] else 0})
        if n.get("rest", 0) >= MB:
            items.append({"name": f"{n['nrest']} smaller items", "path": "", "size": n["rest"], "sizeH": human(n["rest"]),
                          "dir": False, "drill": False, "pct": n["rest"] / n["s"] if n["s"] else 0})
        parent = os.path.dirname(path) if path != HOME else ""
        return json.dumps({"path": path, "label": tilde(path), "ok": True, "size": n["s"], "sizeH": human(n["s"]),
                           "parent": parent, "items": items})

    @Slot(str)
    def trashFile(self, path):
        """Move one file to the trash (gio trash) — QML asks for the two-click confirm first."""
        if not path.startswith(HOME + "/") or not os.path.exists(path):
            self.toast.emit("! not found"); return

        def go():
            rc, _, err = run("gio", "trash", "--", path, timeout=120)
            if rc != 0:
                self.toast.emit(f"! {err.strip()[:90]}"); return
            self._scan_meta["bigFiles"] = [b for b in self._scan_meta.get("bigFiles", []) if b["path"] != path]
            self.toast.emit("moved to trash: " + os.path.basename(path))
            self.scanReady.emit(json.dumps(self._scan_meta))
            if path.startswith(DL + "/"):
                self._analyse_downloads()
        self._bg("trash1", go)

    # ── downloads tidy ────────────────────────────────────────────────────
    def _dl_top(self):
        out = []
        try:
            for e in os.scandir(DL):
                if e.name.startswith(".") or e.name.lower().endswith(PARTIAL) or not e.is_file(follow_symlinks=False):
                    continue
                s = e.stat(follow_symlinks=False)
                out.append((e, s))
        except OSError:
            pass
        return out

    @staticmethod
    def _hash(path, limit=None):
        h = hashlib.blake2b(digest_size=16)
        with open(path, "rb") as f:
            if limit:
                h.update(f.read(limit))
            else:
                for chunk in iter(lambda: f.read(1 << 20), b""):
                    h.update(chunk)
                    time.sleep(0.004)                       # ~250 MB/s cap: big duplicate checks stay in the background
        return h.hexdigest()

    def _analyse_downloads(self):
        if not os.path.isdir(DL):
            self.downloadsReady.emit(json.dumps({"ok": False})); return
        now = time.time()
        groups = {t: {"type": t, "count": 0, "size": 0} for t in TYPE_NAMES}
        old_n, old_sz = 0, 0
        for e, s in self._dl_top():
            g = groups[ftype(e.name)]
            g["count"] += 1; g["size"] += s.st_size
            if now - s.st_mtime > 30 * DAY:
                old_n += 1; old_sz += s.st_size
        # duplicates across the whole folder: same size → same first 64 KB → same full hash
        bysize = {}
        for dp, dns, fns in os.walk(DL):
            dns[:] = [d for d in dns if not d.startswith(".")]
            for fn in fns:
                if fn.startswith(".") or fn.lower().endswith(PARTIAL):
                    continue
                p = os.path.join(dp, fn)
                try:
                    st = os.lstat(p)
                except OSError:
                    continue
                if stat.S_ISREG(st.st_mode) and st.st_size >= 1024:
                    bysize.setdefault(st.st_size, []).append((p, st.st_mtime))
        dups = []
        for size, fs in bysize.items():
            if len(fs) < 2:
                continue
            byhead = {}
            for p, mt in fs:
                try:
                    byhead.setdefault(self._hash(p, 65536), []).append((p, mt))
                except OSError:
                    pass
            for same in byhead.values():
                if len(same) < 2:
                    continue
                byfull = {}
                for p, mt in same:
                    try:
                        byfull.setdefault(self._hash(p) if size > 65536 else "h", []).append((p, mt))
                    except OSError:
                        pass
                for g in byfull.values():
                    if len(g) > 1:
                        g.sort(key=lambda t: t[1])               # oldest first = the one to keep
                        dups.append({"size": size, "sizeH": human(size), "waste": size * (len(g) - 1), "wasteH": human(size * (len(g) - 1)),
                                     "keep": g[0][0], "keepName": os.path.relpath(g[0][0], DL),
                                     "extra": [{"path": p, "name": os.path.relpath(p, DL)} for p, _ in g[1:]]})
        dups.sort(key=lambda d: -d["waste"])
        undo = self._load(UNDO, [])
        olds = self._old_candidates()
        d = {"ok": True, "groups": [dict(g, sizeH=human(g["size"])) for g in groups.values() if g["count"]],
             "total": sum(g["count"] for g in groups.values()), "totalSizeH": human(sum(g["size"] for g in groups.values())),
             "old": old_n, "oldSizeH": human(old_sz), "dups": dups[:25], "dupWasteH": human(sum(x["waste"] for x in dups)),
             "dupCount": len(dups), "undo": len(undo), "undoCount": len(undo[-1]["moves"]) if undo else 0,
             "oldInstallers": len(olds), "oldInstallersH": human(sum(o["size"] for o in olds)),
             "folderSizeH": human(du(DL)), "ts": now}
        self._dl = d
        self.downloadsReady.emit(json.dumps(d))

    @Slot(bool)
    def downloadsAsync(self, force=False):
        if self._dl and not force and time.time() - self._dl["ts"] < 300:
            self.downloadsReady.emit(json.dumps(self._dl)); return
        self._bg("downloads", self._analyse_downloads)

    def _old_candidates(self):
        cut, out = time.time() - 30 * DAY, []
        dirs = [DL] + [os.path.join(DL, t) for t in ("Installers", "Archives")]
        for d in dirs:
            try:
                for e in os.scandir(d):
                    if e.name.startswith(".") or not e.is_file(follow_symlinks=False):
                        continue
                    s = e.stat(follow_symlinks=False)
                    if ftype(e.name) in ("Installers", "Archives") and s.st_mtime < cut:
                        out.append({"path": e.path, "name": os.path.relpath(e.path, DL), "type": ftype(e.name),
                                    "size": s.st_size, "sizeH": human(s.st_size), "age": int((time.time() - s.st_mtime) / DAY)})
            except OSError:
                pass
        out.sort(key=lambda o: -o["size"])
        return out

    @Slot(str)
    def planAsync(self, kind):
        """Preview first: kind 'sort' (move into Downloads/<Type>/) or 'old' (trash installers/archives > 30 days)."""
        def go():
            if kind == "sort":
                items, taken = [], set()
                for e, s in sorted(self._dl_top(), key=lambda t: t[0].name.lower()):
                    t = ftype(e.name)
                    dest_dir = os.path.join(DL, t)
                    base, ext = os.path.splitext(e.name)
                    dest, i = os.path.join(dest_dir, e.name), 1
                    while os.path.exists(dest) or dest in taken:
                        dest = os.path.join(dest_dir, f"{base} ({i}){ext}"); i += 1
                    taken.add(dest)
                    items.append({"path": e.path, "name": e.name, "to": t, "dest": dest, "size": s.st_size, "sizeH": human(s.st_size)})
            else:
                items = self._old_candidates()
            self._plan = {"kind": kind, "items": items}
            self.downloadsPlan.emit(json.dumps({"kind": kind, "items": items, "count": len(items),
                                                "sizeH": human(sum(i["size"] for i in items))}))
        self._bg("plan", go)

    @Slot()
    def cancelPlan(self):
        self._plan = {"kind": "", "items": []}
        self.downloadsPlan.emit(json.dumps({"kind": "", "items": [], "count": 0}))

    @Slot()
    def applyPlan(self):
        plan = self._plan
        self._plan = {"kind": "", "items": []}
        if not plan["items"]:
            return

        def go():
            if plan["kind"] == "sort":
                moves, made = [], []
                for it in plan["items"]:
                    src, dest = it["path"], it["dest"]
                    if not os.path.exists(src) or os.path.exists(dest):
                        continue
                    try:
                        if not os.path.isdir(os.path.dirname(dest)):
                            os.makedirs(os.path.dirname(dest)); made.append(os.path.dirname(dest))
                        shutil.move(src, dest)
                        moves.append([src, dest])
                    except OSError:
                        pass
                if moves:
                    log = self._load(UNDO, [])
                    log.append({"ts": time.time(), "moves": moves, "made": made})
                    with self._lock:
                        write_atomic(UNDO, json.dumps(log[-20:], indent=1))
                self.toast.emit(f"sorted {len(moves)} files into folders — undo is on the tidy panel")
            else:
                paths = [it["path"] for it in plan["items"] if os.path.exists(it["path"])]
                ok = 0
                for i in range(0, len(paths), 50):
                    rc, _, _ = run("gio", "trash", "--", *paths[i:i + 50], timeout=300)
                    ok += len(paths[i:i + 50]) if rc == 0 else 0
                self.toast.emit(f"moved {ok} old installers/archives to the trash")
            self.downloadsPlan.emit(json.dumps({"kind": "", "items": [], "count": 0}))
            self._analyse_downloads()
        self._bg("apply", go)

    @Slot()
    def undoSort(self):
        def go():
            log = self._load(UNDO, [])
            if not log:
                self.toast.emit("nothing to undo"); return
            last = log.pop()
            back = 0
            for src, dest in reversed(last["moves"]):
                if os.path.exists(dest) and not os.path.exists(src):
                    try:
                        shutil.move(dest, src); back += 1
                    except OSError:
                        pass
            for p in last.get("made", []):                      # drop folders the sort created, if empty again
                try:
                    os.rmdir(p)
                except OSError:
                    pass
            with self._lock:
                write_atomic(UNDO, json.dumps(log, indent=1))
            self.toast.emit(f"undo: {back} files moved back")
            self._analyse_downloads()
        self._bg("undo", go)

    # ══════════════════════════════════════════════════════════════════════
    #  startup
    # ══════════════════════════════════════════════════════════════════════
    def _autostart(self):
        udir, sdir = os.path.join(HOME, ".config/autostart"), "/etc/xdg/autostart"
        names = {}
        for d, src in ((sdir, "system"), (udir, "user")):
            try:
                for fn in os.listdir(d):
                    if fn.endswith(".desktop"):
                        names.setdefault(fn, set()).add(src)
            except OSError:
                pass
        out = []
        for fn, srcs in names.items():
            sysd = read_desktop(os.path.join(sdir, fn)) if "system" in srcs else {}
            usr = read_desktop(os.path.join(udir, fn)) if "user" in srcs else {}
            d = {**sysd, **usr}
            if sysd:
                only = [x for x in sysd.get("OnlyShowIn", "").split(";") if x]
                notin = [x for x in sysd.get("NotShowIn", "").split(";") if x]
                if (only and "KDE" not in only) or "KDE" in notin:
                    continue
            hidden = d.get("Hidden", "").lower() == "true" or d.get("X-GNOME-Autostart-enabled", "").lower() == "false"
            exe = d.get("Exec", "")
            out.append({"id": fn, "name": d.get("Name") or fn[:-8], "comment": d.get("Comment", "") or exe[:80],
                        "icon": d.get("Icon", "") or "application-x-executable", "enabled": not hidden,
                        "source": "user" if not sysd else ("override" if usr else "system"),
                        "protected": fn in PROTECTED, "core": fn in CORE_AUTOSTART})
        out.sort(key=lambda a: (a["core"], not a["enabled"], a["name"].lower()))
        return out

    def _units(self):
        _, out, _ = run("systemctl", "--user", "list-unit-files", "--state=enabled", "--no-legend", "--no-pager", timeout=10)
        enabled = [l.split()[0] for l in out.splitlines() if l.split()]
        known = self._state.get("units") or []
        allu = list(dict.fromkeys(enabled + [u for u in known if u not in enabled]))
        if set(allu) != set(known):
            self._state["units"] = allu
            self._save_state()
        desc = {}
        if allu:
            _, info, _ = run("systemctl", "--user", "show", "-p", "Id,Description,ActiveState,UnitFileState", "--no-pager", *allu, timeout=10)
            cur = {}
            for line in info.splitlines() + [""]:
                if not line.strip():
                    if cur.get("Id"):
                        desc[cur["Id"]] = cur
                    cur = {}
                elif "=" in line:
                    k, v = line.split("=", 1); cur[k] = v
        rows = []
        for u in allu:
            i = desc.get(u, {})
            st = i.get("UnitFileState", "enabled" if u in enabled else "disabled")
            if st not in ("enabled", "disabled"):
                continue                                        # static/masked/gone: nothing to toggle
            rows.append({"name": u, "desc": i.get("Description", ""), "enabled": st == "enabled", "active": i.get("ActiveState", ""),
                         "protected": u.startswith("hud-"), "core": u.startswith(CORE_UNITS)})
        rows.sort(key=lambda r: (r["core"], r["name"]))
        return rows

    def _startup_scan(self):
        _, boot, _ = run("systemd-analyze", timeout=15)
        first = boot.strip().splitlines()[0] if boot.strip() else ""
        total = re.search(r"=\s*([\d.]+min [\d.]+s|[\d.]+s)\s*$", first)
        parts = re.findall(r"([\d.]+(?:min [\d.]+)?s) \((\w+)\)", first)
        _, blame, _ = run("systemd-analyze", "--user", "blame", "--no-pager", timeout=15)
        rows = []
        for line in blame.splitlines()[:8]:
            m = re.match(r"^\s*(.+?)\s+(\S+\.\w+)\s*$", line)
            if m:
                rows.append({"t": m.group(1), "unit": m.group(2)})
        self._startup = {"autostart": self._autostart(), "units": self._units(), "boot": first, "total": total.group(1) if total else "",
                         "parts": [{"t": t, "what": w} for t, w in parts], "blame": rows}
        self.startupReady.emit(json.dumps(self._startup))

    @Slot()
    def startupAsync(self):
        self._bg("startup", self._startup_scan)

    @Slot(str, bool)
    def setAutostart(self, fn, enable):
        """KDE way: disabling copies the entry to ~/.config/autostart with Hidden=true; enabling removes that override."""
        fn = os.path.basename(fn)
        udir = os.path.join(HOME, ".config/autostart")
        upath, spath = os.path.join(udir, fn), os.path.join("/etc/xdg/autostart", fn)
        try:
            if enable:
                if os.path.exists(upath) and os.path.exists(spath):
                    os.unlink(upath)                            # drop the override → system entry runs again
                elif os.path.exists(upath):
                    with open(upath, encoding="utf-8", errors="replace") as f:
                        t = f.read()
                    t = set_desktop_key(set_desktop_key(t, "Hidden", None), "X-GNOME-Autostart-enabled", None)
                    write_atomic(upath, t)
            else:
                src = upath if os.path.exists(upath) else spath
                with open(src, encoding="utf-8", errors="replace") as f:
                    t = f.read()
                write_atomic(upath, set_desktop_key(t, "Hidden", "true"))
            self.toast.emit(("enabled " if enable else "disabled ") + fn[:-8] + " at login")
        except Exception as e:
            self.toast.emit(f"! {e}")
        self.startupAsync()

    @Slot(str, bool)
    def setUnit(self, unit, enable):
        if not re.fullmatch(r"[\w@.\-:]+", unit):
            return

        def go():
            rc, _, err = run("systemctl", "--user", "enable" if enable else "disable", unit, timeout=20)
            self.toast.emit((("enabled " if enable else "disabled ") + unit) if rc == 0 else f"! {err.strip()[:90]}")
            self._startup_scan()
        self._bg("unit", go)

    @Slot(result=str)
    def startupCached(self):
        return json.dumps(self._startup or {})
