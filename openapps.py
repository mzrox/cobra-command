"""Open apps: see every open window by app, switch, close, and stick one on top of everything. (context property `openapps`, sidebar → Apps)

Windows   While the Apps page is on screen a small KWin script reports the windows and every change (signals, no polling); it is unloaded the
          moment the page hides, so this costs nothing in the background. Every action is a one-shot KWin script. No screen contents are read.
Stick     = keep above + on every desktop. A window that would cover the screen (maximised, full screen or very big) is made small in a corner
          first; unsticking puts it back the way it was (size, desktop). That memory lives in $XDG_RUNTIME_DIR, like the windows themselves.
Memory    private memory of the app and everything it started, read from /proc when the page opens and every 10 s while it is visible.
"""
import concurrent.futures, json, os, re, shlex, signal, threading, time

from PySide6.QtCore import ClassInfo, QCoreApplication, QObject, QTimer, Signal, Slot

from system import HOME, spawn
from timetrack import SERVICE, TAG, dbus_export, kwin_load, kwin_unload

WATCH = "cobra-apps" + ("-" + TAG if TAG else "")
ACT = WATCH + "-act"
WAS = os.environ.get("HUD_APPS_STATE") or os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "cobra-stuck" + ("-" + TAG if TAG else "") + ".json")
APPDIRS = [f"{HOME}/.local/share/applications", f"{HOME}/.local/share/flatpak/exports/share/applications", "/var/lib/flatpak/exports/share/applications",
           "/usr/local/share/applications", "/usr/share/applications"]
NEVER_KILL = {"plasmashell", "kwin_wayland", "kwin_x11", "systemd", "ksmserver", "startplasma-way"}
CORNERS = ("tl", "tr", "bl", "br")

WATCH_JS = r"""const SVC = "%SVC%";
function mine(w) { return w.resourceClass === "hud-command" || w.caption === "COBRA Command"; }
function send() {
    const st = workspace.stackingOrder, cd = workspace.currentDesktop, ds = workspace.desktops, out = [];
    for (const w of workspace.windowList()) {
        if (!w.normalWindow || w.skipTaskbar || mine(w)) continue;
        out.push({id: w.internalId.toString(), cls: w.resourceClass || "", df: w.desktopFileName || "", cap: w.caption || "", pid: w.pid || 0,
                  top: w.keepAbove, all: w.onAllDesktops, min: w.minimized, here: w.onAllDesktops || w.desktops.some(d => d.id === cd.id),
                  desk: w.desktops.map(d => d.id), dn: w.desktops.length ? ds.findIndex(d => d.id === w.desktops[0].id) + 1 : 0, z: st.indexOf(w)});
    }
    callDBus(SVC, "/Apps", "org.cobra.Apps", "windows", JSON.stringify({desks: ds.length, list: out}));
}
const now = new QTimer(); now.singleShot = true; now.interval = 50; now.timeout.connect(send);
const slow = new QTimer(); slow.singleShot = true; slow.interval = 1200; slow.timeout.connect(send);      // titles that keep changing
function soon() { now.start(); }
function later() { if (!slow.active) slow.start(); }
function watch(w) {
    if (!w || mine(w)) return;
    for (const s of ["minimizedChanged", "keepAboveChanged", "desktopsChanged"]) { try { w[s].connect(soon); } catch (e) {} }
    try { w.captionChanged.connect(later); } catch (e) {}
}
for (const w of workspace.windowList()) watch(w);
workspace.windowAdded.connect(function (w) { watch(w); soon(); });
workspace.windowRemoved.connect(soon);
workspace.currentDesktopChanged.connect(soon);
send();
"""

# every action gets pick(id) and this stick() / unstick() pair
ACT_JS = r"""function pick(id) { for (const w of workspace.windowList()) if (w.internalId.toString() === id) return w; return null; }
function fit(w, corner) {                                  // small, in a corner of the screen it is on
    const a = workspace.clientArea(KWin.MaximizeArea, w), m = 16, g = w.frameGeometry;
    if (w.fullScreen) w.fullScreen = false;
    w.setMaximize(false, false);
    let W = Math.round(Math.max(420, a.width * .34)), H = Math.round(Math.max(280, a.height * .40));
    if (g.width < a.width * .5 && g.height < a.height * .6) { W = g.width; H = g.height; }                  // already small: only move it
    W = Math.min(Math.max(W, w.minSize ? w.minSize.width : 0), a.width - 2 * m); H = Math.min(Math.max(H, w.minSize ? w.minSize.height : 0), a.height - 2 * m);
    w.frameGeometry = {x: corner[1] === "l" ? a.x + m : a.x + a.width - W - m, y: corner[0] === "t" ? a.y + m : a.y + a.height - H - m, width: W, height: H};
}
function stick(id, corner, all) {                        // corner '' = leave it where it is, unless it would cover the screen
    const w = pick(id); if (!w) return;
    const a = workspace.clientArea(KWin.MaximizeArea, w), g = w.frameGeometry, huge = w.fullScreen || w.maximizeMode === 3 || g.width * g.height > .6 * a.width * a.height;
    const to = corner || (huge ? "br" : "");
    callDBus("%SVC%", "/Apps", "org.cobra.Apps", "sticking", id, JSON.stringify({desk: w.desktops.map(d => d.id), max: w.maximizeMode || 0, full: w.fullScreen,
             x: g.x, y: g.y, w: g.width, h: g.height, moved: to !== "", shrunk: to !== corner, fresh: !w.keepAbove, all: all}));
    if (w.minimized) w.minimized = false;
    if (to) fit(w, to);
    w.keepAbove = true;
    if (w.onAllDesktops !== all) w.onAllDesktops = all;
    workspace.raiseWindow(w);
}
function unstick(id, was) {
    const w = pick(id); if (!w) return;
    w.keepAbove = false;
    if (w.onAllDesktops) { const ds = workspace.desktops.filter(d => was.desk && was.desk.indexOf(d.id) >= 0); w.desktops = ds.length ? ds : [workspace.currentDesktop]; }
    if (was.moved) {
        w.frameGeometry = {x: was.x, y: was.y, width: was.w, height: was.h};
        if (was.max) w.setMaximize((was.max & 1) !== 0, (was.max & 2) !== 0);
        if (was.full) w.fullScreen = true;
    }
}
"""


def desktop_entry(ident):
    """Desktop file id → {path, name, icon, new} ('new' = the command behind its "New window" action) or {}."""
    if not ident or "/" in ident:
        return {}
    for d in APPDIRS:
        for n in dict.fromkeys((ident, ident.lower())):
            p = os.path.join(d, n + ".desktop")
            if not os.path.isfile(p):
                continue
            sec, out, acts = "", {"path": p, "name": "", "icon": "", "new": ""}, {}
            with open(p, errors="ignore") as f:
                for ln in f:
                    ln = ln.strip()
                    if ln.startswith("["):
                        sec = ln.strip("[]")
                        continue
                    k, _, v = ln.partition("=")
                    if sec == "Desktop Entry" and k in ("Name", "Icon"):
                        out[k.lower()] = out[k.lower()] or v
                    elif sec.startswith("Desktop Action ") and k == "Exec":
                        acts[sec[15:].lower()] = v
            out["new"] = next((v for k, v in acts.items() if k in ("new-window", "newwindow", "new_window")), "")
            return out
    return {}


def human(b):
    return f"{b / 2 ** 30:.1f} GB" if b >= 2 ** 30 * .95 else f"{round(b / 2 ** 20)} MB" if b else ""


def memory(groups):
    """{key: [pid, …]} → {key: bytes}: private memory of those processes and all their children, each process counted once per group."""
    kids, mem = {}, {}
    for p in os.listdir("/proc"):
        if not p.isdigit():
            continue
        try:
            with open(f"/proc/{p}/status") as f:
                pp, b = 0, 0
                for ln in f:
                    if ln.startswith("PPid:"):
                        pp = int(ln[5:])
                    elif ln.startswith(("RssAnon:", "RssShmem:")):
                        b += int(ln.split()[1]) * 1024
                        if ln.startswith("RssShmem:"):
                            break
        except (OSError, ValueError, IndexError):
            continue
        mem[int(p)] = b
        kids.setdefault(pp, []).append(int(p))
    out = {}
    for k, pids in groups.items():
        seen, todo = set(), [p for p in pids if p in mem]
        while todo:
            p = todo.pop()
            if p not in seen:
                seen.add(p)
                todo += kids.get(p, [])
        out[k] = sum(mem[p] for p in seen)
    return out


@ClassInfo({"D-Bus Interface": "org.cobra.Apps"})
class _Bus(QObject):
    def __init__(self, o):
        super().__init__()
        self.o = o

    @Slot(str)
    def windows(self, j):
        self.o._got(j)

    @Slot(str, str)
    def sticking(self, wid, j):
        self.o._sticking(wid, json.loads(j))


class OpenApps(QObject):
    changed = Signal()
    toast = Signal(str)
    _ui = Signal(object)                     # worker → run this on the UI thread

    _SPIN = re.compile(r"[⠀-⣿✱-✿✢-✦◐-◓]\s*")      # spinners in terminal titles

    def __init__(self, x):
        super().__init__()
        self.x = x
        self._pool = concurrent.futures.ThreadPoolExecutor(max_workers=1, thread_name_prefix="openapps")      # KWin calls, strictly in order
        self._aux = concurrent.futures.ThreadPoolExecutor(max_workers=1, thread_name_prefix="openapps-mem")
        self._on, self._wins, self._apps, self._desks = False, None, [], 1
        self._order = []                     # app keys; fixed while the page is open so nothing jumps under the mouse
        self._mem, self._entries, self._json, self._closing = {}, {}, "", {}
        self._lock = threading.Lock()
        try:
            with open(WAS) as f:
                self._was = json.load(f)
        except (OSError, ValueError):
            self._was = {}
        self._ui.connect(lambda fn: fn())
        self._memt = QTimer(self)
        self._memt.setInterval(10000)
        self._memt.timeout.connect(self._measure)
        self._bus = _Bus(self)
        self.dbus = dbus_export("/Apps", self._bus)
        app = QCoreApplication.instance()
        if app is not None:
            app.aboutToQuit.connect(self._quit)

    # ── watching (only while the page is visible) ────────────────────────
    @Slot(bool)
    def watch(self, on):
        if on == self._on:
            return
        self._on = on
        if on:
            self._order = []
            self._memt.start()
            self._pool.submit(self._load)
        else:
            self._memt.stop()
            self._pool.submit(kwin_unload, WATCH)

    def _load(self):
        if self._on and not (self.dbus and kwin_load(WATCH, WATCH_JS.replace("%SVC%", SERVICE))) and self._wins is None:
            self._ui.emit(lambda: self._got('{"desks": 1, "list": [], "bad": true}'))

    def _quit(self):
        if self._on:
            kwin_unload(WATCH)

    def _entry(self, ident):
        if ident not in self._entries:
            self._entries[ident] = desktop_entry(ident)
        return self._entries[ident]

    def _got(self, j):
        try:
            d = json.loads(j)
        except ValueError:
            return
        first = self._wins is None or not self._order
        ws = d["list"]
        bypid = {w["pid"]: w for w in ws if w["df"] or w["cls"]}
        apps = {}
        for w in ws:
            o = w if w["df"] or w["cls"] else bypid.get(w["pid"], w)                # nameless helper windows (picture in picture) belong to their app
            e = self._entry(o["df"]) or self._entry(o["cls"])
            key = w["app"] = o["df"] or o["cls"] or f"pid{w['pid']}"
            a = apps.setdefault(key, {"key": key, "name": "", "icon": "", "wins": [], "new": False})
            a["name"] = e.get("name") or re.split(r"[.]", key)[-1].replace("-", " ").replace("_", " ").strip().title() or "App"
            a["icon"] = e.get("icon") or o["cls"] or "application-x-executable"
            a["new"] = bool(e.get("path"))
            a["wins"].append(w)
        for a in apps.values():
            a["wins"].sort(key=lambda w: -w["z"])
        if first:
            self._order = [a["key"] for a in sorted(apps.values(), key=lambda a: -max(w["z"] for w in a["wins"]))]
            self._worder = {w["id"]: i for a in apps.values() for i, w in enumerate(a["wins"])}
        else:
            self._order = [k for k in self._order if k in apps] + [k for k in apps if k not in self._order]
            for w in ws:
                self._worder.setdefault(w["id"], 1000 + len(self._worder))
            for a in apps.values():
                a["wins"].sort(key=lambda w: self._worder[w["id"]])
        self._wins, self._apps, self._desks, self._bad = {w["id"]: w for w in ws}, apps, d["desks"], bool(d.get("bad"))
        gone = [i for i in self._was if i not in self._wins or not self._wins[i]["top"]]      # closed, or unstuck by any means
        if gone and not self._bad:
            for i in gone:
                self._was.pop(i)
            self._remember()
        self._publish()
        if first:
            self._measure()

    def _title(self, cap, name):
        s = self._SPIN.sub("", cap).strip()
        s = re.sub(rf"\s+[-—–|·]\s+{re.escape(name)}$", "", s) if name else s
        return s or name

    def _publish(self):
        out = []
        for k in self._order:
            a = self._apps.get(k)
            if a:
                out.append({"key": k, "name": a["name"], "icon": a["icon"], "new": a["new"], "mem": human(self._mem.get(k, 0)),
                            "wins": [{"id": w["id"], "title": self._title(w["cap"], a["name"]), "top": w["top"], "all": w["all"], "min": w["min"], "here": w["here"],
                                      "desk": w["dn"]} for w in a["wins"]]})
        j = json.dumps({"loaded": True, "bad": self._bad, "desks": self._desks, "apps": out})
        if j != self._json:
            self._json = j
            self.changed.emit()

    @Slot(result=str)
    def list(self):
        return self._json or '{"loaded": false, "bad": false, "desks": 1, "apps": []}'

    def _measure(self):
        groups = {k: list({w["pid"] for w in a["wins"] if w["pid"]}) for k, a in self._apps.items()}

        def go():
            m = memory(groups)
            # steps of 10 MB, so the number doesn't flicker
            m = {k: round(v / (10 << 20)) * (10 << 20) if v > 100 << 20 else v for k, v in m.items()}
            self._ui.emit(lambda: (setattr(self, "_mem", m), self._publish()))
        if groups:
            self._aux.submit(go)

    # ── actions ──────────────────────────────────────────────────────────
    def _act(self, js, then=None):
        def go():
            if not kwin_load(ACT, ACT_JS.replace("%SVC%", SERVICE) + js):
                self.toast.emit("!  couldn't reach the desktop")
                return
            time.sleep(0.12)                                                 # KWin reads and runs the file on its own time
            kwin_unload(ACT)
            if then:
                then()
        self._pool.submit(go)

    def _remember(self):
        try:
            with open(WAS + ".tmp", "w") as f:
                json.dump(self._was, f)
            os.replace(WAS + ".tmp", WAS)
        except OSError:
            pass

    @Slot(str)
    def switchTo(self, wid):
        self._act(f"const w = pick({json.dumps(wid)}); if (w) {{ w.minimized = false; workspace.activeWindow = w; }}")

    @Slot(str)
    def toggleStick(self, wid):
        i = json.dumps(wid)
        self._act(f"const w = pick({i}); if (w) {{ if (w.keepAbove) unstick({i}, {json.dumps(self._was.get(wid, {}))}); else stick({i}, '', true); }}")

    @Slot(str, str, bool)
    def stick(self, wid, corner, everywhere):
        """corner: tl tr bl br, or '' = leave it where it is (unless it would cover the screen)."""
        self._act(f"stick({json.dumps(wid)}, {json.dumps(corner if corner in CORNERS else '')}, {'true' if everywhere else 'false'});")

    @Slot(str)
    def unstick(self, wid):
        self._act(f"unstick({json.dumps(wid)}, {json.dumps(self._was.get(wid, {}))});")

    def _sticking(self, wid, w):
        """KWin is about to stick this window: remember how it was the first time, so unsticking can put it back."""
        if w["fresh"] or wid not in self._was:
            self._was[wid] = {k: w[k] for k in ("desk", "max", "full", "x", "y", "w", "h", "moved")}
        elif w["moved"] and not self._was[wid]["moved"]:
            self._was[wid].update({k: w[k] for k in ("max", "full", "x", "y", "w", "h", "moved")})
        self._remember()
        if w["shrunk"]:
            self.toast.emit("stuck on top · made small so it doesn't cover everything")
        elif w["fresh"]:
            self.toast.emit("stuck on top" + (" · on every desktop" if w["all"] else ""))

    @Slot(str, bool)
    def minimize(self, wid, on):
        self._act(f"const w = pick({json.dumps(wid)}); if (w) w.minimized = {'true' if on else 'false'};")

    @Slot(str)
    def bring(self, wid):
        """Move it to the desktop you are on."""
        self._act(f"const w = pick({json.dumps(wid)}); if (w) {{ w.minimized = false; w.desktops = [workspace.currentDesktop]; }}", lambda: self.toast.emit("moved to this desktop"))

    @Slot(str)
    def close(self, wid):
        self._close([wid])

    @Slot(str)
    def closeApp(self, key):
        self._close([w["id"] for w in self._apps.get(key, {"wins": []})["wins"]])

    def _close(self, ids):
        ids = [i for i in ids if i in (self._wins or {})]
        if not ids:
            return
        name = self._apps[self._wins[ids[0]]["app"]]["name"]
        self._act(f"for (const i of {json.dumps(ids)}) {{ const w = pick(i); if (w && w.closeable) w.closeWindow(); }}")

        def still():
            if self._on and any(i in self._wins for i in ids):
                self.toast.emit(f"!  {name} is still open, it may be asking you something · click it to see")
        QTimer.singleShot(3000, self, still)

    @Slot(str)
    def killApp(self, key):
        a = self._apps.get(key)
        me = os.getpid()
        for pid in {w["pid"] for w in a["wins"]} if a else ():
            try:
                with open(f"/proc/{pid}/comm") as f:
                    comm = f.read().strip()
                if pid > 1 and pid != me and comm not in NEVER_KILL and os.stat(f"/proc/{pid}").st_uid == os.getuid():
                    os.kill(pid, signal.SIGKILL)
            except OSError:
                pass

    @Slot(str)
    def newWindow(self, key):
        a = self._apps.get(key)
        e = a and (self._entry(key) or self._entry(a["wins"][0]["cls"]))
        if e and e["new"]:
            spawn(*[p for p in shlex.split(e["new"]) if not re.fullmatch(r"%[a-zA-Z]|@@u?", p)])
        elif e:
            spawn("gio", "launch", e["path"])
