"""Payments (context property `pay`, sidebar → Payments, Ctrl+P): money owed to you and money you owe, added by hand.

A payment: amount + currency, what it's for, who pays (you or someone), the date it was added (editable), paid / not paid.
Storage   DIR (default ~/.local/share/cobra-payments, 700; env HUD_PAYMENTS_DIR; test instances default to <AI_DIR>-payments)
            payments.enc   JSON, AES-256-GCM with the vault data key (always encrypted). Deleted ones stay 30 days ("trash").
Invoice   invoice(pid) → a PDF made on this laptop (pdfdoc.py) from an incoming payment + your invoice details (name,
          contact, how to pay; kept in the same encrypted file). Each payment keeps its number (INV-2026-001) once made.
Monthly   a payment added with "repeats every month" makes a rule; on its day (when COBRA opens or shows) the next
          payment is added, missed months included. Stopping a rule keeps the payments already added.
Months    months() sums by month; exportCsv() writes a plain CSV where you pick.
Nothing runs in the background: the file is read once (worker thread) and written after each change.
Other programs (cobra-link, for Claude Duet) may change the file: writes take DIR/.lock, and the app reloads when
the file changes under it (inotify on DIR, no polling).
"""
import calendar, concurrent.futures, contextlib, datetime as dt, fcntl, json, os, re, secrets, subprocess, threading, time

from PySide6.QtCore import QCoreApplication, QFileSystemWatcher, QObject, Signal, Slot

import vault
from docs import _key, _mkdir, parse_date

DIR = os.environ.get("HUD_PAYMENTS_DIR") or (os.path.abspath(vault.AI_DIR).rstrip("/") + "-payments" if vault.TEST
                                             else f"{vault.HOME}/.local/share/cobra-payments")
DATA = f"{DIR}/payments.enc"
TRASH_DAYS = 30
CURRENCIES = ["PKR", "USD", "EUR", "GBP", "AED", "SAR", "CAD", "AUD", "INR"]
SYMBOL = {"USD": "$", "EUR": "€", "GBP": "£"}
ALIASES = {"rs": "PKR", "rs.": "PKR", "rupees": "PKR", "rupee": "PKR", "pkr": "PKR", "$": "USD", "usd": "USD", "dollar": "USD", "dollars": "USD",
           "€": "EUR", "eur": "EUR", "euro": "EUR", "euros": "EUR", "£": "GBP", "gbp": "GBP", "pound": "GBP", "pounds": "GBP", "aed": "AED",
           "dirham": "AED", "dirhams": "AED", "sar": "SAR", "riyal": "SAR", "cad": "CAD", "aud": "AUD", "inr": "INR"}


def _mtime():
    try:
        return os.stat(DATA).st_mtime_ns
    except OSError:
        return 0


@contextlib.contextmanager
def flock():
    """Cross-process lock for read-modify-write of payments.enc."""
    _mkdir(DIR)
    with open(f"{DIR}/.lock", "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(lk, fcntl.LOCK_UN)


def money(amount, cur):
    a = abs(amount)
    s = f"{a:,.2f}" if a != int(a) else f"{int(a):,}"
    return f"{SYMBOL[cur]}{s}" if cur in SYMBOL else f"{cur} {s}"


def parse_amount(s):
    """'45,000' / '45k' / '1.5k' / '$300' → float or None."""
    s = (s or "").strip().lower().replace(",", "").replace(" ", "")
    s = re.sub(r"^[$€£]|^(rs\.?|pkr|usd|eur|gbp)", "", s)
    m = re.fullmatch(r"(\d+(?:\.\d+)?)(k|m|lac|lakh)?", s)
    if not m:
        return None
    return round(float(m[1]) * {"k": 1e3, "m": 1e6, "lac": 1e5, "lakh": 1e5}.get(m[2] or "", 1), 2)


def parse_day(s):
    """'' → today · today / yesterday / 3d ago / 12 dec / 2026-12-01 → ISO, None if unreadable."""
    s = (s or "").strip().lower()
    t = dt.date.today()
    if s in ("", "today"):
        return t.isoformat()
    if s == "yesterday":
        return (t - dt.timedelta(days=1)).isoformat()
    m = re.fullmatch(r"(\d{1,3})\s*d(?:ays?)?\s*ago", s)
    if m:
        return (t - dt.timedelta(days=int(m[1]))).isoformat()
    for f in ("%d %b", "%d %B", "%b %d", "%B %d"):
        try:
            d = dt.datetime.strptime(s, f).date().replace(year=t.year)
            return (d.replace(year=t.year - 1) if d > t + dt.timedelta(days=31) else d).isoformat()
        except ValueError:
            pass
    return parse_date(s)


def quick(text):
    """'45k logo for Ali from Ali' style → fields. '5000 rs to Hamza for rent' = you pay Hamza.
    Returns {} when there's no amount."""
    w = text.strip().split()
    amount, cur, rest = None, "", []
    for x in w:
        lx = x.lower()
        if amount is None and parse_amount(x) is not None and re.search(r"\d", x):
            amount = parse_amount(x)
            if x[0] in "$€£":
                cur = ALIASES[x[0]]
            continue
        if not cur and lx in ALIASES and amount is not None:
            cur = ALIASES[lx]
            continue
        rest.append(x)
    if amount is None:
        return {}
    s = " ".join(rest)
    dirn, who = "in", ""
    m = re.search(r"\b(from|by)\s+(.+?)(?=\s+(?:for|on|about)\b|$)", s, re.I)
    n = re.search(r"\b(to|owe)\s+(.+?)(?=\s+(?:for|on|about)\b|$)", s, re.I)
    if n and not m:
        dirn, who, s = "out", n[2].strip(), (s[:n.start()] + s[n.end():])
    elif m:
        who, s = m[2].strip(), (s[:m.start()] + s[m.end():])
    cause = re.sub(r"^\s*(for|on|about)\s+", "", re.sub(r"\s+", " ", s)).strip(" ,.-")
    return {"amount": amount, "cur": cur, "who": who, "dir": dirn, "cause": cause}


class Payments(QObject):
    changed = Signal()
    toast = Signal(str)
    openRequested = Signal()                 # launcher: PagePayments takes takePending() and opens that payment

    def __init__(self, x):
        super().__init__()
        self.x = x
        self._pool = concurrent.futures.ThreadPoolExecutor(max_workers=1, thread_name_prefix="payments")
        self._lock = threading.RLock()
        self._d = None
        self._err = ""
        self._mt, self._writing = 0, 0
        app = QCoreApplication.instance()
        if app is not None:
            app.aboutToQuit.connect(lambda: self._pool.shutdown(wait=True))
            _mkdir(DIR)
            self._w = QFileSystemWatcher([DIR])                # changed by another program → reload
            self._w.directoryChanged.connect(self._outside)

    # ── load / save ──────────────────────────────────────────────────────
    def _load(self, force=False):
        if self._d is not None and not force:
            return
        try:
            mt = _mtime()
            if not _key():
                raise vault.VaultLocked("payments")
            d = json.loads(vault.read_bytes(DATA)) if os.path.exists(DATA) else {}
            cut = time.time() - TRASH_DAYS * 86400
            d = {"v": 1, "items": d.get("items", []), "trash": [p for p in d.get("trash", []) if p.get("deleted", 0) > cut],
                 "cur": d.get("cur", "PKR"), "invoice": d.get("invoice", {}), "recurring": d.get("recurring", [])}
            with self._lock:
                self._d, self._err, self._mt = d, "", mt
        except vault.VaultLocked:
            self._err = "The vault is locked. Unlock it in Settings → Privacy with your recovery code."
        except Exception as e:
            self._err = f"Couldn't read your payments ({e.__class__.__name__}). Nothing was changed."
        self.changed.emit()

    def _save(self):
        with self._lock:
            if self._d is None:
                return
            blob = json.dumps(self._d, ensure_ascii=False).encode()
            self._writing += 1

        def go():
            try:
                with flock():
                    vault.write_bytes(DATA, blob, encrypt_=True)
                    self._mt = _mtime()
            except Exception as e:
                self.toast.emit(f"!  couldn't save payments: {e.__class__.__name__}")
            finally:
                with self._lock:
                    self._writing -= 1
        self._pool.submit(go)
        self.changed.emit()

    def _outside(self, *_):
        if self._d is not None and not self._writing and _mtime() != self._mt:
            self._pool.submit(self._load, True)

    def _fresh(self):
        """Before a change: pick up edits another program made since we last read the file."""
        with self._lock:
            if self._d is not None and not self._writing and _mtime() != self._mt:
                self._load(True)

    @Slot()
    def activate(self):
        if self._d is None:
            self._pool.submit(self._load)
        else:
            self._outside()
        self._pool.submit(self._catchup)                       # monthly payments whose day has come (cheap no-op otherwise)

    def ready(self):
        return self._d is not None

    def show(self, pid):
        """Launcher: open the Payments page on this payment."""
        self._pending = pid
        self.openRequested.emit()

    @Slot(result=str)
    def takePending(self):
        p, self._pending = getattr(self, "_pending", ""), ""
        return p

    def _cur(self):
        """Default currency: the one used most (PKR when there's nothing yet)."""
        n = {}
        for p in (self._d or {}).get("items", []):
            n[p["cur"]] = n.get(p["cur"], 0) + 1
        return max(n, key=lambda c: (n[c], c == "PKR")) if n else "PKR"

    def _p(self, pid):
        return next((p for p in (self._d or {}).get("items", []) if p["id"] == pid), None)

    # ── reading ──────────────────────────────────────────────────────────
    @staticmethod
    def _row(p):
        d = dt.date.fromisoformat(p["date"])
        days = (dt.date.today() - d).days
        age = "" if p["paid"] or days < 7 else f"not paid for {days} days"
        return {"id": p["id"], "amount": int(p["amount"]) if p["amount"] == int(p["amount"]) else p["amount"], "cur": p["cur"], "money": money(p["amount"], p["cur"]), "cause": p["cause"],
                "who": p["who"], "dir": p["dir"], "date": p["date"], "dateLabel": d.strftime("%d %b %Y"), "age": age, "old": not p["paid"] and days > 30,
                "paid": p["paid"], "paidOn": dt.date.fromisoformat(p["paid_on"]).strftime("%d %b %Y") if p.get("paid_on") else "",
                "note": p.get("note", ""), "month": d.strftime("%B %Y"), "inv": p.get("inv", ""), "rec": p.get("rec", "")}

    def rows(self, show="open", q=""):
        q = q.strip().lower()
        with self._lock:
            ps = [p for p in (self._d or {}).get("items", [])
                  if (show == "all" or p["paid"] == (show == "paid"))
                  and (not q or q in f"{p['cause']} {p['who']} {p.get('note', '')} {p['cur']} {p['amount']:g}".lower())]
        ps.sort(key=lambda p: (p["date"], p["created"]), reverse=show != "open")       # not paid: oldest first; paid / all: newest first
        return [self._row(p) for p in ps]

    @Slot(str, str, result=str)
    def list(self, show, q):
        return json.dumps(self.rows(show, q))

    @Slot(result=str)
    def meta(self):
        items = (self._d or {}).get("items", [])
        tot = {"in": {}, "out": {}}
        for p in items:
            if not p["paid"]:
                tot[p["dir"]][p["cur"]] = tot[p["dir"]].get(p["cur"], 0) + p["amount"]
        fmt = lambda t: "  ·  ".join(money(v, c) for c, v in sorted(t.items(), key=lambda kv: -kv[1]))
        return json.dumps({"loaded": self._d is not None, "error": self._err, "total": len(items),
                           "open": sum(not p["paid"] for p in items), "paid": sum(p["paid"] for p in items),
                           "owedToMe": fmt(tot["in"]), "iOwe": fmt(tot["out"]), "nIn": sum(p["dir"] == "in" and not p["paid"] for p in items),
                           "nOut": sum(p["dir"] == "out" and not p["paid"] for p in items), "trash": len((self._d or {}).get("trash", [])),
                           "cur": self._cur(), "currencies": CURRENCIES})

    @Slot(str, result=str)
    def people(self, q):
        """Names to pick from: people used before (most used first) + client names."""
        seen = {}
        for p in (self._d or {}).get("items", []):
            if p["who"]:
                seen[p["who"]] = seen.get(p["who"], 0) + 1
        names = sorted(seen, key=lambda n: -seen[n])
        cl = (getattr(self.x, "ctx", None) or {}).get("clients")
        if cl is not None and cl.ready():
            names += [r["name"] for r in cl.rows("", "client") if r["name"] not in seen]
        q = q.strip().lower()
        return json.dumps([n for n in names if not q or q in n.lower()][:8])

    @Slot(str, result=str)
    def quick(self, text):
        q = quick(text)
        if q:
            q["cur"] = q["cur"] or self._cur()
            q["money"] = money(q["amount"], q["cur"])
        return json.dumps(q)

    @Slot(str, result=bool)
    def amountOk(self, s):
        a = parse_amount(s)
        return bool(a and a > 0)

    @Slot(str, result=str)
    def day(self, s):
        return parse_day(s) or ""

    @Slot(str, result=str)
    def paidIso(self, pid):
        p = self._p(pid)
        return (p or {}).get("paid_on", "")

    @Slot(str, result=str)
    def get(self, pid):
        p = self._p(pid)
        r = self._row(p) if p else {}
        if p and p.get("rec"):
            r["repeating"] = any(x["id"] == p["rec"] for x in (self._d or {}).get("recurring", []))
        return json.dumps(r)

    # ── changes ──────────────────────────────────────────────────────────
    def _fields(self, p, f):
        """Apply edits; returns an error message or ''."""
        if "amount" in f:
            a = f["amount"] if isinstance(f["amount"], (int, float)) else parse_amount(str(f["amount"]))
            if not a or a <= 0:
                return "amount: type a number like 45000 or 45k"
            p["amount"] = round(float(a), 2)
        if "date" in f:
            d = parse_day(f["date"])
            if not d:
                return "date: try 12 dec, yesterday or 2026-12-01"
            p["date"] = d
        if "cur" in f and f["cur"]:
            c = ALIASES.get(str(f["cur"]).lower(), str(f["cur"]).upper()[:5])
            p["cur"] = c
        for k, n in (("cause", 300), ("who", 120), ("note", 4000)):
            if k in f:
                p[k] = str(f[k]).strip()[:n]
        if f.get("dir") in ("in", "out"):
            p["dir"] = f["dir"]
        if "paid" in f:
            p["paid"] = bool(f["paid"])
            p["paid_on"] = (parse_day(f.get("paidOn", "")) or dt.date.today().isoformat()) if p["paid"] else ""
        return ""

    @Slot(str, result=str)
    def add(self, fields):
        """JSON fields → new id ('' + toast when something is wrong)."""
        self._fresh()
        if self._d is None:
            return ""
        f = json.loads(fields)
        p = {"id": secrets.token_hex(6), "amount": 0, "cur": self._cur(), "cause": "", "who": "", "dir": "in",
             "date": dt.date.today().isoformat(), "paid": False, "paid_on": "", "note": "", "created": time.time()}
        err = self._fields(p, f)
        if err or not p["amount"]:
            self.toast.emit("!  " + (err or "add an amount"))
            return ""
        with self._lock:
            self._d["items"].append(p)
        if f.get("repeat"):
            self._add_rule(p)
        self._save()
        return p["id"]

    @Slot(str, str, result=bool)
    def update(self, pid, fields):
        self._fresh()
        p = self._p(pid)
        if not p:
            return False
        with self._lock:
            err = self._fields(p, json.loads(fields))
        if err:
            self.toast.emit("!  " + err)
            return False
        self._save()
        return True

    # ── monthly (recurring) payments ─────────────────────────────────────
    @staticmethod
    def _next_month(iso, day):
        d = dt.date.fromisoformat(iso)
        y, m = (d.year + 1, 1) if d.month == 12 else (d.year, d.month + 1)
        return dt.date(y, m, min(day, calendar.monthrange(y, m)[1])).isoformat()

    def _catchup(self):
        """Worker, when COBRA opens/shows: add every monthly payment whose day has come (and any missed months)."""
        if self._d is None or not self._d.get("recurring"):
            return
        today, added = dt.date.today().isoformat(), 0
        with flock():
            if _mtime() != self._mt:
                self._load(True)
            with self._lock:
                for r in self._d.get("recurring", []):
                    n = 0
                    while r["next"] <= today and n < 24:
                        self._d["items"].append({"id": secrets.token_hex(6), "amount": r["amount"], "cur": r["cur"], "cause": r["cause"],
                                                 "who": r["who"], "dir": r["dir"], "date": r["next"], "paid": False, "paid_on": "",
                                                 "note": "", "created": time.time(), "rec": r["id"]})
                        r["next"] = self._next_month(r["next"], r["day"])
                        n += 1
                    added += n
                blob = json.dumps(self._d, ensure_ascii=False).encode() if added else None
            if blob:
                vault.write_bytes(DATA, blob, encrypt_=True)
                self._mt = _mtime()
        if added:
            self.changed.emit()
            self.toast.emit(f"added {added} monthly payment{'s' if added > 1 else ''}")

    @Slot(result=str)
    def recurring(self):
        out = []
        for r in (self._d or {}).get("recurring", []):
            who = (r["who"] + " pays you") if r["dir"] == "in" else ("you pay " + r["who"]) if r["who"] else "you pay"
            out.append({"id": r["id"], "money": money(r["amount"], r["cur"]), "cause": r["cause"], "who": who, "dir": r["dir"],
                        "day": r["day"], "next": dt.date.fromisoformat(r["next"]).strftime("%d %b %Y")})
        return json.dumps(out)

    @Slot(str)
    def stopRecurring(self, rid):
        self._fresh()
        with self._lock:
            rs = (self._d or {}).get("recurring", [])
            r = next((r for r in rs if r["id"] == rid), None)
            if r:
                rs.remove(r)
        if r:
            self._save()
            self.toast.emit(f"stopped: {money(r['amount'], r['cur'])} every month · past ones stay")

    def _add_rule(self, p):
        day = dt.date.fromisoformat(p["date"]).day
        r = {"id": secrets.token_hex(6), "amount": p["amount"], "cur": p["cur"], "cause": p["cause"], "who": p["who"], "dir": p["dir"],
             "day": day, "next": self._next_month(p["date"], day), "created": time.time()}
        with self._lock:
            self._d.setdefault("recurring", []).append(r)
            p["rec"] = r["id"]
        # a start date months ago: fill in the months since, right away
        if r["next"] <= dt.date.today().isoformat():
            self._pool.submit(self._catchup)

    # ── month view + CSV ─────────────────────────────────────────────────
    @Slot(result=str)
    def months(self):
        """Per month (newest first): money that came in / went out (by the day it was paid) and what is still owed from
        payments added that month. Plus who still owes you, and who you still owe."""
        items = (self._d or {}).get("items", [])
        fmt = lambda t: "  ·  ".join(money(v, c) for c, v in sorted(t.items(), key=lambda kv: -kv[1]))
        ms = {}

        def m(key):
            return ms.setdefault(key, {"in": {}, "out": {}, "owed": {}, "nIn": 0, "nOut": 0, "nOwed": 0})
        for p in items:
            if p["paid"] and p.get("paid_on"):
                b = m(p["paid_on"][:7])
                b[p["dir"]][p["cur"]] = b[p["dir"]].get(p["cur"], 0) + p["amount"]
                b["nIn" if p["dir"] == "in" else "nOut"] += 1
            elif not p["paid"] and p["dir"] == "in":
                b = m(p["date"][:7])
                b["owed"][p["cur"]] = b["owed"].get(p["cur"], 0) + p["amount"]
                b["nOwed"] += 1
        rows = [{"key": k, "label": dt.date.fromisoformat(k + "-01").strftime("%B %Y"), "in": fmt(b["in"]), "out": fmt(b["out"]),
                 "owed": fmt(b["owed"]), "nIn": b["nIn"], "nOut": b["nOut"], "nOwed": b["nOwed"]} for k, b in sorted(ms.items(), reverse=True)]

        def people(direction):
            ppl = {}
            for p in items:
                if not p["paid"] and p["dir"] == direction:
                    w = ppl.setdefault(p["who"] or "Someone", {"t": {}, "n": 0, "oldest": p["date"]})
                    w["t"][p["cur"]] = w["t"].get(p["cur"], 0) + p["amount"]
                    w["n"] += 1
                    w["oldest"] = min(w["oldest"], p["date"])
            return [{"who": k, "money": fmt(v["t"]), "n": v["n"], "since": dt.date.fromisoformat(v["oldest"]).strftime("%d %b %Y")}
                    for k, v in sorted(ppl.items(), key=lambda kv: kv[1]["oldest"])]
        return json.dumps({"months": rows, "owers": people("in"), "owe": people("out")})

    def csv_text(self):
        import csv, io
        buf = io.StringIO()
        w = csv.writer(buf)
        w.writerow(["Date added", "Direction", "Who", "What for", "Amount", "Currency", "Paid", "Paid on", "Invoice"])
        for p in sorted((self._d or {}).get("items", []), key=lambda p: (p["date"], p["created"])):
            w.writerow([p["date"], "In" if p["dir"] == "in" else "Out", p["who"], p["cause"], f"{p['amount']:g}", p["cur"],
                        "Yes" if p["paid"] else "No", p.get("paid_on", ""), p.get("inv", "")])
        return buf.getvalue()

    @Slot()
    def exportCsv(self):
        """All payments → a CSV for an accountant, saved where you pick (a plain, unencrypted file)."""
        if self._d is None:
            return
        text = self.csv_text()

        def go():
            start = os.path.join(vault.HOME, "Documents", f"payments {dt.date.today().isoformat()}.csv")
            r = subprocess.run(["zenity", "--file-selection", "--save", "--confirm-overwrite", "--title=Save payments as CSV",
                                f"--filename={start}", "--file-filter=CSV | *.csv"], capture_output=True, text=True,
                               env={**os.environ, "GTK_USE_PORTAL": "1"})
            dest = r.stdout.strip()
            if not dest:
                return
            dest += "" if dest.lower().endswith(".csv") else ".csv"
            with open(dest + ".part", "w", newline="", encoding="utf-8-sig") as f:
                f.write(text)
            os.replace(dest + ".part", dest)
            self.toast.emit(f"saved {len(self._d['items'])} payments to {dest.replace(vault.HOME, '~', 1)}")
        threading.Thread(target=go, daemon=True).start()

    # ── invoices ─────────────────────────────────────────────────────────
    @Slot(result=str)
    def invoiceProfile(self):
        return json.dumps({k: (self._d or {}).get("invoice", {}).get(k, "") for k in ("name", "contact", "pay", "thanks")})

    @Slot(str)
    def setInvoiceProfile(self, fields):
        self._fresh()
        if self._d is None:
            return
        f = json.loads(fields)
        with self._lock:
            prof = self._d.setdefault("invoice", {})
            for k, n in (("name", 120), ("contact", 600), ("pay", 800), ("thanks", 200)):
                if k in f:
                    prof[k] = str(f[k]).strip()[:n]
        self._save()

    def _bill_to(self, who):
        """The client's contact line + email/phone when the payer is one of your clients."""
        cl = (getattr(self.x, "ctx", None) or {}).get("clients")
        if not who or cl is None or not cl.ready():
            return ""
        r = next((r for r in cl.rows("", "client") if r["name"].strip().lower() == who.strip().lower()), None)
        if not r:
            return ""
        c = json.loads(cl.get(r["id"]))
        return "\n".join(b for b in (c.get("contact", ""), c.get("email", ""), c.get("phone", "")) if b)

    def invoice_html(self, p, prof):
        from pdfdoc import esc, INK, INK2, INK3, LINE
        d = dt.date.fromisoformat(p["date"])
        bill = self._bill_to(p["who"])
        amount = esc(money(p["amount"], p["cur"]))
        paid = how = ""
        if p["paid"]:
            on = dt.date.fromisoformat(p["paid_on"]).strftime("%d %B %Y") if p.get("paid_on") else ""
            paid = '<p style="color:#1e8e5a; font-weight:600; margin-top:10px">Paid' + (" on " + on if on else "") + ".</p>"
        elif prof.get("pay"):
            how = ('<p class="mut" style="margin-top:34px; margin-bottom:6px">How to pay</p>'
                   f'<p class="sub">{esc(prof["pay"])}</p>')
        return f"""
<table width="100%" cellspacing="0" cellpadding="0"><tr>
  <td width="60%"><span style="font-size:17pt; font-weight:600; color:{INK}">{esc(prof["name"])}</span><br>
    <span class="sub" style="font-size:9pt">{esc(prof.get("contact", ""))}</span></td>
  <td width="40%" align="right"><span style="font-size:22pt; font-weight:300; color:{INK3}">Invoice</span><br><br>
    <span class="mut">Number</span>&nbsp;&nbsp;{esc(p["inv"])}<br>
    <span class="mut">Date</span>&nbsp;&nbsp;{d.strftime("%d %B %Y")}</td>
</tr></table>
<p style="margin-top:36px; margin-bottom:4px" class="mut">Billed to</p>
<p style="font-size:11pt; font-weight:600; margin:0">{esc(p["who"] or "-")}</p>
<p class="sub" style="margin-top:2px">{esc(bill)}</p>
<table width="100%" cellspacing="0" cellpadding="10" style="margin-top:30px; border-collapse:collapse">
  <tr style="background-color:#f3f4f7"><td width="65%" style="color:{INK2}; font-weight:600">Description</td>
      <td width="35%" align="right" style="color:{INK2}; font-weight:600">Amount</td></tr>
  <tr><td style="border-bottom:1px solid {LINE}">{esc(p["cause"] or "Services")}</td>
      <td align="right" nowrap style="border-bottom:1px solid {LINE}">{amount}</td></tr>
  <tr><td align="right" style="font-weight:600">Total</td>
      <td align="right" nowrap style="font-size:15pt; font-weight:600">{amount}</td></tr>
</table>
{paid}{how}
<p class="sub" style="margin-top:40px">{esc(prof.get("thanks") or "Thank you for your business.")}</p>
"""

    @Slot(str, result=str)
    def invoice(self, pid):
        """PDF invoice for an incoming payment → opened + copied. Returns 'setup' when your invoice details are missing."""
        self._fresh()
        p = self._p(pid)
        if not p:
            return ""
        prof = (self._d or {}).get("invoice", {})
        if not prof.get("name"):
            return "setup"
        if p["dir"] != "in":
            self.toast.emit("!  invoices are for money someone pays you")
            return ""
        if not p.get("inv"):
            year = dt.date.today().year
            with self._lock:
                used = [int(m[1]) for q in self._d["items"] + self._d["trash"]
                        if (m := re.fullmatch(rf"INV-{year}-(\d+)", q.get("inv", "")))]
                p["inv"] = f"INV-{year}-{max(used, default=0) + 1:03d}"
            self._save()
        import pdfdoc
        data = pdfdoc.render(self.invoice_html(p, prof), title=f"Invoice {p['inv']}")
        pdfdoc.deliver(self, f"{p['inv']} {p['who']}".strip(), data, self.toast, f"invoice {p['inv']}")
        return p["inv"]

    @Slot(str, bool)
    def setPaid(self, pid, paid):
        self._fresh()
        p = self._p(pid)
        if p and p["paid"] != paid:
            self.update(pid, json.dumps({"paid": paid}))
            self.toast.emit(("marked paid: " if paid else "back to not paid: ") + money(p["amount"], p["cur"]))

    @Slot(str)
    def remove(self, pid):
        self._fresh()
        p = self._p(pid)
        if p:
            with self._lock:
                self._d["items"].remove(p)
                p["deleted"] = time.time()
                self._d["trash"].append(p)
            self._save()
            self.toast.emit(f"deleted {money(p['amount'], p['cur'])} · Undo is in the ⋯ menu for {TRASH_DAYS} days")

    @Slot()
    def undoDelete(self):
        self._fresh()
        if self._d and self._d["trash"]:
            with self._lock:
                p = self._d["trash"].pop()
                p.pop("deleted", None)
                self._d["items"].append(p)
            self._save()
            self.toast.emit(f"restored {money(p['amount'], p['cur'])}")
