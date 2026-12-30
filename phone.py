"""Phone link via KDE Connect. (context property `phone`)

Talks to the kdeconnectd daemon through kdeconnect-cli (+ busctl for battery). Every call runs in a worker thread;
QML reads the last snapshot with state() after `changed`. The card polls refreshAsync() every 30 s only while visible.
"""
import json, os, re, shutil, subprocess, threading

from PySide6.QtCore import QObject, QTimer, Signal, Slot

HOME = os.path.expanduser("~")
INSTALL = "sudo pacman -S kdeconnect"
CLI = "kdeconnect-cli"


def _run(*args, timeout=8):
    """(returncode, stdout, stderr) — never raises."""
    try:
        r = subprocess.run(list(args), capture_output=True, text=True, timeout=timeout, stdin=subprocess.DEVNULL)
        return r.returncode, r.stdout, r.stderr
    except FileNotFoundError:
        return 127, "", "not installed"
    except subprocess.TimeoutExpired:
        return 124, "", "timed out"
    except Exception as e:
        return 1, "", str(e)


def parse_devices(out):
    """kdeconnect-cli -l → [{id, name, paired, reachable}]. Lines look like '- Pixel 7: 1a2b3c (paired and reachable)'."""
    devs = []
    for line in out.splitlines():
        # newer kdeconnect adds " on <ip> via LAN" before the status: '- Pixel 7: 1a2b3c on 192.168.1.20 via LAN (paired and reachable)'
        m = re.match(r"^-\s+(.*?):\s+(\S+)(?:\s+on\s+\S+(?:\s+via\s+\S+)?)?\s*(?:\((.*)\))?\s*$", line.strip())
        if not m:
            continue
        st = (m.group(3) or "").lower()
        devs.append({"id": m.group(2), "name": m.group(1).strip(), "paired": "paired" in st, "reachable": "reachable" in st,
                     "battery": -1, "charging": False})
    return devs


def parse_notifs(out):
    """kdeconnect-cli --list-notifications → [{app, text}] (lines '- App: ticker')."""
    res = []
    for line in out.splitlines():
        m = re.match(r"^-\s+([^:]+):\s*(.*)$", line.strip())
        if m:
            res.append({"app": m.group(1).strip(), "text": m.group(2).strip()[:140]})
    return res


class Phone(QObject):
    changed = Signal()
    toast = Signal(str)
    _done = Signal(str)

    def __init__(self, x):
        super().__init__()
        self.x = x                  # Extras: x.sys (System), x.ai (LocalAI), x.cfg (config dict), x.brain, x.ctx (all backends)
        self._st = {"checked": False, "installed": False, "devices": [], "notifs": [], "error": ""}
        self._js = json.dumps(self._st)
        self._busy = False
        self._done.connect(self._on_done)
        QTimer.singleShot(2500, self.refreshAsync)   # detect once at startup, off the UI thread

    # ── state ─────────────────────────────────────────────────────────────
    @Slot(result=str)
    def state(self):
        return self._js

    @Slot(result=bool)
    def paired(self):
        return any(d["paired"] for d in self._st.get("devices", []))

    @Slot(result=str)
    def installCommand(self):
        return INSTALL

    def _device(self):
        """The phone to act on: config 'phone_device' if paired, else the first paired+reachable, else first paired."""
        devs = [d for d in self._st.get("devices", []) if d["paired"]]
        want = self.x.cfg.get("phone_device", "")
        for d in devs:
            if d["id"] == want:
                return d
        return next((d for d in devs if d["reachable"]), devs[0] if devs else None)

    def _on_done(self, js):
        self._st = json.loads(js)
        if js != self._js:
            self._js = js
            self.changed.emit()

    @Slot()
    def refreshAsync(self):
        if self._busy:
            return
        self._busy = True
        threading.Thread(target=self._refresh, daemon=True).start()

    def _refresh(self):
        st = {"checked": True, "installed": bool(shutil.which(CLI)), "devices": [], "notifs": [], "error": ""}
        try:
            if st["installed"]:
                rc, out, err = _run(CLI, "-l", timeout=8)
                if rc != 0:
                    st["error"] = "KDE Connect daemon isn't running — start it: kdeconnectd &" if "dbus" in (err + out).lower() or rc == 124 \
                        else (err.strip().splitlines() or ["kdeconnect-cli failed"])[0][:120]
                st["devices"] = parse_devices(out)
                for d in st["devices"]:
                    if not (d["paired"] and d["reachable"]):
                        continue
                    path = f"/modules/kdeconnect/devices/{d['id']}/battery"
                    rc, out, _ = _run("busctl", "--user", "get-property", "org.kde.kdeconnect", path,
                                      "org.kde.kdeconnect.device.battery", "charge", "isCharging", timeout=3)
                    vals = out.split()
                    try:
                        # output: "i 85\nb true"
                        d["battery"] = int(vals[1])
                        d["charging"] = len(vals) > 3 and vals[3] == "true"
                    except (IndexError, ValueError):
                        pass
                dev = next((d for d in st["devices"] if d["paired"] and d["reachable"]), None)
                if dev:
                    rc, out, _ = _run(CLI, "-d", dev["id"], "--list-notifications", timeout=5)
                    if rc == 0:
                        st["notifs"] = parse_notifs(out)[:6]
        finally:
            self._busy = False
        self._done.emit(json.dumps(st))

    # ── actions (all threaded; feedback via toast) ────────────────────────
    def _act(self, args, ok_msg, fail_msg, timeout=15):
        d = self._device()
        if not d:
            self.toast.emit("no paired phone · pair it in KDE Connect first" if self._st.get("installed")
                            else f"KDE Connect isn't installed · {INSTALL}")
            return False

        def go():
            rc, out, err = _run(CLI, "-d", d["id"], *args, timeout=timeout)
            self.toast.emit(ok_msg.format(name=d["name"]) if rc == 0 else
                            f"! {fail_msg}: " + ((err or out).strip().splitlines() or ["failed"])[-1][:90])
        threading.Thread(target=go, daemon=True).start()
        return True

    @Slot()
    def ring(self):
        self._act(["--ring"], "ringing {name}…", "couldn't ring the phone")

    @Slot()
    def ping(self):
        self._act(["--ping"], "pinged {name}", "ping failed")

    @Slot(str)
    def sendFile(self, path):
        path = os.path.expanduser(path.strip())
        if path.startswith("file://"):
            path = path[7:]
        if not os.path.exists(path):
            self.toast.emit(f"! no such file: {path}")
            return
        self._act(["--share", path], "sent " + os.path.basename(path) + " to {name}", "send failed", timeout=60)

    @Slot(str)
    def shareUrl(self, url):
        self._act(["--share", url.strip()], "link sent to {name}", "share failed")

    @Slot()
    def pickAndSend(self):
        if not self._device():
            self._act([], "", "")                 # emits the right "not set up" toast
            return
        if not shutil.which("zenity"):
            self.toast.emit("! file picker needs zenity · sudo pacman -S zenity")
            return

        def go():
            r = subprocess.run(["zenity", "--file-selection", "--multiple", "--separator=\n", "--title=Send to phone", f"--filename={HOME}/"],
                               capture_output=True, text=True, env={**os.environ, "GTK_USE_PORTAL": "1"})
            for p in [p for p in r.stdout.strip().splitlines() if p]:
                self.sendFile(p)
        threading.Thread(target=go, daemon=True).start()

    @Slot()
    def sendClipboard(self):
        d = self._device()
        if not d:
            self._act([], "", "")
            return

        def go():
            txt = self.x.sys.clip_text()          # never logged: it can be a password
            if not txt.strip():
                self.toast.emit("clipboard is empty")
                return
            args = ["--share", txt.strip()] if re.match(r"^https?://\S+$", txt.strip()) else ["--share-text", txt]
            rc, out, err = _run(CLI, "-d", d["id"], *args, timeout=15)
            if rc != 0:
                rc, out, err = _run(CLI, "-d", d["id"], "--send-clipboard", timeout=15)
            self.toast.emit(f"clipboard sent to {d['name']}" if rc == 0 else "! couldn't send the clipboard")
        threading.Thread(target=go, daemon=True).start()

    @staticmethod
    def clean_number(n):
        n = re.sub(r"[\s\-().]", "", n or "")
        return n if re.fullmatch(r"\+?\d{3,16}", n) else ""

    @Slot(str, str, result=bool)
    def sendSms(self, number, text):
        num = self.clean_number(number)
        if not num:
            self.toast.emit("! that doesn't look like a phone number")
            return False
        if not text.strip():
            self.toast.emit("! the message is empty")
            return False
        return self._act(["--send-sms", text.strip(), "--destination", num], f"SMS to {num} sent via " + "{name}", "SMS failed")

    @Slot()
    def openSettings(self):
        """KDE Connect's own window (to pair a phone)."""
        for cmd in (["kdeconnect-app"], ["systemsettings", "kcm_kdeconnect"]):
            if shutil.which(cmd[0]):
                subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
                return
        self.toast.emit(f"! KDE Connect isn't installed · {INSTALL}")

    @Slot(str)
    def copyInstall(self, _=""):
        self.x.sys.copy(INSTALL)
        self.toast.emit("⧉  copied: " + INSTALL)
