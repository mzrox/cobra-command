#!/usr/bin/env python3
"""COBRA Command — one window for everything (Meta+Space).

Usage: app.py [--hidden]      --hidden starts resident without showing (autostart)
A second launch toggles the running window instantly (via a Unix socket).
"""
import mimetypes, os, socket, sys

HERE = os.path.dirname(os.path.realpath(__file__))
SOCK = os.environ.get("HUD_COMMAND_SOCK") or os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "hud-command.sock")


def poke(msg):
    """Tell a running instance what to do. True if one answered."""
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(0.4)
        s.connect(SOCK)
        s.sendall(msg.encode())
        s.close()
        return True
    except OSError:
        return False


SKILL = sys.argv[sys.argv.index("--skill") + 1] if "--skill" in sys.argv[:-1] else ""
if __name__ == "__main__" and SKILL:
    if poke("skill " + SKILL):
        sys.exit(0)
    sys.argv.append("--hidden")                                # not running: start resident, then run the skill
elif __name__ == "__main__" and "--hidden" not in sys.argv:
    if poke("toggle " + os.environ.get("XDG_ACTIVATION_TOKEN", "")):
        sys.exit(0)

sys.path.insert(0, HERE)
from PySide6.QtCore import QObject, QSize, Qt, QUrl, Signal, Slot  # noqa: E402
from PySide6.QtGui import QGuiApplication, QIcon, QPixmap, QPainter, QColor, QFont  # noqa: E402
from PySide6.QtNetwork import QLocalServer  # noqa: E402
from PySide6.QtQml import QQmlApplicationEngine  # noqa: E402
from PySide6.QtQuick import QQuickImageProvider  # noqa: E402

from system import System, sh  # noqa: E402
from search import Search  # noqa: E402
from pim import Pim  # noqa: E402
from brain import Brain  # noqa: E402
from focus import Focus  # noqa: E402
from settings import Settings  # noqa: E402
from projects import Projects  # noqa: E402
from sites import Sites  # noqa: E402
from timetrack import TimeTrack  # noqa: E402
from workspaces import Workspaces  # noqa: E402
from voice import Voice  # noqa: E402
from syscare import SysCare  # noqa: E402
from phone import Phone  # noqa: E402
from briefing import Briefing  # noqa: E402
from shots import Shots  # noqa: E402
from journal import Journal  # noqa: E402
from docs import Docs  # noqa: E402
from clients import Clients  # noqa: E402
from payments import Payments  # noqa: E402
from calls import Calls  # noqa: E402
from places import Places  # noqa: E402
from openapps import OpenApps  # noqa: E402
from convert import Convert  # noqa: E402

THEME = {
    "base": "#080b10", "panel": "#0d131b", "raised": "#121a24", "line": "#1a2430",
    "ice": "#eef5fb", "soft": "#b7c6d4", "muted": "#6e7f93", "faint": "#3a4757",
    "cyan": "#22d3ee", "red": "#ff4d6d", "amber": "#ffb547", "green": "#34d399",
    "sans": "Inter", "mono": "JetBrainsMono Nerd Font Mono",
}


def _apply_accent():
    """Settings → Appearance: the accent (THEME["cyan"] is the accent everywhere) comes from config 'accent'.
    accentRgb = the same colour as 0-1 floats, for QML tints: Qt.rgba(c.accentRgb[0], c.accentRgb[1], c.accentRgb[2], a)."""
    import json, re
    try:
        with open(os.path.expanduser("~/.config/hud-command/config.json")) as f:
            acc = str(json.load(f).get("accent", "")).strip().lower()
    except Exception:
        acc = ""
    if re.fullmatch(r"#[0-9a-f]{6}", acc):
        THEME["cyan"] = acc
    h = THEME["cyan"]
    THEME["accentRgb"] = [round(int(h[i:i + 2], 16) / 255, 3) for i in (1, 3, 5)]
    mix = lambda t, k: "#" + "".join(f"{round(v * 255 + (t - v * 255) * k):02x}" for v in THEME["accentRgb"])
    THEME["accentHover"] = mix(255, 0.3)               # lighter, for hovered filled buttons
    THEME["accentPress"] = mix(0, 0.18)                # darker, for pressed filled buttons


_apply_accent()

# ── v2 "Signal" design tokens (see DESIGN.md). QML reads them as `t`. ──────────────────────────────
ACCENTS2 = {                       # name → (accent, hover, pressed)  — OKLCH-derived
    "vermilion": ("#f7693b", "#ff8755", "#db4d29"),
    "cobalt":    ("#5b8cff", "#7ba3ff", "#3f6fe0"),
    "jade":      ("#2fc79a", "#55d8b0", "#1fa97f"),
    "iris":      ("#a07cff", "#b598ff", "#8660e6"),
    "amber":     ("#f0b43c", "#f6c763", "#d39a24"),
}
THEME2 = {
    "bg": "#0e0c0b", "rail": "#141110", "surface": "#181514", "raised": "#231f1e", "overlay": "#211d1c",
    "line": "#12f6f2f1", "lineStrong": "#1ff6f2f1",
    "ink": "#f6f2f1", "ink2": "#c1bcbb", "ink3": "#989291", "ink4": "#6d6866",
    "onAccent": "#16100f", "success": "#52cd86", "warning": "#f0bb3b", "danger": "#f84e5d", "info": "#65b2f1",
    "sans": "Inter", "mono": "JetBrainsMono Nerd Font Mono", "icons": "lucide",
    "fsDisplay": 26, "fsTitle": 16, "fsHeading": 14, "fsBody": 13, "fsSmall": 12, "fsMicro": 11, "fsReadout": 24,
    "s1": 4, "s2": 8, "s3": 12, "s4": 16, "s5": 20, "s6": 24, "s8": 32, "s10": 40, "gap": 10,
    "r1": 4, "r2": 6, "r3": 8, "r4": 12,
    "fast": 90, "med": 160, "slow": 200,
}


def _system_accent():
    """The desktop's accent: KDE kdeglobals [Colors:Selection] BackgroundNormal (falls back to cyan)."""
    import configparser
    rgb = (34, 211, 238)
    try:
        cp = configparser.ConfigParser(interpolation=None, strict=False)
        cp.read(os.path.expanduser("~/.config/kdeglobals"))
        rgb = tuple(int(x) for x in cp.get("Colors:Selection", "BackgroundNormal").split(",")[:3])
    except Exception:
        pass
    mix = lambda t, k: "#" + "".join(f"{round(v + (t - v) * k):02x}" for v in rgb)
    return ("#" + "".join(f"{v:02x}" for v in rgb), mix(255, 0.25), mix(0, 0.18))


ACCENTS2 = {"system": _system_accent(), **ACCENTS2}     # "Match system" first: follows the KDE accent colour


def _apply_theme2():
    import json as _j
    try:
        cfg = _j.load(open(os.path.expanduser("~/.config/hud-command/config.json")))
    except Exception:
        cfg = {}
    a = ACCENTS2.get(cfg.get("accent2", "system"), ACCENTS2["system"])
    THEME2.update(accent=a[0], accentHi=a[1], accentLo=a[2], accentName=cfg.get("accent2", "system"),
                  glass=bool(cfg.get("glass", False)), accents=list(ACCENTS2))
    try:
        THEME2["glyph"] = _j.load(open(os.path.join(HERE, "qml-v2", "assets", "lucide-codepoints.json")))
    except Exception:
        THEME2["glyph"] = {}


_apply_theme2()


def ui_dir():
    """Which frontend to load: config 'ui_version' ("v2" new, "v1" previous look) — env HUD_UI overrides."""
    import json as _j
    v = os.environ.get("HUD_UI")
    if not v:
        try:
            v = _j.load(open(os.path.expanduser("~/.config/hud-command/config.json"))).get("ui_version", "v1")
        except Exception:
            v = "v1"
    d = {"v2": "qml-v2", "v1": "qml"}.get(v, "qml")
    return d if os.path.exists(os.path.join(HERE, d, "Main.qml")) else "qml"


class Icons(QQuickImageProvider):
    """image://icon/<theme-name | /abs/path | mime:/file/path>"""

    def __init__(self):
        super().__init__(QQuickImageProvider.Pixmap)
        self.cache = {}

    def requestPixmap(self, ident, size, requested):
        px = requested.width() if requested.width() > 0 else 48
        key = (ident, px)
        if key in self.cache:
            return self.cache[key]
        icon = QIcon()
        if ident.startswith("mime:"):
            mt = mimetypes.guess_type(ident[5:])[0] or ""
            names = ["folder"] if os.path.isdir(ident[5:]) else [mt.replace("/", "-"), (mt.split("/")[0] + "-x-generic") if mt else "", "text-x-generic"]
            for n in names:
                if n and QIcon.hasThemeIcon(n):
                    icon = QIcon.fromTheme(n); break
        elif ident.startswith("/"):
            icon = QIcon(ident)
        else:
            icon = QIcon.fromTheme(ident)
            if icon.isNull():
                for alt in (ident.lower(), ident.split(".")[-1].lower(), "application-x-executable"):
                    if QIcon.hasThemeIcon(alt):
                        icon = QIcon.fromTheme(alt); break
        pm = icon.pixmap(QSize(px, px)) if not icon.isNull() else QPixmap()
        if pm.isNull():
            pm = QPixmap(px, px); pm.fill(Qt.transparent)
        self.cache[key] = pm
        return pm


class Shell(QObject):
    """Window plumbing the QML talks to."""
    toggleRequested = Signal()
    showRequested = Signal()

    @Slot(str)
    def setActivationToken(self, tok):
        if tok:
            os.environ["XDG_ACTIVATION_TOKEN"] = tok


def main():
    os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Basic")
    QGuiApplication.setDesktopFileName("hud-command")
    app = QGuiApplication(sys.argv)
    if not (os.environ.get("HUD_COMMAND_GRAB") or os.environ.get("HUD_COMMAND_PROFILE") or os.environ.get("HUD_COMMAND_SOCK")
            or os.environ.get("HUD_COMMAND_AI_DIR")):
        import vault
        vault.startup()                                  # one-time vault setup + encrypt plain private files (idempotent, real app only)
    app.setApplicationName("COBRA Command")
    app.setQuitOnLastWindowClosed(False)
    QIcon.setThemeSearchPaths([os.path.expanduser("~/.local/share/icons"), os.path.expanduser("~/.icons"), "/usr/share/icons", "/usr/share/pixmaps"])
    QIcon.setThemeName(sh("kreadconfig6", "--group", "Icons", "--key", "Theme") or "breeze-dark")
    QIcon.setFallbackThemeName("breeze-dark")
    app.setWindowIcon(QIcon.fromTheme("utilities-terminal"))

    system = System()
    pim = Pim()
    search = Search(system, pim)
    brain = Brain(search.x)
    search.x.brain = brain
    shell = Shell()
    focus = Focus(system)
    cfg = Settings(search.x, brain, THEME["cyan"])
    cfg.toast.connect(system.toast)
    focus.toast.connect(system.toast)
    feats = {ctx: cls(search.x) for ctx, cls in (("proj", Projects), ("sites", Sites), ("tt", TimeTrack), ("wsp", Workspaces), ("voice", Voice), ("care", SysCare), ("phone", Phone), ("brief", Briefing), ("shots", Shots), ("journal", Journal), ("docs", Docs), ("clients", Clients), ("pay", Payments), ("calls", Calls), ("places", Places), ("openapps", OpenApps), ("conv", Convert))}
    for o in feats.values():
        o.toast.connect(system.toast)

    srv = QLocalServer()
    QLocalServer.removeServer(SOCK)
    srv.listen(SOCK)

    def on_conn():
        c = srv.nextPendingConnection()

        def read():
            msg = bytes(c.readAll()).decode(errors="ignore").strip()
            if not msg:
                return
            cmd, _, arg = msg.partition(" ")
            if cmd == "skill":
                brain.runSkill(arg.strip())
                return
            if cmd == "shotjob":                                 # Meta+Shift+J: screenshot straight into a client job
                feats["clients"].shotJob()
                return
            if cmd == "voice":                                   # push-to-talk hotkey: "voice start|stop|toggle"
                if hasattr(feats["voice"], "command"):
                    feats["voice"].command(arg.strip())
                return
            if cmd in ("toggle", "show"):
                shell.setActivationToken(arg.strip())
            if cmd == "toggle":
                shell.toggleRequested.emit()
            elif cmd == "show":
                shell.showRequested.emit()
            elif cmd == "view" and arg.strip():                  # "view work" → switch tab (also handy for scripts)
                eng.rootObjects()[0].setProperty("view", arg.strip())
                shell.showRequested.emit()
            elif cmd == "quit":
                app.quit()
        c.readyRead.connect(read)
        if c.bytesAvailable():
            read()
    srv.newConnection.connect(on_conn)

    def _pick_shot_job():
        from PySide6.QtCore import QMetaObject, Q_ARG
        shell.showRequested.emit()
        QMetaObject.invokeMethod(eng.rootObjects()[0], "openPalette", Q_ARG("QVariant", "shot → "))
    feats["clients"].shotReady.connect(_pick_shot_job)

    from PySide6.QtGui import QFontDatabase
    fid = QFontDatabase.addApplicationFont(os.path.join(HERE, "qml-v2", "assets", "lucide.ttf"))
    fams = QFontDatabase.applicationFontFamilies(fid) if fid >= 0 else []
    if fams:
        THEME2["icons"] = fams[0]                          # Lucide icon font for the v2 frontend
    eng = QQmlApplicationEngine()
    eng.addImageProvider("icon", Icons())
    ctx = eng.rootContext()
    search.x.ctx = {"pim": pim, "search": search, "sys": system, "ai": brain, "pomo": focus, "cfg": cfg, **feats}
    # `t` must be a real QObject (QQmlPropertyMap): a Python dict context property is converted to a JS object on EVERY read
    # (~1.3 ms each with the icon table). Icons come from qml-v2/Glyphs.js instead.
    import warnings
    warnings.filterwarnings("ignore", message=".*QQmlPropertyMap.*", category=DeprecationWarning)
    from PySide6.QtQml import QQmlPropertyMap
    tmap = QQmlPropertyMap(); app._tmap = tmap
    for k, v in THEME2.items():
        if k != "glyph":
            tmap.insert(k, v)
    cmap = QQmlPropertyMap(); app._cmap = cmap         # same fix for the v1 theme
    for k, v in THEME.items():
        cmap.insert(k, v)
    for name, obj in [("c", cmap), ("t", tmap), ("pim", pim), ("search", search), ("sys", system), ("shell", shell), ("ai", brain), ("pomo", focus),
                      ("cfg", cfg)] + list(feats.items()):
        ctx.setContextProperty(name, obj)
    ctx.setContextProperty("startHidden", "--hidden" in sys.argv)
    eng.load(QUrl.fromLocalFile(os.path.join(HERE, ui_dir(), "Main.qml")))
    if not eng.rootObjects():
        sys.exit(1)
    if SKILL:
        from PySide6.QtCore import QTimer
        QTimer.singleShot(1500, lambda: brain.runSkill(SKILL))
    brain.toast.connect(lambda t: print("COBRA:", t, flush=True))
    from PySide6.QtCore import QEvent

    def _clear_hover(vis, root=eng.rootObjects()[0]):
        if not vis:                                      # hidden mid-hover: drop every hover state so nothing is lit when reopened
            QGuiApplication.sendEvent(root, QEvent(QEvent.Leave))
    eng.rootObjects()[0].visibleChanged.connect(_clear_hover)
    if os.environ.get("HUD_COMMAND_HOVERLOG"):          # dev: record why hover disappears (see hoverlog.py)
        import hoverlog
        hoverlog.start(app, eng.rootObjects()[0])
    if os.environ.get("HUD_COMMAND_PROFILE"):           # dev: find what freezes the UI thread (see devprof.py)
        import devprof
        devprof.start(app, eng.rootObjects()[0])
    grab = os.environ.get("HUD_COMMAND_GRAB")           # dev: "out.png|view|query" → render offscreen and quit
    if grab:
        from PySide6.QtCore import QTimer
        out, view, query = (grab.split("|") + ["", ""])[:3]
        root = eng.rootObjects()[0]

        def step1():
            root.setProperty("view", view or "home")
            if query == "!":                             # "!" = the empty palette (suggestions)
                from PySide6.QtCore import QMetaObject, Q_ARG
                QMetaObject.invokeMethod(root, "openPalette", Q_ARG("QVariant", ""))
            elif query.startswith("prop:"):                 # dev: "prop:objectName.property=json" (e.g. open a drawer)
                import json as _j

                def setp():                              # after the page has loaded
                    for part in query[5:].split(";"):
                        k, v = part.split("=", 1)
                        on, pn = k.rsplit(".", 1)
                        def walk(it):                    # Repeater/Loader items aren't QObject children: walk visual children
                            if it.objectName() == on:
                                return it
                            for c in it.childItems():
                                r = walk(c)
                                if r:
                                    return r
                            return None
                        o = root.findChild(QObject, on) or walk(root.contentItem())
                        if o:
                            o.setProperty(pn, _j.loads(v))
                        else:
                            print("grab: no object", on, file=sys.stderr)
                QTimer.singleShot(900, setp)
            elif query:
                root.findChild(QObject, "q").setProperty("text", query)
            QTimer.singleShot(2500, step2)

        def step2():
            root.grabWindow().save(out)
            app.quit()
        QTimer.singleShot(1500, step1)
    code = app.exec()
    for r in eng.rootObjects():                          # tear the UI down first, while every backend it binds to still exists
        r.setProperty("visible", False)
    del eng
    import gc
    gc.collect()
    srv.close()
    QLocalServer.removeServer(SOCK)
    sys.exit(code)


if __name__ == "__main__":
    main()
