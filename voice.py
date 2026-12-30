"""Voice: push-to-talk dictation (local Whisper) and spoken replies (local TTS). (context property `voice`)

Everything runs on this laptop. Speech models live in a separate venv (~/.local/share/cobra-voice/venv, Python 3.12) and run
in voice_worker.py, a long-lived child process spoken to over JSON lines — COBRA itself never imports faster_whisper/piper.
The worker starts on first use and exits by itself after 15 idle minutes (zero cost when you don't talk to her).

  dictation : pw-record (16 kHz mono) between start and stop → whisper (base.en, int8 CPU) → text
              → AI composer (mic button / composer open) or the focused app (ydotool) or the clipboard + notification
  speech    : reply → voicestyle.plan() (mood, pauses, fillers, *actions* → sounds) → Kokoro (natural, default) or piper (classic),
              chunk by chunk (the first clause alone so she starts quickly) → pw-play
  hotkey    : Meta+H (hud-voice.desktop → ~/.local/bin/cobra-voice toggle → socket "voice toggle" → command())
"""
import glob, json, os, queue, re, shutil, signal, subprocess, threading, time

from PySide6.QtCore import QObject, Property, Signal, Slot

import extras
import voicestyle
from system import HOME
from voicestyle import strip_md        # noqa: F401  (kept importable as voice.strip_md)

VDIR = f"{HOME}/.local/share/cobra-voice"
VENV_PY = f"{VDIR}/venv/bin/python"
VOICES = f"{VDIR}/voices"
KDIR = f"{VDIR}/kokoro"
KMODEL, KVOICES = f"{KDIR}/kokoro-v1.0.onnx", f"{KDIR}/voices-v1.0.bin"
SAMPLES = f"{VDIR}/samples"
KURL = "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0"
KINSTALL = (f"VIRTUAL_ENV={VDIR}/venv uv pip install kokoro-onnx && mkdir -p {KDIR} && "
            f"curl -L -o {KMODEL} {KURL}/kokoro-v1.0.onnx && curl -L -o {KVOICES} {KURL}/voices-v1.0.bin")
PREVIEW = "Hi, I'm COBRA. Hmm… okay. I've got it — give me a second, and… done."
MOOD_SAMPLES = {
    "work": "Your build passed, and the client site is back online. I've logged two hours to the project.",
    "soft": "*whispers* Hey… come here. *sighs softly* Mmm… I missed you today.",
    "playful": "*giggles* Oh, really? You think you can keep up with me? Hehe… we'll see.",
    "angry": "*snaps* Seriously? I told you TWICE already! Ugh. Fine, I'll do it myself.",
}
WORKER = os.path.join(os.path.dirname(os.path.realpath(__file__)), "voice_worker.py")
RUN = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "cobra-voice")
LOG = f"{HOME}/.cache/hud-command/voice-worker.log"
HOTKEY = "Meta+H"
MAX_REC = 120                       # seconds; dictation stops by itself after this
INSTALL = (f"uv venv --python 3.13 {VDIR}/venv && "
           f"VIRTUAL_ENV={VDIR}/venv uv pip install faster-whisper piper-tts")
YDOTOOL = ("sudo pacman -S ydotool  &&  echo 'KERNEL==\"uinput\", GROUP=\"input\", MODE=\"0660\", OPTIONS+=\"static_node=uinput\"' "
           "| sudo tee /etc/udev/rules.d/80-uinput.rules  &&  sudo usermod -aG input $USER  &&  systemctl --user enable --now ydotool  (then log out/in)")


def chunks(t, first=120, rest=260):
    """Sentences grouped into speakable chunks; the first one short so she starts talking quickly."""
    out, cur = [], ""
    for s in re.split(r"(?<=[.!?])\s+", t):
        lim = first if not out else rest
        if cur and len(cur) + len(s) + 1 > lim:
            out.append(cur); cur = s
        else:
            cur = (cur + " " + s).strip()
    if cur:
        out.append(cur)
    return out[:80]


class Voice(QObject):
    changed = Signal()
    toast = Signal(str)
    dictated = Signal(str, str)          # text, target ("composer" → AI input field)
    _ui = Signal(object)                 # run a callable on the UI thread (results from worker threads)

    def __init__(self, x):
        super().__init__()
        self.x = x                  # Extras: x.sys (System), x.ai (LocalAI), x.cfg (config dict), x.brain, x.ctx (all backends)
        self._ui.connect(self._run_ui)          # a bound Slot → queued onto the UI thread when emitted from workers
        self._state = "idle"             # idle | listening | transcribing
        self._target = "type"
        self._speaking = ""              # key of the message being spoken ("" = silent)
        self._composer = False           # AI tab open → hotkey dictation goes into its input field
        self._last = ""                  # last latency line, for the UI/launcher
        self._rec = None                 # pw-record process
        self._wav = ""
        self._nid = 0                    # notification replace-id
        self._proc = None                # worker process
        self._wlock = threading.Lock()
        self._pending = {}
        self._rid = 0
        self._loaded = False
        self._gen = 0                    # speech generation: bump to cancel everything older
        self._player = None
        self._playq = queue.Queue()
        self._jobs = queue.Queue()       # ordered background actions (recording, notifications)
        self._rec_timer = None
        self._watch = None
        self._ask_sid, self._ask_t = "", 0.0
        os.makedirs(RUN, exist_ok=True)
        threading.Thread(target=self._job_loop, daemon=True).start()
        threading.Thread(target=self._play_loop, daemon=True).start()
        b = getattr(x, "brain", None)
        if b is not None:
            b.busyChanged.connect(self._on_busy)
        self._apply_hint()

    @Slot(object)
    def _run_ui(self, fn):
        fn()

    # ── properties for QML ───────────────────────────────────────────────
    def _get_state(self): return self._state
    def _get_target(self): return self._target
    def _get_speaking(self): return self._speaking
    def _get_ready(self): return self.ready()
    def _get_autospeak(self): return bool(self.x.cfg.get("voice_autospeak", False))
    def _get_last(self): return self._last
    def _get_engine(self): return self.engine()
    def _get_human(self): return bool(self.x.cfg.get("voice_human", True))
    state = Property(str, _get_state, notify=changed)
    target = Property(str, _get_target, notify=changed)
    speakingKey = Property(str, _get_speaking, notify=changed)
    installed = Property(bool, _get_ready, notify=changed)
    autospeak = Property(bool, _get_autospeak, notify=changed)
    latency = Property(str, _get_last, notify=changed)
    engineId = Property(str, _get_engine, notify=changed)
    human = Property(bool, _get_human, notify=changed)
    kokoroReady = Property(bool, lambda self: self.kokoro_ready(), notify=changed)
    kokoroHint = Property(str, lambda self: KINSTALL, constant=True)
    hotkey = Property(str, lambda self: HOTKEY, constant=True)
    installHint = Property(str, lambda self: INSTALL, constant=True)

    def ready(self):
        return os.path.exists(VENV_PY) and bool(glob.glob(f"{VDIR}/venv/lib/python3*/site-packages/faster_whisper"))

    def kokoro_ready(self):
        return (os.path.exists(KMODEL) and os.path.exists(KVOICES)
                and bool(glob.glob(f"{VDIR}/venv/lib/python3*/site-packages/kokoro_onnx")))

    def engine(self):
        e = self.x.cfg.get("voice_engine") or ("kokoro" if self.kokoro_ready() else "piper")
        return "kokoro" if e == "kokoro" and self.kokoro_ready() else "piper"

    def kvoice(self):
        return self.x.cfg.get("voice_kokoro") or "af_heart"

    def tts_model(self):
        name = self.x.cfg.get("voice_tts", "en_US-amy-medium")
        p = f"{VOICES}/{name}.onnx"
        if os.path.exists(p):
            return p
        any_ = sorted(glob.glob(f"{VOICES}/*.onnx"))
        return any_[0] if any_ else ""

    def _set(self, **kw):
        for k, v in kw.items():
            setattr(self, "_" + k, v)
        self.changed.emit()

    # ── entry points ─────────────────────────────────────────────────────
    @Slot(str)
    def command(self, arg):
        """From the socket ("voice <arg>", the Meta+H hotkey) and the launcher."""
        arg = (arg or "toggle").lower()
        tgt = "composer" if self._composer else "job" if getattr(self, "_field", "") == "job" else "type"
        if arg in ("toggle", "dictate"):
            self.toggle(tgt)
        elif arg == "start":
            self.start(tgt)
        elif arg == "stop":
            self.stop()
        elif arg in ("cancel", "esc"):
            self.cancel()
        elif arg in ("shutup", "quiet", "silence"):
            self.stopSpeaking()

    @Slot(str)
    def toggle(self, target="composer"):
        if self._state == "listening":
            self.stop()
        elif self._state == "idle":
            self.start(target)

    @Slot(bool)
    def setComposer(self, on):
        self._composer = bool(on)

    @Slot(str)
    def setField(self, name):
        """A COBRA field that takes Meta+H dictation while it is on screen ("job" = the open job's "What I did")."""
        self._field = name or ""

    # ── voice picker (Settings → AI) ─────────────────────────────────────
    NICE = {"en_US-amy-medium": "Amy · American, warm", "en_US-hfc_female-medium": "Hailey · American, bright",
            "en_US-kristin-medium": "Kristin · American, soft", "en_US-ljspeech-high": "Linda · American, clear (HQ)",
            "en_GB-jenny_dioco-medium": "Jenny · British, friendly", "en_GB-cori-high": "Cori · British, elegant (HQ)",
            "en_US-lessac-medium": "Lessac · American, neutral"}
    KNICE = [("af_heart", "Heart · American, warm"), ("af_bella", "Bella · American, expressive"),
             ("af_nicole", "Nicole · American, soft & whispery"), ("af_sarah", "Sarah · American, natural"),
             ("af_sky", "Sky · American, light"), ("bf_emma", "Emma · British, gentle"), ("bf_isabella", "Isabella · British, poised"),
             ("af_bella:0.7+af_nicole:0.3", "Bella × Nicole · breathy blend"), ("af_heart:0.6+af_bella:0.4", "Heart × Bella · warm blend")]

    def _label(self, vid):
        return dict(self.KNICE).get(vid) or self.NICE.get(vid) or vid

    @Slot(result=str)
    def engines(self):
        return json.dumps([{"id": "kokoro", "label": "Kokoro · natural", "ok": self.kokoro_ready()},
                           {"id": "piper", "label": "Piper · classic", "ok": bool(glob.glob(f"{VOICES}/*.onnx"))}])

    @Slot(str)
    def setEngine(self, e):
        if e not in ("kokoro", "piper") or (e == "kokoro" and not self.kokoro_ready()):
            if e == "kokoro":
                self.toast.emit("kokoro isn't installed: " + KINSTALL)
            return
        self.stopSpeaking()
        self.x.cfg["voice_engine"] = e
        extras.save_json(extras.CONFIG, self.x.cfg)
        self.changed.emit()
        self.toast.emit("voice engine → " + ("Kokoro" if e == "kokoro" else "Piper"))

    @Slot(bool)
    def setHuman(self, on):
        self.x.cfg["voice_human"] = bool(on)
        extras.save_json(extras.CONFIG, self.x.cfg)
        self.changed.emit()

    @Slot(result=str)
    def voices(self):
        out = []
        if self.engine() == "kokoro":
            cur = self.kvoice()
            ids = [v for v, _ in self.KNICE] + ([cur] if cur not in dict(self.KNICE) else [])
            return json.dumps([{"id": v, "label": self._label(v), "current": v == cur} for v in ids])
        cur = os.path.basename(self.tts_model())[:-5] if self.tts_model() else ""
        for f in sorted(glob.glob(f"{VOICES}/*.onnx")):
            n = os.path.basename(f)[:-5]
            out.append({"id": n, "label": self.NICE.get(n, n), "current": n == cur})
        out.sort(key=lambda v: (v["id"] == "en_US-lessac-medium", v["label"]))
        return json.dumps(out)

    @staticmethod
    def _safe(vid):
        return re.sub(r"[^A-Za-z0-9._-]+", "_", vid)

    def _play_sample(self, wav):
        subprocess.run(["pkill", "-f", f"pw-play {SAMPLES}/"], capture_output=True)
        subprocess.Popen(["pw-play", wav], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def _kokoro_sample(self, vid, text, wav, play=True):
        """Render a sample with the human layer (once, cached in samples/), then play it."""
        if os.path.exists(wav):
            if play:
                self._play_sample(wav)
            return
        os.makedirs(os.path.dirname(wav), exist_ok=True)
        plan = voicestyle.plan(text, vid, human=True)

        def done(r):
            if r.get("ok") and play:
                self._play_sample(wav)
            elif not r.get("ok"):
                self._ui.emit(lambda: self.toast.emit("preview failed: " + r.get("error", "?")))
        self._request({"op": "speak", "engine": "kokoro", "chunks": plan, "out": wav, "nvtable": voicestyle.NV}, done)

    @Slot(str)
    def preview(self, name):
        """Play the pre-made sample for a voice (made on first preview if missing)."""
        if self.engine() == "kokoro":
            wav = f"{SAMPLES}/kokoro/{self._safe(name)}.wav"
            self._jobs.put(lambda: self._kokoro_sample(name, PREVIEW, wav))
            return
        wav = f"{SAMPLES}/{name}.wav"

        def go():
            if not os.path.exists(wav):
                os.makedirs(os.path.dirname(wav), exist_ok=True)
                subprocess.run([f"{VDIR}/venv/bin/piper", "-m", f"{VOICES}/{name}.onnx", "-f", wav],
                               input="Hi, I'm COBRA. Your day looks clear, and I'm ready whenever you are.",
                               text=True, capture_output=True, timeout=60)
            self._play_sample(wav)
        threading.Thread(target=go, daemon=True).start()

    @Slot(str)
    def moodPreview(self, mood):
        """▶ Work · Soft · Playful · Angry: the same voice delivering each mood (Kokoro)."""
        if mood not in MOOD_SAMPLES:
            return
        if self.engine() != "kokoro":
            self.toast.emit("mood samples need the Kokoro engine")
            return
        vid = self.kvoice()
        wav = f"{SAMPLES}/kokoro/{self._safe(vid)}-{mood}.wav"
        self._jobs.put(lambda: self._kokoro_sample(vid, MOOD_SAMPLES[mood], wav))

    @Slot(str)
    def setVoice(self, name):
        if self.engine() == "kokoro":
            if not re.fullmatch(r"[a-z]{2}_[a-z]+(:[0-9.]+)?(\+[a-z]{2}_[a-z]+(:[0-9.]+)?)*", name or ""):
                return
            self.x.cfg["voice_kokoro"] = name
            extras.save_json(extras.CONFIG, self.x.cfg)
            self.changed.emit()
            self.toast.emit("voice → " + self._label(name).split(" ·")[0])
            return
        if not os.path.exists(f"{VOICES}/{name}.onnx"):
            return
        self.x.cfg["voice_tts"] = name
        extras.save_json(extras.CONFIG, self.x.cfg)
        with self._wlock:                                # the worker loads one piper voice: restart it on next use
            p, self._proc = self._proc, None
        if p and p.poll() is None:
            try:
                p.terminate()
            except OSError:
                pass
        self.changed.emit()
        self.toast.emit("voice → " + self.NICE.get(name, name).split(" ·")[0])

    def _apply_hint(self):
        """Autospeak on → her persona gets a short "you're being spoken" note (brain._system reads brain.voice_hint)."""
        b = getattr(self.x, "brain", None)
        if b is not None:
            b.voice_hint = voicestyle.HINT if self.x.cfg.get("voice_autospeak", False) else ""

    @Slot(bool)
    def setAutospeak(self, on):
        self.x.cfg["voice_autospeak"] = bool(on)
        extras.save_json(extras.CONFIG, self.x.cfg)
        self._apply_hint()
        self.changed.emit()

    # ── dictation ────────────────────────────────────────────────────────
    @Slot(str)
    def start(self, target="type"):
        if self._state != "idle":
            return
        if not self.ready():
            self.toast.emit("voice isn't installed: " + INSTALL)
            return
        if not shutil.which("pw-record"):
            self.toast.emit("pw-record missing: sudo pacman -S pipewire")
            return
        self.stopSpeaking()
        self._wav = f"{RUN}/dictate-{int(time.time() * 1000)}.wav"
        self._set(state="listening", target=target)
        wav = self._wav

        def go():
            try:
                self._rec = subprocess.Popen(["pw-record", "--rate", "16000", "--channels", "1", "--format", "s16", wav],
                                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                             start_new_session=True)
            except OSError as e:
                self._ui.emit(lambda m=str(e): (self._set(state="idle"), self.toast.emit(f"can't record: {m}")))
                return
            self._request({"op": "load"}, lambda r: setattr(self, "_loaded", bool(r.get("ok"))))   # model loads while you talk
            if target not in ("composer", "job"):
                self._notify("● listening…", f"press {HOTKEY} again to stop", sticky=True)
        self._jobs.put(go)
        self._rec_timer = threading.Timer(MAX_REC, lambda: self._ui.emit(self.stop))
        self._rec_timer.daemon = True
        self._rec_timer.start()

    @Slot()
    def stop(self):
        if self._state != "listening":
            return
        if self._rec_timer:
            self._rec_timer.cancel()
        self._set(state="transcribing")
        target, wav, t_stop = self._target, self._wav, time.time()

        def go():
            self._end_rec()
            try:
                size = os.path.getsize(wav)
            except OSError:
                size = 0
            if size < 44 + 16000 * 2 * 0.3:                        # < 0.3 s of audio
                self._ui.emit(lambda: self._finish("", target, "didn't hear anything"))
                return
            if target not in ("composer", "job"):
                self._notify("◌ transcribing…", "" if self._loaded else "loading the speech model (first run downloads ~145 MB)", sticky=True)

            def done(r):
                try:
                    os.remove(wav)
                except OSError:
                    pass
                if not r.get("ok"):
                    self._ui.emit(lambda: self._finish("", target, "voice error: " + r.get("error", "?")))
                    return
                total = time.time() - t_stop
                self._last = f"{r.get('audio', 0):.1f}s of speech → text in {total:.1f}s"
                print("voice:", self._last, f"(whisper {r.get('secs')}s)", flush=True)
                self._ui.emit(lambda: self._finish(r.get("text", ""), target, ""))
            self._request({"op": "transcribe", "wav": wav}, done)
        self._jobs.put(go)
        self._watch = threading.Timer(180, lambda: self._ui.emit(lambda: self._state == "transcribing" and self._finish("", target, "transcription timed out")))
        self._watch.daemon = True
        self._watch.start()

    @Slot()
    def cancel(self):
        """Throw the recording away."""
        if self._state != "listening":
            return
        if self._rec_timer:
            self._rec_timer.cancel()
        wav = self._wav
        self._set(state="idle")
        self._jobs.put(lambda: (self._end_rec(), os.path.exists(wav) and os.remove(wav), self._close_notify()))

    def _end_rec(self):
        p, self._rec = self._rec, None
        if p and p.poll() is None:
            p.send_signal(signal.SIGTERM)                         # pw-record finalises the WAV header on SIGINT/SIGTERM (SIGINT may be inherited-ignored)
            try:
                p.wait(2)
            except subprocess.TimeoutExpired:
                p.kill()

    def _finish(self, text, target, err):
        if self._watch:
            self._watch.cancel()
        self._set(state="idle")
        text = (text or "").strip()
        if err or not text:
            msg = err or "didn't catch that"
            if target in ("composer", "job"):
                self.toast.emit("🎙  " + msg)
            else:
                self._jobs.put(lambda: self._notify("🎙  " + msg, "", sticky=False))
            return
        if target in ("composer", "job"):
            self.dictated.emit(text, target)
            self._jobs.put(self._close_notify)
            return
        self._jobs.put(lambda: self._deliver(text))

    def _deliver(self, text):
        """Type into the focused app (ydotool) or fall back to the clipboard."""
        if self._ydotool():
            try:
                subprocess.run(["ydotool", "type", "--key-delay", "2", "--", text], timeout=60,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                self._close_notify()
                return
            except Exception:
                pass
        self._ui.emit(lambda: self.x.sys.copy(text))
        self._notify("dictated — press Ctrl+V", text[:160], sticky=False)

    def _ydotool(self):
        if not shutil.which("ydotool"):
            return False
        socks = [os.environ.get("YDOTOOL_SOCKET", ""), os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), ".ydotool_socket"),
                 "/tmp/.ydotool_socket"]
        return any(s and os.path.exists(s) for s in socks)

    # ── notifications while COBRA is hidden (one bubble, replaced in place) ──
    def _notify(self, title, body, sticky):
        args = ["notify-send", "-a", "COBRA", "-i", "audio-input-microphone", "-p", "-e", "-u", "low",
                "-t", "0" if sticky else "4000"]
        if self._nid:
            args += ["-r", str(self._nid)]
        try:
            out = subprocess.run(args + [title, body], capture_output=True, text=True, timeout=4).stdout.strip()
            self._nid = int(out.splitlines()[-1]) if out else self._nid
        except Exception:
            pass
        if not sticky:
            self._nid = 0

    def _close_notify(self):
        nid, self._nid = self._nid, 0
        if nid:
            subprocess.run(["gdbus", "call", "--session", "-d", "org.freedesktop.Notifications", "-o", "/org/freedesktop/Notifications",
                            "-m", "org.freedesktop.Notifications.CloseNotification", str(nid)],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=4)

    # ── speech ───────────────────────────────────────────────────────────
    @Slot(str, str)
    def speak(self, text, key=""):
        """Read text aloud. Same key again (second click) = stop."""
        key = key or "say"
        if self._speaking and self._speaking == key:
            self.stopSpeaking()
            return
        self.stopSpeaking()
        if not re.search(r"\w", strip_md(text)):
            return
        if not self.ready():
            self.toast.emit("voice isn't installed: " + INSTALL)
            return
        eng = self.engine()
        if eng == "piper" and not self.tts_model():
            self.toast.emit(f"no voice in {VOICES} — say 'voice install' in the launcher")
            return
        self._gen += 1
        gen = self._gen
        self._set(speaking=key)
        human = bool(self.x.cfg.get("voice_human", True))
        vid = self.kvoice() if eng == "kokoro" else "piper"

        def got(r):
            if not r.get("ok"):
                self._playq.put((gen, None))
                self._ui.emit(lambda: self.toast.emit("speech error: " + r.get("error", "?")))
            elif r.get("done"):
                self._playq.put((gen, None))
            elif "wav" in r:
                self._playq.put((gen, r["wav"]))

        def go():
            plan = voicestyle.plan(text, vid, human=human, context=self._recent_context() if human else "")
            if gen != self._gen or not plan:
                return self._playq.put((gen, None))
            self._request({"op": "speak", "engine": eng, "chunks": plan, "dir": RUN, "gen": gen, "nvtable": voicestyle.NV}, got)
        self._jobs.put(go)

    def _recent_context(self):
        """Your last few messages in the current chat: tells the style layer whether this is work talk or roleplay."""
        b, sid = getattr(self.x, "brain", None), self._ask_sid
        if b is None or not sid:
            return ""
        try:
            msgs = json.loads(b.messages(sid))
        except Exception:
            return ""
        return "\n".join(m.get("content", "")[:400] for m in msgs[-8:] if m.get("role") == "user")[-1200:]

    @Slot()
    def stopSpeaking(self):
        if not self._speaking and not self._player:
            return
        self._gen += 1
        gen = self._gen
        p, self._player = self._player, None
        if p and p.poll() is None:
            p.terminate()
        self._set(speaking="")
        self._jobs.put(lambda: self._send_raw({"op": "cancel", "gen": gen}))

    def _play_loop(self):
        while True:
            gen, wav = self._playq.get()
            if gen != self._gen:
                if wav:
                    self._rm(wav)
                continue
            if wav is None:                                       # all chunks played
                self._ui.emit(lambda g=gen: g == self._gen and self._speaking and self._set(speaking=""))
                continue
            try:
                self._player = subprocess.Popen(["pw-play", wav], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                                stderr=subprocess.DEVNULL, start_new_session=True)
                self._player.wait()
            except Exception:
                pass
            self._player = None
            self._rm(wav)

    @staticmethod
    def _rm(p):
        try:
            os.remove(p)
        except OSError:
            pass

    # autospeak + "a new message stops her talking"
    def _on_busy(self, busy):
        b = self.x.brain
        if busy:
            self.stopSpeaking()
            self._ask_sid, self._ask_t = getattr(b, "_busy_sid", ""), time.time()
            if self.x.cfg.get("voice_autospeak", False) and self.ready():    # load her voice while she thinks
                eng = self.engine()
                self._jobs.put(lambda: self._request({"op": "load_tts", "engine": eng, "voice": self.kvoice()}, lambda r: None))
            return
        if not self.x.cfg.get("voice_autospeak", False) or not self._ask_sid:
            return
        sid, t0 = self._ask_sid, self._ask_t

        def look():
            try:
                msgs = json.loads(b.messages(sid))
            except Exception:
                return
            m = msgs[-1] if msgs else {}
            if m.get("role") == "assistant" and m.get("kind") != "note" and (m.get("t") or t0) >= t0 - 1 and m.get("content"):
                self._ui.emit(lambda: self.speak(m["content"], str(m.get("t", ""))))
        self._jobs.put(look)

    # ── worker process (venv python) ─────────────────────────────────────
    def _ensure_worker(self):
        with self._wlock:
            if self._proc and self._proc.poll() is None:
                return self._proc
            env = {**os.environ, "COBRA_VOICE_MODEL": self.x.cfg.get("voice_model", "base.en"),
                   "COBRA_VOICE_TTS": self.tts_model(), "PYTHONUNBUFFERED": "1", "OMP_NUM_THREADS": "4"}
            os.makedirs(os.path.dirname(LOG), exist_ok=True)
            self._loaded = False
            self._proc = subprocess.Popen([VENV_PY, "-I", WORKER], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                          stderr=open(LOG, "a"), text=True, bufsize=1, cwd=HOME, env=env,
                                          start_new_session=True)
            threading.Thread(target=self._read_loop, args=(self._proc,), daemon=True).start()
            return self._proc

    def _send_raw(self, obj):
        p = self._proc
        if p and p.poll() is None:
            try:
                p.stdin.write(json.dumps(obj) + "\n"); p.stdin.flush()
            except OSError:
                pass

    def _request(self, obj, cb):
        """Send a request; cb(resp) runs on the reader thread (once, or per chunk for tts)."""
        try:
            p = self._ensure_worker()
        except OSError as e:
            cb({"ok": False, "error": str(e)})
            return
        with self._wlock:
            self._rid += 1
            obj = {**obj, "id": self._rid}
            self._pending[self._rid] = cb
        try:
            p.stdin.write(json.dumps(obj) + "\n"); p.stdin.flush()
        except OSError as e:
            self._pending.pop(obj["id"], None)
            cb({"ok": False, "error": f"worker: {e}"})

    def _read_loop(self, p):
        for line in p.stdout:
            try:
                r = json.loads(line)
            except ValueError:
                continue
            cb = self._pending.get(r.get("id"))
            if not cb:
                continue
            if "i" not in r:                                      # final answer for this id
                self._pending.pop(r.get("id"), None)
            try:
                cb(r)
            except Exception as e:
                print("voice callback:", e, flush=True)
        with self._wlock:                                         # worker exited (idle timeout or crash): fail what's left
            left = [cb for rid, cb in self._pending.items()]
            if self._proc is p:
                self._pending.clear()
            else:
                left = []
        for cb in left:
            try:
                cb({"ok": False, "error": "voice worker exited (see ~/.cache/hud-command/voice-worker.log)"})
            except Exception:
                pass

    def _job_loop(self):
        while True:
            fn = self._jobs.get()
            try:
                fn()
            except Exception as e:
                print("voice:", type(e).__name__, e, flush=True)

    def shutdown(self):
        p = self._proc
        if p and p.poll() is None:
            p.terminate()
