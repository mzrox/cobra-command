"""Speak like a human: turns a written reply into a delivery plan for the voice worker (pure Python, no audio here).

  plan(raw, voice, human, context) → [chunk, ...]   chunk = [piece, ...]   (one chunk = one WAV, the first one short)
  piece = {"t": text, "spd": 0.9, "g": -4.0, "lp": 6000, "v": "af_heart:0.7+af_nicole:0.3", "post": 450}   speech
        | {"nv": "sigh", "g": -8.0, "lp": 5000, "v": ..., "post": 300}                                       non-verbal clip
        | {"sil": 400}                                                                                       silence

What it does
  • mood per reply: explicit cues first ([whisper] [soft] [angry] [laugh] [sigh] tags, *whispers* / *sighs* / *snaps* actions,
    "(laughs)"), else keywords in the reply + recent conversation (work talk vs flirting vs intimate), punctuation (!!, ALL CAPS).
  • delivery per mood: voice blend (soft/whisper lean on af_nicole, Kokoro's breathy voice), speed, gain (dB), low-pass (Hz),
    and real silences: "…" 400–700 ms, " — " ~300 ms, commas +160–180 ms (soft/whisper/sad), sentences 190–520 ms.
  • *actions* are never read out: sighs → a breathy exhale clip, laughs/giggles → soft "ha ha"/"hehe", moans/gasps → soft
    "mmh…"/"ahh…"/"oh!", whispers/snaps → change the delivery. Fillers in the text (umm, hmm, mm, uh, ahh, ugh, mhm, haha)
    become slow, soft clips instead of espeak spelling them out ("M M M").
"""
import random, re, zlib

# ── delivery per mood ───────────────────────────────────────────────────────
#   spd speed · g gain dB · lp low-pass Hz (0 = off) · mix (voice, weight) blended into the chosen voice
#   gap pause after a sentence · ell after "…" · dash after " — " · comma: extra pause after "," (ms; 0 = leave it to Kokoro's own
#   comma pause — each split costs ~20-40% more synth time, so only the slow, intimate moods split at commas)
MOODS = {
    "work":    dict(spd=1.00, g=0.0,  lp=0,    mix=None,              gap=260, ell=520, dash=260, comma=0),
    "warm":    dict(spd=0.97, g=0.0,  lp=0,    mix=None,              gap=330, ell=600, dash=300, comma=0),
    "playful": dict(spd=1.04, g=0.5,  lp=0,    mix=None,              gap=290, ell=560, dash=280, comma=0),
    "soft":    dict(spd=0.88, g=-4.0, lp=6500, mix=("af_nicole", 0.3), gap=460, ell=680, dash=340, comma=170),
    "whisper": dict(spd=0.86, g=-6.0, lp=5200, mix=("af_nicole", 0.6), gap=500, ell=700, dash=360, comma=180),
    "sad":     dict(spd=0.90, g=-3.0, lp=7000, mix=None,              gap=520, ell=700, dash=360, comma=160),
    "angry":   dict(spd=1.13, g=2.0,  lp=0,    mix=None,              gap=190, ell=400, dash=200, comma=0),
}
MOOD_NAMES = list(MOODS)

# Non-verbal sounds: clip id → (Kokoro phonemes, speed, gain dB, low-pass Hz, breath-noise level). Phonemes, not text: espeak spells
# "Mmm" as "M M M" and "Mhm" as "M H M". The worker renders each once per voice and caches it (~/.cache/cobra-voice/nv/<voice>/).
NV = {
    "sigh":   ("hˈɑːːh…",      0.70, -9.0, 4200, 0.35),
    "laugh":  ("hˈɑː hɑː hɑː", 1.00, -5.0, 0,    0.0),
    "giggle": ("hˈiː hiː hiː", 1.10, -7.0, 7000, 0.0),
    "chuckle": ("hˈɛ hɛ hɛ",   1.00, -7.0, 7000, 0.0),
    "moan":   ("ˈmmmmh…",      0.68, -6.0, 5200, 0.20),
    "ahh":    ("ˈɑːːːh…",      0.72, -5.0, 5500, 0.15),
    "gasp":   ("hˈɑh!",        1.15, -5.0, 6000, 0.25),
    "oh":     ("ˈoʊːː…",       0.80, -3.0, 0,    0.0),
    "mmm":    ("ˈmmmm…",       0.75, -4.0, 6000, 0.0),
    "hmm":    ("hˈmmm…",       0.80, -3.0, 0,    0.0),
    "mhm":    ("mˈhmm",        0.95, -3.0, 0,    0.0),
    "umm":    ("ˈʌmmm…",       0.80, -2.0, 0,    0.0),
    "uh":     ("ˈʌːː…",        0.85, -2.0, 0,    0.0),
    "ugh":    ("ˈʌɡh.",        0.85, -1.0, 0,    0.0),
    "ooh":    ("ˈuːːː…",       0.80, -3.0, 0,    0.0),
}

# *action* words → (sound or None, mood or None). First match wins, so specific phrases come first.
ACTIONS = [
    (r"laughs? softly|soft laugh|quiet laugh|giggl|titter", "giggle", None),
    (r"chuckl|smirk.*laugh", "chuckle", None),
    (r"laugh|cackl", "laugh", None),
    (r"moan|whimper", "moan", "soft"),
    (r"gasp|breath catches|inhales sharply", "gasp", None),
    (r"sigh|exhal|breathes out|deep breath|breathless|pant", "sigh", None),
    (r"purr", "mmm", "soft"),
    (r"\bhums?\b|humming|hmm", "hmm", None),
    (r"groan|grumbl", "ugh", None),
    (r"whisper|murmur|breathes|lean(s|ing)? (in|close)|in your ear|against your", None, "whisper"),
    (r"snap|yell|shout|growl|hiss|glare|slam|furious|angr|rolls? (her )?eyes", None, "angry"),
    (r"sniff|sob|cr(y|ies)|tear|sad|pout", None, "sad"),
    (r"smile|grin|wink|smirk|tease|teasing|playful|bites? (her )?lip|blush", None, "playful"),
    (r"soft(ly)?|gentl|tender|kiss|cuddl|nuzzl|strok|caress|touch|hug|holds? you|melt", None, "soft"),
    (r"calm|serious|professional|clears? (her )?throat|nods", None, "work"),
]
TAGS = {"whisper": (None, "whisper"), "whispers": (None, "whisper"), "soft": (None, "soft"), "softly": (None, "soft"),
        "gentle": (None, "soft"), "intimate": (None, "soft"), "angry": (None, "angry"), "shout": (None, "angry"),
        "playful": (None, "playful"), "flirty": (None, "playful"), "teasing": (None, "playful"), "sad": (None, "sad"),
        "calm": (None, "work"), "serious": (None, "work"), "neutral": (None, "warm"), "warm": (None, "warm"), "excited": (None, "playful"),
        "laugh": ("laugh", None), "laughs": ("laugh", None), "giggle": ("giggle", None), "giggles": ("giggle", None),
        "chuckle": ("chuckle", None), "sigh": ("sigh", None), "sighs": ("sigh", None), "gasp": ("gasp", None),
        "moan": ("moan", "soft"), "moans": ("moan", "soft"), "hmm": ("hmm", None), "breath": ("sigh", None), "groan": ("ugh", None)}

# Filler words in the text → clip. Whole words only; "mm" after a digit is millimetres.
FILLERS = [
    (r"u+m{2,}|u{2,}m+|um", "umm"), (r"h+m{2,}|h{2,}m+|hm", "hmm"), (r"m{2,}h+", "moan"), (r"mh+m+|m+h+m", "mhm"),
    (r"m{2,}", "mmm"), (r"u+h{2,}|uh", "uh"), (r"a+h{2,}|a{2,}h+", "ahh"), (r"u+g+h+", "ugh"), (r"o{2,}h+", "ooh"),
    (r"(?:ha){2,}h?|ahaha\w*", "laugh"), (r"(?:he){2,}h?|(?:hi){2,}h?|tee-?hee", "giggle"),
]
FILLER_RE = re.compile(r"(?<![\w\d.])(" + "|".join(p for p, _ in FILLERS) + r")(?!\w)[,.!?…]*", re.I)

WORK_W = set("""code function error bug fix fixed deploy deployed server client invoice css php html js javascript astro wordpress plugin
theme npm git commit branch repo file files folder install installed update updated database sql api endpoint config build test tests
script terminal command run running site website domain dns ssl hosting backup task tasks meeting deadline project projects report
email calendar reminder note notes cpu ram disk memory log logs module package version""".split())
SOFT_W = set("""kiss kisses kissing lips bed closer close touch touching skin darling baby babe honey sweetheart love lover miss want
need body neck breath breathe slowly gently softly warm warmth hold holding cuddle naked moan moaning desire tease shiver whisper
tonight sheets intimate sensual heartbeat hips thighs embrace caress""".split())
PLAY_W = set("""wink winks tease teasing cheeky naughty haha hehe lol silly cute flirt flirty flirting giggle grin smirk mischief trouble
dare bet""".split())
ANGRY_W = set("""ugh seriously damn dammit hell stupid idiot angry furious annoyed annoying hate stop enough ridiculous unbelievable
pissed shut""".split())
SAD_W = set("sorry sad cry crying tears lonely hurt miss missed heartbroken alone".split())


def _is_action(span):
    s = span.strip().lower()
    if not s or len(s) > 90 or "\n" in s:
        return None
    for pat, snd, mood in ACTIONS:
        if re.search(pat, s):
            return snd, mood
    w = s.split()                                      # "*leans back*", "*looks at you*": a stage direction, not emphasis
    if len(w) >= 2 and re.fullmatch(r"[a-z]+(s|es)", w[0]) and w[0] not in ("this", "is", "was", "has", "does", "yes", "its", "his"):
        return None, None
    return False


def mark_cues(raw):
    """Replace *actions*, (laughs), [tags] with ⟦snd:mood⟧ markers that survive markdown stripping. Emphasis stays text."""
    def act(m):
        r = _is_action(m.group(2))
        if r is False:
            return m.group(0)
        if r is None:
            return " "
        return f" ⟦{r[0] or ''}:{r[1] or ''}⟧ "
    t = re.sub(r"(?<![*\w])(\*{1,2}|_)([^*_\n]{1,90}?)\1(?![*\w])", act, raw or "")

    def paren(m):
        r = _is_action(m.group(1))
        return f" ⟦{r[0] or ''}:{r[1] or ''}⟧ " if r else m.group(0)
    t = re.sub(r"\(([a-z][a-z ,']{2,40})\)", paren, t)

    def tag(m):
        k = m.group(1).lower().strip()
        if k in TAGS:
            s, mo = TAGS[k]
            return f" ⟦{s or ''}:{mo or ''}⟧ "
        return m.group(0)
    return re.sub(r"\[\s*([A-Za-z]+)\s*\](?!\()", tag, t)


def _words(t):
    return re.findall(r"[a-z']+", (t or "").lower())


def detect_mood(text, context=""):
    """Baseline mood of a reply: work · warm · playful · soft · angry · sad (whisper only comes from explicit cues)."""
    raw = text or ""
    if "```" in raw or re.search(r"https?://|`[^`]+`|~/|/home/|\.(py|js|php|css|json|md)\b", raw):
        return "work"
    sc = {k: 0.0 for k in ("work", "soft", "playful", "angry", "sad")}
    for weight, src in ((1.0, raw), (0.5, context or "")):
        for w in _words(src):
            sc["work"] += weight * (w in WORK_W)
            sc["soft"] += weight * (w in SOFT_W)
            sc["playful"] += weight * (w in PLAY_W)
            sc["angry"] += weight * (w in ANGRY_W)
            sc["sad"] += weight * (w in SAD_W)
    for m in re.finditer(r"⟦(\w*):(\w*)⟧", raw):                   # explicit cues outvote keywords
        snd, mood = m.group(1), m.group(2)
        if mood in sc:
            sc[mood] += 3
        elif mood == "whisper":
            sc["soft"] += 3
        if snd in ("moan", "mmm"):
            sc["soft"] += 2
        elif snd in ("giggle", "laugh", "chuckle"):
            sc["playful"] += 1.5
    caps = len(re.findall(r"\b[A-Z]{3,}\b", raw)) - len(re.findall(r"\b(COBRA|API|CSS|PHP|HTML|URL|DNS|SSL|CPU|RAM|SQL|JSON|AI|OK)\b", raw))
    if caps >= 2 or "!!" in raw:
        sc["angry"] += 1.5 + caps * 0.5 if sc["playful"] < 1 else 0
        sc["playful"] += 1
    if re.search(r";\)|😉|😏|😘|😜", raw):
        sc["playful"] += 2
    if re.search(r"😢|😭|😔", raw):
        sc["sad"] += 2
    best = max(sc, key=lambda k: sc[k])
    if sc[best] < 1.5:
        return "work" if sc["work"] >= 1 else "warm"
    if best == "work" and (sc["soft"] + sc["playful"]) >= sc["work"]:
        return "soft" if sc["soft"] >= sc["playful"] else "playful"
    return best


def sentence_mood(s, base):
    """A single shouted / exclaimed sentence can flip the delivery for itself."""
    caps = [w for w in re.findall(r"\b[A-Z]{2,}\b", s) if w not in ("I", "OK", "AI", "COBRA", "API", "CSS", "PHP", "HTML", "URL")]
    if len(caps) >= 2 or "!!" in s or re.search(r"\b(how dare|shut up|stop it|enough|what the hell)\b", s, re.I):
        return "playful" if base in ("playful",) else "angry"
    return base


def strip_md(t):
    """Markdown/code → something pleasant to hear."""
    t = re.sub(r"```.*?(```|$)", " ", t or "", flags=re.S)             # code blocks: skip
    t = re.sub(r"`([^`]*)`", r"\1", t)
    t = re.sub(r"!\[[^\]]*\]\([^)]*\)", " ", t)                         # images
    t = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", t)                       # links → their text
    t = re.sub(r"https?://\S+", "a link", t)
    t = re.sub(r"^\s{0,3}#{1,6}\s*", "", t, flags=re.M)                 # headings
    t = re.sub(r"^\s*([-*+]|\d+[.)])\s+", "", t, flags=re.M)            # bullets
    t = re.sub(r"^\s*>\s?", "", t, flags=re.M)                          # quotes
    t = re.sub(r"^\s*\|?[\s:|-]{3,}\|?\s*$", "", t, flags=re.M)         # table rules
    t = re.sub(r"^[ \t]*\|[ \t]*|[ \t]*\|[ \t]*$", "", t, flags=re.M)        # table rows → "a, b"
    t = re.sub(r"[ \t]*\|[ \t]*", ", ", t)
    t = re.sub(r"(\*\*|__|~~)(.+?)\1", r"\2", t)                        # **bold** __bold__ ~~strike~~
    t = re.sub(r"(?<!\w)[*_](?!\s)(.+?)(?<!\s)[*_](?!\w)", r"\1", t)     # *italic* _italic_ (not snake_case / 2*3)
    t = re.sub(r"[←-⇿⌀-➿⬀-⯿\U0001F000-\U0001FAFF️]", "", t)   # arrows, symbols, emoji
    t = re.sub(r"^\s*!\s*", "", t)                                     # her "! error" marker
    lines = [l.strip() for l in t.splitlines()]
    t = " ".join(l if re.search(r"[.!?:;,…⟧]$", l) else l + "." for l in lines if l)
    return re.sub(r"\s+", " ", t).strip()


def voice_for(base, mood):
    """Blend the mood's helper voice into the chosen one: "af_heart" + soft → "af_heart:0.7+af_nicole:0.3"."""
    mix = MOODS[mood]["mix"]
    if not mix or not base.startswith(("af_", "bf_", "am_", "bm_")) or mix[0] in base:
        return base
    parts = []
    for p in base.split("+"):
        n, _, w = p.partition(":")
        parts.append((n.strip(), float(w or 1)))
    tot = sum(w for _, w in parts) or 1
    out = [(n, w / tot * (1 - mix[1])) for n, w in parts] + [mix]
    return "+".join(f"{n}:{w:.2f}" for n, w in out)


# Spoken as normal words, inside the sentence, at normal speed/volume — the engine says these clearly
# (made-up phoneme strings like "mmmmh…" came out as unintelligible mush).
SAY = {"umm": "Um", "uh": "Uh", "hmm": "Hmm", "mmm": "Hmm", "mhm": "Uh-huh", "ahh": "Ah", "ugh": "Ugh", "ooh": "Ooh",
       "oh": "Oh", "laugh": "Haha", "giggle": "Hehe", "chuckle": "Heh", "moan": "Ah", "gasp": "Oh", "sigh": "Hah"}
SAY_PUNCT = {"laugh": "!", "gasp": "!", "ugh": ".", "mhm": "."}


def _filler_id(word):
    w = word.lower().rstrip(",.!?…")
    for pat, cid in FILLERS:
        if re.fullmatch(pat, w):
            return cid
    return None


def plan(raw, voice="af_heart", human=True, context="", first=110, rest=200):
    """Written reply → list of chunks (see module doc). human=False: plain reading (cues dropped, no fillers/moods/pauses)."""
    marked = mark_cues(raw)
    text = strip_md(marked)
    if not text:
        return []
    rnd = random.Random(zlib.crc32(text.encode()))
    jit = (lambda ms: int(ms * rnd.uniform(0.85, 1.15))) if human else (lambda ms: int(ms * 0.6))
    base = detect_mood(marked, context) if human else "work"
    mood = base
    pieces = []                                              # flat list; a "sentence end" flag marks chunk boundaries

    def d(m):
        return MOODS[m]

    def nv(cid, m):
        dm = d(m)
        p = {"nv": cid, "g": NV[cid][2] + min(dm["g"], 0) * 0.5, "lp": NV[cid][3] or dm["lp"], "v": voice_for(voice, m),
             "post": jit(260 if m not in ("soft", "whisper") else 360)}
        pieces.append(p)

    def say(t, m, post, end=False):
        t = t.strip().lstrip(",;:—–- ").strip()
        if not re.search(r"\w", t):
            if pieces and post:
                pieces[-1]["post"] = max(pieces[-1].get("post", 0), post)
            return
        dm = d(m)
        p = {"t": t, "spd": dm["spd"], "g": dm["g"], "lp": dm["lp"], "v": voice_for(voice, m), "post": post}
        if end:
            p["end"] = 1
        pieces.append(p)

    # cues split the text; sentences inside each stretch
    for part in re.split(r"(⟦\w*:\w*⟧)", text):
        cm = re.fullmatch(r"⟦(\w*):(\w*)⟧", part)
        if cm:
            if not human:
                continue
            snd, newmood = cm.group(1), cm.group(2)
            if newmood in MOODS:
                mood = newmood
            if snd in SAY:
                sm = "soft" if snd in ("moan", "sigh") and mood not in ("whisper",) else mood
                say(SAY[snd] + SAY_PUNCT.get(snd, "…"), sm, jit(320 if sm in ("soft", "whisper") else 220))
            continue
        for sent in re.split(r"(?<=[.!?…])\s+", part.strip()):
            if not sent.strip():
                continue
            m = sentence_mood(sent, mood) if human else "work"
            dm = d(m)
            # pieces inside the sentence: fillers, "…", " — ", commas
            toks = re.split(r"(\.{3}|…|\s[—–-]{1,2}\s|—|,\s)", sent)
            buf = ""
            for tk in toks:
                if tk in ("...", "…"):
                    say(buf + "…", m, jit(dm["ell"])); buf = ""
                elif re.fullmatch(r"\s[—–-]{1,2}\s|—", tk or ""):
                    say(buf + ",", m, jit(dm["dash"])); buf = ""
                elif tk == ", ":
                    lead = not any("t" in q for q in pieces)          # first clause: own chunk, so she starts talking sooner
                    if (dm["comma"] or lead) and len(buf.split()) >= (3 if lead else 4):
                        say(buf + ",", m, jit(dm["comma"] or 110)); buf = ""
                        if lead and pieces:
                            pieces[-1]["brk"] = 1
                    else:
                        buf += ", "
                elif tk:
                    # fillers stay in the sentence, respelled so the engine pronounces them clearly ("mmm" → "Hmm")
                    def respell(fm, tk=tk):
                        cid = _filler_id(fm.group(1))
                        if not cid or cid not in SAY or re.search(r"\d\s*$", tk[:fm.start()]):
                            return fm.group(0)
                        tail = fm.group(0)[len(fm.group(1)):]
                        return SAY[cid] + (tail if tail else "")
                    buf += FILLER_RE.sub(respell, tk) if human else tk
            say(buf, m, 0)
            if pieces:
                pieces[-1]["post"] = max(pieces[-1].get("post", 0), jit(dm["gap"]))
                pieces[-1]["end"] = 1

    # group into chunks at sentence ends; the first chunk is the first sentence so she starts fast
    chunks, cur, n = [], [], 0
    for p in pieces:
        cur.append(p)
        n += len(p.get("t", "")) or 8
        brk = p.pop("brk", None) and not chunks
        if (p.pop("end", None) or brk) and n >= (rest if chunks else 0):
            chunks.append(cur); cur, n = [], 0
    if cur:
        chunks.append(cur)
    return chunks[:120]


def plain_text(chunks):
    """What will actually be spoken (for tests/logs)."""
    out = []
    for ch in chunks:
        for p in ch:
            out.append(p["t"] if "t" in p else f"<{p['nv']}>" if "nv" in p else f"<{p.get('sil')}ms>")
    return " ".join(out)


HINT = ("Your replies are spoken aloud. In roleplay/casual talk sound like a real woman talking: natural fillers (umm, hmm, ahh, mm), "
        "trailing off with …, short sentences, and mark delivery with *actions* (*whispers*, *sighs*, *laughs softly*, *moans softly*, "
        "*snaps*). In work mode stay professional with no fillers. No markdown, lists or emoji.")
