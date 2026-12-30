"""Call notes (context property `calls`): record a meeting or call, get a transcript, a short summary and the to-dos.

Record   two tracks with pw-record into a private tmpfs folder ($XDG_RUNTIME_DIR/cobra-call, 0700): your microphone ("Me")
         and what the laptop plays, i.e. the other people on the call ("Them"). Recording only runs between Start and Stop.
Notes    local Whisper (voice_worker, the same model as dictation) transcribes both tracks with timestamps; they are interleaved
         into one "Me: … / Them: …" transcript. The local model then writes a title, a summary and the to-dos (JSON).
         The audio is deleted as soon as the transcript exists.
Storage  DIR (default ~/.local/share/cobra-calls, 0700; env HUD_CALLS_DIR): one AES-256-GCM file per call (vault). Not shared
         with the Claude Duet link. Each to-do can go to the Planner or become a job for a client.
Nothing runs in the background: no timers or watchers unless a call is being recorded or processed.
"""
import datetime as dt, glob, json, os, re, secrets, signal, subprocess, threading, time

from PySide6.QtCore import QObject, Property, Signal, Slot

import vault
from docs import _mkdir

DIR = os.environ.get("HUD_CALLS_DIR") or (os.path.abspath(vault.AI_DIR).rstrip("/") + "-calls" if vault.TEST
                                          else f"{vault.HOME}/.local/share/cobra-calls")
RUN = os.environ.get("HUD_CALL_TMP") or os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/cobra-{os.getuid()}", "cobra-call")
MAX_HOURS = 3


def merge(me, them):
    """Two lists of {s, e, t} → one transcript, in time order, speaker changes on new lines."""
    rows = sorted([(x["s"], "Me", x["t"]) for x in me] + [(x["s"], "Them", x["t"]) for x in them])
    out, last = [], None
    for s, who, t in rows:
        if who == last:
            out[-1] += " " + t
        else:
            out.append(f"{who}: {t}")
            last = who
    return "\n".join(out)


def stamp(sec):
    sec = int(sec)
    return f"{sec // 3600}:{sec // 60 % 60:02d}:{sec % 60:02d}" if sec >= 3600 else f"{sec // 60}:{sec % 60:02d}"


class Calls(QObject):
    changed = Signal()
    toast = Signal(str)
    ready = Signal(str)                      # call id: notes are done (the page opens it)

    def __init__(self, x):
        super().__init__()
        self.x = x
        self._state, self._started, self._procs, self._files, self._err = "idle", 0.0, [], {}, ""
        self._lock = threading.Lock()

    # ── state for QML ────────────────────────────────────────────────────
    def _get_state(self):
        return self._state

    def _get_started(self):
        return self._started * 1000

    state = Property(str, _get_state, notify=changed)
    startedMs = Property(float, _get_started, notify=changed)

    def _set(self, st):
        self._state = st
        self.changed.emit()

    # ── recording ────────────────────────────────────────────────────────
    @Slot()
    def start(self):
        if self._state != "idle":
            return
        voice = (getattr(self.x, "ctx", None) or {}).get("voice")
        if voice is not None and not voice.ready():
            self.toast.emit("!  speech-to-text isn't installed yet (Settings → Voice)")
            return
        os.makedirs(RUN, mode=0o700, exist_ok=True)
        os.chmod(RUN, 0o700)
        tag = secrets.token_hex(4)
        self._files = {"me": f"{RUN}/{tag}-me.wav", "them": f"{RUN}/{tag}-them.wav"}
        base = ["pw-record", "--rate", "16000", "--channels", "1", "--format", "s16"]
        kw = dict(stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        try:
            self._procs = [subprocess.Popen(base + [self._files["me"]], **kw)]
        except OSError as e:
            self.toast.emit(f"!  can't record: {e}")
            return
        try:                                                    # what the laptop plays = the other side of the call
            self._procs.append(subprocess.Popen(base + ["-P", "{ stream.capture.sink = true }", self._files["them"]], **kw))
        except OSError:
            pass
        self._started = time.time()
        self._set("recording")
        self.toast.emit("● recording the call · tell the others you're taking notes")
        tm = threading.Timer(MAX_HOURS * 3600, lambda s=self._started: self._state == "recording" and self._started == s and self.stop())
        tm.daemon = True
        tm.start()

    def _end(self):
        for p in self._procs:
            if p.poll() is None:
                p.send_signal(signal.SIGTERM)                   # pw-record writes the WAV header on exit
        for p in self._procs:
            try:
                p.wait(3)
            except subprocess.TimeoutExpired:
                p.kill()
        self._procs = []

    @Slot()
    def cancel(self):
        if self._state != "recording":
            return
        self._end()
        self._wipe_audio()
        self._set("idle")
        self.toast.emit("call recording thrown away")

    def _wipe_audio(self):
        for p in list(self._files.values()) + glob.glob(os.path.join(glob.escape(RUN), "*.wav")):
            try:
                os.remove(p)
            except OSError:
                pass
        self._files = {}

    @Slot()
    def stop(self):
        if self._state != "recording":
            return
        self._end()
        started, files = self._started, dict(self._files)
        self._set("transcribing")
        threading.Thread(target=self._process, args=(started, files), daemon=True).start()

    # ── transcript → notes ───────────────────────────────────────────────
    def _whisper(self, wav):
        """Blocking: segments from the shared voice worker (None when the file is empty/missing)."""
        if not os.path.exists(wav) or os.path.getsize(wav) < 44 + 16000 * 2:
            return []
        voice = self.x.ctx["voice"]
        ev, res = threading.Event(), {}

        def done(r):
            res.update(r)
            ev.set()
        voice._request({"op": "transcribe", "wav": wav, "segments": True}, done)
        ev.wait(4 * 3600)
        if not res.get("ok"):
            raise RuntimeError(res.get("error", "transcription failed"))
        return res.get("segments", [])

    def _process(self, started, files, transcribe=None):
        cid = secrets.token_hex(6)
        rec = {"id": cid, "started": started, "dur": int(time.time() - started), "title": "", "summary": "", "todos": [], "transcript": ""}
        try:
            tr = transcribe or self._whisper
            me = tr(files.get("me", ""))
            them = tr(files.get("them", ""))
            self._wipe_audio()
            rec["transcript"] = merge(me, them)
            if not rec["transcript"].strip():
                self._set("idle")
                self.toast.emit("!  nothing was heard in that recording")
                return
            self._set("summarising")
            self._save(rec)                                     # keep the transcript even if the model step fails
            rec.update(self._notes(rec["transcript"]))
            self._save(rec)
            self._set("idle")
            self.toast.emit("call notes ready · " + (rec["title"] or "untitled"))
            self.ready.emit(cid)
        except Exception as e:
            self._wipe_audio()
            self._set("idle")
            self.toast.emit(f"!  call notes: {e.__class__.__name__}: {str(e)[:80]}")

    def _notes(self, transcript):
        """Local model → {title, summary, todos:[{t, done}]}. Never invents: told to use only the transcript."""
        j = (getattr(self.x, "ctx", None) or {}).get("journal")
        from localai import LocalAI
        ai = LocalAI(self.x.cfg)
        text = transcript if len(transcript) < 14000 else transcript[:9000] + "\n…\n" + transcript[-4500:]
        msgs = [{"role": "system", "content":
                 "You turn a call transcript into notes for the user (\"Me\" in the transcript). Reply with JSON only: "
                 '{"title": "4-8 words", "summary": "3-5 short sentences: what was discussed and decided", '
                 '"todos": ["each thing someone agreed to do, starting with a verb; if someone other than me will do it, start with their name and a colon, e.g. Sara: send the new prices"]}. '
                 "Use only what is in the transcript. Empty list if there are no to-dos."},
                {"role": "user", "content": text}]
        model = self.x.cfg.get("chat_model") or (j.fast_model() if j is not None else None)
        raw = ai.chat(msgs, None, fmt="json", max_tokens=700, temperature=0.2, model=model)
        raw = re.sub(r"<think>.*?(</think>|$)", "", raw or "", flags=re.S).strip()
        try:
            d = json.loads(raw[raw.find("{"): raw.rfind("}") + 1])
        except ValueError:
            d = {}
        todos = [str(t).strip() for t in (d.get("todos") or []) if str(t).strip()][:20]
        return {"title": str(d.get("title") or "").strip()[:80] or "Call",
                "summary": (" ".join(map(str, d["summary"])) if isinstance(d.get("summary"), list) else str(d.get("summary") or "")).strip()[:2000],
                "todos": [{"t": t[:300], "done": False, "sent": ""} for t in todos]}

    # ── storage ──────────────────────────────────────────────────────────
    def _path(self, cid):
        return f"{DIR}/{cid}.enc" if re.fullmatch(r"[0-9a-f]{12}", cid or "") else ""

    def _save(self, rec):
        _mkdir(DIR)
        with self._lock:
            vault.write_bytes(self._path(rec["id"]), json.dumps(rec, ensure_ascii=False).encode(), encrypt_=True)
        self.changed.emit()

    def _read(self, cid):
        p = self._path(cid)
        try:
            return json.loads(vault.read_bytes(p)) if p and os.path.exists(p) else None
        except Exception:
            return None

    def all_records(self):
        out = []
        for p in glob.glob(os.path.join(glob.escape(DIR), "*.enc")):
            r = self._read(os.path.basename(p)[:-4])
            if r:
                out.append(r)
        out.sort(key=lambda r: -r.get("started", 0))
        return out

    @Slot(result=str)
    def list(self):
        return json.dumps([{"id": r["id"], "title": r.get("title") or "Call", "when": dt.datetime.fromtimestamp(r["started"]).strftime("%a %d %b, %H:%M"),
                            "dur": stamp(r.get("dur", 0)), "todos": len(r.get("todos", [])),
                            "open": sum(1 for t in r.get("todos", []) if not t.get("done") and not t.get("sent"))} for r in self.all_records()])

    @Slot(str, result=str)
    def get(self, cid):
        r = self._read(cid)
        if not r:
            return "{}"
        r["when"] = dt.datetime.fromtimestamp(r["started"]).strftime("%A %d %B %Y, %H:%M")
        r["durLabel"] = stamp(r.get("dur", 0))
        return json.dumps(r)

    @Slot(str, str)
    def rename(self, cid, title):
        r = self._read(cid)
        if r and title.strip():
            r["title"] = title.strip()[:80]
            self._save(r)

    @Slot(str, int, bool)
    def setDone(self, cid, i, done):
        r = self._read(cid)
        if r and 0 <= i < len(r["todos"]):
            r["todos"][i]["done"] = bool(done)
            self._save(r)

    @Slot(str, int, str)
    def send(self, cid, i, target):
        """A to-do → 'planner' (a task) or a client id (a new job for that client)."""
        r = self._read(cid)
        if not r or not (0 <= i < len(r["todos"])):
            return
        t = r["todos"][i]["t"]
        ctx = getattr(self.x, "ctx", None) or {}
        if target == "planner":
            ctx["pim"].capture("t " + t)
            r["todos"][i]["sent"] = "Planner"
            self.toast.emit("added to the Planner")
        else:
            cl = ctx.get("clients")
            c = cl._c(target) if cl is not None else None
            if not c:
                return
            cl.addJob(target, t)
            r["todos"][i]["sent"] = c["name"]
            self.toast.emit(f"job added for {c['name']}")
        self._save(r)

    @Slot(str)
    def remove(self, cid):
        p = self._path(cid)
        if p and os.path.exists(p):
            os.remove(p)
            self.changed.emit()
            self.toast.emit("call notes deleted")

    @Slot(str, result=str)
    def asText(self, cid):
        r = self._read(cid)
        if not r:
            return ""
        todo = "\n".join(f"- {t['t']}" for t in r.get("todos", []))
        return f"{r.get('title') or 'Call'} · {dt.datetime.fromtimestamp(r['started']).strftime('%d %b %Y, %H:%M')}\n\n{r.get('summary', '')}" + \
               (f"\n\nTo-dos\n{todo}" if todo else "") + "\n"
