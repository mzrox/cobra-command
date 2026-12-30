"""Dev-only lag finder: HUD_COMMAND_PROFILE=1 (with QT_QPA_PLATFORM=offscreen) drives every view, sweeps the mouse
over it, and reports every time the UI thread froze for more than 30 ms, with the Python code it was stuck in."""
import collections, os, sys, threading, time, traceback

from PySide6.QtCore import QObject, QPointF, QTimer, Qt
from PySide6.QtGui import QMouseEvent, QGuiApplication
from PySide6.QtCore import QEvent

VIEWS = ["home", "organize", "organize/journal", "organize/habits", "clipboard", "clipboard/shots", "system", "system/updates",
         "system/cleanup", "system/storage", "system/startup", "ai", "work", "settings", "home"]
SUBS = {"organize": ("Organizer", "page", "planner"), "clipboard": ("ClipboardView", "mode", "clip"), "system": ("SystemView", "sub", "overview")}
if os.environ.get("HUD_PROF_VIEWS"):                   # e.g. HUD_PROF_VIEWS=home,work,system
    VIEWS = os.environ["HUD_PROF_VIEWS"].split(",")
STALL_MS = 30


class Prof:
    def __init__(self, app, root):
        self.app, self.root = app, root
        self.beat = time.perf_counter()
        self.main = threading.main_thread().ident
        self.stalls = []                          # (ms, phase, stack)
        self.frames = []
        self.phase = "startup"
        self.t = QTimer(); self.t.setInterval(4); self.t.timeout.connect(self._beat); self.t.start()
        threading.Thread(target=self._watch, daemon=True).start()
        root.frameSwapped.connect(lambda: self.frames.append((self.phase, time.perf_counter())))

    def _beat(self):
        self.beat = time.perf_counter()

    def _watch(self):
        while True:
            time.sleep(0.004)
            gap = (time.perf_counter() - self.beat) * 1000
            if gap > STALL_MS:
                fr = sys._current_frames().get(self.main)
                stack = traceback.extract_stack(fr)[-6:] if fr else []
                where = " > ".join(f"{os.path.basename(f.filename)}:{f.lineno}:{f.name}" for f in stack)
                start = self.beat
                while self.beat == start:
                    time.sleep(0.002)
                self.stalls.append(((time.perf_counter() - start) * 1000, self.phase, where))

    def move(self, x, y):
        ev = QMouseEvent(QEvent.MouseMove, QPointF(x, y), QPointF(x, y), Qt.NoButton, Qt.NoButton, Qt.NoModifier)
        QGuiApplication.sendEvent(self.root, ev)

    def run(self):
        steps = []
        for v in VIEWS:
            steps.append(("view", v))
            steps.append(("wait", 2200))
            steps.append(("sweep", 2500))
        self.steps = steps
        QTimer.singleShot(2500, self._next)

    def _next(self):
        if not self.steps:
            return self.report()
        kind, arg = self.steps.pop(0)
        if kind == "view":
            if self.phase != "startup":
                self.running_anims(self.phase)
            self.phase = arg
            view, _, sub = arg.partition("/")
            self.root.setProperty("view", view)
            if view in SUBS:                                  # "system/updates" → SystemView.sub = "updates" (plain "system" = its first sub-tab)
                cls, prop, first = SUBS[view]
                o = next((o for o in self.root.findChildren(QObject) if o.metaObject().className().startswith(cls + "_QMLTYPE")), None)
                if o is not None:
                    o.setProperty(prop, sub or first)
            QTimer.singleShot(10, self._next)
        elif kind == "wait":
            QTimer.singleShot(arg, self._next)
        else:
            self.phase = self.phase.split(":")[0] + ":hover"
            w, h = self.root.width(), self.root.height()
            t0 = time.perf_counter()
            self._i = 0

            def tick():
                el = (time.perf_counter() - t0) * 1000
                if el > arg:
                    self.phase = self.phase.split(":")[0]
                    return QTimer.singleShot(10, self._next)
                self._i += 1
                x = (self._i * 23) % int(w)
                y = 60 + ((self._i * 7) % int(h - 80))
                self.move(x, y)
                QTimer.singleShot(8, tick)
            tick()

    def running_anims(self, label):
        from PySide6.QtQml import QQmlEngine, qmlContext
        out = []
        for o in self.root.findChildren(QObject):
            cn = o.metaObject().className()
            if ("Animat" in cn or "Behavior" in cn) and o.property("running"):
                par = o.parent()
                ctx = QQmlEngine.contextForObject(o)
                url = ctx.baseUrl().fileName() if ctx else "?"
                out.append(f"{cn} in {par.metaObject().className() if par else '-'} ({url}) dur={o.property('duration')} loops={o.property('loops')}")
        print(f"\n--- running animations [{label}]: {len(out)}")
        for l in collections.Counter(out).most_common(15):
            print("   ", l[1], "x", l[0])

    def report(self):
        print(f"\n=== UI-thread stalls > {STALL_MS} ms ===")
        by = collections.defaultdict(list)
        for ms, ph, where in self.stalls:
            by[(ph, where)].append(ms)
        for (ph, where), l in sorted(by.items(), key=lambda kv: -sum(kv[1])):
            print(f"{ph:16} n={len(l):3} max={max(l):6.0f}ms sum={sum(l):6.0f}ms  {where[-160:]}")
        print("\n=== frames per phase (hover phases should be ~60 fps) ===")
        ph = collections.defaultdict(list)
        for p, t in self.frames:
            ph[p].append(t)
        for p, ts in ph.items():
            if len(ts) > 2:
                gaps = [(b - a) * 1000 for a, b in zip(ts, ts[1:])]
                gaps.sort()
                print(f"{p:16} frames={len(ts):4}  median={gaps[len(gaps)//2]:5.1f}ms  p95={gaps[int(len(gaps)*.95)]:6.1f}ms  max={gaps[-1]:6.0f}ms")
        sys.stdout.flush()
        self.app.quit()


def hidden_probe(app, root):
    """HUD_PROF_HIDDEN=1: with the window hidden, list every animation/timer still running (should be none)."""
    from PySide6.QtQml import QQmlEngine

    def probe():
        out = []
        for o in root.findChildren(QObject):
            cn = o.metaObject().className()
            if ("Animat" in cn or "Behavior" in cn or cn.startswith("QQmlTimer")) and o.property("running"):
                ctx = QQmlEngine.contextForObject(o)
                url = ctx.baseUrl().fileName() if ctx else "?"
                out.append(f"{cn} ({url}) interval={o.property('interval')} dur={o.property('duration')} loops={o.property('loops')} repeat={o.property('repeat')}")
        print(f"window visible={root.isVisible()} exposed={root.isExposed()} · running while hidden: {len(out)}")
        for l in sorted(set(out)):
            print("  ", l)
        sys.stdout.flush()
        app.quit()
    if os.environ.get("HUD_PROF_HIDDEN") == "cycle":       # open it, visit every tab, hide it — then probe
        seq = ["home", "organize", "clipboard", "system", "ai", "work", "settings", "me", "home"]
        root.setProperty("visible", True)

        def step(i=0):
            if i < len(seq):
                root.setProperty("view", seq[i])
                return QTimer.singleShot(1200, lambda: step(i + 1))
            root.setProperty("visible", False)
            QTimer.singleShot(4000, probe)
        QTimer.singleShot(2000, step)
        return
    QTimer.singleShot(9000, probe)


def park_probe(app, root, spec):
    """HUD_PROF_PARK="view:x,y" — park the cursor on one spot and log every hover flip + what happened around it."""
    view, _, xy = spec.partition(":")
    x, y = (float(v) for v in xy.split(","))
    root.setProperty("visible", True)
    root.setProperty("view", view or "home")
    t0 = time.monotonic()
    log = []
    sysobj = None
    from PySide6.QtCore import QPointF
    st = {"handlers": [], "prev": None, "frames": 0}
    root.frameSwapped.connect(lambda: st.__setitem__("frames", st["frames"] + 1))

    def stamp(msg):
        log.append(f"{time.monotonic() - t0:6.2f}s  {msg}")

    def park():
        QGuiApplication.sendEvent(root, QMouseEvent(QEvent.MouseMove, QPointF(x, y), QPointF(x, y), Qt.NoButton, Qt.NoButton, Qt.NoModifier))
        item = root.contentItem()
        while True:
            nxt = None
            for ch in reversed(item.childItems()):
                if ch.isVisible() and ch.contains(ch.mapFromScene(QPointF(x, y))):
                    nxt = ch
                    break
            if nxt is None:
                break
            item = nxt
        chain = []
        it = item
        while it is not None:
            for h in it.children():
                if h.metaObject().className().startswith("QQuickHoverHandler"):
                    chain.append(h)
            if it.metaObject().className().startswith("QQuickMouseArea") and it.property("hoverEnabled"):
                chain.append(it)
            it = it.parentItem()
        st["handlers"] = chain[:3]
        stamp(f"parked at {x},{y} over {item.metaObject().className()} · watching {[h.metaObject().className() for h in st['handlers']]}")

    def sample():
        vals = tuple(bool(h.property("hovered") if h.metaObject().className().startswith("QQuickHoverHandler") else h.property("containsMouse"))
                     for h in st["handlers"])
        if vals != st["prev"]:
            item = root.contentItem(); path = []
            while True:
                nxt = None
                for ch in reversed(item.childItems()):
                    if ch.isVisible() and ch.contains(ch.mapFromScene(QPointF(x, y))):
                        nxt = ch
                        break
                if nxt is None:
                    break
                item = nxt
                path.append(item.metaObject().className().split("_QML")[0])
            h0 = st["handlers"][0] if st["handlers"] else None
            extra = ""
            if h0 is not None:
                pi = h0 if h0.metaObject().className().startswith("QQuickMouseArea") else h0.parent()
                sp = pi.mapToScene(QPointF(0, 0))
                extra = f" · watched item at {sp.x():.0f},{sp.y():.0f} size {pi.width():.0f}x{pi.height():.0f} enabled={pi.isEnabled()} visible={pi.isVisible()}"
            stamp(f"hover state {vals}  (frames {st['frames']}) · under cursor: {' > '.join(path[-4:])}{extra}")
            st["prev"] = vals

    def done():
        print("\n".join(log)); sys.stdout.flush(); app.quit()
    for o in app.allWindows():
        pass
    QTimer.singleShot(2500, park)
    tm = QTimer(); tm.setInterval(20); tm.timeout.connect(sample); app._park_tm = tm
    QTimer.singleShot(2600, tm.start)
    QTimer.singleShot(11000, done)
    return log


def start(app, root):
    if os.environ.get("HUD_PROF_PARK"):
        app._park = park_probe(app, root, os.environ["HUD_PROF_PARK"]); return
    if os.environ.get("HUD_PROF_HIDDEN"):
        return hidden_probe(app, root)
    p = Prof(app, root)
    root.setProperty("visible", True)
    p.run()
    app._prof = p
