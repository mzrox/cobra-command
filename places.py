"""Places (context property `places`): Office / Home modes picked by the Wi-Fi you are on.

A place = name + Wi-Fi names + what to do when you arrive: open a workspace, turn Do Not Disturb on or off, and open a
list of apps / browser profiles, each put on its own virtual desktop and screen (laptop or external) and maximised.
Trigger: NetworkManager's StateChanged signal on the system bus (no polling); 3 s later the current Wi-Fi name is read once
with nmcli. COBRA starting counts as arriving. A place runs once per login and day: logging in at the office runs it, a Wi-Fi
drop or coming back later the same day doesn't; the next day (same login) it opens only what is missing.
Windows are found by before/after KWin snapshots (one app at a time) and moved only by KWin scripts — never key presses.
Config: <CONF_DIR>/places.json (no passwords, just names). Per-login state: $XDG_RUNTIME_DIR/cobra-places.json.
"""
import datetime as dt, glob, json, os, re, shutil, threading, time, uuid

from PySide6.QtCore import QObject, QTimer, Signal, Slot, SLOT
from PySide6.QtDBus import QDBusConnection

from extras import CONF_DIR, load_json, save_json
from system import HOME, sh, spawn
from timetrack import TAG, kwin_load, kwin_unload

FILE = f"{CONF_DIR}/places.json"
DEFAULT = {"places": []}
RUN = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "cobra-places" + ("-" + TAG if TAG else "") + ".json")
PLACE = "cobra-place-win" + ("-" + TAG if TAG else "")
# Browsers whose profiles can be opened: key, label, profile folder, launch command, window class (lower case)
BROWSERS = [("chrome-flatpak", "Chrome", "~/.var/app/com.google.Chrome/config/google-chrome", ["flatpak", "run", "com.google.Chrome"], "com.google.chrome"),
            ("chrome", "Chrome", "~/.config/google-chrome", ["google-chrome-stable"], "google-chrome"),
            ("chromium", "Chromium", "~/.config/chromium", ["chromium"], "chromium"),
            ("brave", "Brave", "~/.config/BraveSoftware/Brave-Browser", ["brave"], "brave-browser"),
            ("edge", "Edge", "~/.config/microsoft-edge", ["microsoft-edge-stable"], "microsoft-edge")]
APP_DIRS = [f"{HOME}/.local/share/applications", f"{HOME}/.local/share/flatpak/exports/share/applications",
            "/var/lib/flatpak/exports/share/applications", "/usr/share/applications"]

PLACE_JS = r"""const p = %P%, desks = workspace.desktops, outs = workspace.screens;
const lap = outs.find(o => /^(eDP|LVDS|DSI)/.test(o.name)) || outs[0];
const ext = outs.find(o => o !== lap) || lap;
for (const w of workspace.windowList()) {
    if (w.internalId.toString() !== p.id) continue;
    if (w.fullScreen) w.fullScreen = false;
    if (w.minimized) w.minimized = false;
    w.setMaximize(false, false);
    const o = p.screen === "external" ? ext : lap;
    if (o && w.output !== o) workspace.sendClientToScreen(w, o);
    const d = desks[Math.min(Math.max(p.desk, 1), desks.length) - 1];
    if (d) w.desktops = [d];
    w.setMaximize(true, true);
}
if (p.go) { const d = desks[Math.min(p.go, desks.length) - 1]; if (d) workspace.currentDesktop = d; }
"""


def _entry(path):
    """[Desktop Entry] of a .desktop file → dict (only the keys we use); {} if hidden / not an app."""
    e, on = {}, False
    try:
        with open(path, errors="replace") as f:
            for line in f:
                line = line.strip()
                if line.startswith("["):
                    on = line == "[Desktop Entry]"
                elif on and "=" in line:
                    k, v = line.split("=", 1)
                    if k in ("Name", "Type", "NoDisplay", "Hidden", "StartupWMClass", "Exec") and k not in e:
                        e[k] = v
    except OSError:
        return {}
    if e.get("Type") != "Application" or e.get("NoDisplay") == "true" or e.get("Hidden") == "true" or not e.get("Name"):
        return {}
    return e


class _NM(QObject):
    def __init__(self, cb):
        super().__init__()
        self.cb = cb

    @Slot("uint")
    def state(self, st):
        self.cb()


class Places(QObject):
    changed = Signal()
    toast = Signal(str)
    _here = Signal(str)                      # worker → UI thread: current Wi-Fi name

    def __init__(self, x):
        super().__init__()
        self.x = x
        self.d = load_json(FILE, json.loads(json.dumps(DEFAULT)))
        self.d.setdefault("places", [])
        self.d.pop("last", None)
        self._busy = threading.Lock()
        self.ssid, self.cur = "", ""
        self._deb = QTimer(self)
        self._deb.setSingleShot(True)
        self._deb.setInterval(3000)
        self._deb.timeout.connect(self.check)
        self._here.connect(self._arrived)
        self._nm = _NM(self._deb.start)
        if not os.environ.get("HUD_COMMAND_SOCK"):              # test instances never touch the real network / apps
            QDBusConnection.systemBus().connect("org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager",
                                                "org.freedesktop.NetworkManager", "StateChanged", self._nm, SLOT("state(uint)"))
            QTimer.singleShot(8000, self.check)                 # once at start: you may have logged in at the office

    # ── detection ────────────────────────────────────────────────────────
    @Slot()
    def check(self):
        if os.environ.get("HUD_COMMAND_SOCK"):                  # test instance: never read the real network
            return

        def go():
            ssid = ""
            for line in sh("nmcli", "-t", "-f", "active,ssid", "dev", "wifi").splitlines():
                if line.startswith("yes:"):
                    ssid = line[4:].replace("\\:", ":")
                    break
            self._here.emit(ssid)
        threading.Thread(target=go, daemon=True).start()

    def _arrived(self, ssid):
        self.ssid = ssid
        p = next((p for p in self.d["places"] if ssid and ssid in p.get("ssids", [])), None)
        self.cur = p["id"] if p else ""
        self.changed.emit()
        if not p:
            return
        run, key = self._run(), f"{p['id']}:{dt.date.today().isoformat()}"
        if key in run["done"]:
            return                                              # already ran here in this login today
        run["done"] = run["done"][-20:] + [key]
        self._save_run(run)
        self.apply(p["id"])

    def _run(self):
        try:
            with open(RUN) as f:
                r = json.load(f)
        except Exception:
            r = {}
        r.setdefault("done", [])
        r.setdefault("wins", {})
        return r

    def _save_run(self, r):
        tmp = RUN + ".tmp"
        with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
            json.dump(r, f)
        os.replace(tmp, RUN)

    @Slot(str)
    def apply(self, pid):
        p = self._p(pid)
        if not p:
            return
        ctx = getattr(self.x, "ctx", None) or {}
        did = []
        if p.get("workspace") and ctx.get("wsp") is not None:
            ctx["wsp"].open(p["workspace"])
            name = next((w["name"] for w in json.loads(ctx["wsp"].list()) if w["id"] == p["workspace"]), "")
            did.append(f"opened {name or 'your workspace'}")
        if p.get("dnd") in ("on", "off"):
            sysb = self.x.sys
            want = p["dnd"] == "on"

            def dnd():
                if bool(json.loads(sysb.toggles()).get("dnd")) != want:
                    sysb.toggle("dnd")
            threading.Thread(target=dnd, daemon=True).start()
            did.append("Do Not Disturb " + p["dnd"])
        steps = [o for o in p.get("opens", []) if o.get("app") or o.get("profile")]
        if steps and TAG and not os.environ.get("HUD_PLACES_ARRANGE"):
            steps = []                                          # test instance: never open / move real windows
        if steps:
            did.append(f"opening {len(steps)} app" + ("s" if len(steps) > 1 else ""))
            threading.Thread(target=self._arrange, args=(p["name"], steps), daemon=True).start()
        self.toast.emit(f"{p['name']} mode" + (" · " + " · ".join(did) if did else ""))

    # ── opening apps on their desktop + screen ───────────────────────────
    def _browser(self, key):
        return next((b for b in BROWSERS if b[0] == key), None)

    def _browsers(self):
        out = []
        for b in BROWSERS:
            if b[0] in [o[0] for o in out]:
                continue
            ok = (os.path.isdir("/var/lib/flatpak/app/com.google.Chrome") or os.path.isdir(f"{HOME}/.local/share/flatpak/app/com.google.Chrome")) \
                if b[3][0] == "flatpak" else bool(shutil.which(b[3][0]))
            if ok and os.path.isfile(os.path.expanduser(b[2]) + "/Local State"):
                out.append(b)
        return out

    def _profiles(self, b):
        try:
            with open(os.path.expanduser(b[2]) + "/Local State") as f:
                cache = json.load(f)["profile"]["info_cache"]
        except Exception:
            return []
        return sorted(((d, v.get("name") or d, v.get("user_name") or "") for d, v in cache.items()), key=lambda r: r[1].lower())

    def _desktop(self, app):
        for d in APP_DIRS:
            f = os.path.join(d, app + ".desktop")
            if os.path.isfile(f):
                return f
        return ""

    @Slot(result=str)
    def choices(self):
        """What can be opened on arrival: every browser profile, then every app. Also the number of virtual desktops."""
        items = []
        for b in self._browsers():
            for d, name, user in self._profiles(b):
                items.append({"kind": "browser", "b": b[0], "profile": d, "name": f"{b[1]} · {name}", "sub": user})
        seen = set()
        for d in APP_DIRS:
            for f in sorted(glob.glob(os.path.join(d, "*.desktop"))):
                app = os.path.basename(f)[:-8]
                if app in seen:
                    continue
                seen.add(app)
                e = _entry(f)
                if e:
                    items.append({"kind": "app", "app": app, "name": e["Name"], "sub": ""})
        apps = sorted((i for i in items if i["kind"] == "app"), key=lambda i: i["name"].lower())
        n = re.search(r"(\d+)\s*$", sh("busctl", "--user", "get-property", "org.kde.KWin", "/VirtualDesktopManager",
                                       "org.kde.KWin.VirtualDesktopManager", "count") or "")
        return json.dumps({"items": [i for i in items if i["kind"] == "browser"] + apps, "desks": int(n.group(1)) if n else 4})

    def _launch(self, st):
        if st.get("kind") == "browser":
            b = self._browser(st.get("b"))
            if not b:
                return False
            urls = [u if re.match(r"^[a-z][a-z0-9+.-]*://", u) else "https://" + u for u in self._urls(st)]
            return spawn(*b[3], f"--profile-directory={st['profile']}", "--new-window", *urls)     # several pages = tabs in one window
        f = self._desktop(st.get("app", ""))
        return spawn("gio", "launch", f) if f else False

    @staticmethod
    def _urls(o):
        """A browser step's pages (old configs had one `url`)."""
        us = o.get("urls") if isinstance(o.get("urls"), list) else [o.get("url", "")]
        return [str(u).strip()[:500] for u in us if str(u or "").strip()][:12]

    def _matcher(self, st):
        if st.get("kind") == "browser":
            b = self._browser(st.get("b"))
            if not b:
                return None
            return lambda w: w.get("cls", "").lower() == b[4] or w.get("df", "").lower() == b[4]
        app = (st.get("app") or "").lower()
        if not app:
            return None
        wm = (_entry(self._desktop(st["app"])).get("StartupWMClass") or "").lower()
        return lambda w: w.get("df", "").lower() == app or w.get("cls", "").lower() in {app, wm} - {""}

    def _wait_new(self, wsp, seen, match, timeout):
        """Poll KWin (only while opening) until a new window of this app shows up; settle briefly, take the newest one."""
        end = time.time() + timeout
        while time.time() < end:
            time.sleep(0.7)
            snap = wsp._snapshot() or []
            new = [w for w in snap if w["id"] not in seen and match(w)]
            if new:
                time.sleep(1.2)                                 # a browser may open a couple of windows at once
                snap = wsp._snapshot() or snap
                new = [w for w in snap if w["id"] not in seen and match(w)] or new
                seen.update(w["id"] for w in snap)
                return max(new, key=lambda w: w.get("z", 0))["id"]
            seen.update(w["id"] for w in snap if not match(w))
        return ""

    def _place(self, wid, st, go=0):
        kwin_load(PLACE, PLACE_JS.replace("%P%", json.dumps({"id": wid, "desk": int(st.get("desk") or 1),
                                                              "screen": st.get("screen") or "laptop", "go": go})))
        time.sleep(0.25)
        kwin_unload(PLACE)

    def _arrange(self, pname, steps):
        if not self._busy.acquire(blocking=False):
            return
        try:
            wsp = (getattr(self.x, "ctx", None) or {}).get("wsp")
            snap = wsp._snapshot() if wsp is not None else None
            if snap is None:
                self.toast.emit(f"{pname}: couldn't reach the window manager, nothing opened")
                return
            run = self._run()
            seen = {w["id"] for w in snap}
            ok, missed = 0, []
            for st in steps:
                match = self._matcher(st)
                if not match:
                    missed.append(st.get("name") or "app")
                    continue
                wid = run["wins"].get(st["id"], "")
                if wid not in seen:
                    wid = ""
                    if st.get("kind") == "app":                 # one-window apps (WhatsApp…): use the one already open
                        wid = next((w["id"] for w in snap if match(w)), "")
                if not wid:
                    if not self._launch(st):
                        missed.append(st.get("name") or "app")
                        continue
                    wid = self._wait_new(wsp, seen, match, 40)
                if not wid:
                    missed.append(st.get("name") or "app")
                    continue
                self._place(wid, st)
                run["wins"][st["id"]] = wid
                self._save_run(run)
                ok += 1
            if ok:
                time.sleep(0.4)
                self._place("", {}, go=int(steps[0].get("desk") or 1))     # end on the first app's desktop
            self.toast.emit(f"{pname}: {ok} app{'s' if ok != 1 else ''} in place"
                            + (" · couldn't open " + ", ".join(missed) if missed else ""))
        finally:
            self._busy.release()

    # ── editing ──────────────────────────────────────────────────────────
    def _p(self, pid):
        return next((p for p in self.d["places"] if p["id"] == pid), None)

    @Slot(result=str)
    def list(self):
        return json.dumps({"places": self.d["places"], "ssid": self.ssid, "cur": self.cur})

    @Slot(str, result=str)
    def save(self, j):
        f = json.loads(j)
        p = self._p(f.get("id", "")) or {"id": uuid.uuid4().hex[:8]}
        p["name"] = (f.get("name") or "Place").strip()[:40]
        p["ssids"] = [s.strip() for s in f.get("ssids", []) if s.strip()][:8]
        p["workspace"] = f.get("workspace", "")
        p["dnd"] = f.get("dnd", "") if f.get("dnd") in ("on", "off") else ""
        opens = []
        for o in (f.get("opens") or [])[:12]:
            kind = "browser" if o.get("kind") == "browser" else "app"
            opens.append({"id": str(o.get("id") or uuid.uuid4().hex[:8])[:12], "kind": kind, "name": str(o.get("name", ""))[:60],
                          "b": str(o.get("b", "")) if kind == "browser" else "", "profile": str(o.get("profile", ""))[:40] if kind == "browser" else "",
                          "app": str(o.get("app", ""))[:120] if kind == "app" else "", "urls": self._urls(o) if kind == "browser" else [],
                          "desk": max(1, min(20, int(o.get("desk") or 1))), "screen": "external" if o.get("screen") == "external" else "laptop"})
        p["opens"] = opens
        if p not in self.d["places"]:
            self.d["places"].append(p)
        save_json(FILE, self.d)
        self.changed.emit()
        if self.ssid and self.ssid in p["ssids"]:
            self.cur = p["id"]
        return p["id"]

    @Slot(str)
    def remove(self, pid):
        self.d["places"] = [p for p in self.d["places"] if p["id"] != pid]
        save_json(FILE, self.d)
        self.changed.emit()

    @Slot(result=str)
    def currentName(self):
        p = self._p(self.cur)
        return p["name"] if p else ""
