"""COBRA agent: the tools she can use on this computer, and the loop that lets her chain them.

The model gets these tools on every chat turn (Ollama tool calling). She calls one, sees the result,
decides the next step, and keeps going until the job is done, then writes a short summary.

Autonomy (config "agent_autonomy"):
  "ask"   risky things (rm, sudo, kill, shutdown, …) wait for your Allow / Deny in the chat   (default)
  "full"  everything runs without asking
Every file she writes or edits is backed up first to ~/.local/share/cobra-ai/backups/.
"""
import html, json, os, re, shutil, subprocess, sys, threading, time, urllib.parse, urllib.request

HOME = os.path.expanduser("~")
APP_DIR = os.path.dirname(os.path.realpath(__file__))
TOOLS = [
    ("run_command", "Run a bash command (sudo works) and get its output.", {"command": "bash command"}),
    ("read_file", "Read a text file or list a folder.", {"path": "path"}),
    ("write_file", "Create or overwrite a file.", {"path": "path", "content": "full content"}),
    ("edit_file", "Replace exact text in a file (read it first).", {"path": "path", "find": "exact old text", "replace": "new text"}),
    ("computer", "Desktop action in plain English: open app/site/folder, volume 40, brightness, wifi/bluetooth, music, "
                 "timer, reminder, close/switch app, play X on youtube.", {"action": "action"}),
    ("web_search", "Search the web.", {"query": "query"}),
    ("fetch_url", "Get a web page's text.", {"url": "URL"}),
    ("remember", "Save a lasting fact about the user.", {"fact": "fact, as the user ('I ...')"}),
    ("my_stuff", "Search the user's own things saved in COBRA: notes, journal, Planner tasks, client jobs (what was asked and done), "
                 "client notes and messages, payments, locker document titles, call notes. Use it for any question about what the "
                 "user did, has, owes, was told or wrote. Results carry dates.", {"query": "what to look for, e.g. 'Nova website october'"}),
    ("cobra", "Use COBRA's own features with a launcher command. mode 'run' does it, 'look' only reads info. Commands: "
              "'focus 50 label' / 'focus stop', 't call Ali friday' (task), 'r 5pm call mom' (reminder), 'n text' (note), "
              "'j text' (journal), 'habit gym', 'hours' (time per project this week), 'time' (today), 'ws name' (open workspace), "
              "'proj name', 'cl name' (look: a client's open jobs), 'jobs' (look: all open client jobs), 'pay' (look: unpaid payments), 'pay+ 45k logo from Ali' / 'pay+ 5000 to Hamza for rent' (add a payment), 'job+ client: text' (add a job), 'sites', 'updates', 'brief', 'timer 10m tea', 'ring phone', 's name' (snippet), 'vol 40', 'scenes'.",
     {"command": "the launcher command", "mode": "run or look"}),
    ("browser", "Use a web browser like a person: open sites, read pages, click, fill forms, log in. After each action you get "
                "the page's elements with refs (@e1, @e2 …); only use refs from the latest result.",
     {"do": "one command: 'open <url>', 'snapshot', 'click @e3', 'fill @e2 <text>', 'type @e2 <text>', 'press Enter', "
            "'select @e4 <option>', 'check @e5', 'get text @e5', 'scroll down', 'back', 'tab list'"}),
    ("desktop", "See and use open app windows like a person: list apps, look at a window's buttons and fields, press them, "
                "type into them. Open apps first with the computer tool.",
     {"do": "'apps', 'look <app name>', 'press <n>', 'type <n> <text>', 'read <n>', 'focus <n>' (n comes from the latest look)"}),
    ("restart_cobra", "Check your code for errors and restart COBRA to load your edits.", {}),
]
BROWSER_VERBS = {"open", "snapshot", "click", "dblclick", "fill", "type", "press", "select", "check", "uncheck", "hover", "focus",
                 "get", "scroll", "scrollintoview", "back", "forward", "reload", "wait", "find", "tab", "upload", "download",
                 "screenshot", "keyboard"}
BROWSER_CHANGES = {"open", "click", "dblclick", "fill", "type", "press", "select", "check", "uncheck", "back", "forward", "reload",
                   "scroll", "find", "tab", "upload", "keyboard"}
CAREFUL = re.compile(r"\b(buy|pay|purchase|order|checkout|place order|send|post|publish|tweet|reply|submit|delete|remove|trash|"
                     r"transfer|confirm|subscribe|unsubscribe|sign out|log ?out|uninstall|format|erase)\b", re.I)
SCHEMA = [{"type": "function", "function": {
    "name": n, "description": d,
    "parameters": {"type": "object", "properties": {k: {"type": "string", "description": v} for k, v in p.items()},
                   "required": [k for k in p if k != "mode"]}}}
    for n, d, p in TOOLS]

RISKY = re.compile(r"(^|[;&|`(]\s*|\b(sudo|pkexec|xargs)\s+)(rm|rmdir|shred|dd|mkfs\S*|wipefs|fdisk|parted|kill|pkill|killall|shutdown|"
                   r"reboot|poweroff|halt)\b|\bsudo\b|\bpkexec\b|\bchmod\s+-R\b|\bchown\b|\bgit\s+(push|reset\s+--hard|clean)\b|"
                   r"\b(pacman|yay|paru)\s+-R|\bsystemctl\s+(?!--user)(stop|disable|mask|restart)\b|\|\s*(ba|z)?sh\b|>\s*/dev/sd|"
                   r"\bmv\s+.*\s+/(etc|usr|boot)\b", re.I)


SMART = str.maketrans({"\u2018": "'", "\u2019": "'", "\u201c": '"', "\u201d": '"', "\u2013": "-", "\u2014": "-", "\u00a0": " "})


def expand(p):
    return os.path.realpath(os.path.expanduser(os.path.expandvars((p or "").strip().strip("'\""))))


RISKY_COBRA = re.compile(r"^\s*(kill|sms|send to phone|remove|uninstall|pkg\s+remove|docker\s+(rm|stop|kill)|svc\s+(stop|restart|disable)|"
                         r"(in|at)\s+.*\b(shutdown|reboot|poweroff|sleep|logout)\b|shutdown|reboot|logout)", re.I)


def is_risky(name, args):
    if name == "cobra":
        return (args.get("mode") or "run") != "look" and bool(RISKY_COBRA.search(args.get("command", "")))
    if name == "run_command":
        return bool(RISKY.search(args.get("command", "")))
    if name in ("write_file", "edit_file"):
        p = expand(args.get("path", ""))
        return not p.startswith(HOME + "/")                     # system files
    return False


def clip(s, n=3500):
    s = (s or "").strip()
    return s if len(s) <= n else s[:600] + f"\n…[{len(s) - n} chars cut]…\n" + s[-(n - 600):]


from PySide6.QtCore import QObject, Qt, Signal


class _Main(QObject):
    """Runs a function on the UI thread and waits for it (COBRA actions start QTimers / touch Qt objects)."""
    job = Signal(object)

    def __init__(self):
        super().__init__()
        self.job.connect(self._do, Qt.QueuedConnection)

    def _do(self, j):
        fn, box, ev = j
        try:
            box.append(fn())
        except Exception as e:
            box.append(e)
        finally:
            ev.set()

    def run(self, fn, timeout=30):
        if threading.current_thread() is threading.main_thread():
            return fn()
        box, ev = [], threading.Event()
        self.job.emit((fn, box, ev))
        if not ev.wait(timeout):
            raise TimeoutError("COBRA didn't respond")
        if isinstance(box[0], Exception):
            raise box[0]
        return box[0]


class Agent:
    def __init__(self, brain):
        self.br = brain
        self.x = brain.x
        self.backups = os.path.join(brain_dir(brain), "backups")
        self.main = _Main()
        self._snap, self._look, self.browser_used = "", "", False

    # ── tools ────────────────────────────────────────────────────────────
    def call(self, name, args):
        """Run a tool. Returns (result_text, ok)."""
        try:
            f = getattr(self, "t_" + name, None)
            if not f:
                return f"unknown tool {name}", False
            return f(**{k: v for k, v in (args or {}).items() if isinstance(k, str)})
        except TypeError as e:
            return f"bad arguments: {e}", False
        except Exception as e:
            return f"error: {e.__class__.__name__}: {e}", False

    def validate(self, name, args):
        """Catch made-up arguments before anything runs. Returns an error for the model, or ''."""
        spec = next((p for n, _, p in TOOLS if n == name), None)
        if spec is None:
            return f"there is no tool called {name}"
        miss = [k for k in spec if k != "mode" and not str((args or {}).get(k, "")).strip() and not (name == "write_file" and k == "content")]
        if miss:
            return f"{name} needs {', '.join(miss)}"
        if name in ("read_file", "edit_file"):
            p = expand(args.get("path", ""))
            if not os.path.exists(p):
                d = os.path.dirname(p)
                near = sorted(os.listdir(d))[:40] if os.path.isdir(d) else []
                return f"{p} doesn't exist." + (f" That folder has: {', '.join(near)}" if near else " Find the real path first (run_command: ls or find).")
            if name == "edit_file" and os.path.isdir(p):
                return f"{p} is a folder, not a file"
        return ""

    def t_run_command(self, command="", **_):
        if not command.strip():
            return "empty command", False
        command = command.translate(SMART)                       # small models like to type ’curly quotes’ into shell code
        cmd, timeout = command, 180
        if re.search(r"\bsudo\b", cmd):                          # no terminal here: use the graphical password prompt
            cmd = ["pkexec", "env", f"HOME={HOME}", "bash", "-c", re.sub(r"\bsudo\s+(-\S+\s+)*", "", command)]
            timeout = 900
        else:
            cmd = ["bash", "-lc", command]
        try:
            r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=timeout, cwd=HOME, stdin=subprocess.DEVNULL,
                               env={**os.environ, "PAGER": "cat", "GIT_PAGER": "cat", "SYSTEMD_PAGER": "", "TERM": "dumb"})
            out = (r.stdout + ("\n[stderr]\n" + r.stderr if r.stderr.strip() else "")).strip() or "(no output)"
            return clip(f"exit {r.returncode}\n{out}"), r.returncode == 0
        except subprocess.TimeoutExpired:
            return f"timed out after {timeout}s (for long-running programs, start them in the background with nohup … &)", False

    def t_my_stuff(self, query="", **_):
        import mystuff
        hits = mystuff.search(getattr(self.x, "ctx", {}) or {}, query, k=8)
        return (mystuff.as_context(hits) or f"Nothing in COBRA matches “{query}”."), True

    def t_read_file(self, path="", **_):
        p = expand(path)
        if os.path.isdir(p):
            return clip("\n".join(sorted(os.listdir(p))[:300]) or "(empty folder)"), True
        from brain import read_text
        t = read_text(p, 200_000) if not p.endswith((".py", ".qml", ".js", ".sh", ".json", ".md", ".txt", ".conf", ".css", ".html")) \
            else open(p, errors="replace").read()
        if len(t) > 14000:
            return t[:14000] + f"\n…[file continues, {len(t)} chars total; use run_command with sed -n 'A,Bp' to read more]", True
        return t or "(empty file)", True

    def backup(self, p):
        if os.path.exists(p):
            dst = os.path.join(self.backups, time.strftime("%Y%m%d-%H%M%S"), p.lstrip("/"))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(p, dst)
            return dst
        return ""

    def t_write_file(self, path="", content="", **_):
        p = expand(path)
        os.makedirs(os.path.dirname(p) or ".", exist_ok=True)
        b = self.backup(p)
        with open(p, "w") as f:
            f.write(content)
        return f"wrote {len(content)} chars to {p}" + (f" (old version backed up to {b})" if b else ""), True

    def t_edit_file(self, path="", find="", replace="", **_):
        p = expand(path)
        t = open(p, errors="replace").read()
        if find and find not in t and find.translate(SMART) in t:
            find, replace = find.translate(SMART), replace.translate(SMART)
        if not find or find not in t:
            near = ""
            key = (find or "").strip().splitlines()[0][:40] if (find or "").strip() else ""
            if key and key in t:
                i = t.index(key)
                near = f"\nClosest match around:\n{t[max(0, i - 200): i + 400]}"
            return "the 'find' text is not in the file (it must match exactly, including spaces)." + near, False
        b = self.backup(p)
        with open(p, "w") as f:
            f.write(t.replace(find, replace, 1))
        return f"edited {p} (backup: {b})", True

    def t_computer(self, action="", **_):
        steps, unknown = self.x.plan_local(action)
        if not steps:
            return f"couldn't map '{action}' to a desktop action; use run_command instead", False
        res = self.x.run_steps(steps, "done")
        return f"{res}: " + "; ".join(self.x.describe(s) for s in steps) + (f" (not understood: {', '.join(unknown)})" if unknown else ""), True

    def t_web_search(self, query="", **_):
        req = urllib.request.Request("https://html.duckduckgo.com/html/?q=" + urllib.parse.quote(query),
                                     headers={"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) Gecko/20100101 Firefox/130.0"})
        page = urllib.request.urlopen(req, timeout=15).read().decode("utf-8", "replace")
        out = []
        for m in re.finditer(r'class="result__a"[^>]*href="([^"]+)"[^>]*>(.*?)</a>.*?class="result__snippet"[^>]*>(.*?)</a>', page, re.S):
            url = m.group(1)
            if "uddg=" in url:
                url = urllib.parse.unquote(url.split("uddg=")[1].split("&")[0])
            strip = lambda s: html.unescape(re.sub(r"<[^>]+>", "", s)).strip()
            out.append(f"{strip(m.group(2))}\n{url}\n{strip(m.group(3))}")
            if len(out) >= 6:
                break
        return ("\n\n".join(out) or "no results"), bool(out)

    def t_fetch_url(self, url="", **_):
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (X11; Linux x86_64) Gecko/20100101 Firefox/130.0"})
        raw = urllib.request.urlopen(req, timeout=20).read(2_000_000).decode("utf-8", "replace")
        raw = re.sub(r"(?is)<(script|style|noscript|svg|head)[^>]*>.*?</\1>", " ", raw)
        txt = html.unescape(re.sub(r"<[^>]+>", " ", raw))
        txt = re.sub(r"[ \t]+", " ", re.sub(r"\n\s*\n+", "\n", txt)).strip()
        return clip(txt, 5000), True

    def t_remember(self, fact="", **_):
        self.br.addMemory(fact)
        return f"remembered: {fact}", True

    def t_cobra(self, command="", mode="run", **_):
        cmd = (command or "").strip()
        if not cmd:
            return "empty command", False
        srch = self.x.s
        items = srch._fast(cmd)
        if callable(items):
            items = srch._rank(items(), capped=False)
        items = [i for i in items if i.get("title") != "working…"]
        if not items:
            return f"COBRA has no result for '{cmd}'. Try another command (see the tool description) or run_command.", False
        listing = "\n".join(f"- {i['title']}" + (f" — {i['sub']}" if i.get("sub") else "") for i in items[:12])
        top = items[0]
        if (mode or "run").lower().startswith("look") or (top.get("action") or {}).get("type") in ("view", "fill", "noop", "requery"):
            return listing, True
        toasts = []
        grab = lambda t: toasts.append(str(t))
        sigs = [srch.toast, self.x.sys.toast]
        for sg in sigs:
            sg.connect(grab)
        try:
            res = self.main.run(lambda: srch.runMode(json.dumps(top), ""))
            for _ in range(15):                               # async actions report back via toasts
                if toasts:
                    break
                time.sleep(0.1)
        finally:
            for sg in sigs:
                try:
                    sg.disconnect(grab)
                except Exception:
                    pass
        said = "; ".join(t for t in toasts if t.strip() and t.strip() != "…")
        bad = said.startswith("!")
        if bad:
            return f"failed: {top['title']} ({said.lstrip('! ')})", False
        return f"OK, carried out now: {top['title']}" + (f" ({said})" if said else "") + ". Tell the user what you started/added.", True

    # ── browser (agent-browser: its own Chromium + profile, never your Chrome) ──
    def _ab(self, args, timeout=60):
        exe = shutil.which("agent-browser") or HOME + "/.npm-global/bin/agent-browser"
        base = [exe, "--session", "cobra", "--profile", os.path.join(brain_dir(self.br), "browser"), "--max-output", "9000"]
        if self.br.x.cfg.get("agent_browser_show"):
            base.append("--headed")
        self.browser_used = True
        try:
            r = subprocess.run(base + args, capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
        except FileNotFoundError:
            return "agent-browser isn't installed (npm i -g agent-browser && agent-browser install)", False
        except subprocess.TimeoutExpired:
            return "the browser took too long", False
        out = (r.stdout.strip() or r.stderr.strip())
        out = re.sub(r"\x1b\[[0-9;]*m", "", out)
        return out or "done", r.returncode == 0

    def t_browser(self, do="", **_):
        import shlex
        do = (do or "").translate(SMART).strip()
        try:
            parts = shlex.split(do)
        except ValueError:
            parts = do.split()
        if parts and parts[0] == "agent-browser":
            parts = parts[1:]
        if not parts:
            return "empty browser command", False
        verb = parts[0].lower()
        if verb in ("goto", "navigate", "go", "visit"):
            parts[0] = verb = "open"
        parts[0] = verb
        if verb == "open" and len(parts) > 1 and not re.match(r"^[a-z]+:", parts[1]):
            parts[1] = "https://" + parts[1]
        if verb not in BROWSER_VERBS:
            return f"unknown browser command '{verb}'. Use open, snapshot, click, fill, type, press, select, get, scroll, back, tab", False
        bad = [r for r in re.findall(r"@e\d+", " ".join(parts[1:])) if not self._has_ref(r)]
        if bad:
            return f"{', '.join(bad)} isn't on the latest page snapshot. Run 'snapshot' and use a ref from it.", False
        if verb == "snapshot" and len(parts) == 1:
            parts += ["-i", "-c"]
        out, ok = self._ab(parts)
        if ok and verb == "snapshot":
            self._snap = out
        elif ok and verb in BROWSER_CHANGES:
            snap, sok = self._ab(["snapshot", "-i", "-c"])
            if sok:
                self._snap = snap
                out = (out + "\n\n" if out.strip() and out.strip() != "done" else "") + "Page now:\n" + snap
        return clip(out, 6000), ok

    def _has_ref(self, ref):
        """Snapshots list refs as [ref=e3]; the model writes @e3."""
        return bool(re.search(r"(?:@|ref=)" + re.escape(ref.lstrip("@")) + r"\b", self._snap))

    def browser_close(self):
        if getattr(self, "browser_used", False):
            self.browser_used, self._snap = False, ""
            self._ab(["close"], timeout=20)

    # ── desktop apps (accessibility tree, see desktop_ax.py) ──
    def _a11y(self, on):
        bus = ["busctl", "--user"]
        try:
            if on:
                r = subprocess.run(bus + ["get-property", "org.a11y.Bus", "/org/a11y/bus", "org.a11y.Status", "IsEnabled"],
                                   capture_output=True, text=True, timeout=5)
                if "false" in r.stdout:
                    subprocess.run(bus + ["set-property", "org.a11y.Bus", "/org/a11y/bus", "org.a11y.Status", "IsEnabled", "b", "true"],
                                   timeout=5)
                    self._a11y_was_off = True
                    time.sleep(1.5)                                # apps publish their windows when it turns on
            elif getattr(self, "_a11y_was_off", False):
                subprocess.run(bus + ["set-property", "org.a11y.Bus", "/org/a11y/bus", "org.a11y.Status", "IsEnabled", "b", "false"],
                               timeout=5)
                self._a11y_was_off = False
        except Exception:
            pass

    def t_desktop(self, do="", **_):
        import shlex
        do = (do or "").translate(SMART).strip()
        try:
            parts = shlex.split(do)
        except ValueError:
            parts = do.split()
        if not parts:
            return "say apps, look <app>, press <n>, type <n> <text>, read <n> or focus <n>", False
        self._a11y(True)
        if parts[0].lower() in ("look", "see", "show"):
            self._look = ""
        try:
            r = subprocess.run([sys.executable, os.path.join(APP_DIR, "desktop_ax.py")] + parts, capture_output=True, text=True,
                               timeout=40, stdin=subprocess.DEVNULL)
        except subprocess.TimeoutExpired:
            return "the app didn't answer in time", False
        out = r.stdout.strip() or r.stderr.strip()[-800:]
        if parts[0].lower() in ("look", "see", "show") and r.returncode == 0:
            self._look = out
        return clip(out, 6000), r.returncode == 0

    def task_done(self):
        """End of a task: close the browser and put accessibility back how it was, so nothing keeps running."""
        self.browser_close()
        self._a11y(False)

    def risky(self, name, args):
        """is_risky plus: clicking something like Buy / Send / Delete in a page or app."""
        if is_risky(name, args):
            return True
        do = (args or {}).get("do", "")
        if name == "browser":
            m = re.match(r"\s*(click|dblclick|press|find)\b(.*)", do, re.I)
            if m:
                ref = re.search(r"@e\d+", m.group(2))
                line = next((l for l in self._snap.splitlines()
                             if ref and re.search(r"(?:@|ref=)" + re.escape(ref.group()[1:]) + r"\b", l)), "")
                return bool(CAREFUL.search(line or m.group(2)))
        if name == "desktop":
            m = re.match(r"\s*(press|click)\s+(\d+)", do, re.I)
            if m:
                line = next((l for l in getattr(self, "_look", "").splitlines() if l.startswith(f"[{m.group(2)}]")), "")
                return bool(CAREFUL.search(line))
        return False

    def t_restart_cobra(self, **_):
        problems = check_app()
        if problems:
            return "NOT restarted, your code has errors. Fix them, then call restart_cobra again:\n" + clip(problems, 2500), False
        self.br.restartSoon()
        return "code checks passed; COBRA restarts in a moment", True


def brain_dir(brain):
    from brain import AI_DIR
    return AI_DIR


def check_app():
    """Compile every Python file and render the app offscreen. Returns '' when healthy, else the errors."""
    errs = []
    for f in os.listdir(APP_DIR):
        if f.endswith(".py"):
            try:
                compile(open(os.path.join(APP_DIR, f)).read(), f, "exec")
            except SyntaxError as e:
                errs.append(f"{f}:{e.lineno}: {e.msg}")
    if errs:
        return "\n".join(errs)
    tmp = f"/tmp/cobra-check-{os.getpid()}"
    os.makedirs(tmp, exist_ok=True)
    env = {**os.environ, "QT_QPA_PLATFORM": "offscreen", "HUD_COMMAND_SOCK": f"{tmp}/s.sock", "HUD_COMMAND_AI_DIR": f"{tmp}/ai",
           "HUD_COMMAND_GRAB": f"{tmp}/out.png|ai|"}
    try:
        r = subprocess.run([sys.executable, os.path.join(APP_DIR, "app.py")], capture_output=True, text=True, timeout=60, env=env)
        bad = [l for l in (r.stderr + r.stdout).splitlines()
               if re.search(r"(\.qml:\d+|Traceback|Error|error:|is not defined|Cannot assign|Unable to assign)", l)
               and "propagateSize" not in l and "Cannot open: file:" not in l]
        if r.returncode != 0 or not os.path.exists(f"{tmp}/out.png") or bad:
            return "\n".join(bad[-30:]) or f"app exited with code {r.returncode}"
        return ""
    except subprocess.TimeoutExpired:
        return "app did not finish starting within 60 s"
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def describe(name, args):
    a = args or {}
    return {"run_command": lambda: "$ " + a.get("command", ""),
            "read_file": lambda: "read " + a.get("path", ""),
            "write_file": lambda: "write " + a.get("path", ""),
            "edit_file": lambda: "edit " + a.get("path", ""),
            "computer": lambda: a.get("action", ""),
            "web_search": lambda: "search: " + a.get("query", ""),
            "fetch_url": lambda: "open " + a.get("url", ""),
            "remember": lambda: "remember: " + a.get("fact", ""),
            "my_stuff": lambda: "look in my stuff: " + a.get("query", ""),
            "cobra": lambda: ("look: " if (a.get("mode") or "run").startswith("look") else "") + a.get("command", ""),
            "browser": lambda: "browser: " + a.get("do", ""),
            "desktop": lambda: "app: " + a.get("do", ""),
            "restart_cobra": lambda: "check my code and restart COBRA"}.get(name, lambda: f"{name} {json.dumps(a)[:120]}")()
