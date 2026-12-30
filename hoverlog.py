"""Dev-only hover diagnostics (lightweight): HUD_COMMAND_HOVERLOG=/path/log.txt
On each real mouse move it finds the item under the cursor and remembers its hover handlers (cheap, once per move).
Every 100 ms (window visible only) it just reads those handlers' state and the item's position. When hover turns OFF while
the cursor has not moved, it logs whether the item MOVED (content shifted under the cursor), got hidden/disabled, or neither."""
import os, time

from PySide6.QtCore import QObject, QPointF, QEvent, QTimer


class HoverLog(QObject):
    def __init__(self, app, root, path):
        super().__init__()
        self.root, self.f = root, open(path, "a", buffering=1)
        self.pos, self.moved_at, self.watch = None, 0.0, None
        self.t0 = time.monotonic()
        root.installEventFilter(self)
        self.timer = QTimer(self)
        self.timer.setInterval(100)
        self.timer.timeout.connect(self.sample)
        self.timer.start()
        self.dirty = False
        self.log("hover log started (lightweight)")

    def log(self, msg):
        self.f.write(f"{time.monotonic() - self.t0:8.2f}  {msg}\n")

    def eventFilter(self, obj, ev):
        t = ev.type()
        if t == QEvent.MouseMove:
            p = ev.position()
            if self.pos is None or (p - self.pos).manhattanLength() > 0.5:
                self.pos, self.moved_at, self.dirty = QPointF(p), time.monotonic(), True
        elif t == QEvent.Leave:
            self.log("window Leave (compositor took the pointer)")
        return False

    def _locate(self):
        item, path = self.root.contentItem(), []
        while True:
            nxt = None
            for ch in reversed(item.childItems()):
                if ch.isVisible() and ch.contains(ch.mapFromScene(self.pos)):
                    nxt = ch
                    break
            if nxt is None:
                break
            item = nxt
            path.append(item.metaObject().className().split("_QML")[0])
        it, hs = item, []
        while it is not None and len(hs) < 2:
            for h in it.children():
                if h.metaObject().className().startswith("QQuickHoverHandler"):
                    hs.append((h, it))
            if it.metaObject().className().startswith("QQuickMouseArea") and it.property("hoverEnabled"):
                hs.append((it, it))
            it = it.parentItem()
        return hs[:1], " > ".join(path[-4:])

    def sample(self):
        if not self.root.isVisible() or self.pos is None:
            self.watch = None
            return
        if self.dirty and time.monotonic() - self.moved_at > 0.15:      # cursor settled: (re)pick what to watch
            self.dirty = False
            hs, path = self._locate()
            if hs:
                h, it = hs[0]
                self.watch = (h, it, it.mapToScene(QPointF(0, 0)), path, False)
            else:
                self.watch = None
        if not self.watch or self.dirty:
            return
        h, it, p0, path, was = self.watch
        try:
            on = bool(h.property("hovered") if h.metaObject().className().startswith("QQuickHoverHandler") else h.property("containsMouse"))
            p1 = it.mapToScene(QPointF(0, 0))
        except RuntimeError:
            self.log(f"HOVER LOST · item DESTROYED (rebuilt) · {path}")
            self.watch = None
            return
        if was and not on:
            moved = (p1 - p0).manhattanLength()
            why = (f"item MOVED {p1.x() - p0.x():+.0f},{p1.y() - p0.y():+.0f} px" if moved > 1 else
                   "item hidden/disabled" if not (it.isVisible() and it.isEnabled()) else "item did not move")
            self.log(f"HOVER LOST without mouse move · {why} · {path}")
        self.watch = (h, it, p0, path, on)


def start(app, root):
    app._hoverlog = HoverLog(app, root, os.environ["HUD_COMMAND_HOVERLOG"])
