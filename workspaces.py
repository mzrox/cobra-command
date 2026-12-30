"""Workspaces: open a project's apps/tabs/terminal and arrange windows; save/restore layouts. (context property `wsp`)

A workspace = name + items (app / folder / url / terminal at a path / VS Code on a path) + an optional window layout.
Window info comes from one-shot KWin scripts that callDBus() back into us (org.cobra.Command /Workspaces); windows are
only ever moved / resized / un-minimized by KWin scripts — never any key presses.
"""
import json, os, re, shlex, shutil, threading, time, uuid

from PySide6.QtCore import QObject, Signal, Slot, ClassInfo

from system import HOME, sh, spawn
from timetrack import SERVICE, TAG, EDITORS, TERMINALS, dbus_export, kwin_load, kwin_unload

FILE = os.environ.get("HUD_WS_FILE") or os.path.join(HOME, ".local/share/hud-pim/workspaces.json")   # env: dev/test file
SNAP = "cobra-ws-snap" + ("-" + TAG if TAG else "")
APPLY = "cobra-ws-apply" + ("-" + TAG if TAG else "")
GAP = 12
KINDS = ["code", "term", "url", "folder", "app"]

SNAP_JS = r"""const out = [], st = workspace.stackingOrder, cd = workspace.currentDesktop;
for (const w of workspace.windowList()) {
    if (!w.normalWindow || w.skipTaskbar || !w.resourceClass) continue;
    if (w.resourceClass === "hud-command" || w.caption === "COBRA Command") continue;
    const g = w.frameGeometry;
    out.push({id: w.internalId.toString(), cls: w.resourceClass, df: w.desktopFileName || "", cap: w.caption || "", pid: w.pid || 0,
              x: Math.round(g.x), y: Math.round(g.y), w: Math.round(g.width), h: Math.round(g.height),
              desk: w.desktops.map(d => d.id), deskn: w.desktops.map(d => d.x11DesktopNumber), all: w.onAllDesktops,
              here: w.onAllDesktops || w.desktops.some(d => d.id === cd.id), out: w.output ? w.output.name : "",
              max: w.maximizeMode || 0, min: w.minimized, full: w.fullScreen, z: st.indexOf(w), act: w === workspace.activeWindow});
}
callDBus("%SVC%", "/Workspaces", "org.cobra.Workspaces", "windows", "%TOKEN%", JSON.stringify(out));
"""

APPLY_JS = r"""const plan = %PLAN%;
const desks = workspace.desktops, screens = workspace.screens;
function onScreen(r) { return screens.some(s => { const g = s.geometry; return r.x < g.x + g.width - 40 && r.x + r.width > g.x + 40 && r.y < g.y + g.height - 40 && r.y + r.height > g.y + 40; }); }
let last = null;
for (const w of workspace.windowList()) {
    const p = plan[w.internalId.toString()];
    if (!p) continue;
    if (w.fullScreen) w.fullScreen = false;
    w.setMaximize(false, false);
    if (w.minimized) w.minimized = false;
    if (p.desk && p.desk.length && !p.all) {
        let ds = desks.filter(d => p.desk.indexOf(d.id) >= 0);
        if (!ds.length && p.deskn) ds = desks.filter(d => p.deskn.indexOf(d.x11DesktopNumber) >= 0);
        if (ds.length) w.desktops = ds;
    }
    let r = {x: p.x, y: p.y, width: p.w, height: p.h};
    if (!onScreen(r)) { const a = workspace.clientArea(KWin.MaximizeArea, w); r = {x: a.x + 40, y: a.y + 40, width: Math.min(p.w, a.width - 80), height: Math.min(p.h, a.height - 80)}; }
    w.frameGeometry = r;
    if (p.max === 3) w.setMaximize(true, true);
    if (p.raise) last = w;
}
if (last) workspace.activeWindow = last;
"""

PRESET_JS = r"""const kind = "%KIND%", only = %ONLY%, gap = %GAP%, cd = workspace.currentDesktop;
const st = workspace.stackingOrder.filter(w => w.normalWindow && !w.skipTaskbar && !w.minimized && w.resourceClass
    && w.resourceClass !== "hud-command" && w.caption !== "COBRA Command"
    && (w.onAllDesktops || w.desktops.some(d => d.id === cd.id)) && (!only || w.caption.indexOf(only) >= 0));
function place(w, x, y, ww, hh) { if (w.fullScreen) w.fullScreen = false; w.setMaximize(false, false); w.frameGeometry = {x: Math.round(x), y: Math.round(y), width: Math.round(ww), height: Math.round(hh)}; }
if (kind === "halves" && st.length >= 2) {
    const a1 = st[st.length - 1], a2 = st[st.length - 2];
    const A = workspace.clientArea(KWin.MaximizeArea, a1);
    const hw = (A.width - 3 * gap) / 2;
    place(a1, A.x + gap, A.y + gap, hw, A.height - 2 * gap);
    place(a2, A.x + 2 * gap + hw, A.y + gap, hw, A.height - 2 * gap);
    workspace.activeWindow = a1;
} else if (kind === "centre" && st.length >= 1) {
    const w = st[st.length - 1];
    const A = workspace.clientArea(KWin.MaximizeArea, w);
    const ww = Math.min(A.width - 2 * gap, Math.max(900, A.width * 0.62)), hh = A.height * 0.86;
    place(w, A.x + (A.width - ww) / 2, A.y + (A.height - hh) / 2, ww, hh);
    workspace.activeWindow = w;
}
"""

DEV_PORTS = [("astro", 4321), ("@sveltejs/kit", 5173), ("vite", 5173), ("next", 3000), ("nuxt", 3000), ("react-scripts", 3000),
             ("gatsby", 8000), ("@wordpress/env", 8888), ("@11ty/eleventy", 8080), ("@angular/core", 4200), ("remix", 3000)]


@ClassInfo({"D-Bus Interface": "org.cobra.Workspaces"})
class _Bus(QObject):
    def __init__(self, ws):
        super().__init__()
        self.ws = ws

    @Slot(str, str)
    def windows(self, token, j):
        ev = self.ws._waits.get(token)
        if ev:
            try:
                self.ws._snaps[token] = json.loads(j)
            except Exception:
                self.ws._snaps[token] = []
            ev.set()


def _words(s):
    return set(w for w in re.findall(r"[a-z0-9]{3,}", (s or "").lower()))


class Workspaces(QObject):
    changed = Signal()
    toast = Signal(str)
    status = Signal(str)            # progress line while restoring ("" = idle)

    def __init__(self, x):
        super().__init__()
        self.x = x                  # Extras: x.sys (System), x.ai (LocalAI), x.cfg (config dict), x.brain, x.ctx (all backends)
        self._lock = threading.Lock()
        self._busy = threading.Lock()
        self._waits, self._snaps = {}, {}
        self.only = ""              # tests: restrict every snapshot / preset to windows whose title contains this
        self.data = self._load()
        self._sugg = []
        self._sugg_t = 0
        self._browser = None
        self._bus = _Bus(self)
        self.dbus = dbus_export("/Workspaces", self._bus)

    # ── storage ────────────────────────────────────────────────────────────
    def _load(self):
        try:
            with open(FILE) as f:
                d = json.load(f)
        except Exception:
            d = {}
        d.setdefault("workspaces", [])
        return d

    def _save(self):
        with self._lock:
            os.makedirs(os.path.dirname(FILE), exist_ok=True)
            tmp = f"{FILE}.{threading.get_ident()}.tmp"
            with open(tmp, "w") as f:
                json.dump(self.data, f, indent=1, ensure_ascii=False)
            os.replace(tmp, FILE)
        self.changed.emit()

    def _find(self, key):
        key = (key or "").strip().lower()
        ws = self.data["workspaces"]
        return (next((w for w in ws if w["id"] == key), None) or next((w for w in ws if w["name"].lower() == key), None)
                or next((w for w in ws if w["name"].lower().startswith(key)), None) if key else None)

    @staticmethod
    def describe(it):
        t, v = it.get("t", ""), it.get("v", "")
        short = v.replace(HOME, "~")
        return {"code": "code " + os.path.basename(v.rstrip("/")), "term": "term " + short, "url": re.sub(r"^https?://", "", v)[:40],
                "folder": short, "app": v.replace(".desktop", "").split(".")[-1], "cmd": v.split()[0] if v else ""}.get(t, v)

    @Slot(result=str)
    def list(self):
        out = []
        for w in self.data["workspaces"]:
            its = w.get("items", [])
            lay = w.get("layout", [])
            sub = " · ".join(self.describe(i) for i in its[:4]) + (" …" if len(its) > 4 else "")
            if lay:
                sub = (sub + "  ·  " if sub else "") + f"{len(lay)} window layout"
            out.append({"id": w["id"], "name": w["name"], "items": its, "nItems": len(its), "nLayout": len(lay), "sub": sub or "empty"})
        return json.dumps(out)

    @Slot(str, result=str)
    def get(self, wid):
        w = self._find(wid)
        if not w:
            return "{}"
        return json.dumps(dict(w, items=[{"t": i["t"], "v": i["v"].replace(HOME, "~", 1) if i["v"].startswith(HOME) else i["v"]} for i in w.get("items", [])]))

    @Slot(str, result=str)
    def saveWorkspace(self, j):
        """From the editor: {"id"?, "name", "items": [{"t","v"}]} → returns the id."""
        try:
            d = json.loads(j)
        except Exception:
            return ""
        name = (d.get("name") or "").strip()
        if not name:
            self.toast.emit("give the workspace a name")
            return ""
        items = [{"t": i.get("t", "app"), "v": str(i.get("v", "")).strip()} for i in d.get("items", []) if str(i.get("v", "")).strip()]
        w = next((w for w in self.data["workspaces"] if w["id"] == d.get("id")), None)
        if w:
            w["name"], w["items"] = name, items
        else:
            w = {"id": uuid.uuid4().hex[:8], "name": name, "items": items, "layout": []}
            self.data["workspaces"].append(w)
        threading.Thread(target=self._save, daemon=True).start()
        self.toast.emit(f"workspace “{name}” saved")
        return w["id"]

    @Slot(str)
    def remove(self, wid):
        w = self._find(wid)
        if w:
            self.data["workspaces"].remove(w)
            threading.Thread(target=self._save, daemon=True).start()
            self.toast.emit(f"workspace “{w['name']}” deleted")

    @Slot(str)
    def clearLayout(self, wid):
        w = self._find(wid)
        if w:
            w["layout"] = []
            threading.Thread(target=self._save, daemon=True).start()

    # ── KWin plumbing (worker threads only) ────────────────────────────────
    def _snapshot(self, timeout=3.0):
        if not self.dbus:
            return None
        tok = uuid.uuid4().hex
        ev = threading.Event()
        self._waits[tok] = ev
        try:
            name = f"{SNAP}-{tok[:6]}"
            if not kwin_load(name, SNAP_JS.replace("%SVC%", SERVICE).replace("%TOKEN%", tok)):
                return None
            ev.wait(timeout)
            kwin_unload(name)
            try:
                os.remove(os.path.join(HOME, ".cache/hud-command", name + ".js"))
            except OSError:
                pass
            wins = self._snaps.pop(tok, None)
        finally:
            self._waits.pop(tok, None)
        if wins is not None and self.only:
            wins = [w for w in wins if self.only in w.get("cap", "")]
        return wins

    def _apply(self, plan):
        if plan:
            kwin_load(APPLY, APPLY_JS.replace("%PLAN%", json.dumps(plan)))
            time.sleep(0.2)
            kwin_unload(APPLY)

    # ── launching ──────────────────────────────────────────────────────────
    def _desktop_file(self, ident):
        ident = ident if ident.endswith(".desktop") else ident + ".desktop"
        for d in (f"{HOME}/.local/share/applications", "/usr/share/applications", "/var/lib/flatpak/exports/share/applications",
                  f"{HOME}/.local/share/flatpak/exports/share/applications"):
            p = os.path.join(d, ident)
            if os.path.isfile(p):
                return p
        return ""

    def _browser_desktop(self):
        if self._browser is None:
            self._browser = self._desktop_file(sh("xdg-settings", "get", "default-web-browser") or "")
        return self._browser

    def _launch(self, it):
        t, v = it.get("t"), os.path.expanduser(str(it.get("v", "")).strip())
        if not v:
            return
        if t == "code":
            ed = self.x.cfg.get("editor", "code") if isinstance(getattr(self.x, "cfg", None), dict) else "code"
            spawn(ed if shutil.which(ed) else "code", v)
        elif t == "term":
            term = sh("kreadconfig6", "--group", "General", "--key", "TerminalApplication") or "konsole"
            spawn(term, "--directory", v) if "kitty" in term else spawn(term, "--workdir", v)
        elif t == "url":
            url = v if re.match(r"^[a-z]+://", v) else "https://" + v
            b = self._browser_desktop()
            spawn("gio", "launch", b, url) if b else spawn("xdg-open", url)
        elif t == "folder":
            spawn("xdg-open", v)
        elif t == "app":
            p = self._desktop_file(v)
            spawn("gio", "launch", p) if p else spawn(*shlex.split(v))
        elif t == "cmd":
            spawn(*shlex.split(v))

    def _expect_cls(self, it):
        """Window classes an item will show up as (lower case)."""
        t, v = it.get("t"), str(it.get("v", ""))
        if t == "code":
            return set(EDITORS)
        if t == "term":
            return set(TERMINALS)
        if t == "folder":
            return {"org.kde.dolphin", "dolphin"}
        if t == "url":
            b = os.path.basename(self._browser_desktop() or "").replace(".desktop", "").lower()
            return {b, "google-chrome", "com.google.chrome", "brave-browser", "firefox", "chromium"}
        base = os.path.basename(v).replace(".desktop", "").lower()
        return {base, base.split(".")[-1], (v.split() or [""])[0].lower()}

    def _term_cwds(self, pid):
        try:
            import psutil
            return [k.cwd() for k in psutil.Process(pid).children()]
        except Exception:
            return []

    def _already_open(self, it, snap):
        t, v = it.get("t"), os.path.expanduser(str(it.get("v", ""))).rstrip("/")
        base = os.path.basename(v).lower()
        for w in snap or []:
            cls, cap = w["cls"].lower(), w["cap"].lower()
            if t == "code" and cls in EDITORS and re.search(r"(^|\s[-—–]\s)" + re.escape(base) + r"(\s[-—–]\s|$)", cap):
                return w
            if t == "term" and cls in TERMINALS and (v.replace(HOME, "~").lower() in cap or v in self._term_cwds(w.get("pid", 0))):
                return w
            if t == "folder" and cls in ("org.kde.dolphin", "dolphin") and cap.startswith(base):
                return w
            if t == "app" and (w.get("df", "").lower() == v.replace(".desktop", "").lower() or cls == v.lower()):
                return w
        return None

    # ── open / restore ─────────────────────────────────────────────────────
    @staticmethod
    def _match(layout, snap):
        """saved window index → current window id (same class; best title / desktop / output similarity; each used once)."""
        plan, used = {}, set()
        for i, s in enumerate(layout):
            best, bs = None, -1
            sw = _words(s.get("cap"))
            for w in snap:
                if w["id"] in used or w["cls"].lower() != s.get("cls", "").lower():
                    continue
                cw = _words(w["cap"])
                sc = (len(sw & cw) / max(1, len(sw | cw))) * 10 + (2 if set(w.get("desk", [])) & set(s.get("desk", [])) else 0) \
                    + (1 if w.get("out") == s.get("out") else 0) + (3 if w["cap"] == s.get("cap") else 0)
                if sc > bs:
                    best, bs = w, sc
            if best:
                used.add(best["id"])
                plan[i] = best["id"]
        return plan

    @Slot(str)
    def open(self, key):
        w = self._find(key)
        if not w:
            self.toast.emit(f"no workspace “{key}”")
            return
        threading.Thread(target=self._open, args=(w,), daemon=True).start()

    def _open(self, w):
        if not self._busy.acquire(blocking=False):
            self.toast.emit("a workspace is still opening…")
            return
        try:
            self.status.emit(f"opening {w['name']}…")
            snap = self._snapshot() or []
            launched = []
            for it in w.get("items", []):
                if not self._already_open(it, snap):
                    self._launch(it)
                    launched.append(it)
            layout = w.get("layout") or []
            if not layout:
                self.toast.emit(f"▸ {w['name']}: {len(launched)} opened" + (f", {len(w.get('items', [])) - len(launched)} already open" if len(launched) < len(w.get("items", [])) else ""))
                return
            pending = set()
            for it in launched:
                pending |= self._expect_cls(it)
            t0, relaunched, plan = time.time(), False, {}
            while True:
                snap = self._snapshot() or []
                plan = self._match(layout, snap)
                missing = [i for i in range(len(layout)) if i not in plan]
                self.status.emit(f"{w['name']}: {len(plan)}/{len(layout)} windows")
                if not missing:
                    break
                if not relaunched and (time.time() - t0 > 3 or not launched):
                    relaunched = True
                    done = set()
                    for i in missing:
                        ln = layout[i].get("launch") or {}
                        k = (ln.get("t"), ln.get("v"))
                        if not ln or k in done or any(k == (it.get("t"), it.get("v")) for it in launched) or layout[i]["cls"].lower() in pending:
                            continue
                        if ln.get("t") != "term":                  # one launch per app; every terminal gets its own
                            done.add(k)
                        self._launch(ln)
                if time.time() - t0 > 15:
                    break
                time.sleep(1.0)
            byid = {}
            top = max(range(len(layout)), key=lambda i: layout[i].get("z", 0)) if layout else -1
            for i, wid in plan.items():
                s = layout[i]
                byid[wid] = {k: s.get(k) for k in ("x", "y", "w", "h", "desk", "deskn", "all", "max")}
                byid[wid]["raise"] = i == top
            self._apply(byid)
            miss = len(layout) - len(plan)
            self.toast.emit(f"▸ {w['name']}: {len(plan)} window{'s' if len(plan) != 1 else ''} placed" + (f", {miss} didn't appear" if miss else ""))
        except Exception as e:
            self.toast.emit(f"workspace failed: {e}")
        finally:
            self.status.emit("")
            self._busy.release()

    # ── save layout ────────────────────────────────────────────────────────
    def _launch_info(self, win):
        cls = win["cls"].lower()
        if cls in EDITORS:
            parts = [p.strip() for p in re.split(r"\s[-—–]\s", win["cap"]) if p.strip()]
            if parts and re.search(r"visual studio code|vscodium|code - oss|cursor", parts[-1], re.I):
                parts = parts[:-1]
            if len(parts) >= 2:
                for p in getattr(self.x, "projects", []) or []:
                    if os.path.basename(p).lower() == parts[-1].lower():
                        return {"t": "code", "v": p}
            return {"t": "app", "v": win.get("df") or "code"}
        if cls in TERMINALS:
            cwds = [c for c in self._term_cwds(win.get("pid", 0)) if c]
            return {"t": "term", "v": cwds[-1] if cwds else HOME}
        if win.get("df") and self._desktop_file(win["df"]):
            return {"t": "app", "v": win["df"]}
        try:
            import psutil
            cmd = psutil.Process(win.get("pid", 0)).cmdline()
            if cmd:
                return {"t": "cmd", "v": shlex.join(cmd[:1])}
        except Exception:
            pass
        return None

    @Slot(str, bool)
    def saveLayout(self, name, all_desktops=False):
        threading.Thread(target=self._save_layout, args=((name or "").strip(), bool(all_desktops)), daemon=True).start()

    def _save_layout(self, name, all_desktops):
        snap = self._snapshot()
        if snap is None:
            self.toast.emit("couldn't read windows from KWin")
            return
        wins = [w for w in snap if all_desktops or w.get("here")]
        if not wins:
            self.toast.emit("no windows to save on this desktop")
            return
        layout = []
        for wn in sorted(wins, key=lambda w: w.get("z", 0)):
            s = {k: wn.get(k) for k in ("cls", "df", "cap", "x", "y", "w", "h", "desk", "deskn", "all", "out", "max", "z")}
            s["cap"] = (s["cap"] or "")[:120]
            s["launch"] = self._launch_info(wn)
            layout.append(s)
        name = name or time.strftime("Layout %a %H:%M")
        w = self._find(name) if name else None
        if w and w["name"].lower() != name.lower() and w["id"] != name:
            w = None
        if w:
            w["layout"] = layout
        else:
            w = {"id": uuid.uuid4().hex[:8], "name": name, "items": [], "layout": layout}
            self.data["workspaces"].append(w)
        self._save()
        self.toast.emit(f"▣  “{w['name']}”: {len(layout)} windows saved")

    # ── quick arrangements ─────────────────────────────────────────────────
    @Slot(str)
    def preset(self, kind):
        if kind not in ("halves", "centre"):
            return

        def go():
            kwin_load(APPLY, PRESET_JS.replace("%KIND%", kind).replace("%ONLY%", json.dumps(self.only)).replace("%GAP%", str(GAP)))
            time.sleep(0.2)
            kwin_unload(APPLY)
        threading.Thread(target=go, daemon=True).start()

    # ── suggestions from git projects ──────────────────────────────────────
    def _dev_port(self, path, listening):
        for port, cwd in listening:
            if cwd == path or cwd.startswith(path + "/"):
                return port
        try:
            with open(os.path.join(path, "package.json")) as f:
                pk = json.load(f)
        except Exception:
            pk = None
        if isinstance(pk, dict):
            dev = str((pk.get("scripts") or {}).get("dev", ""))
            m = re.search(r"(?:--port|-p)[ =](\d{2,5})", dev)
            if m:
                return int(m.group(1))
            deps = {**(pk.get("dependencies") or {}), **(pk.get("devDependencies") or {})}
            for k, port in DEV_PORTS:
                if k in deps:
                    return port
        if os.path.exists(os.path.join(path, ".wp-env.json")):
            return 8888
        return 0

    def _compute_sugg(self):
        listening = []
        try:
            import psutil
            for c in psutil.net_connections(kind="inet"):
                if c.status == psutil.CONN_LISTEN and c.pid and c.laddr and c.laddr.port >= 1024:
                    try:
                        listening.append((c.laddr.port, psutil.Process(c.pid).cwd()))
                    except Exception:
                        pass
        except Exception:
            pass
        have = {w["name"].lower() for w in self.data["workspaces"]} | {
            os.path.expanduser(i.get("v", "")).rstrip("/") for w in self.data["workspaces"] for i in w.get("items", []) if i.get("t") == "code"}
        out, seen = [], set()
        for p in (getattr(self.x, "projects", []) or [])[:30]:
            name = os.path.basename(p)
            if name.lower() in have or p in have or name.lower() in seen or not os.path.isdir(os.path.join(p, ".git")):
                continue
            seen.add(name.lower())
            port = self._dev_port(p, listening)
            items = [{"t": "code", "v": p}, {"t": "term", "v": p}] + ([{"t": "url", "v": f"http://localhost:{port}"}] if port else [])
            out.append({"name": name, "path": p, "short": p.replace(HOME, "~"), "port": port, "items": items,
                        "sub": "code + terminal" + (f" + localhost:{port}" if port else "")})
            if len(out) >= 6:
                break
        self._sugg, self._sugg_t = out, time.time()
        self.changed.emit()

    @Slot()
    def refreshSuggestions(self):
        if time.time() - self._sugg_t > 60:
            self._sugg_t = time.time()
            threading.Thread(target=self._compute_sugg, daemon=True).start()

    @Slot(result=str)
    def suggestions(self):
        return json.dumps(self._sugg)

    @Slot(str)
    def addSuggestion(self, path):
        s = next((s for s in self._sugg if s["path"] == path), None)
        if not s:
            return
        self.data["workspaces"].append({"id": uuid.uuid4().hex[:8], "name": s["name"], "items": s["items"], "layout": []})
        self._sugg = [x for x in self._sugg if x["path"] != path]
        threading.Thread(target=self._save, daemon=True).start()
        self.toast.emit(f"workspace “{s['name']}” created")
