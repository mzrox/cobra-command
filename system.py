"""COBRA Command — system layer: stats, processes, media, audio, brightness, toggles, power, clipboard, recents."""
import json, os, re, shutil, signal, subprocess, threading, time, urllib.parse
import xml.etree.ElementTree as ET

import psutil
from PySide6.QtCore import QObject, Signal, Slot
from PySide6.QtDBus import QDBusConnection, QDBusInterface

HOME = os.path.expanduser("~")


def sh(*cmd, timeout=4):
    """Run a command, return stdout ('' on any failure)."""
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout.strip()
    except Exception:
        return ""


def spawn(*cmd):
    """Fire-and-forget, detached from us."""
    try:
        subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True, cwd=HOME)
        return True
    except Exception:
        return False


def human_bytes(n):
    for u in ("B", "K", "M", "G", "T"):
        if abs(n) < 1024 or u == "T":
            return f"{n:.0f}{u}" if u in ("B", "K") else f"{n:.1f}{u}"
        n /= 1024


class System(QObject):
    toast = Signal(str)
    polled = Signal(str)          # {"stats","audio","bright","tog","media"} — gathered off the UI thread
    procsReady = Signal(str)
    clipboardReady = Signal(str)

    # ── background plumbing: nothing slow ever runs on the UI thread ──────
    def _bg(self, fn):
        threading.Thread(target=fn, daemon=True).start()

    _tog_cache, _tog_t, _force_tog = {}, 0.0, True
    _bri_cache, _bri_t = -1, 0.0

    @Slot()
    def pollAsync(self):
        if getattr(self, "_polling", False):
            return
        self._polling = True

        def go():
            try:
                now = time.time()
                # Wi-Fi/Bluetooth/DND/night/caffeine state costs 6 helper programs: refresh it every 15 s (or right after a toggle),
                # brightness every 10 s; cheap psutil stats + volume + media every poll.
                if self._force_tog or now - self._tog_t > 15:
                    self._tog_cache, self._tog_t, self._force_tog = json.loads(self.toggles()), now, False
                if now - self._bri_t > 10:
                    self._bri_cache, self._bri_t = self.brightness(), now
                d = {"stats": json.loads(self.stats()), "audio": json.loads(self.audio()), "bright": self._bri_cache,
                     "tog": self._tog_cache, "media": json.loads(self.media())}
            except Exception:
                d = None
            finally:
                self._polling = False
            if d:
                self.polled.emit(json.dumps(d))
        self._bg(go)

    @Slot(str)
    def procsAsync(self, sort):
        self._bg(lambda: self.procsReady.emit(self.procs(sort)))

    @Slot()
    def clipboardAsync(self):
        """Klipper history, fetched off the UI thread (busctl), emitted via clipboardReady."""
        if getattr(self, "_clip_busy", False):
            return
        self._clip_busy = True

        def go():
            try:
                raw = sh("busctl", "--user", "--json=short", "call", "org.kde.klipper", "/klipper",
                         "org.kde.klipper.klipper", "getClipboardHistoryMenu", timeout=3)
                try:
                    items = json.loads(raw)["data"][0] if raw else None
                except Exception:
                    items = None
                if items is not None:
                    self.clipboardReady.emit(json.dumps([s for s in items if isinstance(s, str) and s.strip()][:100]))
            finally:
                self._clip_busy = False
        self._bg(go)

    @Slot()
    def clearClipboardAsync(self):
        def go():
            sh("busctl", "--user", "call", "org.kde.klipper", "/klipper", "org.kde.klipper.klipper", "clearClipboardHistory", timeout=3)
            self._clip_busy = False
            self.clipboardAsync()
        self._bg(go)

    @Slot(str)
    def toggleAsync(self, name):
        def go():
            self.toast.emit(self.toggle(name))
            time.sleep(0.4)
            self._force_tog = True
            self.pollAsync()
        self._bg(go)

    @Slot(str)
    def mediaAsync(self, cmd):
        def go():
            self.mediaCmd(cmd)
            time.sleep(0.35)
            self.pollAsync()
        self._bg(go)

    def _coalesce(self, key, value, fn):
        """Slider drags: only the latest value is applied, one worker at a time."""
        setattr(self, f"_want_{key}", value)
        if getattr(self, f"_busy_{key}", False):
            return
        setattr(self, f"_busy_{key}", True)

        def go():
            try:
                while True:
                    v = getattr(self, f"_want_{key}")
                    fn(v)
                    if getattr(self, f"_want_{key}") == v:
                        break
            finally:
                setattr(self, f"_busy_{key}", False)
        self._bg(go)

    @Slot(int)
    def setVolumeAsync(self, pct):
        self._coalesce("vol", pct, self.setVolume)

    @Slot(int)
    def setBrightnessAsync(self, pct):
        self._coalesce("bri", pct, self.setBrightness)

    @Slot()
    def toggleMuteAsync(self):
        self._bg(lambda: (self.toggleMute(), self.pollAsync()))

    def __init__(self):
        super().__init__()
        psutil.cpu_percent(None)
        self._net = (time.time(), psutil.net_io_counters())
        self._caffeine = None
        self._night_cookie = None
        self._proc_cache = {}
        self._bus = QDBusConnection.sessionBus()

    # ── stats ──────────────────────────────────────────────────────────────
    @Slot(result=str)
    def stats(self):
        vm, sw = psutil.virtual_memory(), psutil.swap_memory()
        now, io = time.time(), psutil.net_io_counters()
        t0, io0 = self._net
        dt = max(now - t0, 0.5)
        self._net = (now, io)
        disks = []
        seen = set()
        for p in psutil.disk_partitions():
            if p.fstype in ("squashfs", "tmpfs", "overlay") or p.mountpoint.startswith(("/snap", "/var/lib", "/boot/efi")):
                continue
            try:
                u = psutil.disk_usage(p.mountpoint)
            except OSError:
                continue
            key = (u.total, u.used)
            if key in seen:
                continue
            seen.add(key)
            disks.append({"mount": p.mountpoint, "used": human_bytes(u.used), "total": human_bytes(u.total), "pct": round(u.percent)})
        bat = psutil.sensors_battery()
        temp = None
        try:
            t = psutil.sensors_temperatures()
            for k in ("coretemp", "k10temp", "zenpower", "acpitz", "thinkpad"):
                if t.get(k):
                    temp = round(max(x.current for x in t[k])); break
        except Exception:
            pass
        up = int(time.time() - psutil.boot_time())
        return json.dumps({
            "cpu": round(psutil.cpu_percent(None)), "cores": psutil.cpu_count(),
            "load": [round(x, 2) for x in os.getloadavg()],
            "mem": round(vm.percent), "memUsed": human_bytes(vm.used), "memTotal": human_bytes(vm.total),
            "swap": round(sw.percent), "disks": disks[:4],
            "bat": round(bat.percent) if bat else -1, "charging": bool(bat and bat.power_plugged),
            "batLeft": (f"{bat.secsleft // 3600}h {bat.secsleft % 3600 // 60}m" if bat and bat.secsleft > 0 and not bat.power_plugged else ""),
            "temp": temp,
            "uptime": f"{up // 86400}d {up % 86400 // 3600}h" if up > 86400 else f"{up // 3600}h {up % 3600 // 60}m",
            "down": human_bytes((io.bytes_recv - io0.bytes_recv) / dt) + "/s", "up": human_bytes((io.bytes_sent - io0.bytes_sent) / dt) + "/s",
            "ip": self._ip(),
        })

    def _ip(self):
        for name, addrs in psutil.net_if_addrs().items():
            if name == "lo" or name.startswith(("docker", "br-", "veth", "virbr", "tun", "wg", "CloudflareWARP")):
                continue
            for a in addrs:
                if a.family.name == "AF_INET":
                    return a.address
        return ""

    @Slot(str, result=str)
    def procs(self, sort="cpu"):
        """Top 60 processes. Only cheap fields for all ~450; command line/owner only for the 60 shown."""
        rows, ncpu = [], max(psutil.cpu_count() or 1, 1)
        for p in psutil.process_iter(["pid", "name", "memory_info"]):
            try:
                mem = p.info["memory_info"].rss if p.info["memory_info"] else 0
                if not mem:
                    continue                                   # kernel threads
                c = self._proc_cache.get(p.pid)
                if c is None:
                    self._proc_cache[p.pid] = c = p
                rows.append((c.cpu_percent(None) / ncpu, mem, p))
            except (psutil.NoSuchProcess, psutil.AccessDenied, psutil.ZombieProcess):
                continue
        alive = {r[2].pid for r in rows}
        self._proc_cache = {k: v for k, v in self._proc_cache.items() if k in alive}
        rows.sort(key=lambda r: -(r[1] if sort == "mem" else r[0]))
        out = []
        for cpu, mem, p in rows[:60]:
            try:
                cmd, user = " ".join(p.cmdline() or [])[:160], p.username()
            except (psutil.NoSuchProcess, psutil.AccessDenied, psutil.ZombieProcess):
                cmd, user = "", ""
            out.append({"pid": p.pid, "name": p.info["name"] or "?", "user": user, "cpu": round(cpu, 1), "mem": mem,
                        "memH": human_bytes(mem), "cmd": cmd})
        return json.dumps(out)

    @Slot(int, bool, result=str)
    def kill(self, pid, force=False):
        try:
            p = psutil.Process(pid)
            name = p.name()
            if p.username() != psutil.Process().username():
                return f"!  {name} belongs to another user"
            p.send_signal(signal.SIGKILL if force else signal.SIGTERM)
            return f"✕  sent {'KILL' if force else 'stop'} to {name}"
        except Exception as e:
            return f"!  {e}"

    # ── media (MPRIS over busctl) ─────────────────────────────────────────
    def _players(self):
        try:
            names = [x["name"] for x in json.loads(sh("busctl", "--user", "--json=short", "list") or "[]")
                     if x["name"].startswith("org.mpris.MediaPlayer2.")]
        except Exception:
            return []
        return names

    def _prop(self, name, prop, iface="org.mpris.MediaPlayer2.Player"):
        raw = sh("busctl", "--user", "--json=short", "get-property", name, "/org/mpris/MediaPlayer2", iface, prop, timeout=1.5)
        try:
            return json.loads(raw)["data"]
        except Exception:
            return None

    def _active_player(self):
        best, best_rank = None, -1
        for n in self._players():
            st = self._prop(n, "PlaybackStatus") or ""
            rank = {"Playing": 3, "Paused": 2}.get(st, 1) - (0.5 if "plasma-browser-integration" in n else 0)
            if rank > best_rank:
                best, best_rank = (n, st), rank
        return best

    @Slot(result=str)
    def media(self):
        ap = self._active_player()
        if not ap:
            return json.dumps({"ok": False})
        name, st = ap
        md = self._prop(name, "Metadata") or {}
        g = lambda k: (md.get(k) or {}).get("data")
        artist = g("xesam:artist")
        ident = self._prop(name, "Identity", "org.mpris.MediaPlayer2") or name.split(".")[3]
        if "." in ident:                                       # "com.github.th-ch.youtube-music" → "Youtube Music"
            ident = ident.split(".")[-1].replace("-", " ").replace("_", " ").title()
        length = (g("mpris:length") or 0) / 1e6
        pos = (self._prop(name, "Position") or 0) / 1e6
        art = g("mpris:artUrl") or ""
        if art.startswith("file://") and not os.path.exists(urllib.parse.unquote(art[7:])):
            art = ""                                     # browsers hand out temp files that vanish
        return json.dumps({"ok": True, "player": name, "app": ident, "status": st,
                           "title": g("xesam:title") or "", "artist": ", ".join(artist) if isinstance(artist, list) else (artist or ""),
                           "album": g("xesam:album") or "", "art": art,
                           "length": length, "pos": pos})

    @Slot(str)
    def mediaCmd(self, cmd):
        ap = self._active_player()
        if ap and cmd in ("PlayPause", "Play", "Pause", "Next", "Previous", "Stop"):
            sh("busctl", "--user", "call", ap[0], "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", cmd)

    # ── audio / brightness ────────────────────────────────────────────────
    @Slot(result=str)
    def audio(self):
        out = sh("wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@")
        m = re.search(r"([\d.]+)", out)
        return json.dumps({"vol": round(float(m.group(1)) * 100) if m else 0, "muted": "MUTED" in out})

    @Slot(int)
    def setVolume(self, pct):
        pct = max(0, min(150, int(pct)))
        sh("wpctl", "set-volume", "-l", "1.5", "@DEFAULT_AUDIO_SINK@", f"{pct / 100:.2f}")
        if pct > 0:
            sh("wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "0")

    @Slot()
    def toggleMute(self):
        sh("wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle")

    @Slot(result=int)
    def brightness(self):
        out = sh("brightnessctl", "-m")
        try:
            return int(out.split(",")[3].rstrip("%"))
        except Exception:
            return -1

    @Slot(int)
    def setBrightness(self, pct):
        sh("brightnessctl", "-q", "set", f"{max(1, min(100, int(pct)))}%")

    # ── toggles ───────────────────────────────────────────────────────────
    def _night_inhibited(self):
        def prop(name):
            out = sh("busctl", "--user", "get-property", "org.kde.KWin", "/org/kde/KWin/NightLight", "org.kde.KWin.NightLight", name, timeout=1.5)
            return out.endswith("true")
        return prop("inhibited"), prop("enabled")

    @Slot(result=str)
    def toggles(self):
        wifi = sh("nmcli", "radio", "wifi") == "enabled"
        ssid = ""
        if wifi:
            for line in sh("nmcli", "-t", "-f", "active,ssid", "dev", "wifi").splitlines():
                if line.startswith("yes:"):
                    ssid = line[4:]; break
        bt_show = sh("bluetoothctl", "show", timeout=2)
        bt = "Powered: yes" in bt_show
        dnd = sh("kreadconfig6", "--file", "plasmanotifyrc", "--group", "DoNotDisturb", "--key", "Until") != ""
        inhibited, night_enabled = self._night_inhibited()
        return json.dumps({"wifi": wifi, "ssid": ssid, "bt": bt, "btAvail": bool(bt_show), "dnd": dnd,
                           "night": night_enabled and not inhibited, "nightAvail": night_enabled,
                           "caffeine": self._caffeine is not None and self._caffeine.poll() is None})

    @Slot(str, result=str)
    def toggle(self, name):
        t = json.loads(self.toggles())
        if name == "wifi":
            sh("nmcli", "radio", "wifi", "off" if t["wifi"] else "on")
            return f"Wi-Fi {'off' if t['wifi'] else 'on'}"
        if name == "bt":
            sh("bluetoothctl", "power", "off" if t["bt"] else "on", timeout=5)
            return f"Bluetooth {'off' if t['bt'] else 'on'}"
        if name == "dnd":
            sh(f"{HOME}/.local/bin/hud-dnd", timeout=8)
            return f"Do Not Disturb {'off' if t['dnd'] else 'on'}"
        if name == "night":
            sh("busctl", "--user", "call", "org.kde.kglobalaccel", "/component/kwin", "org.kde.kglobalaccel.Component", "invokeShortcut", "s", "Toggle Night Color")
            return f"Night light {'off' if t['night'] else 'on'}"
        if name == "caffeine":
            if t["caffeine"]:
                self._caffeine.terminate(); self._caffeine = None
                return "Caffeine off — screen can sleep again"
            self._caffeine = subprocess.Popen(["systemd-inhibit", "--what=idle:sleep", "--who=COBRA Command",
                                               "--why=Caffeine mode", "sleep", "infinity"],
                                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return "Caffeine on — no sleep, no screen lock"
        if name == "mute":
            self.toggleMute()
            return "Sound toggled"
        return ""

    @Slot(result=str)
    def wifiList(self):
        out = []
        seen = set()
        for line in sh("nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY", "dev", "wifi", "list", timeout=6).splitlines():
            parts = re.split(r"(?<!\\):", line)
            if len(parts) < 4 or not parts[1] or parts[1] in seen:
                continue
            seen.add(parts[1])
            out.append({"ssid": parts[1].replace("\\:", ":"), "active": parts[0] == "*", "signal": int(parts[2] or 0), "secure": parts[3] not in ("", "--")})
        return json.dumps(out)

    def wifi_connect(self, ssid):
        r = subprocess.run(["nmcli", "dev", "wifi", "connect", ssid], capture_output=True, text=True, timeout=30)
        if r.returncode == 0:
            return f"Connected to {ssid}"
        return f"!  {ssid}: needs a password — open Wi-Fi settings" if "password" in (r.stderr + r.stdout).lower() else f"!  {r.stderr.strip()[:80]}"

    @Slot(result=str)
    def btDevices(self):
        out = []
        for line in sh("bluetoothctl", "devices", "Paired", timeout=3).splitlines():
            m = re.match(r"Device ([0-9A-F:]{17}) (.+)", line)
            if m:
                info = sh("bluetoothctl", "info", m.group(1), timeout=2)
                out.append({"mac": m.group(1), "name": m.group(2), "connected": "Connected: yes" in info})
        return json.dumps(out)

    def bt_connect(self, mac, connect):
        sh("bluetoothctl", "connect" if connect else "disconnect", mac, timeout=15)
        return ("Connected" if connect else "Disconnected")

    # ── power ─────────────────────────────────────────────────────────────
    @Slot(str)
    def power(self, action):
        shut_call = lambda m: spawn("busctl", "--user", "call", "org.kde.Shutdown", "/Shutdown", "org.kde.Shutdown", m)
        if action == "lock":
            spawn("loginctl", "lock-session")
        elif action == "sleep":
            spawn("systemctl", "suspend")
        elif action == "logout":
            shut_call("logout")
        elif action == "reboot":
            shut_call("logoutAndReboot")
        elif action == "shutdown":
            shut_call("logoutAndShutdown")

    # ── clipboard (Klipper) ───────────────────────────────────────────────
    def _klipper(self):
        return QDBusInterface("org.kde.klipper", "/klipper", "org.kde.klipper.klipper", self._bus)

    @Slot(result=str)
    def clipboard(self):
        r = self._klipper().call("getClipboardHistoryMenu")
        try:
            items = list(r.arguments()[0])
        except Exception:
            items = []
        return json.dumps([s for s in items if s.strip()][:100])

    @Slot(str)
    def copy(self, text):
        try:
            p = subprocess.Popen(["wl-copy"], stdin=subprocess.PIPE, start_new_session=True,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            p.stdin.write(text.encode()); p.stdin.close()
        except Exception:
            self._klipper().call("setClipboardContents", text)

    def clip_text(self):
        """Current clipboard text ('' if none). Blocking (subprocess) — call from a worker thread only.
        Never log what this returns: it can be a password."""
        txt = ""
        try:
            r = subprocess.run(["wl-paste", "-n", "-t", "text"], capture_output=True, timeout=2, stdin=subprocess.DEVNULL)
            if r.returncode == 0:
                txt = r.stdout.decode(errors="replace")
        except Exception:
            pass
        if not txt.strip():                                # no wl-paste / empty → ask Klipper
            raw = sh("busctl", "--user", "--json=short", "call", "org.kde.klipper", "/klipper",
                     "org.kde.klipper.klipper", "getClipboardContents", timeout=2)
            try:
                txt = json.loads(raw)["data"][0] if raw else ""
            except Exception:
                txt = ""
        return txt if isinstance(txt, str) else ""

    @Slot()
    def clearClipboard(self):
        self._klipper().call("clearClipboardHistory")

    # ── files ─────────────────────────────────────────────────────────────
    @Slot(result=str)
    def recent(self):
        out = []
        try:
            root = ET.parse(f"{HOME}/.local/share/recently-used.xbel").getroot()
            items = []
            for b in root.iter("bookmark"):
                href = b.get("href", "")
                if href.startswith("file://"):
                    items.append((b.get("modified") or b.get("visited") or "", urllib.parse.unquote(href[7:])))
            for _, path in sorted(items, reverse=True):
                if os.path.exists(path) and not os.path.isdir(path) and path not in [o["path"] for o in out]:
                    out.append({"path": path, "name": os.path.basename(path), "dir": os.path.dirname(path).replace(HOME, "~")})
                if len(out) >= 8:
                    break
        except Exception:
            pass
        return json.dumps(out)

    @Slot(str)
    def open(self, target):
        spawn("xdg-open", os.path.expanduser(target))

    @Slot(str)
    def reveal(self, path):
        spawn("dolphin", "--select", os.path.expanduser(path))

    @Slot(str)
    def terminal(self, cmd):
        term = sh("kreadconfig6", "--group", "General", "--key", "TerminalApplication") or "konsole"
        if cmd:
            spawn(term, "--hold", "bash", "-lc", cmd) if term == "kitty" else spawn(term, "--hold", "-e", "bash", "-lc", cmd)
        else:
            spawn(term)
