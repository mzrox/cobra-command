"""COBRA Command — the Settings tab's backend (context property `cfg`).

Everything lives in the shared extras config (~/.config/hud-command/config.json): we edit the same dict
the rest of the app reads (extras.cfg, also used live by LocalAI) and save it with extras.save_json.
All Ollama calls run in threads and report back through Signals — nothing here blocks the UI thread.
"""
import json, os, re, shutil, subprocess, threading, time, urllib.request

from PySide6.QtCore import QObject, Property, Signal, Slot

from system import HOME
from extras import CONFIG, save_json

APP_DIR = os.path.dirname(os.path.realpath(__file__))
AUTOSTART = f"{HOME}/.config/autostart/hud-command.desktop"
BACKUP = f"{HOME}/.local/share/hud-command-backup"
AUTOSTART_DEFAULT = ("[Desktop Entry]\nType=Application\nName=COBRA Command (background)\n"
                     f"Exec={HOME}/.local/bin/cobra --hidden\nIcon=utilities-terminal\nNoDisplay=true\nX-KDE-autostart-phase=2\n")
ACCENTS = ["#22d3ee", "#a78bfa", "#f472b6", "#34d399", "#ffb547", "#60a5fa"]
ACCENTS2 = ["system", "vermilion", "cobalt", "jade", "iris", "amber"]   # v2 accents (app.py ACCENTS2 holds the colours); system = KDE accent
ACCENTS2_FALLBACK = {"system": "#22d3ee", "vermilion": "#f7693b", "cobalt": "#5b8cff", "jade": "#2fc79a", "iris": "#a07cff", "amber": "#f0b43c"}
UI_VERSIONS = ["v2", "v1"]
KEEP = ["5m", "30m", "2h"]
# v2 glass window: KWin Better Blur blurs every window except the classes listed here; glass on = take COBRA off the list.
KWINRC = os.environ.get("HUD_KWINRC") or f"{HOME}/.config/kwinrc"
BLUR_GROUP, BLUR_KEY, BLUR_EFFECT, WM_CLASS = "Effect-better-blur-dx", "WindowClasses", "better_blur_dx", "hud-command"
TEST = bool(os.environ.get("HUD_COMMAND_AI_DIR"))               # test instance: never touch the real kwinrc / KWin


class Settings(QObject):
    changed = Signal()
    psReady = Signal(str)                 # {"ok": bool, "gb": float, "models": [{"name", "gb"}]}
    toast = Signal(str)

    def __init__(self, extras, brain, accent_now):
        super().__init__()
        self.x = extras
        self.brain = brain
        self._accent_now = accent_now                  # the accent this process started with (THEME["cyan"])
        self._unloading = False
        brain.changed.connect(self.changed)            # model / autonomy picked elsewhere → refresh
        from backup import Backup                      # Privacy panel: vault + encrypted backups (QML: cfg.privacy)
        self._privacy = Backup(extras)
        self._privacy.toast.connect(self.toast)

    def _get_privacy(self):
        return self._privacy

    privacy = Property(QObject, _get_privacy, constant=True)

    # ── helpers ──────────────────────────────────────────────────────────
    @property
    def cfg(self):
        return self.x.cfg

    def _save(self):
        save_json(CONFIG, self.cfg)
        self.changed.emit()

    def _url(self):
        return self.brain.ai.url

    def _bg(self, fn):
        threading.Thread(target=fn, daemon=True).start()

    def _ps(self):
        d = json.load(urllib.request.urlopen(self._url() + "/api/ps", timeout=3))
        return d.get("models", [])

    # ── appearance ───────────────────────────────────────────────────────
    def _accent(self):
        return self.cfg.get("accent", ACCENTS[0])

    def _accent_running(self):
        return self._accent_now

    def _reduce(self):
        return bool(self.cfg.get("reduce_motion", False))

    accent = Property(str, _accent, notify=changed)
    accentRunning = Property(str, _accent_running, constant=True)
    reduceMotion = Property(bool, _reduce, notify=changed)

    @Slot(str)
    def setAccent(self, hexc):
        hexc = hexc.strip().lower()
        if not re.fullmatch(r"#[0-9a-f]{6}", hexc):
            return
        self.cfg["accent"] = hexc
        self._save()

    @Slot(bool)
    def setReduceMotion(self, on):
        self.cfg["reduce_motion"] = bool(on)
        self._save()

    # v2 appearance (all apply after a restart; QML compares with t.accentName / t.glass to show "Restart to apply")
    def _accent2(self):
        v = self.cfg.get("accent2", "vermilion")
        return v if v in ACCENTS2 else "system"

    def _glass(self):
        return bool(self.cfg.get("glass", False))

    def _ui_version(self):
        v = self.cfg.get("ui_version", "v1")
        return v if v in UI_VERSIONS else "v1"

    def _swatches(self):
        """[{key, label, hex}] — colours from app.py ACCENTS2 (the single source) when it's the running script."""
        import sys
        src = getattr(sys.modules.get("__main__"), "ACCENTS2", None) or {}
        return json.dumps([{"key": k, "label": "Match system" if k == "system" else k.capitalize(), "hex": (src[k][0] if k in src else ACCENTS2_FALLBACK[k])} for k in ACCENTS2])

    accent2 = Property(str, _accent2, notify=changed)
    accentSwatches = Property(str, _swatches, constant=True)
    glass = Property(bool, _glass, notify=changed)
    uiVersion = Property(str, _ui_version, notify=changed)

    @Slot(str)
    def setAccent2(self, name):
        if name in ACCENTS2:
            self.cfg["accent2"] = name
            self._save()

    @Slot(str)
    def setUiVersion(self, v):
        if v in UI_VERSIONS:
            self.cfg["ui_version"] = v
            self._save()

    @Slot(bool)
    def setGlass(self, on):
        self.cfg["glass"] = bool(on)
        self._save()
        self._bg(lambda: self._apply_blur(bool(on)))

    def _apply_blur(self, on):
        """Worker thread. Glass on → remove hud-command from Better Blur's excluded classes (off → add it back), reload the effect."""
        if TEST and not os.environ.get("HUD_KWINRC"):
            return
        try:
            r = subprocess.run(["kreadconfig6", "--file", KWINRC, "--group", BLUR_GROUP, "--key", BLUR_KEY],
                               capture_output=True, text=True, timeout=10)
            classes = [c for c in r.stdout.splitlines() if c.strip()]
            want = [c for c in classes if c != WM_CLASS] + ([] if on else [WM_CLASS])
            if want != classes:
                if os.path.exists(KWINRC):
                    os.makedirs(BACKUP, exist_ok=True)
                    shutil.copy2(KWINRC, f"{BACKUP}/kwinrc.{time.strftime('%Y%m%d-%H%M%S')}")
                subprocess.run(["kwriteconfig6", "--file", KWINRC, "--group", BLUR_GROUP, "--key", BLUR_KEY, "\n".join(want)],
                               capture_output=True, timeout=10, check=True)
            if not TEST:
                q = ["qdbus6", "org.kde.KWin", "/Effects"]
                subprocess.run(q + ["org.kde.kwin.Effects.unloadEffect", BLUR_EFFECT], capture_output=True, timeout=10)
                subprocess.run(q + ["org.kde.kwin.Effects.loadEffect", BLUR_EFFECT], capture_output=True, timeout=10)
            self.toast.emit("glass on — restart COBRA to apply" if on else "glass off — restart COBRA to apply")
        except (OSError, subprocess.SubprocessError) as e:
            self.toast.emit(f"!  couldn't update the KWin blur list ({e.__class__.__name__})")

    def _bg_updates(self):
        return bool(self.cfg.get("bg_updates", True))

    bgUpdates = Property(bool, _bg_updates, notify=changed)

    @Slot(bool)
    def setBgUpdates(self, on):
        self.cfg["bg_updates"] = bool(on)
        self._save()

    # ── AI ───────────────────────────────────────────────────────────────
    def _chat(self):
        return self.brain.chat_model

    def _fast(self):
        return self.cfg.get("fast_model", "huihui_ai/qwen3.5-abliterated:2B-q8_0") or ""

    def _keep(self):
        return self.cfg.get("ai_keep_alive") or "30m"

    chatModel = Property(str, _chat, notify=changed)
    fastModel = Property(str, _fast, notify=changed)
    keepAlive = Property(str, _keep, notify=changed)

    @Slot(str)
    def setFastModel(self, name):
        self.cfg["fast_model"] = name                  # "" = always use the smart model
        self._save()
        self.toast.emit(f"fast brain → {name or 'same as smart model'}")

    @Slot(str)
    def setKeepAlive(self, v):
        if v in KEEP:
            self.cfg["ai_keep_alive"] = v              # LocalAI reads this dict live: applies from the next message
            self._save()

    @Slot()
    def psAsync(self):
        def go():
            try:
                ms = self._ps()
                out = [{"name": m.get("name", ""), "gb": round(m.get("size", 0) / 1e9, 1)} for m in ms]
                self.psReady.emit(json.dumps({"ok": True, "gb": round(sum(m.get("size", 0) for m in ms) / 1e9, 1), "models": out}))
            except Exception:
                self.psReady.emit(json.dumps({"ok": False, "gb": 0, "models": []}))
        self._bg(go)

    @Slot()
    def unloadAsync(self):
        if self._unloading:
            return
        self._unloading = True

        def go():
            n = 0
            try:
                for m in self._ps():
                    body = json.dumps({"model": m.get("name") or m.get("model"), "keep_alive": 0}).encode()
                    req = urllib.request.Request(self._url() + "/api/generate", data=body, headers={"Content-Type": "application/json"})
                    urllib.request.urlopen(req, timeout=20).read()
                    n += 1
                self.toast.emit(f"AI models unloaded ({n}) — RAM freed" if n else "no AI models were loaded")
            except Exception as e:
                self.toast.emit(f"!  couldn't reach Ollama ({e.__class__.__name__})")
            self._unloading = False
            time.sleep(0.5)
            self.psAsync()
        self._bg(go)

    # ── startup ──────────────────────────────────────────────────────────
    def _autostart(self):
        try:
            with open(AUTOSTART) as f:
                txt = f.read()
        except OSError:
            return False
        return not re.search(r"^\s*Hidden\s*=\s*true\s*$", txt, re.M | re.I)

    autostart = Property(bool, _autostart, notify=changed)

    @Slot(bool)
    def setAutostart(self, on):
        """Same mechanism as before: ~/.config/autostart/hud-command.desktop. Off = Hidden=true (XDG spec), file kept."""
        try:
            txt = open(AUTOSTART).read() if os.path.exists(AUTOSTART) else AUTOSTART_DEFAULT
            if os.path.exists(AUTOSTART):
                os.makedirs(BACKUP, exist_ok=True)
                shutil.copy2(AUTOSTART, f"{BACKUP}/hud-command.desktop.{time.strftime('%Y%m%d-%H%M%S')}")
            lines = [ln for ln in txt.splitlines() if not re.match(r"\s*Hidden\s*=", ln, re.I)]
            if not on:
                lines.append("Hidden=true")
            os.makedirs(os.path.dirname(AUTOSTART), exist_ok=True)
            with open(AUTOSTART + ".tmp", "w") as f:
                f.write("\n".join(lines) + "\n")
            os.replace(AUTOSTART + ".tmp", AUTOSTART)
            self.toast.emit("COBRA starts at login" if on else "COBRA won't start at login")
        except OSError as e:
            self.toast.emit(f"!  couldn't change autostart ({e.strerror})")
        self.changed.emit()

    # ── about ────────────────────────────────────────────────────────────
    def _about(self):
        mf = self.brain.mf
        from brain import AI_DIR
        return json.dumps({
            "appDir": APP_DIR, "dataDir": AI_DIR, "config": CONFIG,
            "hardware": f"{mf.get('cpu', '')}  ·  {mf.get('ram', '?')} GB RAM",
            "system": f"{mf.get('os', '')}  ·  {mf.get('desktop', '')}  ·  kernel {mf.get('kernel', '')}",
            "host": mf.get("host", ""),
        })

    about = Property(str, _about, constant=True)
