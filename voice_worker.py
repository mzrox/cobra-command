#!/usr/bin/env python3
"""COBRA voice worker — runs in ~/.local/share/cobra-voice/venv (NOT system Python).

Loads faster-whisper (speech→text), Kokoro (natural text→speech, main) and piper (classic, fallback) lazily, once, and serves
requests as JSON lines:
  stdin  {"id": 1, "op": "load"}                                         → preload whisper
  stdin  {"id": 2, "op": "transcribe", "wav": "/path.wav"}              → {"id": 2, "ok": true, "text": "...", "secs": 0.9, "audio": 4.2}
         add "segments": true → also "segments": [{"s": start, "e": end, "t": text}]
  stdin  {"id": 3, "op": "tts", "chunks": ["Hi.", "More."], "dir": "/run/..."}
         → one {"id": 3, "ok": true, "i": n, "wav": "...", "secs": ..} per chunk, then {"id": 3, "ok": true, "done": true}
  stdin  {"id": 4, "op": "speak", "engine": "kokoro"|"piper", "chunks": [[piece, ...], ...], "dir": "/run/...", "gen": n}
         → one {"id": 4, "ok": true, "i": n, "wav": "...", "secs": synth s, "audio": audio s} per chunk, then {"done": true}
         pieces come from voicestyle.plan(): speech {"t","spd","g","lp","v","post"}, non-verbal {"nv",...}, silence {"sil"}
         add "out": "/path.wav" to render everything into one file (previews) → {"id": 4, "ok": true, "wav": out, ...}
  stdin  {"op": "cancel", "gen": n}                                      → drop tts jobs whose "gen" < n (after the current chunk)
  stdout {"ready": true} once at start.  Exits on EOF or after IDLE seconds without requests (frees ~300 MB RAM).
"""
import json, os, queue, sys, threading, time, wave

MODEL = os.environ.get("COBRA_VOICE_MODEL", "base.en")
VOICE = os.environ.get("COBRA_VOICE_TTS", "")
IDLE = float(os.environ.get("COBRA_VOICE_IDLE", "900"))
THREADS = int(os.environ.get("COBRA_VOICE_THREADS", "4"))

_out_lock = threading.Lock()
_min_gen = [0]                      # tts jobs with gen below this are cancelled
_jobs = queue.Queue()
_whisper = None
_piper = None
_kokoro = None
_styles = {}
KDIR = os.path.expanduser("~/.local/share/cobra-voice/kokoro")
NVDIR = os.path.expanduser("~/.cache/cobra-voice/nv")
SR = 24000                          # Kokoro sample rate
# non-verbal clips: id → (Kokoro phonemes, speed, gain dB, low-pass Hz, breath-noise level) — kept in sync with voicestyle.NV
NV = {}
PIPER_NV = {"laugh": "Ha ha.", "giggle": "Hehe.", "chuckle": "Heh heh.", "hmm": "Hmm.", "umm": "Um.", "uh": "Uh.", "oh": "Oh.",
            "ugh": "Ugh.", "ahh": "Ah.", "ooh": "Ooh.", "gasp": "Oh!", "mhm": "Uh huh."}


def out(obj):
    with _out_lock:
        sys.stdout.write(json.dumps(obj) + "\n")
        sys.stdout.flush()


def whisper():
    global _whisper
    if _whisper is None:
        from faster_whisper import WhisperModel
        local = os.path.expanduser(f"~/.cache/cobra-voice/whisper/{MODEL}")      # pre-fetched copy, else HF hub → ~/.cache/huggingface
        src = local if os.path.exists(f"{local}/model.bin") else MODEL
        _whisper = WhisperModel(src, device="cpu", compute_type="int8", cpu_threads=THREADS)
    return _whisper


def piper():
    global _piper
    if _piper is None:
        try:
            from piper_tts import PiperVoice
        except ImportError:
            from piper import PiperVoice
        _piper = PiperVoice.load(VOICE)
    return _piper


def kokoro():
    global _kokoro
    if _kokoro is None:
        import onnxruntime as rt
        from kokoro_onnx import Kokoro
        so = rt.SessionOptions()
        so.intra_op_num_threads = THREADS
        so.inter_op_num_threads = 1
        so.graph_optimization_level = rt.GraphOptimizationLevel.ORT_ENABLE_ALL
        model = os.environ.get("COBRA_KOKORO_MODEL") or f"{KDIR}/kokoro-v1.0.onnx"
        sess = rt.InferenceSession(model, so, providers=["CPUExecutionProvider"])
        _kokoro = Kokoro.from_session(sess, f"{KDIR}/voices-v1.0.bin")
    return _kokoro


def style(spec):
    """"af_bella" or a blend "af_bella:0.7+af_nicole:0.3" → style array (weights normalised)."""
    spec = (spec or "af_heart").strip()
    if spec not in _styles:
        k, parts = kokoro(), []
        for p in spec.split("+"):
            n, _, w = p.partition(":")
            n = n.strip()
            if n in k.voices:
                parts.append((k.get_voice_style(n), float(w or 1)))
        if not parts:
            parts = [(k.get_voice_style("af_heart"), 1.0)]
        tot = sum(w for _, w in parts) or 1.0
        _styles[spec] = sum(a * (w / tot) for a, w in parts)
    return _styles[spec]


def k_lang(spec):
    return "en-gb" if (spec or "").strip().startswith(("bf_", "bm_")) else "en-us"


def k_synth(text, spec, speed=1.0, phonemes=False):
    import numpy as np
    a, _ = kokoro().create(text, voice=style(spec), speed=min(2.0, max(0.5, float(speed or 1))), lang=k_lang(spec),
                           is_phonemes=phonemes, sentence_pause=0.25, clause_pause=0.12)
    return np.asarray(a, dtype=np.float32)


def lowpass(a, hz, sr):
    """Gentle windowed-sinc low-pass (31 taps): takes the edge off for soft/breathy delivery."""
    import numpy as np
    if not hz or hz >= sr / 2 - 100 or len(a) < 64:
        return a
    n = np.arange(31) - 15
    h = np.sinc(2 * hz / sr * n) * np.hamming(31)
    return np.convolve(a, h / h.sum(), mode="same").astype(np.float32)


def fade(a, sr, ms=6):
    import numpy as np
    k = min(len(a) // 2, int(sr * ms / 1000))
    if k > 1:
        a = a.copy()
        r = np.linspace(0, 1, k, dtype=np.float32)
        a[:k] *= r
        a[-k:] *= r[::-1]
    return a


def breath(a, sr, level, seed=7):
    """Mix airy noise that follows the clip's loudness: turns a voiced "haah" into a breathy exhale."""
    import numpy as np
    if level <= 0 or not len(a):
        return a
    rng = np.random.default_rng(seed)
    noise = rng.standard_normal(len(a)).astype(np.float32)
    noise = lowpass(noise, 3800, sr) - lowpass(lowpass(noise, 500, sr), 500, sr)      # ~500–3800 Hz: breath, not hiss
    w = max(1, int(sr * 0.03))
    env = np.convolve(np.abs(a), np.ones(w, np.float32) / w, mode="same")
    tail = np.exp(-np.linspace(0, 4, len(a))).astype(np.float32)
    env = np.maximum(env, env.max() * 0.35 * tail)                                     # a little air keeps going as it fades
    n = noise * env
    n *= (np.sqrt(np.mean(a ** 2)) / (np.sqrt(np.mean(n ** 2)) + 1e-9)) * level
    return (a + n).astype(np.float32)


def rms_norm(a, target=0.075):
    import numpy as np
    r = float(np.sqrt(np.mean(a ** 2))) if len(a) else 0
    return (a * (target / r)).astype(np.float32) if r > 1e-5 else a


def nv_clip(cid, spec):
    """Pre-rendered non-verbal sound for this voice, cached on disk (rendered once, ~0.2 s)."""
    import numpy as np
    safe = "".join(ch if ch.isalnum() or ch in "._-" else "_" for ch in (spec or "af_heart"))[:80]
    path = f"{NVDIR}/{safe}/{cid}.wav"
    if os.path.exists(path):
        return read_wav_f32(path)[0]
    if cid not in NV:
        return np.zeros(0, np.float32)
    ph, spd, _g, lp, air = NV[cid]
    a = k_synth(ph, spec, spd, phonemes=True)
    a = rms_norm(breath(lowpass(a, lp, SR), SR, air))
    a = fade(a, SR, 12)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    write_wav(path, a, SR)
    return a


def read_wav_f32(path):
    import numpy as np
    with wave.open(path) as w:
        sr, raw = w.getframerate(), w.readframes(w.getnframes())
    return np.frombuffer(raw, "<i2").astype(np.float32) / 32768, sr


def write_wav(path, a, sr):
    import numpy as np
    pcm = (np.clip(a, -1, 1) * 32767).astype("<i2")
    tmp = path + ".tmp"
    with wave.open(tmp, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
        w.writeframes(pcm.tobytes())
    os.replace(tmp, path)


def p_synth(text, speed=1.0):
    """Piper → float32 array (its own sample rate)."""
    import numpy as np
    v = piper()
    try:
        from piper_tts import SynthesisConfig
    except ImportError:
        from piper import SynthesisConfig
    cfg = SynthesisConfig(length_scale=1.0 / min(2.0, max(0.5, float(speed or 1))))
    parts = [c.audio_float_array for c in v.synthesize(text, syn_config=cfg)]
    return (np.concatenate(parts) if parts else np.zeros(0, np.float32)).astype(np.float32), v.config.sample_rate


def render_chunk(pieces, engine):
    """One chunk of a plan → (float32 audio, sample rate)."""
    import numpy as np
    out, sr = [], SR
    if engine == "piper":
        sr = piper().config.sample_rate
    for p in pieces:
        a = np.zeros(0, np.float32)
        if "t" in p:
            a = k_synth(p["t"], p.get("v"), p.get("spd", 1)) if engine == "kokoro" else p_synth(p["t"], p.get("spd", 1))[0]
            a = lowpass(a, p.get("lp", 0), sr)
        elif "nv" in p:
            if engine == "kokoro":
                a = nv_clip(p["nv"], p.get("v"))
            elif p["nv"] in PIPER_NV:
                a = rms_norm(p_synth(PIPER_NV[p["nv"]], 0.85)[0])
        if len(a):
            g = p.get("g", 0) or 0
            out.append(fade(a * (10 ** (g / 20)), sr) if g else fade(a, sr))
        ms = p.get("post", 0) or p.get("sil", 0)
        if ms:
            out.append(np.zeros(int(sr * ms / 1000), np.float32))
    a = np.concatenate(out) if out else np.zeros(0, np.float32)
    return a, sr


def load_wav(path):
    """WAV → float32 mono 16 kHz array (faster-whisper's own av-based decoder breaks with PyAV 19)."""
    import numpy as np
    try:
        with wave.open(path) as w:
            rate, ch, width, raw = w.getframerate(), w.getnchannels(), w.getsampwidth(), w.readframes(w.getnframes())
    except (wave.Error, EOFError):
        raw = b""
    if not raw:                                       # recorder killed before it wrote the header sizes: raw s16 16k mono after it
        with open(path, "rb") as f:
            raw = f.read()[44:]
        rate, ch, width = 16000, 1, 2
        raw = raw[:len(raw) // 2 * 2]
    a = {1: lambda b: (np.frombuffer(b, np.uint8).astype(np.float32) - 128) / 128,
         2: lambda b: np.frombuffer(b, "<i2").astype(np.float32) / 32768,
         4: lambda b: np.frombuffer(b, "<i4").astype(np.float32) / 2147483648}[width](raw)
    if ch > 1:
        a = a.reshape(-1, ch).mean(axis=1)
    if rate != 16000 and len(a):
        n = int(len(a) * 16000 / rate)
        a = np.interp(np.linspace(0, len(a) - 1, n), np.arange(len(a)), a).astype(np.float32)
    return a


def transcribe(path, with_segments=False):
    t0 = time.time()
    segs, info = whisper().transcribe(load_wav(path), language="en", beam_size=1, vad_filter=True,
                                      vad_parameters={"min_silence_duration_ms": 500}, condition_on_previous_text=False)
    segs = [(s.start, s.end, s.text.strip()) for s in segs]
    r = {"text": " ".join(t for _, _, t in segs).strip(), "secs": round(time.time() - t0, 2), "audio": round(info.duration, 2)}
    if with_segments:                                     # call notes: timestamps let "Me" and "Them" tracks interleave
        r["segments"] = [{"s": round(a, 2), "e": round(b, 2), "t": t} for a, b, t in segs if t]
    return r


def synth(text, path):
    v = piper()
    with wave.open(path, "wb") as wf:
        if hasattr(v, "synthesize_wav"):          # piper-tts ≥ 1.3
            v.synthesize_wav(text, wf)
        else:                                     # piper-tts 1.2
            v.synthesize(text, wf)


def handle(req):
    rid, op = req.get("id"), req.get("op")
    if op == "load":
        t0 = time.time()
        whisper()
        out({"id": rid, "ok": True, "secs": round(time.time() - t0, 2)})
    elif op == "load_tts":
        t0 = time.time()
        if req.get("engine", "piper") == "kokoro":
            k_synth("Hi.", req.get("voice") or "af_heart")          # loads the model and warms onnxruntime
        else:
            piper()
        out({"id": rid, "ok": True, "secs": round(time.time() - t0, 2)})
    elif op == "speak":
        import numpy as np
        d, gen, eng = req.get("dir") or "/tmp", req.get("gen", 0), req.get("engine", "kokoro")
        NV.update({k: tuple(v) for k, v in (req.get("nvtable") or {}).items()})
        whole, sr_all, t_all, first = [], SR, time.time(), None
        for i, chunk in enumerate(req.get("chunks", [])):
            if gen < _min_gen[0]:
                break
            t0 = time.time()
            a, sr = render_chunk(chunk, eng)
            secs = time.time() - t0
            if req.get("out"):
                whole.append(a); sr_all = sr
                first = round(time.time() - t_all, 2) if first is None else first
                continue
            p = os.path.join(d, f"cobra-tts-{rid}-{i}.wav")
            write_wav(p, a, sr)
            out({"id": rid, "ok": True, "i": i, "wav": p, "secs": round(secs, 2), "audio": round(len(a) / sr, 2)})
        if req.get("out"):
            a = np.concatenate(whole) if whole else np.zeros(0, np.float32)
            write_wav(req["out"], a, sr_all)
            out({"id": rid, "ok": True, "wav": req["out"], "secs": round(time.time() - t_all, 2), "first": first,
                 "audio": round(len(a) / sr_all, 2)})
        else:
            out({"id": rid, "ok": True, "done": True, "cancelled": gen < _min_gen[0]})
    elif op == "transcribe":
        out({"id": rid, "ok": True, **transcribe(req["wav"], bool(req.get("segments")))})
    elif op == "tts":
        d, gen = req.get("dir") or "/tmp", req.get("gen", 0)
        for i, chunk in enumerate(req.get("chunks", [])):
            if gen < _min_gen[0]:
                break
            t0 = time.time()
            p = os.path.join(d, f"cobra-tts-{rid}-{i}.wav")
            synth(chunk, p)
            out({"id": rid, "ok": True, "i": i, "wav": p, "secs": round(time.time() - t0, 2)})
        out({"id": rid, "ok": True, "done": True, "cancelled": gen < _min_gen[0]})
    else:
        out({"id": rid, "ok": False, "error": f"unknown op {op}"})


def reader():
    for line in sys.stdin:
        try:
            req = json.loads(line)
        except ValueError:
            continue
        if req.get("op") == "cancel":
            _min_gen[0] = max(_min_gen[0], req.get("gen", 0))
        else:
            _jobs.put(req)
    _jobs.put(None)


def main():
    threading.Thread(target=reader, daemon=True).start()
    out({"ready": True, "model": MODEL})
    while True:
        try:
            req = _jobs.get(timeout=IDLE)
        except queue.Empty:
            break                                    # idle too long: exit, COBRA restarts us on demand
        if req is None:
            break
        try:
            handle(req)
        except Exception as e:                       # report, keep serving
            out({"id": req.get("id"), "ok": False, "error": f"{type(e).__name__}: {e}"})


if __name__ == "__main__":
    main()
