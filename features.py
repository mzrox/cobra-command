"""COBRA's own feature catalog: "can you …?" answers, contextual suggestions, and what-you-never-use tracking.

Pure Python, no Qt, no background work. Used by cmds/features.py (palette), search.py (usage marks + empty-palette
suggestions) and brain.py (capability questions in chat get the matching features next to the question).

Usage file  CONF_DIR/feature-usage.json  {"since": ts, "used": {id: [count, last_ts]}, "hidden": [ids]}
"""
import hashlib, json, os, re, time

HOME = os.path.expanduser("~")
CONF_DIR = os.environ.get("HUD_CONF_DIR") or f"{HOME}/.config/hud-command"
USAGE = os.path.join(CONF_DIR, "feature-usage.json")
REVIEW_DAYS = 30

# (id, title, how, description, extra words, usage regex on what you typed — None = the first word of `how`)
# how: launcher text to fill in, or "view:<tab>" to open a tab.
F = [
    # ── launcher basics
    ("apps", "Launch any app", "", "Type part of its name; initials work (ff, vsc).", "open start run program application launch", None),
    ("calc", "Calculator & unit / currency conversion", "5 km to mi", "Sums, units and currencies right in the palette; Enter copies.",
     "math calculate convert currency dollar rupee pkr usd eur kg lb celsius fahrenheit percent", r"\d\s*[-+*/^x%]|\b(to|in)\b.*\d|^\d"),
    ("paths", "Browse folders and files", "~/", "Type ~/ or / and Tab completes; Enter opens.", "folder directory file explorer find browse dolphin path", r"^[~/]"),
    ("files", "Find files by name", "", "Just type a file name; recent and frequent files rank first.", "file document search find locate", None),
    ("windows", "Switch to or close open windows", "w ", "w name switches; Ctrl+Enter closes it.", "window switch alt tab close focus", r"^w\b"),
    ("openapps", "See every open app; stick a window on top", "view:apps", "Apps shows what is open: go to a window, close it, or pin it so it stays on top on every desktop. stick name does it from here.",
     "open apps windows running manage pin stick sticky always on top above keep floating corner picture in picture pip", r"^(un)?stick\b"),
    ("convert", "Convert files to another format", "view:convert", "Drop files on Convert: pictures, video, music, documents, spreadsheets, PDFs, e-books, archives. All on this laptop, originals are kept.",
     "convert converter file format jpg png webp avif heic mp4 webm avi mp3 wav pdf docx word excel csv epub zip cloudconvert compress smaller", r"^conv(ert)?(er)?$"),
    ("web", "Web search, or search a specific site", "? ", "? query, or g / yt / gh / wiki / aur / aw / maps / tr / rd / gpt + text.",
     "google internet search youtube github wikipedia maps translate reddit chatgpt online", r"^(\?|g|yt|gh|wiki|aur|aw|maps|tr|rd|gpt)\s"),
    ("history", "Browser history & bookmarks", "h ", "h text searches history, bm text bookmarks (all Chrome/Brave profiles).",
     "browser history bookmark visited website page brave chrome", r"^(h|bm)\b"),
    ("emoji", "Emoji picker", ": ", ": name finds an emoji; Enter copies it.", "emoji smiley icon symbol", r"^:"),
    ("shell", "Run a shell command", "> ", "> command runs it and shows the output in the palette.", "terminal bash command shell run script", r"^>"),
    ("help", "See every command", "help", "help lists everything the palette understands.", "commands list all features what can", r"^help$"),
    # ── quick actions & controls
    ("power", "Lock, sleep, log out, restart, shut down", "lock", "One word: lock, sleep, logout, reboot, shutdown (the last three confirm).",
     "power off turn restart reboot suspend logout screen lock", r"^(lock|sleep|logout|reboot|shutdown)$"),
    ("toggles", "Toggle Wi-Fi, Bluetooth, Do Not Disturb, night light, keep awake", "wifi",
     "wifi, bt, dnd, night, caffeine — also on Home → Controls. wifi / bt list networks and devices to connect.",
     "wifi internet network bluetooth earbuds headphones connect dnd notifications quiet night light blue caffeine awake inhibit",
     r"^(wifi|bt|bluetooth|dnd|night|caffeine)\b"),
    ("volume", "Set volume or brightness", "vol 40", "vol 40, bri 70, mute.", "volume sound loud quiet brightness screen dim bright mute audio level",
     r"^(vol|bri|mute)\b"),
    ("audio", "Switch speakers, headphones or microphone", "audio", "audio / mic list output and input devices.",
     "speaker headphone headset microphone mic output input device sound", r"^(audio|mic)$"),
    ("media", "Control music", "play", "play, next, prev — also Now playing on Home.", "music song spotify pause track skip media player", r"^(play|next|prev)$"),
    ("timer", "Countdown timer", "timer 10m", "timer 10m pops up when it's done.", "timer countdown alarm minutes stopwatch", r"^timer\b"),
    ("schedule", "Schedule shutdown, sleep, lock…", "in 30m shutdown", "in 30m shutdown, at 23:00 sleep (also lock, reboot, mute, pause).",
     "later schedule delay shutdown sleep automatic tonight", r"^(in|at)\s+\d"),
    ("scenes", "One-press scenes", "scenes", "Focus, Break, Presentation, Chill, Night, Leave desk — several settings at once.",
     "scene mode preset presentation chill break leave desk meeting", r"^scenes?\b"),
    ("screenshot", "Take a screenshot", "shot", "shot = select an area, shotfull = whole screen.", "screenshot screen capture snip print picture grab", r"^shot"),
    ("ocr", "Copy text from the screen (OCR)", "ocr", "Select an area; its text is copied.", "ocr text image read extract copy recognise picture", r"^ocr\b"),
    ("colorpick", "Colour picker", "pick color", "Pick any pixel's colour on screen.", "color colour picker hex rgb eyedropper", r"^pick colou?r"),
    ("record", "Record the screen", "record", "Start / stop a screen recording.", "record video screen recording capture", r"^record\b"),
    ("kill", "Stop a frozen app or see what uses a port", "kill ", "kill name stops processes; port 8080 shows what holds a port.",
     "kill stop frozen hang process port end task force quit unresponsive", r"^(kill|port)\b"),
    ("docker", "Docker containers & system services", "docker", "Start/stop containers, inspect services and logs (svc name).",
     "docker container service systemd logs daemon", r"^(docker|svc)\b"),
    ("packages", "Install or remove software", "pkg ", "pkg name searches pacman + AUR; remove name uninstalls.",
     "install uninstall package software program app pacman aur yay", r"^(pkg|remove)\b"),
    ("toolbox", "Dev toolbox", "pw 24", "uuid, pw 24 (password), sha256 x, b64 x, #22d3ee (colour), qr x (QR code).",
     "password generate uuid hash sha md5 base64 encode decode qr code colour hex random", r"^(uuid|pw|sha\d*|md5|b64|qr|#[0-9a-f]{3,8})\b"),
    ("worldclock", "World clock & timestamp converter", "time in tokyo", "time in city; paste a unix timestamp to convert it.",
     "time zone clock city country timestamp unix epoch", r"^time in\b|^\d{10}$"),
    ("weather", "Weather forecast", "weather", "Today and the next days.", "weather forecast rain temperature hot cold", r"^weather\b"),
    ("define", "Dictionary", "define ", "define word gives its meaning.", "define meaning dictionary word synonym", r"^define\b"),
    # ── planner
    ("tasks", "Add tasks (with dates, priority, project)", "t ", "t call Ali fri !high +client — or Planner → Tasks.",
     "task todo to-do list add remember thing due deadline priority", r"^(t|task)\s"),
    ("reminders", "Reminders", "r 10m ", "r 10m tea, r fri 14:00 stand-up — a notification pops at the time.",
     "remind reminder alert notify later notification appointment", r"^(r|remind)\s"),
    ("notes", "Notes", "n ", "n text adds a note; Planner → Notes is a full markdown editor.", "note notes write jot markdown idea", r"^(n|note)\s"),
    ("journal", "Private journal", "j ", "j text adds a line to today's journal (encrypted).", "journal diary day log private write feelings", r"^(j|journal)\b"),
    ("habits", "Habit tracker", "habit ", "habit gym checks it for today; set targets in Planner → Habits.",
     "habit streak gym routine daily track exercise", r"^habit"),
    ("snippets", "Snippets (saved text you paste often)", "s ", "s name copies it; s+ name: text saves one; {date} {time} {clipboard} fill in.",
     "snippet template text paste reuse signature email reply canned", r"^s\+?\s"),
    ("capture", "Quick capture from anywhere", "view:organize", "Meta+I adds a task or note without opening COBRA.", "quick capture meta+i jot", None),
    ("focus", "Focus block (Do Not Disturb until it ends)", "focus 50 ", "focus 50 label; focus +10 adds time; focus stop. Ring gauge on Home.",
     "focus pomodoro concentrate deep work timer distraction study", r"^focus\b"),
    ("brief", "Morning briefing", "brief", "Today's tasks, weather, system health; Enter reads it aloud.", "briefing morning summary day today overview",
     r"^brief"),
    # ── clipboard & screenshots
    ("clipboard", "Clipboard history (everything you copied)", "c ", "c text searches everything you copied; Clipboard tab (Ctrl+3).",
     "clipboard copied paste history copy earlier", r"^(c|clip)\b"),
    ("writing", "AI writing tools", "fix ", "fix, rewrite, short, reply, sum, translate … to, explain — on typed text or your clipboard.",
     "grammar spelling rewrite shorten summarize summary translate reply email explain improve text writing proofread",
     r"^(fix|rewrite|short|reply|sum|translate|explain)\b"),
    ("shots", "Screenshot gallery", "shots", "Newest screenshots: annotate, copy, ask the AI about one (Clipboard → Screenshots).",
     "screenshots gallery images pictures annotate", r"^(shots|screenshots?)\b"),
    # ── system
    ("sysmon", "Live system monitor", "view:system", "CPU, memory, disk, temperature, network, top processes (System tab).",
     "cpu ram memory usage slow lag performance faster fast speed temperature heat process task manager", r"^monitor$"),
    ("updates", "System updates", "updates", "Pending pacman / AUR / Flatpak updates; Update all opens kitty.", "update upgrade outdated pacman aur flatpak",
     r"^updates?$"),
    ("cleanup", "Free disk space", "cleanup", "Package caches, orphans, trash, old logs.", "clean cleanup free space junk cache trash disk full reclaim",
     r"^(cleanup|clean up)"),
    ("storage", "What's using my disk", "storage", "Disk use per drive; biggest folders and files.", "disk storage space usage big large files folders du",
     r"^(storage|du)$"),
    ("startup", "Startup apps & boot time", "startup", "What starts at login, slowest items, toggle autostart.",
     "startup boot login autostart slow faster speed", r"^startup$"),
    ("downloads", "Tidy the Downloads folder", "tidy downloads", "Sort by type, find duplicates and old installers; undo.",
     "downloads tidy organize sort messy duplicates installers", r"^tidy"),
    # ── AI
    ("ask", "Ask the AI a quick question", "@ ", "@ question streams the answer in the palette; Ctrl+Enter continues as a chat.",
     "ai ask question chatgpt answer assistant llm", r"^@"),
    ("do", "Tell the AI to do things in plain English", "do ", "do dim the screen and play music.", "automate action command natural language do it",
     r"^do\s"),
    ("assistant", "AI assistant chats (works on your computer)", "view:ai",
     "Runs commands, edits files, searches the web, uses COBRA's features; asks before risky things.",
     "ai assistant chat agent help automate file command research", None),
    ("vision", "Ask the AI about an image or file", "view:ai", "Drop an image or file on the Assistant tab.", "image picture photo look describe attach what is in",
     None),
    ("brain", "Teach the AI about you", "view:ai", "Assistant → Brain: identity, memories, skills, knowledge files.",
     "teach memory remember skill knowledge personality learn", None),
    ("dictation", "Dictation (speech to text)", "dictate", "Meta+H anywhere, speak, Meta+H again — the text is copied.",
     "dictate dictation voice speech talk speak type microphone transcribe", r"^dictate"),
    ("speak", "Speak text aloud / spoken replies", "say ", "say text speaks it; Settings → Voice turns spoken replies on/off.",
     "speak voice read aloud tts talk say", r"^(say|voice)\b"),
    # ── work
    ("projects", "Project cockpit", "proj ", "proj name: Enter VS Code, Ctrl+Enter terminal, Shift+Enter dev server; Work → Projects.",
     "project code git repo vscode editor dev server develop", r"^(proj|pj|p)\s"),
    ("timetrack", "Automatic time tracking", "time", "time = today per project/app, hours = this week; Work → Time has rules and reports.",
     "time tracking hours worked timesheet report billable client spent", r"^(time|tt|hours)$"),
    ("workspaces", "Workspaces (open a whole setup at once)", "ws ", "ws name opens apps, folders, URLs and window positions; ws save name.",
     "workspace layout setup windows session restore open everything", r"^ws\b"),
    ("sites", "Client site monitor", "sites", "Up/down, response time, SSL expiry, WordPress updates; site+ url adds one.",
     "website site uptime down ssl certificate wordpress client monitor", r"^sites?\+?\b"),
    ("payments", "Payments: who owes you, what you owe", "pay+ ", "pay+ 45k logo from Ali adds one; pay lists what's not paid; the Payments page (Ctrl+M) edits dates and marks them paid.",
     "payment payments money owe owed owes debt loan lend borrow paid unpaid invoice due amount rupees dollars rent salary fee income expense account balance",
     r"^(pay|payments?)\b|^pay\+"),
    ("clients", "Clients: logins, jobs, messages and files", "cl ", "cl name opens a client; job+ client: text adds a job; the Clients page shows everything about a client on one screen; your own accounts and projects are in Me.",
     "client customer password login credential username job work status board waiting message update email freelance agency website wordpress shopify notes obsidian crm",
     r"^(cl|clients?|jobs?|job\+|board)\b"),
    # ── me
    ("locker", "Encrypted document locker", "docs", "Me tab: passport, ID, degrees… encrypted; doc query finds one.",
     "document passport id card cnic degree certificate scan locker safe encrypt encrypted files personal official private", r"^(docs?|passport|cnic|degree|id card)\b"),
    ("cv", "Your CV", "cv", "Opens your current CV; Ctrl+Enter copies the file.", "cv resume curriculum job apply", r"^cv$"),
    ("portfolio", "Your portfolio", "portfolio", "Portfolio documents plus your projects.", "portfolio projects showcase work samples", r"^portfolio$"),
    ("expiry", "Document expiry reminders", "view:me", "Set an expiry date on a document; Expiring soon warns ahead.",
     "expire expiry renew passport visa date reminder", None),
    # ── phone
    ("phone", "Phone: ring, send files, SMS", "ring phone", "ring phone, send to phone path, sms number text (KDE Connect).",
     "phone iphone mobile ring find lost send file sms text message", r"^(ring phone|send to phone|sms)\b"),
    # ── privacy
    ("backup", "Encrypted backups", "backup", "backup now, backups lists them; daily automatic; restore in Settings → Privacy.",
     "backup restore save copy safe recovery", r"^backups?\b"),
    ("privacy", "Encryption, PIN & recovery code", "view:settings", "Settings → Privacy: recovery code, Brain PIN, retention.",
     "privacy encryption pin lock password recovery secure", None),
    ("theme", "Change the look", "view:settings", "Settings → Appearance: accent colour, glass, reduce motion.",
     "theme color colour accent look appearance glass transparent dark", None),
]

FEATS = [dict(id=i, title=t, how=h, desc=d, words=w, rx=re.compile(r if r else (r"^" + re.escape(h.split()[0]) + r"\b") if h and not h.startswith("view:") else r"(?!)", re.I))
         for i, t, h, d, w, r in F]
BY_ID = {f["id"]: f for f in FEATS}
TAB_FEATS = {"organize": ["tasks", "notes", "capture"], "clipboard": ["clipboard"], "system": ["sysmon"], "ai": ["assistant"],
             "work": ["projects"], "clients": ["clients"], "payments": ["payments"], "apps": ["openapps"], "convert": ["convert"], "me": ["locker"], "settings": ["theme"]}

STOP = set("""a an the i me my mine you your yours it its is are am be was were can could would will shall should do does did doing done
how what where which who when why there here this that these those to of for in on at by with from and or but not no so if then than
some something any anything thing things way ways able possible feature features app application cobra command please help want need wanna
let lets have has had get got make just also too very really kind sort like using use thru via into out up
whats what's it's its im i'm turn on off see show check tell find know go take laptop computer pc""".split())


def stem(w):
    for suf in ("ing", "ies", "es", "ed", "s"):
        if w.endswith(suf) and len(w) - len(suf) >= 3:
            return w[: -len(suf)] + ("y" if suf == "ies" else "")
    return w


def toks(s):
    return [stem(w) for w in re.findall(r"[a-z0-9+#]+", (s or "").lower()) if w not in STOP and len(w) > 1]


for _f in FEATS:
    _f["tt"] = set(toks(_f["title"]))
    _f["all"] = _f["tt"] | set(toks(_f["desc"])) | set(toks(_f["words"])) | set(toks(_f["how"]))


VOCAB = set().union(*(f["all"] for f in FEATS))
SUF = {"er", "ers", "s", "es", "ing", "ed", "ion", "ions", "al", "ment", "ments", "y", "ly", "ity", "e", "or", "ors", "ic"}


def _pre(w, x):
    """remind ~ reminder, encrypt ~ encryption — but not book ~ bookmark or down ~ download."""
    if len(w) < 4 or len(x) < 4 or w == x:
        return False
    return (x.startswith(w) and x[len(w):] in SUF) or (w.startswith(x) and w[len(x):] in SUF)


def match(q, n=5):
    """[(score 0..1+, feature)] best first."""
    qt = list(dict.fromkeys(toks(q)))
    if not qt:
        return []
    # words no feature knows (names, objects: "call mom", "install vlc") weigh half, so they don't drown the words that matter
    total = sum(1.0 if (w in VOCAB or any(_pre(w, x) for x in VOCAB)) else 0.5 for w in qt)
    out = []
    for f in FEATS:
        s, title_hit = 0.0, False
        for w in qt:
            if w in f["tt"]:
                s += 1.2; title_hit = True
            elif any(_pre(w, x) for x in f["tt"]):
                s += 1.1 + (0.05 if w in f["all"] else 0); title_hit = True
            elif w in f["all"]:
                s += 1.0
            elif any(_pre(w, x) for x in f["all"]):
                s += 0.6
        if s:
            out.append((max(s / total, 0.55 if title_hit else 0), f))   # naming the feature itself always counts as a match
    out.sort(key=lambda p: -p[0])
    return out[:n]


QRX = re.compile(r"^(can|could|does|is|are|how|what|what's|whats|where|which|will|would|any|is there|show me how|help me|i want to|i need to|"
                 r"i wanna|do (you|i|we|cobra|it)\b)\b|\?$|\b(something|anything|a way|feature|command) (for|to|that)\b", re.I)


def is_question(t):
    t = (t or "").strip()
    if len(t) < 6 or t[0] in "?@>:/~" or re.search(r"\d\s*[-+*/^x]\s*\d|\d\s*\w+\s+(to|in)\s+\w+$", t):
        return False
    return bool(QRX.search(t))


def how_text(f):
    h = f["how"]
    if h.startswith("view:"):
        return {"organize": "Planner tab", "ai": "Assistant tab", "system": "System tab", "me": "Me tab", "settings": "Settings"}.get(h[5:], h[5:])
    return h.strip() or "just type it"


def action(f):
    h = f["how"]
    if h.startswith("view:"):
        return {"type": "view", "arg": h[5:]}
    return {"type": "fill", "text": h} if h else {"type": "noop"}


# ── usage ────────────────────────────────────────────────────────────────
_u = None


def _load():
    global _u
    if _u is None:
        try:
            _u = json.load(open(USAGE))
        except Exception:
            _u = {}
        _u.setdefault("since", time.time())
        _u.setdefault("used", {})
        _u.setdefault("hidden", [])
        if not os.path.exists(USAGE):
            _save()
    return _u


def _save():
    try:
        os.makedirs(CONF_DIR, exist_ok=True)
        tmp = USAGE + ".tmp"
        json.dump(_u, open(tmp, "w")); os.replace(tmp, USAGE)
    except OSError:
        pass


def mark(fid):
    u = _load()
    if fid not in BY_ID:
        return
    c = u["used"].get(fid, [0, 0])
    u["used"][fid] = [c[0] + 1, time.time()]
    _save()


def mark_text(text):
    """Called when something is run from the palette: credit every feature whose pattern matches what was typed."""
    t = (text or "").strip()
    if not t:
        return
    for f in FEATS:
        if f["rx"].search(t):
            mark(f["id"])


def mark_view(view):
    for fid in TAB_FEATS.get(view, []):
        c = _load()["used"].get(fid)
        if not c or time.time() - c[1] > 3600:                 # tab visits count once an hour, so the file isn't rewritten constantly
            mark(fid)


def used_today(fid):
    c = _load()["used"].get(fid)
    return bool(c) and time.strftime("%Y-%m-%d", time.localtime(c[1])) == time.strftime("%Y-%m-%d")


def days_tracked():
    return (time.time() - _load()["since"]) / 86400


def unused():
    u = _load()
    return [f for f in FEATS if f["id"] not in u["used"]]


def hide(fid):
    u = _load()
    if fid not in u["hidden"]:
        u["hidden"].append(fid)
        _save()


# ── suggestions (computed only when the palette opens empty) ───────────
_dl = (0, 0)


def _loose_downloads():
    global _dl
    if time.time() - _dl[0] < 600:
        return _dl[1]
    n = 0
    try:
        with os.scandir(f"{HOME}/Downloads") as it:
            for e in it:
                if e.is_file() and not e.name.startswith("."):
                    n += 1
    except OSError:
        pass
    _dl = (time.time(), n)
    return n


def suggest(focus_running=False, limit=3):
    """[(feature, reason)] — up to one or two for right now, the rest are daily 'did you know' tips from features you haven't used."""
    now = time.localtime()
    h, wd = now.tm_hour, now.tm_wday
    out = []
    if 5 <= h < 12 and not used_today("brief"):
        out.append(("brief", "Good morning — your day in one look"))
    n = _loose_downloads()
    if n >= 15:
        out.append(("downloads", f"Downloads has {n} loose files — sort them in one go"))
    if wd < 5 and 9 <= h < 18 and not focus_running and not used_today("focus"):
        out.append(("focus", "Working? A focus block silences notifications until it ends"))
    if 19 <= h < 24 and not used_today("journal"):
        out.append(("journal", "End of day — one line for today's journal"))
    if days_tracked() >= REVIEW_DAYS and len(unused()) > 0:
        out.append(("help", f"{len(unused())} features never used in {int(days_tracked())} days — type unused to review"))
    out = out[:2]
    u = _load()
    pool = [f["id"] for f in FEATS if f["id"] not in u["used"] and f["id"] not in u["hidden"] and f["id"] not in dict(out)
            and f["id"] not in ("apps", "files", "help")]
    seed = time.strftime("%Y-%m-%d")
    pool.sort(key=lambda fid: hashlib.md5((seed + fid).encode()).hexdigest())  # same tips all day, new ones tomorrow
    for fid in pool[: max(0, limit - len(out))]:
        out.append((fid, "Did you know?"))
    return [(BY_ID[fid], why) for fid, why in out]


def brain_hint(text):
    """Capability question in chat → the matching features as a short note (None if it isn't one)."""
    if not is_question(text) and not re.search(r"\b(can|could) (you|cobra)\b|\bdo you have\b|\bwhat can you\b|\bis there a way\b", text or "", re.I):
        return None
    hits = [f for s, f in match(text, 4) if s >= 0.5]
    if re.search(r"\bwhat (else )?can (you|cobra) do\b|\bwhat are your (features|abilities)\b", text or "", re.I):
        return ("COBRA can do (areas): launcher & calculator, quick actions & controls, planner (tasks, reminders, notes, journal, habits, snippets), "
                "focus blocks, clipboard & AI writing tools, screenshots & OCR, system monitor/updates/cleanup/storage/startup/downloads tidy, "
                "AI chat that can run commands, edit files and search the web, dictation & voice, projects, time tracking, workspaces, "
                "client site monitor, encrypted document locker with CV & portfolio, phone via KDE Connect, encrypted backups. "
                "Typing a question like \"can you …\" in the palette finds the exact feature.")
    if not hits:
        return None
    return ("COBRA features that match this (feature — how to use it):\n" +
            "\n".join(f"- {f['title']} — {how_text(f)}: {f['desc']}" for f in hits) +
            "\nIf the user is asking whether COBRA can do it, answer from this list and say how; if they want it done, just do it.")
