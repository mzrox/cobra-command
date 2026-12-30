"""Client sites monitor: uptime, SSL expiry, WordPress updates. (context property `sites`)

Checks run in background threads every 10 min (also while COBRA is hidden), plus checkNow().
Data: ~/.local/share/hud-pim/sites.json  {"sites": [...], "wp_latest": {"ver", "t"}}
"""
import concurrent.futures, datetime, json, os, re, socket, ssl, subprocess, threading, time, urllib.error, urllib.parse, urllib.request, uuid

from PySide6.QtCore import QObject, QTimer, Signal, Slot

from system import HOME, spawn

DATA = os.environ.get("HUD_COMMAND_SITES") or f"{HOME}/.local/share/hud-pim/sites.json"     # env: test instances
INTERVAL = 600_000                       # 10 min
UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
HDRS = {"User-Agent": UA, "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", "Accept-Language": "en-US,en;q=0.9"}
SLOW_MS = 2000
SSL_WARN = 14
_GEN = re.compile(r'<meta[^>]+name=["\']generator["\'][^>]+content=["\']WordPress\s*([\d.]+)', re.I)
_GEN2 = re.compile(r'<meta[^>]+content=["\']WordPress\s*([\d.]+)["\'][^>]+name=["\']generator', re.I)
_FEEDV = re.compile(r"wordpress\.org/\?v=([\d.]+)")


def _vt(v):
    try:
        return tuple(int(x) for x in v.split("."))
    except Exception:
        return ()


def norm_url(u):
    u = (u or "").strip()
    if not u:
        return ""
    if not re.match(r"^https?://", u, re.I):
        u = "https://" + u
    p = urllib.parse.urlsplit(u)
    if not p.netloc or "." not in p.netloc and "localhost" not in p.netloc:
        return ""
    return urllib.parse.urlunsplit((p.scheme.lower(), p.netloc.lower(), p.path or "/", p.query, ""))


def _get(url, timeout=15, limit=600_000):
    """(code, body str, headers, final url, error) — follows redirects; HTTP errors return their code."""
    req = urllib.request.Request(url, headers=HDRS)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.read(limit).decode("utf-8", "ignore"), r.headers, r.geturl(), ""
    except urllib.error.HTTPError as e:
        try:
            body = e.read(limit).decode("utf-8", "ignore")
        except Exception:
            body = ""
        return e.code, body, e.headers, url, f"HTTP {e.code}"
    except urllib.error.URLError as e:
        r = e.reason
        if isinstance(r, ssl.SSLCertVerificationError):
            return 0, "", {}, url, "SSL invalid: " + (r.verify_message or "cert error")
        return 0, "", {}, url, re.sub(r"^\[Errno -?\d+\]\s*", "", str(r) if not isinstance(r, socket.timeout) else "timeout")[:120]
    except (socket.timeout, TimeoutError):
        return 0, "", {}, url, "timeout"
    except Exception as e:
        return 0, "", {}, url, str(e)[:120]


def ssl_days(host, port=443):
    """(days left or None, error)"""
    try:
        ctx = ssl.create_default_context()
        with socket.create_connection((host, port), timeout=10) as s:
            with ctx.wrap_socket(s, server_hostname=host) as ss:
                na = ss.getpeercert().get("notAfter")
        return int((ssl.cert_time_to_seconds(na) - time.time()) // 86400), ""
    except ssl.SSLCertVerificationError as e:
        return None, (e.verify_message or "invalid cert")
    except ssl.SSLError as e:
        return None, str(e)[:80]
    except Exception:
        return None, ""                       # network hiccup: unknown, not invalid


class Sites(QObject):
    changed = Signal()
    toast = Signal(str)

    def __init__(self, x):
        super().__init__()
        self.x = x                  # Extras: x.sys (System), x.ai (LocalAI), x.cfg (config dict), x.brain, x.ctx (all backends)
        self._lock = threading.Lock()
        self._running = set()       # site ids being checked
        self._pool = concurrent.futures.ThreadPoolExecutor(max_workers=4, thread_name_prefix="sites")
        self.data = self._load()
        self._timer = QTimer(self)
        self._timer.setInterval(INTERVAL)
        self._timer.timeout.connect(lambda: self._check_all(manual=False))
        self._timer.start()
        QTimer.singleShot(45_000, lambda: self._check_all(manual=False, stale_only=True))   # after startup settles

    # ── persistence ───────────────────────────────────────────────────────
    def _load(self):
        try:
            with open(DATA) as f:
                d = json.load(f)
            d.setdefault("sites", [])
            return d
        except Exception:
            return {"sites": [], "wp_latest": {}}

    def _save(self):
        with self._lock:
            os.makedirs(os.path.dirname(DATA), exist_ok=True)
            tmp = DATA + ".tmp"
            with open(tmp, "w") as f:
                json.dump(self.data, f, indent=2)
            os.replace(tmp, DATA)

    def _site(self, sid):
        return next((s for s in self.data["sites"] if s.get("id") == sid), None)

    # ── checks ────────────────────────────────────────────────────────────
    def _wp_latest(self):
        w = self.data.get("wp_latest") or {}
        if w.get("ver") and time.time() - w.get("t", 0) < 86400:
            return w["ver"]
        code, body, _, _, _ = _get("https://api.wordpress.org/core/version-check/1.7/", timeout=15, limit=200_000)
        try:
            ver = json.loads(body)["offers"][0]["current"]
            self.data["wp_latest"] = {"ver": ver, "t": time.time()}
            return ver
        except Exception:
            return w.get("ver", "")

    def _check(self, s):
        """Check one site; returns the result fields (merged into the site by the caller)."""
        url = s["url"]
        t0 = time.monotonic()
        code, body, hdrs, final, err = _get(url)
        ms = int((time.monotonic() - t0) * 1000)
        r = {"checked": time.time(), "code": code, "ms": ms if code else -1, "err": err, "final": final}
        fp = urllib.parse.urlsplit(final or url)
        origin = f"{fp.scheme}://{fp.netloc}"
        # SSL
        if fp.scheme == "https":
            r["ssl"], r["sslErr"] = ssl_days(fp.hostname, fp.port or 443)
            if r["ssl"] is None and not err.startswith("SSL") and not code:
                r["sslErr"] = ""                                               # unreachable: SSL unknown, not invalid
        else:
            r["ssl"], r["sslErr"] = None, ("no https" if code else "")
        # keyword
        kw = (s.get("keyword") or "").strip()
        r["kwOk"] = (kw.lower() in body.lower()) if (kw and code) else True
        # WordPress
        low = body.lower()
        link = (hdrs.get("Link", "") if hdrs else "") or ""
        wp = "/wp-content/" in low or "/wp-includes/" in low or "api.w.org" in link
        m = _GEN.search(body) or _GEN2.search(body)
        ver = m.group(1) if m else ""
        now = time.time()
        if code and not wp and now - s.get("wpProbeT", 0) > 86400:            # non-obvious: probe /wp-json/ once a day
            r["wpProbeT"] = now
            c2, b2, _, _, _ = _get(origin + "/wp-json/", timeout=8, limit=8000)
            wp = c2 == 200 and '"namespaces"' in b2
            r["wpProbe"] = wp
        elif code and not wp:
            wp = bool(s.get("wpProbe"))
        if wp and not ver:
            if now - s.get("wpVerT", 0) > 86400 or not s.get("wpVer"):        # feed generator, once a day
                r["wpVerT"] = now
                c3, b3, _, _, _ = _get(origin + "/feed/", timeout=8, limit=20000)
                m = _FEEDV.search(b3) if c3 == 200 else None
                ver = m.group(1) if m else ""
            else:
                ver = s.get("wpVer", "")
        r["wp"], r["wpVer"] = wp if code else s.get("wp", False), ver if code else s.get("wpVer", "")
        # verdict
        if not code or code >= 400 or not r["kwOk"]:
            r["state"] = "down"
            if code and not r["kwOk"]:
                r["err"] = f"missing “{kw}”"
        elif ms > SLOW_MS or (r["ssl"] is not None and r["ssl"] < SSL_WARN) or (fp.scheme == "https" and r["sslErr"]):
            r["state"] = "slow"
        else:
            r["state"] = "up"
        return r

    def _notify(self, s, down):
        name = s.get("name") or urllib.parse.urlsplit(s["url"]).netloc
        if down:
            title, body, icon = f"{name} is down", s.get("err") or f"HTTP {s.get('code')}", "dialog-error"
        else:
            title, body, icon = f"{name} is back up", f"{s.get('ms', 0)} ms", "dialog-information"
        try:
            subprocess.Popen(["notify-send", "-a", "COBRA", "-i", icon, title, body], stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        except Exception:
            pass

    def _run(self, ids, manual):
        try:
            latest = self._wp_latest() if self.data["sites"] else ""
            futs = {}
            for sid in ids:
                s = self._site(sid)
                if s:
                    futs[self._pool.submit(self._check, dict(s))] = sid
            for f in concurrent.futures.as_completed(futs):
                sid = futs[f]
                try:
                    r = f.result()
                except Exception as e:
                    r = {"checked": time.time(), "code": 0, "ms": -1, "err": str(e)[:100], "state": "down"}
                with self._lock:
                    s = self._site(sid)
                    if not s:
                        continue
                    prev = s.get("state")
                    s.update(r)
                    s["hist"] = (s.get("hist") or [])[-11:] + [r.get("ms", -1)]
                    s["latest"] = latest
                    s["outdated"] = bool(s.get("wpVer") and latest and _vt(s["wpVer"]) < _vt(latest))
                    flip = prev in ("up", "slow", "down") and (prev == "down") != (r["state"] == "down")
                    snap = dict(s)
                if flip:
                    self._notify(snap, r["state"] == "down")
                self._running.discard(sid)
                self.changed.emit()
            self._save()
            if manual:
                ss = [self._site(i) for i in ids]
                ss = [s for s in ss if s]
                if len(ss) == 1:
                    s = ss[0]
                    self.toast.emit(f"{'✓' if s['state'] != 'down' else '✕'}  {s.get('name') or urllib.parse.urlsplit(s['url']).netloc}: "
                                    + (s.get('err') or 'HTTP %s' % s.get('code')) + (f" · {s['ms']} ms" if s.get('ms', -1) >= 0 else ""))
                else:
                    down = sum(1 for s in ss if s.get("state") == "down")
                    self.toast.emit(f"✓  checked {len(ss)} sites · {len(ss) - down} up" + (f" · {down} down" if down else ""))
        finally:
            for sid in ids:
                self._running.discard(sid)
            self.changed.emit()

    def _check_all(self, manual, stale_only=False, ids=None):
        if ids is None:
            ids = [s["id"] for s in self.data["sites"]
                   if not stale_only or time.time() - s.get("checked", 0) > INTERVAL / 1000 - 30]
        ids = [i for i in ids if i not in self._running]
        if not ids:
            if manual and not self.data["sites"]:
                self.toast.emit("no sites yet — add one with +")
            return
        self._running.update(ids)
        self.changed.emit()
        threading.Thread(target=self._run, args=(ids, manual), daemon=True).start()

    # ── QML API ───────────────────────────────────────────────────────────
    @Slot(result=str)
    def list(self):
        with self._lock:
            rows = []
            for s in self.data["sites"]:
                r = {k: s[k] for k in ("id", "url", "name", "keyword", "state", "ms", "code", "err", "checked", "wp", "wpVer", "outdated",
                                       "latest", "sslErr") if k in s}
                r.setdefault("name", "")
                r["host"] = urllib.parse.urlsplit(s["url"]).netloc
                r["title"] = s.get("name") or r["host"]
                r["checking"] = s["id"] in self._running
                r["hist"] = ",".join(str(v) for v in (s.get("hist") or []))
                for k, d in (("state", ""), ("ms", -1), ("code", 0), ("err", ""), ("checked", 0), ("wp", False), ("wpVer", ""),
                             ("outdated", False), ("latest", ""), ("keyword", ""), ("sslErr", "")):
                    r.setdefault(k, d)
                r["ssl"] = -9999 if s.get("ssl") is None else s["ssl"]
                rows.append(r)
            return json.dumps(rows)

    def summary(self):
        ss = self.data["sites"]
        return {"total": len(ss), "down": sum(1 for s in ss if s.get("state") == "down"),
                "slow": sum(1 for s in ss if s.get("state") == "slow"), "up": sum(1 for s in ss if s.get("state") == "up")}

    @Slot(str, str, str, result=str)
    def add(self, url, name, keyword):
        u = norm_url(url)
        if not u:
            return "that doesn't look like a URL"
        if any(s["url"].rstrip("/") == u.rstrip("/") for s in self.data["sites"]):
            return "already monitored"
        sid = uuid.uuid4().hex[:8]
        with self._lock:
            self.data["sites"].append({"id": sid, "url": u, "name": name.strip(), "keyword": keyword.strip(), "added": time.time()})
        self._save()
        self.changed.emit()
        self._check_all(manual=True, ids=[sid])
        return ""

    @Slot(str, str, str, str, result=str)
    def update(self, sid, url, name, keyword):
        u = norm_url(url)
        if not u:
            return "that doesn't look like a URL"
        with self._lock:
            s = self._site(sid)
            if not s:
                return "gone"
            changed_url = s["url"] != u
            s.update({"url": u, "name": name.strip(), "keyword": keyword.strip()})
            if changed_url:
                for k in ("hist", "state", "wpProbeT", "wpVerT", "wpProbe", "wpVer", "wp", "ssl"):
                    s.pop(k, None)
        self._save()
        self.changed.emit()
        self._check_all(manual=True, ids=[sid])
        return ""

    @Slot(str)
    def remove(self, sid):
        with self._lock:
            self.data["sites"] = [s for s in self.data["sites"] if s.get("id") != sid]
        self._save()
        self.changed.emit()

    @Slot(str)
    def checkNow(self, sid):
        """'' = every site."""
        self._check_all(manual=True, ids=[sid] if sid else None)

    @Slot(str)
    def open(self, sid):
        s = self._site(sid)
        if s:
            spawn("xdg-open", s["url"])
