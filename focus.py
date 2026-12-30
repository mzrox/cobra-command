"""Focus timer (Pomodoro-style): start a block, Do Not Disturb turns on, a notification + chime when it ends,
and today's focused minutes are counted. State survives a COBRA restart (it is stored with the end time)."""
import json, os, subprocess, threading, time

from PySide6.QtCore import QObject, QTimer, Signal, Slot

HOME = os.path.expanduser("~")
FILE = os.path.join(HOME, ".local/share/hud-pim/focus.json")


def _load():
    try:
        return json.load(open(FILE))
    except Exception:
        return {}


class Focus(QObject):
    changed = Signal()
    toast = Signal(str)

    def __init__(self, system):
        super().__init__()
        self.sys = system
        self.d = _load()
        self.d.setdefault("days", {})
        self.t = QTimer(self)
        self.t.setSingleShot(True)
        self.t.timeout.connect(self._done)
        if self.d.get("ends", 0) > time.time():          # resume a block that was running before a restart
            self.t.start(int((self.d["ends"] - time.time()) * 1000))
        elif self.d.get("ends"):
            self._done(quiet=True)

    _lock = threading.Lock()

    def _save(self):
        with self._lock:                                  # the DND thread saves too
            os.makedirs(os.path.dirname(FILE), exist_ok=True)
            tmp = f"{FILE}.{threading.get_ident()}.tmp"
            with open(tmp, "w") as fh:
                json.dump(self.d, fh)
            os.replace(tmp, FILE)

    def _dnd(self, on):
        try:
            cur = json.loads(self.sys.toggles()).get("dnd")
            if bool(cur) != on:
                self.sys.toggle("dnd")
                return True
        except Exception:
            pass
        return False

    def _credit(self, minutes):
        day = time.strftime("%Y-%m-%d")
        rec = self.d["days"].setdefault(day, {"min": 0, "blocks": 0})
        rec["min"] += int(round(minutes))
        rec["blocks"] += 1
        for k in sorted(self.d["days"])[:-30]:           # keep a month
            del self.d["days"][k]

    @Slot(int, str)
    def start(self, minutes, label):
        minutes = max(1, min(240, int(minutes or 25)))
        if self.d.get("ends"):
            self.stop()
        self.d.update({"ends": time.time() + minutes * 60, "minutes": minutes, "label": (label or "Focus").strip()[:60],
                       "started": time.time(), "dnd": False})
        self._save()
        self.changed.emit()
        self.t.start(minutes * 60 * 1000)

        started = self.d["started"]

        def bg():                                         # DND toggling shells out: keep it off the UI thread
            turned = self._dnd(True)
            if self.d.get("started") == started:          # still the same block
                self.d["dnd"] = turned
                self._save()
            elif turned:
                self._dnd(False)
        threading.Thread(target=bg, daemon=True).start()
        self.toast.emit(f"Focus {minutes} min · Do Not Disturb on")

    @Slot()
    def stop(self):
        if not self.d.get("ends"):
            return
        done = (time.time() - self.d.get("started", time.time())) / 60
        if done >= 1:
            self._credit(done)
        self._finish()
        self.toast.emit("Focus stopped" + (f" · {int(done)} min counted" if done >= 1 else ""))

    @Slot(int)
    def extend(self, minutes):
        if self.d.get("ends"):
            self.d["ends"] += minutes * 60
            self.d["minutes"] += minutes
            self._save()
            self.t.start(int((self.d["ends"] - time.time()) * 1000))
            self.changed.emit()

    def _finish(self):
        self.t.stop()
        turn_off = self.d.get("dnd")
        for k in ("ends", "minutes", "label", "started", "dnd"):
            self.d.pop(k, None)
        self._save()
        self.changed.emit()
        if turn_off:
            threading.Thread(target=lambda: self._dnd(False), daemon=True).start()

    def _done(self, quiet=False):
        label, mins = self.d.get("label", "Focus"), self.d.get("minutes", 0)
        self._credit(mins)
        self._finish()
        if not quiet:
            subprocess.Popen(["notify-send", "-a", "COBRA", "-i", "chronometer", f"{label} done",
                              f"{mins} minutes of focus. Take a short break."], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            for snd in ("/usr/share/sounds/ocean/stereo/completion-success.oga", "/usr/share/sounds/freedesktop/stereo/complete.oga"):
                if os.path.exists(snd):
                    subprocess.Popen(["pw-play", snd], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    break

    @Slot(result=str)
    def state(self):
        day = self.d["days"].get(time.strftime("%Y-%m-%d"), {"min": 0, "blocks": 0})
        week = sum(v["min"] for k, v in self.d["days"].items()
                   if time.mktime(time.strptime(k, "%Y-%m-%d")) > time.time() - 7 * 86400)
        return json.dumps({"running": bool(self.d.get("ends")), "ends": self.d.get("ends", 0) * 1000,
                           "minutes": self.d.get("minutes", 0), "label": self.d.get("label", ""),
                           "todayMin": day["min"], "todayBlocks": day["blocks"], "weekMin": week})
