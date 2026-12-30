"""COBRA encrypted backups (.cobrabak) + the Settings → Privacy backend (exposed to QML as cfg.privacy).

Archive   tar.gz of ~/.local/share/cobra-ai (minus backups/ self-edit code copies and the vault key/state),
          ~/.local/share/hud-pim, ~/.config/hud-command and the ME locker (cobra-docs, minus thumbnails). Private files are stored decrypted inside, so a backup doesn't
          depend on KWallet or this disk.
Format    b"COBRABAK1\\n" + u32 header length + JSON header {created, host, summary, kdf, wrapped, fp, nonce_prefix}
          + chunks [u8 last][u32 len][AES-256-GCM(chunk)], 1 MiB each, AAD = header hash + index + last flag
          (no reordering/truncation). The archive key is derived from the vault key; the header holds that key wrapped
          with the recovery code (scrypt), so a backup opens with the recovery code alone on any machine.
Schedule  daily, by COBRA itself: hourly check (first one 20 min after start) → if the last backup is > 24 h old, run at
          idle CPU/IO priority in a thread. Keeps the newest `backup_keep` (14) backups in `backup_dir`.
Restore   verify the whole archive first, take a safety snapshot of the current data (itself a backup), then write the files
          back (private ones re-encrypted with this machine's vault). COBRA must restart afterwards.
"""
import hashlib, io, json, os, socket, struct, subprocess, tarfile, threading, time

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from PySide6.QtCore import Property, QObject, QTimer, Signal, Slot

import vault

MAGIC = b"COBRABAK1\n"
CHUNK = 1 << 20
EXT = ".cobrabak"
SKIP_NAMES = {"vault.json", "vault-state.json", ".vault-key", ".lock"}
STATE = f"{vault.AI_DIR}/backup-state.json"
DAY = 24 * 3600


def default_dir():
    return os.environ.get("HUD_BACKUP_DIR") or os.path.join(vault.HOME, "Backups", "COBRA")


def roots():
    """(label in the archive, directory on this machine)."""
    r = [("cobra-ai", vault.AI_DIR), ("hud-pim", vault.PIM_DIR), ("hud-command", vault.CONF_DIR)]
    jd = os.path.abspath(vault.JOURNAL_DATA)
    if jd != os.path.abspath(vault.PIM_DIR):
        r.append(("journal-data", vault.JOURNAL_DATA))
    r.append(("cobra-docs", docs_dir()))                       # ME tab document locker (files stay encrypted on disk)
    r.append(("cobra-payments", os.environ.get("HUD_PAYMENTS_DIR") or (os.path.abspath(vault.AI_DIR).rstrip("/") + "-payments" if vault.TEST
                                         else os.path.join(vault.HOME, ".local/share/cobra-payments"))))
    r.append(("cobra-clients", clients_dir()))                 # Work tab clients: logins, jobs, files (same encryption)
    return r


def docs_dir():
    """Same rule as docs.DIR (kept here so backups don't import the Qt backend)."""
    return os.environ.get("HUD_DOCS_DIR") or (os.path.abspath(vault.AI_DIR).rstrip("/") + "-docs" if vault.TEST
                                              else os.path.join(vault.HOME, ".local/share/cobra-docs"))


def clients_dir():
    """Same rule as clients.DIR."""
    return os.environ.get("HUD_CLIENTS_DIR") or (os.path.abspath(vault.AI_DIR).rstrip("/") + "-clients" if vault.TEST
                                                 else os.path.join(vault.HOME, ".local/share/cobra-clients"))


def _skip(label, rel):
    parts = rel.split("/")
    n = parts[-1]
    if n in SKIP_NAMES or n.endswith(".tmp") or vault.TMP_TAG in n or ".tmp" in n.rsplit(".", 1)[-1] or n.endswith(".part"):
        return True
    if label == "cobra-ai" and parts[0] == "backups":           # self-edit code copies: not your data
        return True
    if label in ("cobra-docs", "cobra-clients") and parts[0] == "cache":           # locker thumbnails: regenerated on demand
        return True
    if "__pycache__" in parts:
        return True
    return False


def collect():
    out = []
    for label, root in roots():
        if not os.path.isdir(root):
            continue
        for dp, dns, fns in os.walk(root):
            dns[:] = sorted(d for d in dns if not os.path.islink(os.path.join(dp, d)))
            for fn in sorted(fns):
                p = os.path.join(dp, fn)
                rel = os.path.relpath(p, root).replace(os.sep, "/")
                if _skip(label, rel) or os.path.islink(p) or not os.path.isfile(p):
                    continue
                try:
                    out.append((f"{label}/{rel}", p, os.path.getsize(p)))
                except OSError:
                    pass
    return out


# ── chunked AES-GCM stream ───────────────────────────────────────────────
class _EncWriter(io.RawIOBase):
    def __init__(self, f, key, prefix, aad):
        self.f, self.g, self.prefix, self.aad = f, AESGCM(key), prefix, aad
        self.buf, self.idx = bytearray(), 0

    def writable(self):
        return True

    def write(self, b):
        self.buf += b
        while len(self.buf) > CHUNK:
            self._emit(bytes(self.buf[:CHUNK]), False)
            del self.buf[:CHUNK]
        return len(b)

    def _emit(self, chunk, last):
        nonce = self.prefix + struct.pack(">I", self.idx)
        ct = self.g.encrypt(nonce, chunk, self.aad + struct.pack(">QB", self.idx, last))
        self.f.write(struct.pack(">BI", last, len(ct)) + ct)
        self.idx += 1

    def finish(self):
        self._emit(bytes(self.buf), True)
        self.buf = bytearray()


class _DecReader(io.RawIOBase):
    def __init__(self, f, key, prefix, aad):
        self.f, self.g, self.prefix, self.aad = f, AESGCM(key), prefix, aad
        self.buf, self.idx, self.done = b"", 0, False

    def readable(self):
        return True

    def _next(self):
        h = self.f.read(5)
        if len(h) < 5:
            raise ValueError("backup is truncated")
        last, n = struct.unpack(">BI", h)
        ct = self.f.read(n)
        if len(ct) < n or n > CHUNK + 64:
            raise ValueError("backup is truncated")
        try:
            pt = self.g.decrypt(self.prefix + struct.pack(">I", self.idx), ct, self.aad + struct.pack(">QB", self.idx, last))
        except InvalidTag:
            raise ValueError("backup is damaged or the key is wrong") from None
        self.idx += 1
        if last:
            self.done = True
            if self.f.read(1):
                raise ValueError("unexpected data after the end of the backup")
        return pt

    def read(self, n=-1):
        while (n < 0 or len(self.buf) < n) and not self.done:
            self.buf += self._next()
        if n < 0:
            out, self.buf = self.buf, b""
        else:
            out, self.buf = self.buf[:n], self.buf[n:]
        return out

    def readinto(self, b):
        d = self.read(len(b))
        b[:len(d)] = d
        return len(d)


def read_header(path):
    with open(path, "rb") as f:
        if f.read(len(MAGIC)) != MAGIC:
            raise ValueError("not a COBRA backup")
        n = struct.unpack(">I", f.read(4))[0]
        if n > 1 << 20:
            raise ValueError("not a COBRA backup")
        raw = f.read(n)
    h = json.loads(raw)
    h["_raw_len"] = len(MAGIC) + 4 + n
    h["_aad"] = hashlib.sha256(raw).digest()[:16]
    return h


def _open_stream(path, bk):
    h = read_header(path)
    f = open(path, "rb")
    f.seek(h["_raw_len"])
    return f, _DecReader(f, bk, vault.unb64(h["nonce_prefix"]), h["_aad"])


# ── backup ───────────────────────────────────────────────────────────────
def _unique(dest, prefix):
    base = f"{prefix}-{time.strftime('%Y%m%d-%H%M')}"
    p, i = os.path.join(dest, base + EXT), 2
    while os.path.exists(p):
        p = os.path.join(dest, f"{base}-{i}{EXT}")
        i += 1
    return p


def list_backups(dest, prefix="cobra-backup"):
    try:
        names = [n for n in os.listdir(dest) if n.startswith(prefix + "-") and n.endswith(EXT)]
    except OSError:
        return []
    out = []
    for n in names:
        p = os.path.join(dest, n)
        try:
            st = os.stat(p)
            out.append({"path": p, "name": n, "size": st.st_size, "mtime": st.st_mtime})
        except OSError:
            pass
    out.sort(key=lambda b: (b["mtime"], b["name"]), reverse=True)
    return out


def prune(dest, prefix, keep):
    for b in list_backups(dest, prefix)[max(1, keep):]:
        try:
            os.remove(b["path"])
        except OSError:
            pass


def make_backup(dest, prefix="cobra-backup", keep=14):
    """Write one encrypted archive. Returns {path, size, files, bytes}. Raises on any problem (nothing half-written stays)."""
    bk, mat = vault.backup_material()
    files = collect()
    summary = {"files": len(files), "bytes": sum(s for _, _, s in files), "roots": {}}
    for arc, _, s in files:
        r = summary["roots"].setdefault(arc.split("/", 1)[0], {"files": 0, "bytes": 0})
        r["files"] += 1
        r["bytes"] += s
    prefix_nonce = os.urandom(8)
    header = {"v": 1, "app": "COBRA Command", "created": time.time(), "host": socket.gethostname(), **mat,
              "nonce_prefix": vault.b64(prefix_nonce), "chunk": CHUNK, "summary": summary}
    raw = json.dumps(header).encode()
    aad = hashlib.sha256(raw).digest()[:16]
    os.makedirs(dest, exist_ok=True)
    path = _unique(dest, prefix)
    part = path + ".part"
    n_ok = 0
    try:
        with open(part, "wb") as f:
            f.write(MAGIC + struct.pack(">I", len(raw)) + raw)
            w = _EncWriter(f, bk, prefix_nonce, aad)
            with tarfile.open(fileobj=w, mode="w|gz", compresslevel=6) as tar:
                for arc, p, _ in files:
                    try:
                        st = os.stat(p)
                        ti = tarfile.TarInfo(arc)
                        ti.mtime, ti.mode = int(st.st_mtime), 0o600
                        if vault.is_encrypted(p) or st.st_size < (16 << 20):
                            data = vault.read_bytes(p)            # private files go in decrypted (the archive itself is encrypted)
                            ti.size = len(data)
                            tar.addfile(ti, io.BytesIO(data))
                        else:
                            with open(p, "rb") as src:
                                ti.size = os.fstat(src.fileno()).st_size
                                tar.addfile(ti, src)
                        n_ok += 1
                    except FileNotFoundError:
                        continue                                  # vanished meanwhile
            w.finish()
            f.flush()
            os.fsync(f.fileno())
        verify(part, bk)
        os.replace(part, path)
    except BaseException:
        try:
            os.remove(part)
        except OSError:
            pass
        raise
    prune(dest, prefix, keep)
    return {"path": path, "size": os.path.getsize(path), "files": n_ok, "bytes": summary["bytes"]}


def verify(path, bk):
    """Decrypt every chunk and walk the tar index (no files written)."""
    f, r = _open_stream(path, bk)
    n = 0
    try:
        with tarfile.open(fileobj=r, mode="r|gz") as tar:
            for _ in tar:
                n += 1
        r.read()
        if not r.done:
            raise ValueError("backup is truncated")
    finally:
        f.close()
    return n


def info(path):
    """What a backup contains (no key needed) + whether it needs the recovery code here."""
    h = read_header(path)
    try:
        vault.backup_key_for(h)
        need = False
    except Exception:
        need = True
    return {"path": path, "name": os.path.basename(path), "created": h.get("created", 0), "host": h.get("host", ""),
            "size": os.path.getsize(path), "summary": h.get("summary", {}), "needsCode": need}


def _safe_target(label, rel, rootmap):
    root = rootmap.get(label)
    if not root or not rel or rel.startswith("/") or any(x in ("", ".", "..") for x in rel.split("/")):
        return None
    dest = os.path.abspath(os.path.join(root, rel))
    r = os.path.abspath(root)
    if not dest.startswith(r + os.sep) or os.path.islink(dest):
        return None
    d = os.path.dirname(dest)                              # no symlinked parent dirs
    while d != r:
        if os.path.islink(d):
            return None
        d = os.path.dirname(d)
    return dest


def restore(path, code="", safety_dir=None):
    """Restore a backup over the current data. Returns {files, safety}. Raises before touching anything if the archive is bad."""
    h = read_header(path)
    bk = vault.backup_key_for(h, code or None)
    nfiles = verify(path, bk)                              # 1) whole archive decrypts and parses
    rootmap = dict(roots())
    safety = make_backup(safety_dir or default_dir(), prefix="cobra-safety", keep=3)   # 2) snapshot of what's here now
    f, r = _open_stream(path, bk)                          # 3) write back
    written, skipped = 0, 0
    try:
        with tarfile.open(fileobj=r, mode="r|gz") as tar:
            for m in tar:
                if not m.isreg():
                    continue
                label, _, rel = m.name.partition("/")
                dest = None if _skip(label, rel) else _safe_target(label, rel, rootmap)
                if not dest:
                    skipped += 1
                    continue
                data = tar.extractfile(m).read()
                vault.write_bytes(dest, data, True if label in ("cobra-docs", "cobra-clients", "cobra-payments") else None)   # private files + locker re-encrypted with this machine's key
                try:
                    os.utime(dest, (m.mtime, m.mtime))
                except OSError:
                    pass
                written += 1
    finally:
        f.close()
    return {"files": written, "skipped": skipped, "total": nfiles, "safety": safety["path"]}


def load_state():
    try:
        with open(STATE) as fh:
            return json.load(fh)
    except Exception:
        return {}


def save_state(d):
    vault.write_bytes(STATE, json.dumps(d, indent=1).encode(), encrypt_=False)


def _idle_priority():
    """This worker thread only: lowest CPU and IO priority (Linux nice/ionice are per thread)."""
    tid = threading.get_native_id()
    try:
        os.setpriority(os.PRIO_PROCESS, tid, 19)
    except OSError:
        pass
    try:
        subprocess.run(["ionice", "-c", "3", "-p", str(tid)], capture_output=True, timeout=5)
    except Exception:
        pass


def human(n):
    for u in ("B", "KB", "MB", "GB"):
        if n < 1024 or u == "GB":
            return f"{n:.0f} {u}" if u == "B" else f"{n:.1f} {u}"
        n /= 1024


# ── Settings → Privacy backend ───────────────────────────────────────────
class Backup(QObject):
    changed = Signal()
    toast = Signal(str)
    statusReady = Signal(str)          # JSON: vault + backup status
    codeReady = Signal(str)            # JSON {ok, code, error}
    restoreInfo = Signal(str)          # JSON info() of the picked backup, or {error}
    restoreDone = Signal(str)          # JSON {ok, msg}
    busyChanged = Signal()

    def __init__(self, x):
        super().__init__()
        self.x = x
        self._busy = ""
        self._timer = QTimer(self)
        self._timer.setInterval(3600 * 1000)
        self._timer.timeout.connect(self._auto)
        if not vault.TEST or os.environ.get("HUD_BACKUP_DIR"):            # test instances never back up on their own
            self._timer.start()
            QTimer.singleShot(20 * 60 * 1000, self._auto)              # never right at login

    # ── config ──
    @property
    def cfg(self):
        return self.x.cfg

    def _save_cfg(self):
        from extras import CONFIG, save_json
        save_json(CONFIG, self.cfg)
        self.changed.emit()

    def dest(self):
        return os.path.expanduser(self.cfg.get("backup_dir") or default_dir())

    def keep(self):
        try:
            return max(1, min(90, int(self.cfg.get("backup_keep", 14))))
        except (TypeError, ValueError):
            return 14

    def _daily(self):
        return bool(self.cfg.get("backup_enabled", True))

    def _get_busy(self):
        return self._busy

    daily = Property(bool, _daily, notify=changed)
    busy = Property(str, _get_busy, notify=busyChanged)

    def _set_busy(self, v):
        self._busy = v
        self.busyChanged.emit()

    def _bg(self, name, fn):
        if self._busy:
            self.toast.emit(f"busy: {self._busy}…")
            return False
        self._set_busy(name)

        def go():
            try:
                fn()
            finally:
                self._set_busy("")
                self.statusAsync()
        threading.Thread(target=go, daemon=True).start()
        return True

    # ── status ──
    def status(self):
        v = vault.status()
        st = load_state()
        dest = self.dest()
        home = os.path.realpath(vault.HOME)
        try:
            same = os.stat(dest if os.path.isdir(dest) else home).st_dev == os.stat(home).st_dev
        except OSError:
            same = True
        bl = list_backups(dest)
        return {"vault": v, "daily": self._daily(), "dest": dest, "destShort": dest.replace(vault.HOME, "~", 1), "sameDisk": same,
                "keep": self.keep(), "last": st.get("last", 0), "lastSize": st.get("size", 0), "lastSizeH": human(st.get("size", 0)),
                "lastFiles": st.get("files", 0), "error": st.get("error", ""), "count": len(bl),
                "pinSet": bool(self.x.brain and self.x.brain.hasPin())}

    @Slot()
    def statusAsync(self):
        def go():
            try:
                self.statusReady.emit(json.dumps(self.status()))
            except Exception as e:
                self.statusReady.emit(json.dumps({"error": e.__class__.__name__}))
        threading.Thread(target=go, daemon=True).start()

    # ── recovery code ──
    def _pin_ok(self, pin):
        b = self.x.brain
        return not (b and b.hasPin()) or b.checkPin(pin)

    @Slot(str)
    def showCodeAsync(self, pin):
        def go():
            try:
                if not self._pin_ok(pin):
                    self.codeReady.emit(json.dumps({"ok": False, "error": "wrong PIN"}))
                    return
                self.codeReady.emit(json.dumps({"ok": True, "code": vault.recovery_code()}))
            except Exception as e:
                self.codeReady.emit(json.dumps({"ok": False, "error": str(e) or e.__class__.__name__}))
        threading.Thread(target=go, daemon=True).start()

    @Slot(str)
    def regenerateCodeAsync(self, pin):
        def go():
            try:
                if not self._pin_ok(pin):
                    self.codeReady.emit(json.dumps({"ok": False, "error": "wrong PIN"}))
                    return
                code = vault.regenerate_code()
                self.codeReady.emit(json.dumps({"ok": True, "code": code, "new": True}))
                self.toast.emit("new recovery code — older backups still open with the old one")
            except Exception as e:
                self.codeReady.emit(json.dumps({"ok": False, "error": str(e) or e.__class__.__name__}))
            self.statusAsync()
        threading.Thread(target=go, daemon=True).start()

    @Slot()
    def codeSaved(self):
        vault.mark_code_saved()
        self.statusAsync()

    @Slot(str)
    def unlockWithCode(self, code):
        def go():
            try:
                vault.unlock_with_code(code)
                self.toast.emit("vault unlocked — restart COBRA to load your data")
            except Exception as e:
                self.toast.emit(f"!  {e}")
        self._bg("unlocking", go)

    @Slot()
    def moveToKeyring(self):
        def go():
            try:
                vault.move_to_keyring()
                self.toast.emit("data key moved to KWallet")
            except Exception as e:
                self.toast.emit(f"!  KWallet unavailable ({e})")
        self._bg("moving key", go)

    # ── vault on/off ──
    @Slot(bool)
    def setVaultEnabled(self, on):
        def go():
            try:
                r = vault.set_enabled(on)
                self.cfg["vault_enabled"] = bool(on)
                self._save_cfg()
                bad = r.get("failed") or []
                if on:
                    self.toast.emit(f"encryption on — {r.get('encrypted', 0)} file(s) encrypted" + (f", {len(bad)} failed" if bad else ""))
                else:
                    self.toast.emit(f"encryption off — {r.get('decrypted', 0)} file(s) decrypted" + (f", {len(bad)} failed" if bad else ""))
            except Exception as e:
                self.toast.emit(f"!  couldn't change encryption ({e})")
        self._bg("encrypting" if on else "decrypting", go)

    # ── backup settings ──
    @Slot(bool)
    def setDaily(self, on):
        self.cfg["backup_enabled"] = bool(on)
        self._save_cfg()
        self.statusAsync()

    @Slot(int)
    def setKeep(self, n):
        self.cfg["backup_keep"] = max(1, min(90, int(n)))
        self._save_cfg()
        self.statusAsync()

    @Slot()
    def pickDestination(self):
        def go():
            start = self.dest() if os.path.isdir(self.dest()) else vault.HOME
            r = subprocess.run(["zenity", "--file-selection", "--directory", "--title=Back up COBRA to…", f"--filename={start}/"],
                               capture_output=True, text=True, env={**os.environ, "GTK_USE_PORTAL": "1"})
            p = r.stdout.strip()
            if p and os.path.isdir(p):
                self.cfg["backup_dir"] = p
                self._save_cfg()
                self.toast.emit("backups → " + p.replace(vault.HOME, "~", 1))
                self.statusAsync()
        threading.Thread(target=go, daemon=True).start()

    # ── run ──
    def _run_backup(self, idle):
        if idle:
            _idle_priority()
        st = load_state()
        try:
            r = make_backup(self.dest(), keep=self.keep())
            st.update(last=time.time(), size=r["size"], files=r["files"], path=r["path"], error="")
            save_state(st)
            return r
        except Exception as e:
            st.update(error=f"{e.__class__.__name__}: {e}"[:200], errorAt=time.time())
            save_state(st)
            raise

    @Slot()
    def backupNow(self):
        def go():
            try:
                r = self._run_backup(False)
                self.toast.emit(f"✓  backed up {r['files']} files · {human(r['size'])}")
            except Exception as e:
                self.toast.emit(f"!  backup failed ({e})")
        self._bg("backing up", go)

    def _auto(self):
        if not self._daily() or self._busy:
            return
        if time.time() - load_state().get("last", 0) < DAY:
            return
        try:
            with open("/proc/uptime") as fh:
                if float(fh.read().split()[0]) < 20 * 60:
                    return
        except (OSError, ValueError):
            pass

        def go():
            try:
                self._run_backup(True)
            except Exception:
                pass                                   # shown in Settings (last error)
        self._bg("daily backup", go)

    # ── restore ──
    @Slot()
    def pickRestore(self):
        def go():
            start = self.dest() if os.path.isdir(self.dest()) else vault.HOME
            r = subprocess.run(["zenity", "--file-selection", "--title=Restore COBRA from…", f"--filename={start}/",
                                f"--file-filter=COBRA backups | *{EXT}"],
                               capture_output=True, text=True, env={**os.environ, "GTK_USE_PORTAL": "1"})
            p = r.stdout.strip()
            if p:
                self.inspect(p)
        threading.Thread(target=go, daemon=True).start()

    @Slot(str)
    def inspect(self, path):
        def go():
            try:
                self.restoreInfo.emit(json.dumps(info(path)))
            except Exception as e:
                self.restoreInfo.emit(json.dumps({"error": str(e) or e.__class__.__name__, "path": path}))
        threading.Thread(target=go, daemon=True).start()

    @Slot(str, str)
    def restore(self, path, code):
        def go():
            try:
                r = restore(path, code, self.dest())
                self.restoreDone.emit(json.dumps({"ok": True, "msg": f"restored {r['files']} files — restart COBRA now to load them",
                                                  "safety": r["safety"]}))
            except Exception as e:
                self.restoreDone.emit(json.dumps({"ok": False, "msg": str(e) or e.__class__.__name__}))
        self._bg("restoring", go)

    def backups(self):
        return list_backups(self.dest())
