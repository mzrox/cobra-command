"""COBRA vault: transparent encryption at rest for private data (chats, brain, knowledge, journal, habits, snippets).

Data key   random 256-bit key in KWallet via Secret Service (label "COBRA data key", attributes application=cobra-command,
           vault=<id>). Keyring missing/locked at first setup → key file AI_DIR/.vault-key (0600, "keyfile" mode, weaker).
File       MAGIC + 12-byte nonce + AES-256-GCM ciphertext (tag included). Plain files still read fine (migration safety).
Recovery   a 24-char base32 code (XXXX-XXXX-…) wraps a copy of the data key (scrypt KEK) in AI_DIR/vault.json. It opens
           backups on a new machine and re-unlocks the vault if KWallet is reset. The code itself is kept encrypted with
           the data key so Settings can show it again (behind the Brain PIN).
Safety     never overwrites an encrypted file it can't decrypt; atomic writes (tmp + fsync + os.replace); migration verifies
           a decrypt round-trip per file before replacing it; idempotent and safe if interrupted.
Test instances (HUD_COMMAND_AI_DIR set) use a key file in their own dir and never encrypt files outside it unless
HUD_PIM_DIR / HUD_JOURNAL_DATA point at scratch dirs too. Env overrides: HUD_VAULT_KEYFILE, HUD_VAULT_NO_KEYRING=1,
HUD_VAULT_KEYRING=1 (let a test instance use the keyring), HUD_PIM_DIR, HUD_CONF_DIR.
The key is never logged or printed.
"""
import base64, glob, json, os, secrets, sys, threading, time

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.primitives.kdf.scrypt import Scrypt

HOME = os.path.expanduser("~")
TEST = bool(os.environ.get("HUD_COMMAND_AI_DIR"))
AI_DIR = os.environ.get("HUD_COMMAND_AI_DIR") or f"{HOME}/.local/share/cobra-ai"
PIM_DIR = os.environ.get("HUD_PIM_DIR") or f"{HOME}/.local/share/hud-pim"
JOURNAL_DATA = os.environ.get("HUD_JOURNAL_DATA") or PIM_DIR
CONF_DIR = os.environ.get("HUD_CONF_DIR") or f"{HOME}/.config/hud-command"
STATE = f"{AI_DIR}/vault.json"
MIRROR = f"{CONF_DIR}/vault-state.json"            # second copy of vault.json (wrapped key only), in case AI_DIR is damaged
KEYFILE = os.environ.get("HUD_VAULT_KEYFILE") or f"{AI_DIR}/.vault-key"
MAGIC = b"COBRAENC1\n"
NONCE = 12
SCRYPT = {"n": 2 ** 15, "r": 8, "p": 1}
ALPH = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
LABEL = "COBRA data key"
APP = "cobra-command"
TMP_TAG = ".vtmp"


class VaultError(RuntimeError):
    pass


class VaultLocked(VaultError):
    pass


_lock = threading.RLock()
_key = None
_state_cache = None
_status = {"state": "new", "note": ""}            # new | ready | locked
_last_try = 0.0
_booted = False


# ── small crypto helpers ─────────────────────────────────────────────────
def b64(b):
    return base64.b64encode(b).decode()


def unb64(s):
    return base64.b64decode(s.encode())


def subkey(key, info):
    return HKDF(algorithm=hashes.SHA256(), length=32, salt=None, info=info).derive(key)


def fingerprint(key):
    return subkey(key, b"cobra-vault-fingerprint")[:8].hex()


def encrypt(data, key):
    n = os.urandom(NONCE)
    return MAGIC + n + AESGCM(key).encrypt(n, bytes(data), None)


def decrypt(blob, key):
    if not blob.startswith(MAGIC):
        raise VaultError("not an encrypted file")
    n = blob[len(MAGIC):len(MAGIC) + NONCE]
    try:
        return AESGCM(key).decrypt(n, blob[len(MAGIC) + NONCE:], None)
    except InvalidTag:
        raise VaultError("wrong key or damaged file") from None


def new_code():
    s = "".join(secrets.choice(ALPH) for _ in range(24))
    return "-".join(s[i:i + 4] for i in range(0, 24, 4))


def norm_code(code):
    c = (code or "").upper().translate({ord("0"): "O", ord("1"): "I", ord("8"): "B"})
    return "".join(ch for ch in c if ch in ALPH)


def _kek(code, kdf):
    c = norm_code(code)
    if len(c) != 24:
        raise VaultError("a recovery code has 24 letters/digits")
    return Scrypt(salt=unb64(kdf["salt"]), length=32, n=kdf["n"], r=kdf["r"], p=kdf["p"]).derive(c.encode())


def wrap(key, code):
    kdf = {"salt": b64(os.urandom(16)), **SCRYPT}
    n = os.urandom(NONCE)
    return {"kdf": kdf, "wrapped": b64(n + AESGCM(_kek(code, kdf)).encrypt(n, key, b"cobra-vault-key"))}


def unwrap(rec, code):
    """rec = {"kdf", "wrapped"} → data key. VaultError on a wrong code."""
    blob = unb64(rec["wrapped"])
    try:
        return AESGCM(_kek(code, rec["kdf"])).decrypt(blob[:NONCE], blob[NONCE:], b"cobra-vault-key")
    except InvalidTag:
        raise VaultError("wrong recovery code") from None


# ── which files are private ──────────────────────────────────────────────
def _scope_pim():
    return not TEST or bool(os.environ.get("HUD_PIM_DIR"))


def _scope_journal():
    return not TEST or bool(os.environ.get("HUD_JOURNAL_DATA"))


def _scope_conf():
    return not TEST or bool(os.environ.get("HUD_CONF_DIR"))


def is_private(path):
    """True for the files the vault encrypts (whether or not they exist yet), within this instance's scope."""
    p = os.path.abspath(path)
    d, n = os.path.split(p)
    if TMP_TAG in n or n.endswith(".tmp"):
        return False
    ai = os.path.abspath(AI_DIR)
    if p in (f"{ai}/brain.json", f"{ai}/knowledge.json") or (d == f"{ai}/sessions" and n.endswith(".json")):
        return True
    if _scope_journal():
        jd = os.path.abspath(JOURNAL_DATA)
        if (d == f"{jd}/journal" and (n.endswith(".md") or n == "meta.json")) or p == f"{jd}/habits.json":
            return True
    if _scope_pim() and p == os.path.abspath(f"{PIM_DIR}/snippets.json"):
        return True
    return False


def private_files():
    """Existing private files in scope."""
    out = [f"{AI_DIR}/brain.json", f"{AI_DIR}/knowledge.json"] + sorted(glob.glob(f"{glob.escape(AI_DIR)}/sessions/*.json"))
    if _scope_journal():
        out += sorted(glob.glob(f"{glob.escape(JOURNAL_DATA)}/journal/*.md")) + [f"{JOURNAL_DATA}/journal/meta.json", f"{JOURNAL_DATA}/habits.json"]
    if _scope_pim():
        out.append(f"{PIM_DIR}/snippets.json")
    return [p for p in out if os.path.isfile(p) and not os.path.islink(p) and is_private(p)]


def is_encrypted(path):
    try:
        with open(path, "rb") as f:
            return f.read(len(MAGIC)) == MAGIC
    except OSError:
        return False


# ── state (vault.json) ───────────────────────────────────────────────────
def _read_json_file(p):
    try:
        with open(p) as f:
            d = json.load(f)
        return d if isinstance(d, dict) and d.get("fp") and d.get("wrapped") else None
    except Exception:
        return None


def _load_state():
    global _state_cache
    if _state_cache is None:
        _state_cache = _read_json_file(STATE)
        if _state_cache is None and _scope_conf():
            m = _read_json_file(MIRROR)                      # AI_DIR/vault.json lost: the mirror in the config dir still has it
            if m and m.get("ai_dir") == os.path.abspath(AI_DIR):
                _state_cache = m
                _save_state(m)
    return _state_cache


def _atomic(path, blob, mode=None):
    d = os.path.dirname(path) or "."
    os.makedirs(d, exist_ok=True)
    if mode is None:
        try:
            mode = os.stat(path).st_mode & 0o777
        except OSError:
            mode = 0o600
    tmp = f"{path}{TMP_TAG}{os.getpid()}.{threading.get_ident()}"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        mv = memoryview(blob)
        while mv:
            mv = mv[os.write(fd, mv):]
        os.fsync(fd)
    finally:
        os.close(fd)
    try:
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.remove(tmp)
        except OSError:
            pass
        raise
    try:
        dfd = os.open(d, os.O_RDONLY)
        try:
            os.fsync(dfd)
        finally:
            os.close(dfd)
    except OSError:
        pass


def _save_state(st):
    global _state_cache
    st = dict(st)
    st["ai_dir"] = os.path.abspath(AI_DIR)
    _atomic(STATE, json.dumps(st, indent=1).encode(), 0o600)
    if _scope_conf():
        try:
            _atomic(MIRROR, json.dumps(st, indent=1).encode(), 0o600)
        except OSError:
            pass
    _state_cache = st


# ── keyring / key file ───────────────────────────────────────────────────
class KeyringUnavailable(VaultError):
    pass


def _keyring_allowed():
    if os.environ.get("HUD_VAULT_NO_KEYRING"):
        return False
    return not TEST or bool(os.environ.get("HUD_VAULT_KEYRING"))


def _timed(fn, secs):
    """Run fn in a thread; KeyringUnavailable if it doesn't finish (a hung D-Bus call must not freeze COBRA)."""
    box = {}

    def go():
        try:
            box["v"] = fn()
        except BaseException as e:                       # noqa: BLE001 — re-raised below
            box["e"] = e
    t = threading.Thread(target=go, daemon=True)
    t.start()
    t.join(secs)
    if t.is_alive():
        raise KeyringUnavailable("keyring did not answer")
    if "e" in box:
        raise box["e"]
    return box.get("v")


def _collection(conn, unlock):
    import secretstorage
    try:
        col = secretstorage.get_default_collection(conn)
        if col.is_locked() and unlock:
            col.unlock()                                  # KWallet asks for its password (only if it wasn't opened at login)
        if col.is_locked():
            raise KeyringUnavailable("keyring is locked")
        return col
    except KeyringUnavailable:
        raise
    except Exception as e:
        raise KeyringUnavailable(e.__class__.__name__) from None


def _kr_get(vid, unlock=False):
    import secretstorage
    try:
        conn = secretstorage.dbus_init()
    except Exception as e:
        raise KeyringUnavailable(e.__class__.__name__) from None
    try:
        col = _collection(conn, unlock)
        for it in col.search_items({"application": APP, "vault": vid}):
            if it.is_locked():
                it.unlock()
            return unb64(it.get_secret().decode())
        return None
    finally:
        try:
            conn.close()
        except Exception:
            pass


def _kr_all(unlock=False):
    """Every COBRA data key in the keyring (used only when vault.json was lost)."""
    import secretstorage
    conn = secretstorage.dbus_init()
    try:
        col = _collection(conn, unlock)
        return [unb64(it.get_secret().decode()) for it in col.search_items({"application": APP})]
    finally:
        conn.close()


def _kr_put(vid, key):
    import secretstorage
    try:
        conn = secretstorage.dbus_init()
    except Exception as e:
        raise KeyringUnavailable(e.__class__.__name__) from None
    try:
        col = _collection(conn, False)                   # never prompt during setup: locked → key file instead
        col.create_item(LABEL, {"application": APP, "vault": vid}, b64(key).encode(), replace=True, content_type="text/plain")
    except KeyringUnavailable:
        raise
    except Exception as e:
        raise KeyringUnavailable(e.__class__.__name__) from None
    finally:
        try:
            conn.close()
        except Exception:
            pass
    if _kr_get(vid) != key:                               # read it back before trusting it
        raise KeyringUnavailable("keyring didn't keep the key")


def _kr_delete(vid):
    import secretstorage
    conn = secretstorage.dbus_init()
    try:
        col = _collection(conn, False)
        for it in col.search_items({"application": APP, "vault": vid}):
            it.delete()
    finally:
        conn.close()


def _write_keyfile(key):
    _atomic(KEYFILE, b64(key).encode() + b"\n", 0o600)


def _read_keyfile():
    try:
        with open(KEYFILE) as f:
            return unb64(f.read().strip())
    except Exception:
        return None


def _store_key(st, key):
    """Keep the key in the keyring when possible, else in the key file. Returns the mode used."""
    if _keyring_allowed():
        try:
            _timed(lambda: _kr_put(st["id"], key), 10)
            return "keyring"
        except Exception as e:
            _status["note"] = f"keyring unavailable ({e}) — using a key file"
    _write_keyfile(key)
    return "keyfile"


# ── key resolution ───────────────────────────────────────────────────────
def _sample_encrypted():
    for p in private_files():
        if is_encrypted(p):
            return p
    return None


def _setup():
    """First run: new data key + recovery code."""
    key = AESGCM.generate_key(256)
    code = new_code()
    st = {"v": 1, "id": secrets.token_hex(8), "enabled": True, "created": time.time(), "fp": fingerprint(key),
          "code_saved": False, "code_created": time.time()}
    st["mode"] = _store_key(st, key)
    st.update(wrap(key, code))
    st["code_enc"] = b64(encrypt(code.encode(), subkey(key, b"cobra-recovery-code")))
    _save_state(st)
    print(f"vault: set up ({st['mode']} mode)", file=sys.stderr, flush=True)
    return key


def _fetch(st, interactive):
    if st.get("mode") == "keyring":
        if not _keyring_allowed():
            return None
        tries = 3 if interactive else 1
        for i in range(tries):
            try:
                k = _timed(lambda: _kr_get(st["id"], unlock=interactive and i == tries - 1), 60 if interactive and i == tries - 1 else 8)
                if k:
                    return k
                return None
            except KeyringUnavailable as e:
                _status["note"] = f"keyring: {e}"
                if i < tries - 1:
                    time.sleep(1.5)                      # at login KWallet can come up a moment after COBRA
        return None
    return _read_keyfile()


def _recover_lost_state():
    """vault.json and its mirror are gone but encrypted files exist: find a matching key in the keyring / key file."""
    sample = _sample_encrypted()
    if not sample:
        return None
    with open(sample, "rb") as f:
        blob = f.read()
    cands = []
    if _keyring_allowed():
        try:
            cands += _timed(_kr_all, 10) or []
        except Exception:
            pass
    k = _read_keyfile()
    if k:
        cands.append(k)
    for k in cands:
        try:
            decrypt(blob, k)
        except VaultError:
            continue
        code = new_code()                                 # a fresh code: the old one can't be checked without the old vault.json
        st = {"v": 1, "id": secrets.token_hex(8), "enabled": True, "created": time.time(), "fp": fingerprint(k),
              "code_saved": False, "code_created": time.time()}
        st["mode"] = _store_key(st, k)
        st.update(wrap(k, code))
        st["code_enc"] = b64(encrypt(code.encode(), subkey(k, b"cobra-recovery-code")))
        _save_state(st)
        return k
    return "missing"


def key(interactive=False):
    """The data key, or None if the vault is locked. Sets the vault up on first use (when nothing is encrypted yet)."""
    global _key, _last_try
    if _key:
        return _key
    with _lock:
        if _key:
            return _key
        if _status["state"] == "locked" and not interactive and time.time() - _last_try < 30:
            return None
        _last_try = time.time()
        st = _load_state()
        k = None
        if st is None:                                    # not set up: only startup() (the real app) creates a vault
            r = _recover_lost_state()
            if r == "missing":
                _status.update(state="locked", note="encrypted files found but no key — use your recovery code")
                return None
            if not r:
                return None
            k = r
        else:
            k = _fetch(st, interactive)
            if k and fingerprint(k) != st["fp"]:
                _status["note"] = "the stored key doesn't match this vault"
                k = None
        if not k:
            _status["state"] = "locked"
            print("vault: locked — private files stay encrypted and won't be overwritten", file=sys.stderr, flush=True)
            return None
        _key = k
        _status.update(state="ready")
        return _key


def state():
    with _lock:
        return dict(_load_state() or {})


def enabled():
    st = _load_state()
    return bool(st and st.get("enabled", True))


def mode():
    return (_load_state() or {}).get("mode", "")


def should_encrypt(path):
    return is_private(path) and enabled()


# ── file IO ──────────────────────────────────────────────────────────────
def startup():
    """Called once by app.py main() of the REAL app only (never by tests/imports): set the vault up on first run and
    encrypt any plain private files. Idempotent, safe if interrupted. Returns migrate()'s result or None."""
    global _booted
    if _booted:
        return None
    with _lock:
        if _booted:
            return None
        _booted = True
        try:
            if _load_state() is None and not _sample_encrypted():
                _setup()
            if key(interactive=True) and enabled():
                r = migrate()
                if r["encrypted"]:
                    print(f"vault: encrypted {r['encrypted']} file(s)", file=sys.stderr, flush=True)
                return r
        except Exception as e:                            # never stop COBRA from starting
            print(f"vault: startup check skipped ({e.__class__.__name__})", file=sys.stderr, flush=True)
        return None


def read_bytes(path):
    """Plaintext of `path`, encrypted or not. VaultLocked if it's encrypted and no key is available."""
    with open(path, "rb") as f:
        data = f.read()
    if not data.startswith(MAGIC):
        return data
    k = key()
    if not k:
        raise VaultLocked(os.path.basename(path))
    return decrypt(data, k)


def read_text(path):
    return read_bytes(path).decode("utf-8", "replace")


def write_bytes(path, data, encrypt_=None):
    """Atomic write; encrypted when the vault is set up + on and `path` is a private file (or encrypt_=True)."""
    data = data.encode() if isinstance(data, str) else bytes(data)
    enc = should_encrypt(path) if encrypt_ is None else encrypt_
    k = key() if enc else None
    if enc and not k:
        raise VaultLocked(os.path.basename(path))
    if is_encrypted(path):                                # never clobber an encrypted file we can't read
        kk = k or key()
        if not kk:
            raise VaultLocked(os.path.basename(path))
        with open(path, "rb") as f:
            decrypt(f.read(), kk)                         # raises VaultError if it was made with another key
    if enc:
        _atomic(path, encrypt(data, k), 0o600)
    else:
        _atomic(path, data)


def write_text(path, text, encrypt_=None):
    write_bytes(path, text.encode("utf-8"), encrypt_)


def load_json(path, default=None):
    try:
        return json.loads(read_bytes(path))
    except Exception:
        return default


def save_json(path, data, indent=1, encrypt_=None):
    write_bytes(path, json.dumps(data, indent=indent, ensure_ascii=False).encode("utf-8"), encrypt_)


# ── migration ────────────────────────────────────────────────────────────
def _clean_tmp():
    dirs = {os.path.dirname(p) for p in private_files()} | {AI_DIR, f"{AI_DIR}/sessions", f"{JOURNAL_DATA}/journal", JOURNAL_DATA, PIM_DIR}
    now = time.time()
    for d in dirs:
        for t in glob.glob(f"{glob.escape(d)}/*{TMP_TAG}*"):
            try:
                pid = int(t.rsplit(TMP_TAG, 1)[1].split(".")[0])
                alive = pid == os.getpid() or os.path.exists(f"/proc/{pid}")
            except (ValueError, IndexError):
                alive = False
            try:
                if not alive or now - os.path.getmtime(t) > 3600:    # left behind by an interrupted write/migration
                    os.remove(t)
            except OSError:
                pass


def _convert(p, k, to_encrypted):
    """Encrypt (or decrypt) one file in place, verified. Returns True if it changed."""
    st = os.stat(p)
    with open(p, "rb") as f:
        raw = f.read()
    if raw.startswith(MAGIC) == to_encrypted:
        return False
    plain = decrypt(raw, k) if not to_encrypted else raw
    out = encrypt(plain, k) if to_encrypted else plain
    if to_encrypted and decrypt(out, k) != plain:
        raise VaultError("round-trip check failed")
    tmp = f"{p}{TMP_TAG}{os.getpid()}.m"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        os.write(fd, out)
        os.fsync(fd)
    finally:
        os.close(fd)
    with open(tmp, "rb") as f:                            # verify what actually hit the disk
        back = f.read()
    if (decrypt(back, k) if to_encrypted else back) != plain:
        os.remove(tmp)
        raise VaultError("written copy didn't verify")
    st2 = os.stat(p)
    if (st2.st_mtime_ns, st2.st_size) != (st.st_mtime_ns, st.st_size):   # someone wrote it meanwhile: try next time
        os.remove(tmp)
        return False
    if not to_encrypted:
        os.chmod(tmp, st.st_mode & 0o777)
    os.replace(tmp, p)
    return True


def migrate():
    """Encrypt every plain private file in place. Safe to run any number of times, and after an interruption."""
    out = {"encrypted": 0, "already": 0, "failed": []}
    with _lock:
        k = key()
        if not k or not enabled():
            return out
        _clean_tmp()
        for p in private_files():
            try:
                if _convert(p, k, True):
                    out["encrypted"] += 1
                else:
                    out["already"] += 1
            except Exception as e:
                out["failed"].append(f"{os.path.basename(p)}: {e.__class__.__name__}")
    return out


def decrypt_all():
    """Turn every encrypted private file back into plain text (vault switched off)."""
    out = {"decrypted": 0, "failed": []}
    with _lock:
        k = key()
        if not k:
            raise VaultLocked("vault")
        for p in private_files():
            try:
                if _convert(p, k, False):
                    out["decrypted"] += 1
            except Exception as e:
                out["failed"].append(f"{os.path.basename(p)}: {e.__class__.__name__}")
    return out


def set_enabled(on):
    with _lock:
        st = _load_state()
        if st is None:                                    # explicit user action: allowed to set the vault up
            if _sample_encrypted() or not on:
                raise VaultLocked("vault")
            _setup()
            st = _load_state()
        st = dict(st)
        st["enabled"] = bool(on)
        _save_state(st)
        return migrate() if on else decrypt_all()


def counts():
    enc = plain = 0
    for p in private_files():
        if is_encrypted(p):
            enc += 1
        else:
            plain += 1
    return {"encrypted": enc, "plain": plain}


def status():
    st = _load_state() or {}
    key()
    return {"setup": bool(st), "enabled": enabled(), "mode": st.get("mode", ""), "state": _status["state"],
            "note": _status["note"], "codeSaved": bool(st.get("code_saved")), "codeCreated": st.get("code_created", 0),
            **counts()}


# ── recovery code ────────────────────────────────────────────────────────
def recovery_code():
    k = key()
    st = _load_state()
    if not k or not st or not st.get("code_enc"):
        raise VaultLocked("vault")
    return decrypt(unb64(st["code_enc"]), subkey(k, b"cobra-recovery-code")).decode()


def regenerate_code():
    """New recovery code (old backups still need the code they were made with)."""
    with _lock:
        k = key()
        if not k:
            raise VaultLocked("vault")
        code = new_code()
        st = dict(_load_state())
        st.update(wrap(k, code))
        st["code_enc"] = b64(encrypt(code.encode(), subkey(k, b"cobra-recovery-code")))
        st["code_saved"] = False
        st["code_created"] = time.time()
        _save_state(st)
        return code


def mark_code_saved():
    with _lock:
        st = _load_state()
        if st:
            st = dict(st)
            st["code_saved"] = True
            _save_state(st)


def unlock_with_code(code):
    """KWallet reset / key file lost: recover the data key from the recovery code and store it again."""
    global _key
    with _lock:
        st = _load_state()
        if not st:
            raise VaultError("no vault on this machine")
        k = unwrap(st, code)
        if fingerprint(k) != st["fp"]:
            raise VaultError("that code belongs to another vault")
        st = dict(st)
        st["mode"] = _store_key(st, k)
        _save_state(st)
        _key = k
        _status.update(state="ready", note="")
        return True


def move_to_keyring():
    """Key-file mode → KWallet (then the key file is wiped)."""
    with _lock:
        k = key()
        st = _load_state()
        if not k or not st:
            raise VaultLocked("vault")
        if st.get("mode") == "keyring":
            return True
        if not _keyring_allowed():
            raise KeyringUnavailable("keyring disabled for this instance")
        _timed(lambda: _kr_put(st["id"], k), 15)
        st = dict(st)
        st["mode"] = "keyring"
        _save_state(st)
        try:
            n = os.path.getsize(KEYFILE)
            with open(KEYFILE, "r+b") as f:
                f.write(os.urandom(n))
                f.flush()
                os.fsync(f.fileno())
            os.remove(KEYFILE)
        except OSError:
            pass
        _status["note"] = ""
        return True


def backup_material():
    """(backup key, header fields) for .cobrabak files: the archive opens with the recovery code alone."""
    k = key()
    st = _load_state()
    if not k or not st:
        raise VaultLocked("vault")
    return subkey(k, b"cobra-backup-v1"), {"kdf": st["kdf"], "wrapped": st["wrapped"], "fp": st["fp"]}


def backup_key_for(header, code=None):
    """Backup key for an archive header: from this vault's key when it matches, else from the recovery code."""
    if not code:
        k = key()
        if k and fingerprint(k) == header.get("fp"):
            return subkey(k, b"cobra-backup-v1")
        raise VaultLocked("recovery code needed")
    k = unwrap(header, code)
    if fingerprint(k) != header.get("fp"):
        raise VaultError("wrong recovery code")
    return subkey(k, b"cobra-backup-v1")


def _reset_for_tests():
    """Tests only: forget cached key/state (as if the process restarted)."""
    global _key, _state_cache, _booted, _last_try
    _key = None
    _state_cache = None
    _booted = False
    _last_try = 0.0
    _status.update(state="new", note="")
