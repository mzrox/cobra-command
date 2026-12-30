"""Project cockpit: git projects with status and dev-server/open buttons. (context property `proj`)

Discovery reuses extras.Extras._scan_projects (same roots as the launcher's "p …" provider).
All git / gh calls run in a 4-worker thread pool; QML gets JSON via list() after `changed`.
"""
import concurrent.futures, glob, json, os, re, shlex, shutil, signal, subprocess, threading, time

import psutil
from PySide6.QtCore import QObject, QTimer, Signal, Slot

from system import HOME, sh, spawn

DATA = f"{HOME}/.local/share/hud-pim/projects.json"
DEVLOGS = f"{HOME}/.cache/hud-command/dev"
GH_TTL = 600            # PR / issue counts cached 10 min
SCAN_TTL = 300          # re-walk the disk for new repos at most every 5 min
DEFAULT_PORTS = {"astro": 4321, "vite": 5173, "svelte": 5173, "vue": 5173, "next": 3000, "nuxt": 3000, "react": 3000, "node": 3000, "gatsby": 8000}
_URL_RE = re.compile(r"https?://(?:localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1?\]):(\d{2,5})")
_ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")


def _rel(ts):
    if not ts:
        return ""
    d = max(0, time.time() - ts)
    for n, u in ((31536000, "y"), (2592000, "mo"), (604800, "w"), (86400, "d"), (3600, "h"), (60, "m")):
        if d >= n:
            return f"{int(d // n)}{u} ago"
    return "just now"


def _git(path, *args, timeout=6):
    try:
        r = subprocess.run(["git", "--no-optional-locks", "-C", path, *args], capture_output=True, text=True, timeout=timeout,
                           env={**os.environ, "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C"})
        return r.stdout.rstrip("\n"), r.returncode, r.stderr.strip()
    except Exception as e:
        return "", 1, str(e)


def _read(p, n=200_000):
    try:
        with open(p, errors="ignore") as f:
            return f.read(n)
    except OSError:
        return ""


def remote_url(path):
    """origin URL from .git/config (no subprocess), credentials stripped."""
    cfg = _read(os.path.join(path, ".git", "config"), 50_000)
    m = re.search(r'\[remote "origin"\][^\[]*?url\s*=\s*(\S+)', cfg)
    return re.sub(r"(https?://)[^@/]+@", r"\1", m.group(1)) if m else ""


def web_url(remote):
    """git@github.com:o/r.git / ssh://git@host/o/r.git / https://… → https://host/o/r"""
    r = remote.strip()
    if not r:
        return ""
    m = re.match(r"^(?:ssh://)?[^@/]+@([^:/]+)[:/](?:\d+/)?(.+?)(?:\.git)?/?$", r)
    if m and not r.startswith("http"):
        return f"https://{m.group(1)}/{m.group(2)}"
    m = re.match(r"^(https?://[^/]+/.+?)(?:\.git)?/?$", r)
    return m.group(1) if m else ""


def detect_stack(path):
    """(stack badge, package.json dict or {})"""
    pj = {}
    if os.path.isfile(os.path.join(path, "package.json")):
        try:
            pj = json.loads(_read(os.path.join(path, "package.json")))
        except Exception:
            pj = {}
        deps = {**(pj.get("dependencies") or {}), **(pj.get("devDependencies") or {})}
        for k, v in (("astro", "astro"), ("next", "next"), ("nuxt", "nuxt"), ("gatsby", "gatsby"), ("@sveltejs/kit", "svelte"),
                     ("svelte", "svelte"), ("vue", "vue"), ("vite", "vite"), ("react", "react"), ("electron", "electron")):
            if k in deps:
                return v, pj
        if not os.path.isfile(os.path.join(path, "wp-config.php")):
            return "node", pj
    if os.path.isfile(os.path.join(path, "wp-config.php")) or os.path.isdir(os.path.join(path, "wp-content")):
        return "wordpress", pj
    if "Theme Name:" in _read(os.path.join(path, "style.css"), 4000):
        return "wp theme", pj
    for f in sorted(glob.glob(os.path.join(path, "*.php")))[:25]:
        if "Plugin Name:" in _read(f, 3000):
            return "wp plugin", pj
    if os.path.isfile(os.path.join(path, "composer.json")):
        return ("laravel" if os.path.isfile(os.path.join(path, "artisan")) else "php"), pj
    for f, v in (("pyproject.toml", "python"), ("requirements.txt", "python"), ("setup.py", "python"), ("Cargo.toml", "rust"),
                 ("go.mod", "go"), ("Gemfile", "ruby"), ("pubspec.yaml", "flutter"), ("Dockerfile", "docker")):
        if os.path.isfile(os.path.join(path, f)):
            return v, pj
    if glob.glob(os.path.join(path, "*.php")):
        return "php", pj
    if glob.glob(os.path.join(path, "*.html")):
        return "static", pj
    return "", pj


def package_manager(path):
    for f, pm in (("pnpm-lock.yaml", "pnpm"), ("bun.lockb", "bun"), ("bun.lock", "bun"), ("yarn.lock", "yarn")):
        if os.path.isfile(os.path.join(path, f)):
            return pm
    return "npm"


def dev_script(pj):
    sc = pj.get("scripts") or {}
    for k in ("dev", "start"):
        if k in sc:
            return k, str(sc[k])
    return "", ""


def guess_port(path, stack, script_cmd):
    m = re.search(r"(?:--port[ =]|-p\s+|PORT=)(\d{2,5})", script_cmd or "")
    if m:
        return int(m.group(1))
    for pat in ("astro.config.*", "vite.config.*", "nuxt.config.*", "svelte.config.*"):
        for f in glob.glob(os.path.join(path, pat)):
            m = re.search(r"\bport\s*:\s*(\d{2,5})", _read(f, 20000))
            if m:
                return int(m.group(1))
    return DEFAULT_PORTS.get(stack, 3000)


class Projects(QObject):
    changed = Signal()
    toast = Signal(str)
    detailsReady = Signal(str, str)        # path, {"status": [...], "log": [...], "dev": "..."}

    def __init__(self, x):
        super().__init__()
        self.x = x                  # Extras: x.sys (System), x.ai (LocalAI), x.cfg (config dict), x.brain, x.ctx (all backends)
        self._lock = threading.Lock()
        self._ilock = threading.Lock()
        self._pool = concurrent.futures.ThreadPoolExecutor(max_workers=4, thread_name_prefix="proj-git")
        self._busy = False
        self._scan_t = 0
        self._info = {}             # path → dict (see _one)
        self._stack = {}            # path → (t, stack, pj)
        self._gh = {"t": 0, "auth": None, "counts": {}}
        self._json = "[]"
        self._term = "kitty"
        d = self._load()
        self.pins = d.get("pins", [])
        self.hidden = d.get("hidden", [])
        self.devs = d.get("devs", {})                  # path → {pid, ct, log, port, cmd}
        threading.Thread(target=self._detect_term, daemon=True).start()
        # no refresh at startup: git status for every project runs only when the WORK tab is opened

    # ── persistence ───────────────────────────────────────────────────────
    def _load(self):
        try:
            with open(DATA) as f:
                return json.load(f)
        except Exception:
            return {}

    def _save(self):
        with self._lock:
            data = {"pins": self.pins, "hidden": self.hidden, "devs": self.devs}
            os.makedirs(os.path.dirname(DATA), exist_ok=True)
            tmp = DATA + ".tmp"
            with open(tmp, "w") as f:
                json.dump(data, f, indent=2)
            os.replace(tmp, DATA)

    def _detect_term(self):
        self._term = sh("kreadconfig6", "--group", "General", "--key", "TerminalApplication") or ("kitty" if shutil.which("kitty") else "konsole")

    def _bg(self, fn):
        threading.Thread(target=fn, daemon=True).start()

    # ── scanning ──────────────────────────────────────────────────────────
    def paths(self):
        return list(getattr(self.x, "projects", None) or [])

    def _stack_of(self, p):
        c = self._stack.get(p)
        if c and time.time() - c[0] < 600:
            return c[1], c[2]
        st, pj = detect_stack(p)
        self._stack[p] = (time.time(), st, pj)
        return st, pj

    def _dev_alive(self, p):
        d = self.devs.get(p)
        if not d:
            return False
        try:
            pr = psutil.Process(d["pid"])
            return abs(pr.create_time() - d.get("ct", 0)) < 2 and pr.status() != psutil.STATUS_ZOMBIE
        except Exception:
            return False

    def _dev_port(self, p, stack, cmd):
        d = self.devs.get(p)
        if d and self._dev_alive(p):
            m = _URL_RE.search(_ANSI.sub("", _read(d.get("log", ""), 30000)))
            if m:
                return int(m.group(1))
            return d.get("port") or guess_port(p, stack, cmd)
        return guess_port(p, stack, cmd)

    def _one(self, p):
        """Everything shown for one project (runs in the pool)."""
        name = os.path.basename(p.rstrip("/"))
        isgit = os.path.isdir(os.path.join(p, ".git"))
        st, pj = self._stack_of(p)
        script, cmd = dev_script(pj)
        info = {"path": p, "name": name, "short": p.replace(HOME, "~"), "git": isgit, "branch": "", "dirty": 0, "ahead": 0, "behind": 0,
                "upstream": False, "msg": "", "ts": 0, "rel": "", "stack": st, "remote": "", "github": "",
                "script": script, "pm": package_manager(p) if script else "", "dev": False, "port": 0}
        mt = 0
        for f in ((os.path.join(p, ".git", "index"), os.path.join(p, ".git", "HEAD")) if isgit else (p,)):
            try:
                mt = max(mt, os.path.getmtime(f))
            except OSError:
                pass
        if isgit:
            out, _, _ = _git(p, "status", "--porcelain=v2", "--branch")
            for line in out.splitlines():
                if line.startswith("# branch.head "):
                    info["branch"] = line[14:].replace("(detached)", "detached")
                elif line.startswith("# branch.upstream "):
                    info["upstream"] = True
                elif line.startswith("# branch.ab "):
                    m = re.match(r"# branch\.ab \+(\d+) -(\d+)", line)
                    if m:
                        info["ahead"], info["behind"] = int(m.group(1)), int(m.group(2))
                elif line and not line.startswith("#"):
                    info["dirty"] += 1
            out, _, _ = _git(p, "log", "-1", "--format=%ct%x1f%s")
            if "\x1f" in out:
                ct, msg = out.split("\x1f", 1)
                info["msg"] = msg[:140]
                try:
                    info["ts"] = int(ct)
                except ValueError:
                    pass
            info["remote"] = web_url(remote_url(p))
            m = re.match(r"https://github\.com/([^/]+)/([^/]+)$", info["remote"])
            if m:
                info["github"] = f"{m.group(1)}/{m.group(2)}"
        info["act"] = max(info["ts"], mt)
        info["rel"] = _rel(info["ts"] or mt)
        if script:
            info["dev"] = self._dev_alive(p)
            info["port"] = self._dev_port(p, st, cmd)
        return info

    def _gh_counts(self, repos):
        """{"owner/name": (prs, issues)} — one batched GraphQL call, cached GH_TTL."""
        g = self._gh
        now = time.time()
        if g["auth"] is None or now - g.get("auth_t", 0) > GH_TTL:
            if not shutil.which("gh"):
                g["auth"] = False
            else:
                try:
                    g["auth"] = subprocess.run(["gh", "auth", "status"], capture_output=True, timeout=15).returncode == 0
                except Exception:
                    g["auth"] = False
            g["auth_t"] = now
        if not g["auth"]:
            return
        want = [r for r in repos if r not in g["counts"] or now - g["t"] > GH_TTL]
        if not want:
            return
        parts = []
        for i, r in enumerate(want):
            o, n = r.split("/", 1)
            parts.append(f'r{i}: repository(owner: {json.dumps(o)}, name: {json.dumps(n)}) '
                         '{ pullRequests(states: OPEN) { totalCount } issues(states: OPEN) { totalCount } }')
        try:
            out = subprocess.run(["gh", "api", "graphql", "-f", "query={ " + " ".join(parts) + " }"],
                                 capture_output=True, text=True, timeout=25).stdout
            data = (json.loads(out or "{}").get("data") or {})
        except Exception:
            return
        for i, r in enumerate(want):
            v = data.get(f"r{i}")
            g["counts"][r] = (v["pullRequests"]["totalCount"], v["issues"]["totalCount"]) if v else (-1, -1)
        g["t"] = now

    def _rebuild(self):
        rows = []
        with self._ilock:
            items = list(self._info.items())
        for p, i in items:
            if p in self.hidden:
                continue
            r = dict(i)
            r["pinned"] = p in self.pins
            pr, iss = self._gh["counts"].get(i["github"], (-1, -1)) if i["github"] else (-1, -1)
            r["prs"], r["issues"] = pr, iss
            rows.append(r)
        rows.sort(key=lambda r: (not r["pinned"], -r["act"]))
        self._json = json.dumps(rows)
        self.changed.emit()

    @Slot()
    def refresh(self):
        """Re-read every project's git state (async). Called when the WORK tab shows and every 60 s while it's up."""
        if self._busy:
            return
        self._busy = True

        def go():
            try:
                if not self.paths() or time.time() - self._scan_t > SCAN_TTL:
                    import extras
                    extras.Extras._scan_projects(self.x)          # same roots/logic as the launcher's "p …"
                    self._scan_t = time.time()
                ps = self.paths()
                res = {}
                for f in concurrent.futures.as_completed([self._pool.submit(self._one, p) for p in ps]):
                    try:
                        i = f.result()
                        res[i["path"]] = i
                    except Exception:
                        pass
                self._info = res
                self._rebuild()                                     # show git state now, gh counts follow
                repos = sorted({i["github"] for i in res.values() if i["github"] and i["path"] not in self.hidden})
                if repos:
                    before = dict(self._gh["counts"])
                    self._gh_counts(repos)
                    if self._gh["counts"] != before:
                        self._rebuild()
                elif self._gh["auth"] is None:
                    self._gh_counts([])
            finally:
                self._busy = False
        self._bg(go)

    def _refresh_one(self, p):
        try:
            i = self._pool.submit(self._one, p).result()
            with self._ilock:
                self._info[p] = i
            self._rebuild()
        except Exception:
            pass

    # ── QML API ───────────────────────────────────────────────────────────
    @Slot(result=str)
    def list(self):
        return self._json

    @Slot(result=str)
    def meta(self):
        return json.dumps({"gh": self._gh["auth"], "ghMissing": not shutil.which("gh"), "hidden": len([h for h in self.hidden if h in self._info]),
                           "busy": self._busy, "total": len(self._info)})

    def find(self, q):
        """Cached rows matching q (launcher use: no subprocess)."""
        rows = json.loads(self._json)
        q = q.lower().strip()
        return [r for r in rows if not q or q in r["name"].lower() or q in r["short"].lower()]

    @Slot(str)
    def details(self, p):
        def go():
            out = {"status": [], "log": [], "dev": ""}
            if os.path.isdir(os.path.join(p, ".git")):
                f1 = self._pool.submit(_git, p, "status", "--short")
                f2 = self._pool.submit(_git, p, "log", "-5", "--format=%h\x1f%ar\x1f%s")
                out["status"] = f1.result()[0].splitlines()[:30]
                out["log"] = [dict(zip(("h", "rel", "msg"), l.split("\x1f", 2))) for l in f2.result()[0].splitlines() if l.count("\x1f") == 2]
            d = self.devs.get(p)
            if d and os.path.isfile(d.get("log", "")):
                txt = _ANSI.sub("", _read(d["log"], 2_000_000))
                out["dev"] = "\n".join(txt.splitlines()[-8:])
            self.detailsReady.emit(p, json.dumps(out))
        self._bg(go)

    @Slot(str)
    def togglePin(self, p):
        if p in self.pins:
            self.pins.remove(p)
        else:
            self.pins.append(p)
        self._save()
        self._rebuild()

    @Slot(str)
    def hide(self, p):
        if p not in self.hidden:
            self.hidden.append(p)
        if p in self.pins:
            self.pins.remove(p)
        self._save()
        self._rebuild()

    @Slot()
    def unhideAll(self):
        self.hidden = []
        self._save()
        self._rebuild()

    @Slot(str)
    def openCode(self, p):
        ed = self.x.cfg.get("editor", "code") if isinstance(getattr(self.x, "cfg", None), dict) else "code"
        if shutil.which(ed):
            spawn(ed, p)
        else:
            self.toast.emit(f"{ed} not found — install: yay -S visual-studio-code-bin")

    @Slot(str)
    def terminal(self, p):
        t = self._term
        spawn(t, "--directory", p) if t == "kitty" else spawn(t, "--workdir", p)

    @Slot(str)
    def folder(self, p):
        spawn("dolphin", p) if shutil.which("dolphin") else spawn("xdg-open", p)

    @Slot(str)
    def github(self, p):
        i = self._info.get(p) or {}
        url = i.get("remote") or web_url(remote_url(p))
        if url:
            spawn("xdg-open", url)
        else:
            self.toast.emit("no origin remote")

    @Slot(str)
    def openLocal(self, p):
        i = self._info.get(p) or {}
        port = i.get("port") or 3000
        spawn("xdg-open", f"http://localhost:{port}")

    @Slot(str)
    def devToggle(self, p):
        self.devStop(p) if self._dev_alive(p) else self.devStart(p)

    @Slot(str)
    def devStart(self, p):
        if self._dev_alive(p):
            self.toast.emit(f"dev server already running · :{(self._info.get(p) or {}).get('port', '')}")
            return

        def go():
            st, pj = self._stack_of(p)
            script, cmd = dev_script(pj)
            if not script:
                self.toast.emit("no dev/start script in package.json")
                return
            pm = package_manager(p)
            if not shutil.which(pm):
                hint = {"pnpm": "npm i -g pnpm", "yarn": "npm i -g yarn", "bun": "curl -fsSL https://bun.sh/install | bash"}.get(pm, "sudo pacman -S npm")
                self.toast.emit(f"{pm} not installed — {hint}")
                return
            run = f"{pm} run {script}" if pm != "npm" or script != "start" else "npm start"
            if not os.path.isdir(os.path.join(p, "node_modules")):
                run = f"{pm} install && {run}"
            os.makedirs(DEVLOGS, exist_ok=True)
            name = os.path.basename(p.rstrip("/"))
            log = os.path.join(DEVLOGS, re.sub(r"[^\w.-]", "_", name) + ".log")
            try:
                with open(log, "w") as lf:
                    lf.write(f"$ {run}   ({p})\n")
                    lf.flush()
                    pr = subprocess.Popen(["bash", "-lc", run], cwd=p, stdin=subprocess.DEVNULL, stdout=lf, stderr=subprocess.STDOUT,
                                          start_new_session=True, env={**os.environ, "FORCE_COLOR": "0", "BROWSER": "none"})
                ct = psutil.Process(pr.pid).create_time()
            except Exception as e:
                self.toast.emit(f"dev server failed: {e}")
                return
            self.devs[p] = {"pid": pr.pid, "ct": ct, "log": log, "port": guess_port(p, st, cmd), "cmd": run}
            self._save()
            self.toast.emit(f"▶  {name}: {run}")
            self._refresh_one(p)
            for _ in range(20):                                  # pick up the real port once it prints its URL
                time.sleep(1.5)
                if not self._dev_alive(p):
                    self.toast.emit(f"{name}: dev server exited — see log")
                    break
                if _URL_RE.search(_ANSI.sub("", _read(log, 30000))):
                    break
            self._refresh_one(p)
        self._bg(go)

    @Slot(str)
    def devStop(self, p):
        d = self.devs.get(p)
        if d and self._dev_alive(p):
            try:
                os.killpg(d["pid"], signal.SIGTERM)             # only the process group we started
            except Exception:
                try:
                    os.kill(d["pid"], signal.SIGTERM)
                except Exception:
                    pass
            self.toast.emit(f"■  stopped {os.path.basename(p)} dev server")
        self._bg(lambda: (time.sleep(0.8), self._refresh_one(p)))

    @Slot(str)
    def devLog(self, p):
        d = self.devs.get(p)
        if not d or not os.path.isfile(d.get("log", "")):
            self.toast.emit("no dev log yet")
            return
        name = os.path.basename(p.rstrip("/"))
        if self._term == "kitty":
            spawn("kitty", "--title", f"{name} · dev", "--directory", p, "tail", "-n", "200", "-f", d["log"])
        else:
            spawn("xdg-open", d["log"])

    @Slot(str)
    def pull(self, p):
        name = os.path.basename(p.rstrip("/"))
        self.toast.emit(f"pulling {name}…")

        def go():
            out, rc, err = _git(p, "pull", "--ff-only", timeout=90)
            if rc == 0:
                last = (out.splitlines() or ["done"])[-1].strip()
                self.toast.emit(f"✓  {name}: {last[:80]}")
            else:
                self.toast.emit(f"✕  {name}: {(err.splitlines() or ['pull failed'])[-1][:100]}")
            self._refresh_one(p)
        self._bg(go)
