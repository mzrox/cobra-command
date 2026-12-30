"""Automatic time tracking by active window/project + weekly report. (context property `tt`)

How it works (zero polling):
  • A tiny persistent KWin script (loaded once via org.kde.KWin /Scripting) listens to workspace.windowActivated and the
    active window's captionChanged (throttled to one message / 1.5 s, spinner/counter noise ignored) and calls
    callDBus(...) into a D-Bus object this module registers (org.cobra.Command /TimeTrack). So we only wake on a real change.
  • Idle: a raw Wayland client for ext-idle-notify-v1 (KWin) in a blocking daemon thread → "idled" after 5 min without
    input, "resumed" on input. Screen lock: org.freedesktop.ScreenSaver ActiveChanged signal (+ a GetActive check per minute).
  • Spans go to ~/.local/share/hud-pim/timetrack/<YYYY-MM-DD>.json (consecutive same activity merged, flushed every 60 s,
    120 days kept). Everything stays on this machine.
"""
import datetime, glob, hashlib, json, os, re, socket, struct, threading, time

from PySide6.QtCore import QObject, QTimer, Signal, Slot, ClassInfo, QCoreApplication, SLOT
from PySide6.QtDBus import QDBusConnection, QDBusMessage

from system import sh

HOME = os.path.expanduser("~")
DATA = os.path.join(HOME, ".local/share/hud-pim")
DIR = os.environ.get("HUD_TT_DIR") or os.path.join(DATA, "timetrack")          # env: dev/test data dir
CONF = os.path.join(DATA, "timetrack.json")
FOCUS = os.path.join(DATA, "focus.json")
REPORTS = os.path.join(HOME, "Documents", "COBRA Reports")
IDLE_MS = 5 * 60 * 1000
KEEP_DAYS = 120
CACHE = os.path.join(HOME, ".cache/hud-command")

# test instances (HUD_COMMAND_SOCK set) get their own D-Bus name + KWin script names so they never clash with the real one
_SOCK = os.environ.get("HUD_COMMAND_SOCK", "")
TAG = hashlib.md5(_SOCK.encode()).hexdigest()[:6] if _SOCK else ""
SERVICE = "org.cobra.Command" + (".t" + TAG if TAG else "")
SCRIPT = "cobra-timetrack" + ("-" + TAG if TAG else "")
WRITE = not TAG or bool(os.environ.get("HUD_TT_WRITE"))   # test instances only read the real day files

TERMINALS = {"kitty", "konsole", "org.kde.konsole", "alacritty", "foot", "wezterm", "org.wezfurlong.wezterm", "xterm",
             "com.mitchellh.ghostty", "ghostty", "yakuake", "org.kde.yakuake", "tilix", "gnome-terminal-server", "org.gnome.ptyxis"}
EDITORS = {"code", "code-oss", "vscodium", "codium", "cursor", "code-url-handler", "com.visualstudio.code", "windsurf"}
BROWSERS = ("chrome", "chromium", "brave", "firefox", "vivaldi", "opera", "edge", "zen", "librewolf", "falkon", "konqueror")
PLAYERS = ("mpv", "vlc", "celluloid", "haruna", "totem", "smplayer", "freetube")
GENERIC = {"platform", "backup", "backups", "testing", "tools", "local", "github", "projects", "project", "scripts", "script",
           "dotfiles", "notes", "documents", "downloads", "chatbot", "portal", "server", "client", "website", "frontend", "backend",
           "public", "source", "assets", "config", "settings", "master", "inventory", "market", "final"}


# ═════════════════════════════════════════════════════════════════════════
#  shared plumbing (also used by workspaces.py)
# ═════════════════════════════════════════════════════════════════════════
_svc_ok = None


def dbus_export(path, obj):
    """Register our session-bus name once and export obj's slots at path. Main thread, startup only."""
    global _svc_ok
    bus = QDBusConnection.sessionBus()
    if _svc_ok is None:
        _svc_ok = bus.isConnected() and bus.registerService(SERVICE)
    return bool(_svc_ok) and bus.registerObject(path, obj, QDBusConnection.ExportAllSlots)


def kwin_load(name, js):
    """Load + run a KWin script (replacing one of the same name). Blocking (busctl) — worker threads only."""
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, name + ".js")
    with open(path, "w") as f:
        f.write(js)
    kwin_unload(name)
    out = sh("busctl", "--user", "call", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "loadScript", "ss", path, name)
    m = re.search(r"(-?\d+)\s*$", out)
    if not m or int(m.group(1)) < 0:
        return False
    sh("busctl", "--user", "call", "org.kde.KWin", f"/Scripting/Script{m.group(1)}", "org.kde.kwin.Script", "run")
    if TAG:                                                # test instance: leave nothing behind in the cache
        try:
            os.remove(path)
        except OSError:
            pass
    return True


def kwin_unload(name):
    sh("busctl", "--user", "call", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", "s", name, timeout=2)


def kwin_loaded(name):
    return sh("busctl", "--user", "call", "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "isScriptLoaded", "s", name).endswith("true")


def fmt_dur(sec):
    m = int(sec) // 60
    return f"{m // 60}h {m % 60:02d}m" if m >= 60 else f"{m}m"


def _write_json(path, data, lock):
    with lock:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        tmp = f"{path}.{threading.get_ident()}.tmp"
        with open(tmp, "w") as f:
            json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
        os.replace(tmp, path)


def _read_json(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except Exception:
        return default


TRACK_JS = r"""// COBRA time tracking: tell COBRA which window is active (no polling).
const SVC = "%SVC%", PATH = "/TimeTrack", IFACE = "org.cobra.TimeTrack";
let cur = null, lastKey = "";
const tm = new QTimer(); tm.singleShot = true; tm.interval = 1500;
function norm(s) { return (s || "").replace(/\(\d+\)|\d+%|[⠀-⣿▀-▟■-◿✀-➿*·•●○◐◓◑◒✳✶✻✽⠿]/g, "").replace(/^[^A-Za-z0-9~\/]+/, "").trim(); }
function send() {
    const w = workspace.activeWindow;
    const o = w ? {c: w.resourceClass || "", n: w.resourceName || "", d: w.desktopFileName || "", t: w.caption || "", p: w.pid || 0} : {c: ""};
    const key = o.c + "\n" + norm(o.t);
    if (key === lastKey) return;
    lastKey = key;
    callDBus(SVC, PATH, IFACE, "win", JSON.stringify(o));
}
function onCaption() { if (!tm.active) tm.start(); }
tm.timeout.connect(send);
function watch(w) {
    if (cur) { try { cur.captionChanged.disconnect(onCaption); } catch (e) {} }
    cur = w;
    if (w) w.captionChanged.connect(onCaption);
}
workspace.windowActivated.connect(function (w) { watch(w); tm.stop(); send(); });
watch(workspace.activeWindow);
send();
"""


@ClassInfo({"D-Bus Interface": "org.cobra.TimeTrack"})
class _Bus(QObject):
    """What the KWin script (and the screensaver signal) call into. Runs on the UI thread; does almost nothing."""

    def __init__(self, tt):
        super().__init__()
        self.tt = tt

    @Slot(str)
    def win(self, j):
        self.tt._on_win(j)

    @Slot(bool)
    def locked(self, on):
        self.tt._on_lock(on)


class _IdleWatch(threading.Thread):
    """ext-idle-notify-v1 over the raw Wayland wire protocol: a blocking recv, so it costs nothing while waiting."""

    def __init__(self, ms, cb):
        super().__init__(daemon=True)
        self.ms, self.cb = ms, cb
        self.ok = None

    @staticmethod
    def _msg(obj, op, payload=b""):
        return struct.pack("<II", obj, ((8 + len(payload)) << 16) | op) + payload

    @staticmethod
    def _str(s):
        b = s.encode() + b"\0"
        return struct.pack("<I", len(b)) + b + b"\0" * (-len(b) % 4)

    def run(self):
        fails = 0
        while fails < 5:
            try:
                self._session()
            except Exception:
                pass
            self.ok = False if self.ok is None else self.ok
            fails += 1
            time.sleep(60)

    def _session(self):
        disp = os.environ.get("WAYLAND_DISPLAY", "wayland-0")
        path = disp if disp.startswith("/") else os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/run/user/%d" % os.getuid()), disp)
        sk = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sk.connect(path)
        buf = b""

        def events():
            nonlocal buf
            while True:
                while len(buf) >= 8:
                    obj, so = struct.unpack_from("<II", buf)
                    size = so >> 16
                    if size < 8 or len(buf) < size:
                        break
                    yield obj, so & 0xFFFF, buf[8:size]
                    buf = buf[size:]
                d = sk.recv(4096)
                if not d:
                    return
                buf += d

        sk.sendall(self._msg(1, 1, struct.pack("<I", 2)) + self._msg(1, 0, struct.pack("<I", 3)))   # get_registry, sync
        globs, ev = {}, events()
        for obj, op, p in ev:
            if obj == 2 and op == 0:
                n = struct.unpack_from("<I", p)[0]
                ln = struct.unpack_from("<I", p, 4)[0]
                iface = p[8:8 + ln - 1].decode(errors="replace")
                ver = struct.unpack_from("<I", p, 8 + ((ln + 3) & ~3))[0]
                globs.setdefault(iface, (n, ver))
            elif obj == 3:
                break
        if "ext_idle_notifier_v1" not in globs or "wl_seat" not in globs:
            self.ok = False
            sk.close()
            raise RuntimeError("no ext_idle_notifier_v1")
        (sn, _), (nn, nv) = globs["wl_seat"], globs["ext_idle_notifier_v1"]
        v = min(2, nv)
        out = self._msg(2, 0, struct.pack("<I", sn) + self._str("wl_seat") + struct.pack("<II", 1, 4))
        out += self._msg(2, 0, struct.pack("<I", nn) + self._str("ext_idle_notifier_v1") + struct.pack("<II", v, 5))
        out += self._msg(5, 2 if v >= 2 else 1, struct.pack("<III", 6, self.ms, 4))    # (input-)idle notification, seat
        sk.sendall(out)
        self.ok = True
        for obj, op, p in ev:
            if obj == 6:
                self.cb(op == 0)
            elif obj == 1 and op == 0:                     # protocol error
                break
        sk.close()


# ═════════════════════════════════════════════════════════════════════════
class TimeTrack(QObject):
    changed = Signal()
    toast = Signal(str)
    reportReady = Signal(str)
    _idleSig = Signal(bool)
    _notPlaying = Signal()

    def __init__(self, x):
        super().__init__()
        self.x = x                  # Extras: x.sys (System), x.ai (LocalAI), x.cfg (config dict), x.brain, x.ctx (all backends)
        self._lock = threading.Lock()
        self._flock = threading.Lock()
        self.conf = _read_json(CONF, {})
        self.conf.setdefault("enabled", True)
        self.conf.setdefault("rules", [])
        self.conf.setdefault("clients", {})
        self.day = time.strftime("%Y-%m-%d")
        self.segs = _read_json(self._path(self.day), {}).get("segs", [])
        self.cur = None             # {"a","k","app","s"} — the span being timed right now
        self.win = None             # last window info from KWin
        self.idle = False
        self.locked = False
        self.kwin = None            # True once the KWin script is loaded
        self.dirty = False
        self._days = {}             # past days: {date: {"total": s, "by": {name: [s, kind]}}}
        self._apps = {}
        self._proj = ([], {})
        self._projn = -1
        self._tcache = {}
        self._ticks = 0
        self._playing = False
        self._last_win_t = 0

        self._bus = _Bus(self)
        self.dbus = dbus_export("/TimeTrack", self._bus)
        QDBusConnection.sessionBus().connect("", "/ScreenSaver", "org.freedesktop.ScreenSaver", "ActiveChanged",
                                             self._bus, SLOT("locked(bool)"))
        self._idleSig.connect(self._on_idle)
        self._notPlaying.connect(self._stopped_playing)
        self._idle = _IdleWatch(IDLE_MS, lambda on: self._idleSig.emit(on))
        self._idle.start()

        self.timer = QTimer(self)
        self.timer.setInterval(60_000)
        self.timer.timeout.connect(self._flush)
        self.timer.start()
        app = QCoreApplication.instance()
        if app:
            app.aboutToQuit.connect(self._quit)
        threading.Thread(target=self._boot, daemon=True).start()

    # ── setup / teardown ───────────────────────────────────────────────────
    def _boot(self):
        self._load_days()
        if not TAG:                                        # leftovers from killed test instances: unload + forget them
            for f in glob.glob(os.path.join(CACHE, "cobra-timetrack-*.js")) + glob.glob(os.path.join(CACHE, "cobra-ws-*-*.js")):
                n = os.path.basename(f)[:-3]
                if kwin_loaded(n):
                    kwin_unload(n)
                try:
                    os.remove(f)
                except OSError:
                    pass
        if self.dbus and self.conf["enabled"]:
            self.kwin = kwin_load(SCRIPT, TRACK_JS.replace("%SVC%", SERVICE))
        cut = (datetime.date.today() - datetime.timedelta(days=KEEP_DAYS)).isoformat()
        for f in glob.glob(os.path.join(DIR, "*.json")):
            if os.path.basename(f)[:10] < cut:
                try:
                    os.remove(f)
                except OSError:
                    pass
        self.changed.emit()

    def _quit(self):
        self._cut(time.time())
        self._save(sync=True)
        kwin_unload(SCRIPT)

    def _path(self, day):
        return os.path.join(DIR, day + ".json")

    def _load_days(self):
        today = datetime.date.today()
        for i in range(1, 15):
            d = (today - datetime.timedelta(days=i)).isoformat()
            self._days[d] = self._agg(_read_json(self._path(d), {}).get("segs", []))

    @staticmethod
    def _agg(segs):
        by, tot = {}, 0
        for s in segs:
            dur = max(0, s["e"] - s["s"])
            tot += dur
            r = by.setdefault(s["a"], [0, s.get("k", "a")])
            r[0] += dur
        return {"total": tot, "by": by}

    # ── events ─────────────────────────────────────────────────────────────
    def _on_win(self, j):
        try:
            w = json.loads(j)
        except Exception:
            return
        self.win = w if w.get("c") or w.get("t") else None
        self._last_win_t = time.time()
        self._retime()

    def _on_lock(self, on):
        if bool(on) != self.locked:
            self.locked = bool(on)
            self._retime()

    @Slot(bool)
    def _on_idle(self, on):
        t = time.time()
        if on and self._is_watching():
            self._playing = True                           # watching a video in the active window: keep counting
            threading.Thread(target=self._check_playing, daemon=True).start()
            return
        self._playing = False
        self.idle = on
        self._retime(t - IDLE_MS / 1000 if on else t)

    def _is_watching(self):
        if not self.win:
            return False
        c = (self.win.get("c", "") + " " + self.win.get("d", "")).lower()
        return any(b in c for b in BROWSERS + PLAYERS)

    def _check_playing(self):
        try:
            st = json.loads(self.x.sys.media()).get("status")
        except Exception:
            st = ""
        if st != "Playing":
            self._notPlaying.emit()

    @Slot()
    def _stopped_playing(self):
        if self._playing:                                  # the video ended while nobody touched anything → idle now
            self._playing = False
            self.idle = True
            self._retime()

    def _tracking(self):
        return self.conf["enabled"] and not self.idle and not self.locked and self.win is not None

    def _retime(self, t=None):
        """The active window / idle / lock state changed: close the running span, open the next one."""
        t = t or time.time()
        new = self._classify(self.win) if self._tracking() else None
        c = self.cur
        if c and new and (c["a"], c["k"], c["app"]) == (new["a"], new["k"], new["app"]):
            return
        self._cut(t)
        self.cur = dict(new, s=t) if new else None
        self.changed.emit()

    def _cut(self, t):
        c = self.cur
        if not c:
            return
        t = max(t, c["s"])
        if t - c["s"] >= 1:
            self._add(int(c["s"]), int(t), c)
        c["s"] = t

    def _add(self, s, e, c):
        while True:                                        # split at midnight
            d0 = datetime.datetime.fromtimestamp(s)
            mid = int(datetime.datetime.combine(d0.date() + datetime.timedelta(days=1), datetime.time()).timestamp())
            part_e = min(e, mid)
            self._add_day(d0.date().isoformat(), s, part_e, c)
            if e <= mid:
                break
            s = mid

    def _add_day(self, day, s, e, c):
        if day > self.day:                                 # rollover: archive yesterday
            self._save()
            self._days[self.day] = self._agg(self.segs)
            self.day, self.segs = day, _read_json(self._path(day), {}).get("segs", [])
        if day < self.day:                                 # tail of a span that started before midnight
            segs = _read_json(self._path(day), {}).get("segs", [])
            self._merge(segs, s, e, c)
            if WRITE:
                _write_json(self._path(day), {"date": day, "segs": segs}, self._flock)
            self._days[day] = self._agg(segs)
            return
        self._merge(self.segs, s, e, c)
        self.dirty = True

    @staticmethod
    def _merge(segs, s, e, c):
        if segs:
            l = segs[-1]
            if l["a"] == c["a"] and l.get("app") == c["app"] and l.get("k") == c["k"] and 0 <= s - l["e"] <= 5:
                l["e"] = max(l["e"], e)
                return
        segs.append({"s": s, "e": e, "a": c["a"], "k": c["k"], "app": c["app"]})

    def _flush(self):
        self._ticks += 1
        if self.cur:
            self._cut(time.time())
        elif time.strftime("%Y-%m-%d") != self.day:
            self._roll()
        self._save()
        if self.dbus:                                      # lock state safety net (signal could be missed)
            msg = QDBusMessage.createMethodCall("org.freedesktop.ScreenSaver", "/ScreenSaver", "org.freedesktop.ScreenSaver", "GetActive")
            QDBusConnection.sessionBus().callWithCallback(msg, self._bus, SLOT("locked(bool)"), 2000)
        if self._playing and self._ticks % 2 == 0:
            threading.Thread(target=self._check_playing, daemon=True).start()
        if self._ticks % 10 == 0 and self.conf["enabled"] and self.dbus:
            threading.Thread(target=self._health, daemon=True).start()

    def _roll(self):
        self._save()
        self._days[self.day] = self._agg(self.segs)
        self.day = time.strftime("%Y-%m-%d")
        self.segs = _read_json(self._path(self.day), {}).get("segs", [])
        self.changed.emit()

    def _health(self):
        if not kwin_loaded(SCRIPT):                        # KWin restarted → load the script again
            self.kwin = kwin_load(SCRIPT, TRACK_JS.replace("%SVC%", SERVICE))

    def _save(self, sync=False):
        if not self.dirty or not WRITE:
            return
        self.dirty = False
        data = {"date": self.day, "segs": list(self.segs)}
        path = self._path(self.day)
        if sync:
            _write_json(path, data, self._flock)
        else:
            threading.Thread(target=_write_json, args=(path, data, self._flock), daemon=True).start()

    # ── classification ─────────────────────────────────────────────────────
    def _app_name(self, w):
        key = w.get("d") or w.get("c") or ""
        if key in self._apps:
            return self._apps[key]
        name = ""
        for d in (f"{HOME}/.local/share/applications", "/usr/share/applications", "/var/lib/flatpak/exports/share/applications",
                  f"{HOME}/.local/share/flatpak/exports/share/applications"):
            p = os.path.join(d, key + ".desktop")
            if key and os.path.isfile(p):
                try:
                    with open(p, errors="replace") as f:
                        for line in f:
                            if line.startswith("Name="):
                                name = line[5:].strip()
                                break
                except OSError:
                    pass
                break
        if not name and not (w.get("c") or w.get("n")) and w.get("p"):    # class-less window (e.g. a browser popup) → its process
            try:
                import psutil
                pn = psutil.Process(int(w["p"])).name().lower()
                name = next((b.title() for b in BROWSERS if b in pn), "") or pn.title()
            except Exception:
                pass
            key = f"pid:{w['p']}"
        if not name:
            c = w.get("c") or w.get("n") or "unknown"
            c = c.split(".")[-1] if c.count(".") >= 2 else c
            name = c.replace("-", " ").replace("_", " ").title()
        self._apps[key] = name
        return name

    def _projects(self):
        ps = list(getattr(self.x, "projects", []) or [])
        if len(ps) != self._projn:
            self._projn = len(ps)
            names = {}
            for p in ps:
                names.setdefault(os.path.basename(p).lower(), (os.path.basename(p), p))
            self._proj = (sorted(ps, key=len, reverse=True), names)
        return self._proj

    def _in_project(self, path):
        paths, _ = self._projects()
        path = path.rstrip("/")
        for p in paths:
            if path == p or path.startswith(p + "/"):
                return os.path.basename(p)
        return ""

    def _term_cwds(self, pid):
        hit = self._tcache.get(pid)
        if hit and time.time() - hit[0] < 30:
            return hit[1]
        cwds = []
        try:
            import psutil
            kids = sorted(psutil.Process(pid).children(), key=lambda k: k.create_time(), reverse=True)
            for k in kids[:8]:
                try:
                    cwds.append(k.cwd())
                except Exception:
                    pass
        except Exception:
            pass
        self._tcache[pid] = (time.time(), cwds)
        return cwds

    def _classify(self, w):
        cls = (w.get("c") or "").strip()
        title = (w.get("t") or "").strip()
        app = self._app_name(w)
        low, lcls = title.lower(), cls.lower()
        lapp = app.lower()
        for r in self.conf["rules"]:                       # 1. the user's own rules win
            m = r.get("m", "").strip().lower()
            if m and (m in low or m == lcls or m == lapp):
                return {"a": r["p"], "k": "p", "app": app}
        _, names = self._projects()
        if lcls in EDITORS or (w.get("d") or "").lower() in EDITORS:   # 2. VS Code: "file - folder - Visual Studio Code"
            parts = [p.strip() for p in re.split(r"\s[-—–]\s", title) if p.strip()]
            if parts and re.search(r"visual studio code|vscodium|code - oss|cursor|windsurf", parts[-1], re.I):
                parts = parts[:-1]
            for cand in reversed(parts[-2:]):
                cand = re.sub(r"\s*[\[(](ssh|wsl|dev container|workspace|codespaces)[^\])]*[\])]\s*", "", cand, flags=re.I).lstrip("●• ").strip()
                if cand.lower() in names:
                    return {"a": names[cand.lower()][0], "k": "p", "app": app}
            if len(parts) >= 2:                            # "file - folder": the folder is the project even if not a git repo
                cand = re.sub(r"\s*[\[(][^\])]*[\])]\s*$", "", parts[-1]).lstrip("●• ").strip()
                if cand and len(cand) < 60:
                    return {"a": cand, "k": "p", "app": app}
        if lcls in TERMINALS:                              # 3. terminals: a path in the title, else the shells' cwd
            for m in re.finditer(r"(~|/home/[^/\s]+)(/[^\s:;|'\"]*)?", title):
                path = os.path.expanduser(m.group(0)) if m.group(0).startswith("~") else m.group(0)
                pr = self._in_project(path)
                if pr:
                    return {"a": pr, "k": "p", "app": app}
            if w.get("p"):
                for cwd in self._term_cwds(int(w["p"])):
                    pr = self._in_project(cwd)
                    if pr:
                        return {"a": pr, "k": "p", "app": app}
        if title:                                          # 4. a (distinctive) project name anywhere in the title
            flat = re.sub(r"[^a-z0-9]", "", low)
            for key, (name, _p) in names.items():
                k = re.sub(r"[^a-z0-9]", "", key)
                if len(k) >= 5 and key not in GENERIC and k not in GENERIC and k in flat:
                    return {"a": name, "k": "p", "app": app}
        return {"a": app, "k": "a", "app": app}            # 5. just the app

    # ── data for the panel / launcher ──────────────────────────────────────
    def _today_segs(self):
        segs = list(self.segs)
        c = self.cur
        if c and time.time() - c["s"] >= 1:
            segs.append({"s": int(c["s"]), "e": int(time.time()), "a": c["a"], "k": c["k"], "app": c["app"]})
        return segs

    def _focus_days(self):
        f = self.x.ctx.get("pomo") if isinstance(getattr(self.x, "ctx", None), dict) else None
        days = getattr(f, "d", {}).get("days") if f is not None else None
        if days is None:
            days = _read_json(FOCUS, {}).get("days", {})
        return days or {}

    @Slot(result=str)
    def state(self):
        segs = self._today_segs()
        agg = self._agg(segs)
        apps = {}
        for s in segs:
            apps.setdefault(s["a"], {})
            apps[s["a"]][s.get("app", "")] = apps[s["a"]].get(s.get("app", ""), 0) + s["e"] - s["s"]
        clients = self.conf["clients"]
        top = sorted(agg["by"].items(), key=lambda kv: -kv[1][0])
        mx = top[0][1][0] if top else 1
        rows = [{"name": n, "kind": k, "sec": sec, "dur": fmt_dur(sec), "frac": sec / max(1, mx), "client": clients.get(n, "") if k == "p" else "",
                 "apps": " · ".join(a for a, _ in sorted(apps.get(n, {}).items(), key=lambda kv: -kv[1]) if a and a != n)[:60]}
                for n, (sec, k) in top[:12] if sec >= 60]
        today = datetime.date.today()
        fdays = self._focus_days()
        week, wk_tot, wk_focus, projs = [], 0, 0, {}
        for i in range(6, -1, -1):
            d = today - datetime.timedelta(days=i)
            iso = d.isoformat()
            a = agg if i == 0 else self._days.get(iso, {"total": 0, "by": {}})
            if d >= today - datetime.timedelta(days=today.weekday()):
                wk_tot += a["total"]
                wk_focus += (fdays.get(iso) or {}).get("min", 0)
            for n, (sec, k) in a["by"].items():
                if k == "p":
                    projs[n] = projs.get(n, 0) + sec
            week.append({"day": d.strftime("%a")[:2], "date": iso, "sec": a["total"], "dur": fmt_dur(a["total"]), "today": i == 0})
        wmax = max([w["sec"] for w in week] + [3600])
        for w in week:
            w["frac"] = w["sec"] / wmax
        c = self.cur
        status = ("off" if not self.conf["enabled"] else "locked" if self.locked else "idle" if self.idle
                  else "starting" if self.kwin is None and self.dbus else "nokwin" if not self.dbus or not self.kwin else "on")
        return json.dumps({
            "enabled": self.conf["enabled"], "status": status, "idleOk": self._idle.ok is not False,
            "cur": {"name": c["a"], "kind": c["k"], "app": c["app"], "since": int(c["s"] * 1000), "client": clients.get(c["a"], "")} if c else None,
            "today": agg["total"], "todayDur": fmt_dur(agg["total"]), "rows": rows, "week": week,
            "weekDur": fmt_dur(wk_tot), "focusToday": (fdays.get(today.isoformat()) or {}).get("min", 0), "focusWeek": wk_focus,
            "rules": [dict(r, i=i) for i, r in enumerate(self.conf["rules"])],
            "projects": [{"name": n, "client": clients.get(n, ""), "dur": fmt_dur(s)} for n, s in sorted(projs.items(), key=lambda kv: -kv[1])[:20]],
        })

    def summary(self):
        """For the launcher: (total seconds, [(name, kind, seconds, client)])."""
        agg = self._agg(self._today_segs())
        cl = self.conf["clients"]
        return agg["total"], [(n, k, s, cl.get(n, "") if k == "p" else "") for n, (s, k) in sorted(agg["by"].items(), key=lambda kv: -kv[1][0]) if s >= 60]

    # ── settings ───────────────────────────────────────────────────────────
    def _save_conf(self):
        threading.Thread(target=_write_json, args=(CONF, json.loads(json.dumps(self.conf)), self._lock), daemon=True).start()

    @Slot(bool)
    def setEnabled(self, on):
        self.conf["enabled"] = bool(on)
        self._save_conf()
        self._retime()
        if on and self.dbus and not self.kwin:
            def go():
                self.kwin = kwin_load(SCRIPT, TRACK_JS.replace("%SVC%", SERVICE))
                self.changed.emit()
            threading.Thread(target=go, daemon=True).start()
        self.toast.emit("◷  time tracking " + ("on" if on else "paused"))

    @Slot(str, str, str)
    def addRule(self, match, project, client):
        match, project, client = match.strip(), project.strip(), client.strip()
        if not match or not project:
            self.toast.emit("rule needs “title contains” and a project")
            return
        self.conf["rules"] = [r for r in self.conf["rules"] if r.get("m", "").lower() != match.lower()] + [{"m": match, "p": project}]
        if client:
            self.conf["clients"][project] = client
        self._save_conf()
        self._retime()
        self.changed.emit()
        self.toast.emit(f"rule: “{match}” → {project}")

    @Slot(int)
    def removeRule(self, i):
        if 0 <= i < len(self.conf["rules"]):
            self.conf["rules"].pop(i)
            self._save_conf()
            self._retime()
            self.changed.emit()

    @Slot(str, str)
    def setClient(self, project, client):
        project, client = project.strip(), client.strip()
        if not project or self.conf["clients"].get(project, "") == client:
            return
        if client:
            self.conf["clients"][project] = client
        else:
            self.conf["clients"].pop(project, None)
        self._save_conf()
        self.changed.emit()

    # ── weekly report ──────────────────────────────────────────────────────
    @Slot(int)
    def weeklyReport(self, offset):
        threading.Thread(target=self._report, args=(int(offset),), daemon=True).start()

    def _report(self, offset):
        try:
            path, summary = self.make_report(offset)
            self.x.sys.copy(summary)
            self.toast.emit(f"⧉  report saved to ~/Documents/COBRA Reports/{os.path.basename(path)} · summary copied")
            self.reportReady.emit(path)
        except Exception as e:
            self.toast.emit(f"report failed: {e}")

    def make_report(self, offset=0):
        """Write markdown + CSV for a Mon–Sun week (offset 0 = this week, -1 = last week). Returns (md path, summary text)."""
        today = datetime.date.today()
        mon = today - datetime.timedelta(days=today.weekday()) + datetime.timedelta(weeks=offset)
        days = [mon + datetime.timedelta(days=i) for i in range(7)]
        days = [d for d in days if d <= today]
        clients = dict(self.conf["clients"])
        proj, apps, perday = {}, {}, {}
        for d in days:
            iso = d.isoformat()
            segs = self._today_segs() if d == today else _read_json(self._path(iso), {}).get("segs", [])
            for s in segs:
                dur = max(0, s["e"] - s["s"])
                tgt = proj if s.get("k") == "p" else apps
                tgt[s["a"]] = tgt.get(s["a"], 0) + dur
                perday.setdefault(s["a"], {})[iso] = perday.setdefault(s["a"], {}).get(iso, 0) + dur
        h = lambda sec: round(sec / 3600, 2)
        total = sum(proj.values()) + sum(apps.values())
        wk = mon.isocalendar()
        label = f"{wk[0]}-W{wk[1]:02d}"
        span = f"{mon.strftime('%a %d %b')} – {(mon + datetime.timedelta(days=6)).strftime('%a %d %b %Y')}"
        byc = {}
        for p, sec in proj.items():
            byc.setdefault(clients.get(p, "") or "No client", []).append((p, sec))
        corder = sorted(byc.items(), key=lambda kv: (kv[0] == "No client", -sum(s for _, s in kv[1])))
        md = [f"# Time report {label}", "", f"{span}  ·  **{h(total)} h** tracked  ·  projects {h(sum(proj.values()))} h", ""]
        md += ["## By client / project", "", "| Client | Project | Hours |", "|---|---|---:|"]
        for cname, ps in corder:
            for p, sec in sorted(ps, key=lambda kv: -kv[1]):
                md.append(f"| {cname} | {p} | {h(sec):.2f} |")
            md.append(f"| **{cname}** | **total** | **{h(sum(s for _, s in ps)):.2f}** |")
        md += ["", "## Per day (hours)", "", "| Project | " + " | ".join(d.strftime("%a %d") for d in days) + " | Total |",
               "|---|" + "---:|" * (len(days) + 1)]
        for p, sec in sorted(proj.items(), key=lambda kv: -kv[1]):
            md.append(f"| {p} | " + " | ".join(f"{h(perday.get(p, {}).get(d.isoformat(), 0)):.2f}" for d in days) + f" | {h(sec):.2f} |")
        if apps:
            md += ["", "## Other apps (no project)", "", "| App | Hours |", "|---|---:|"]
            md += [f"| {a} | {h(s):.2f} |" for a, s in sorted(apps.items(), key=lambda kv: -kv[1]) if s >= 60]
        foc = sum((self._focus_days().get(d.isoformat()) or {}).get("min", 0) for d in days)
        md += ["", f"Focus timer: {foc} min.", "", f"_Generated by COBRA on {datetime.datetime.now().strftime('%Y-%m-%d %H:%M')} — tracked locally._", ""]
        os.makedirs(REPORTS, exist_ok=True)
        mdp = os.path.join(REPORTS, f"time-{label}.md")
        with open(mdp, "w") as f:
            f.write("\n".join(md))
        with open(os.path.join(REPORTS, f"time-{label}.csv"), "w") as f:
            f.write("client,project,kind," + ",".join(d.isoformat() for d in days) + ",total_hours\n")
            q = lambda s: '"' + str(s).replace('"', '""') + '"'
            for p, sec in sorted(proj.items(), key=lambda kv: -kv[1]):
                f.write(f"{q(clients.get(p, ''))},{q(p)},project," + ",".join(f"{h(perday.get(p, {}).get(d.isoformat(), 0)):.2f}" for d in days) + f",{h(sec):.2f}\n")
            for a, sec in sorted(apps.items(), key=lambda kv: -kv[1]):
                f.write(f",{q(a)},app," + ",".join(f"{h(perday.get(a, {}).get(d.isoformat(), 0)):.2f}" for d in days) + f",{h(sec):.2f}\n")
        lines = [f"Week {wk[1]} ({span}): {h(total)} h tracked"]
        for cname, ps in corder:
            ps = sorted(ps, key=lambda kv: -kv[1])
            lines.append(f"• {cname} — {h(sum(s for _, s in ps)):.1f} h (" + ", ".join(f"{p} {h(s):.1f}" for p, s in ps[:6]) + ")")
        if apps:
            lines.append(f"• Other apps — {h(sum(apps.values())):.1f} h")
        return mdp, "\n".join(lines)
