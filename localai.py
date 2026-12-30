"""COBRA Command — free, local AI.

* Ollama (http://localhost:11434) with a small CPU-friendly model (default qwen3.5:2b), streamed token by token.
* An instant rule-based planner for "do …" requests; the model only sees clauses the rules don't understand.
"""
import json, os, re, threading, time, urllib.error, urllib.parse, urllib.request

from extras import parse_dur

ASK_SYSTEM = ("You are COBRA, a helper on an Arch Linux KDE Plasma 6 Wayland laptop (pacman/yay, PipeWire, systemd). "
              "Answer in as few words as possible, plain text, no markdown. If a shell command answers it, give just the command. "
              "PipeWire and desktop services are user services (systemctl --user).")

DO_SYSTEM = """Convert the request to JSON {"steps":[...]}. Step types:
volume{value} brightness{value} toggle{name:wifi|bt|dnd|night|caffeine,on} mute{on} media{cmd:Play|Pause|Next|Previous}
open_app{name} open_url{url} web{query} folder{path} timer{text:"20m Stretch"} task{text} note{name}
power{action:lock|sleep|logout|reboot|shutdown} schedule{in:"10m"|at:"23:00",action:lock|sleep|shutdown|reboot|mute|pause}
focus_window{match} close_window{match} kill{name} audio_output{match} scene{name} say{text}
Example: "lock in 10 minutes" -> {"steps":[{"do":"schedule","in":"10m","action":"lock"}]}
A question -> {"steps":[{"do":"say","text":"answer"}]}
Only use scene names from: SCENES."""

DO_SCHEMA = {"type": "object", "properties": {"steps": {"type": "array", "items": {"type": "object"}}}, "required": ["steps"]}

NUM = {"one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "fifteen": 15,
       "twenty": 20, "thirty": 30, "forty": 40, "forty five": 45, "fifty": 50, "sixty": 60, "ninety": 90, "a": 1, "an": 1, "half an": 0.5}
TOG = {"wifi": "wifi", "wi-fi": "wifi", "wireless": "wifi", "internet": "wifi", "bluetooth": "bt", "bt": "bt", "dnd": "dnd",
       "do not disturb": "dnd", "notifications": "dnd", "night light": "night", "night mode": "night", "night color": "night",
       "blue light filter": "night", "caffeine": "caffeine", "keep awake": "caffeine"}
POWER = {"lock": "lock", "sleep": "sleep", "suspend": "sleep", "shut down": "shutdown", "shutdown": "shutdown", "power off": "shutdown",
         "turn off the computer": "shutdown", "restart": "reboot", "reboot": "reboot", "log out": "logout", "logout": "logout", "sign out": "logout"}
SITES = {"youtube": "https://www.youtube.com/results?search_query={}", "github": "https://github.com/search?q={}",
         "reddit": "https://www.reddit.com/search/?q={}", "google": "https://www.google.com/search?q={}",
         "amazon": "https://www.amazon.com/s?k={}", "maps": "https://www.google.com/maps/search/{}", "wikipedia": "https://en.wikipedia.org/w/index.php?search={}"}
FOLDERS = {"downloads": "~/Downloads", "documents": "~/Documents", "pictures": "~/Pictures", "music": "~/Music", "videos": "~/Videos",
           "desktop": "~/Desktop", "home": "~", "projects": "~/Projects", "trash": "trash:/"}
QUESTION = re.compile(r"^(what|who|why|how|when|where|which|is|are|can|does|do you|explain|tell me|define)\b", re.I)


def words_to_num(s):
    s = s.lower()
    for w, n in sorted(NUM.items(), key=lambda kv: -len(kv[0])):
        s = re.sub(rf"\b{w}\b(?=\s+(?:hours?|hrs?|minutes?|mins?|seconds?|secs?)\b)", str(n), s)
    return s


def dur(s):
    """'20 minutes' / 'half an hour' / '1h30' → '20m' style string (or '')."""
    secs = parse_dur(words_to_num(s))
    if not secs:
        return ""
    h, rem = divmod(secs, 3600)
    m, sec = divmod(rem, 60)
    return (f"{h}h" if h else "") + (f"{m}m" if m else "") + (f"{sec}s" if sec and not h else "")


DUR = r"(\d+(?:\.\d+)?\s*(?:h|hrs?|hours?|m|mins?|minutes?|s|secs?|seconds?)(?:\s*(?:and\s*)?\d+\s*(?:m|mins?|minutes?))?|(?:an?|one|two|three|five|ten|fifteen|twenty|thirty|forty|fifty|half an)\s+(?:hours?|minutes?|mins?|seconds?))"
TIME = r"(\d{1,2}(?::\d{2})?\s*(?:am|pm)?)"


def plan_clause(c, scenes):
    """One clause → step dict, or None when not understood."""
    c = c.strip().strip(".!").lower()
    c = re.sub(r"^(please|can you|could you|i want to|i want you to|kindly|also|then|and)\s+", "", c)
    c = re.sub(r"^(please|then)\s+", "", c)
    if not c:
        return {}
    # scheduled power ------------------------------------------------------
    pw = r"(lock(?: the)?(?: screen| computer| pc)?|sleep|suspend|shut ?down(?: the)?(?: computer| pc| laptop)?|power off|restart(?: the)?(?: computer| pc)?|reboot|mute(?: the)?(?: sound| audio)?|pause(?: the)?(?: music)?|stop(?: the)? music)"

    def pnorm(a):
        a = a.split()[0]
        return {"shut": "shutdown", "suspend": "sleep", "power": "shutdown", "restart": "reboot", "stop": "pause"}.get(a, a)
    m = re.fullmatch(pw + r"\s+(?:in|after)\s+" + DUR, c) or None
    if m:
        return {"do": "schedule", "action": pnorm(m.group(1)), "in": dur(m.group(2))}
    m = re.fullmatch(r"(?:in|after)\s+" + DUR + r"\s+" + pw, c)
    if m:
        return {"do": "schedule", "action": pnorm(m.group(2)), "in": dur(m.group(1))}
    m = re.fullmatch(pw + r"\s+at\s+" + TIME, c)
    if m:
        return {"do": "schedule", "action": pnorm(m.group(1)), "at": m.group(2)}
    # reminders / timers --------------------------------------------------
    m = re.fullmatch(r"remind me\s+(?:in|after)\s+" + DUR + r"\s+(?:to\s+|that\s+|about\s+)?(.+)", c) or \
        re.fullmatch(r"(?:in|after)\s+" + DUR + r"\s+remind me\s+(?:to\s+|that\s+|about\s+)?(.+)", c)
    if m:
        return {"do": "timer", "text": f"{dur(m.group(1))} {m.group(2).capitalize()}"}
    m = re.fullmatch(r"remind me\s+(?:to\s+|about\s+)?(.+?)\s+(?:in|after)\s+" + DUR, c)
    if m:
        return {"do": "timer", "text": f"{dur(m.group(2))} {m.group(1).capitalize()}"}
    m = re.fullmatch(r"remind me\s+(?:at\s+)?" + TIME + r"\s+(?:to\s+|about\s+)?(.+)", c) or \
        re.fullmatch(r"remind me\s+(?:to\s+|about\s+)?(.+?)\s+at\s+" + TIME, c)
    if m:
        a, b = m.groups()
        when, what = (a, b) if re.match(r"\d", a) else (b, a)
        return {"do": "timer", "text": f"{when} {what.capitalize()}"}
    m = re.fullmatch(r"(?:set |start )?(?:a )?(?:timer|countdown)(?: for)?\s+" + DUR + r"(?:\s+(?:for|to)\s+(.+))?", c) or \
        re.fullmatch(DUR + r"\s+timer(?:\s+(?:for|to)\s+(.+))?", c)
    if m:
        return {"do": "timer", "text": f"{dur(m.group(1))} ⏱ {(m.group(2) or 'Timer done').capitalize()}"}
    # volume / brightness -------------------------------------------------
    m = re.fullmatch(r"(?:set |turn |change |put )?(?:the )?(?:volume|sound|audio)(?: up| down)?\s*(?:to|at)?\s*(\d{1,3})\s*%?(?: percent)?", c) or \
        re.fullmatch(r"(?:set |turn )?(?:the )?(?:volume|sound) (?:to )?(\d{1,3})", c)
    if m:
        return {"do": "volume", "value": int(m.group(1))}
    m = re.fullmatch(r"(?:turn |crank )?(?:the )?(?:volume|sound|music) (up|down)|(louder|quieter|softer)", c)
    if m:
        return {"do": "volume_rel", "delta": 15 if (m.group(1) == "up" or m.group(2) == "louder") else -15}
    if re.fullmatch(r"(?:max(?:imum)?|full) (?:volume|sound)", c):
        return {"do": "volume", "value": 100}
    m = re.fullmatch(r"(?:set |turn |change |dim |put )?(?:the )?(?:screen |display )?(?:brightness|screen|display)?\s*(?:to|at)\s*(\d{1,3})\s*%?(?: percent)?", c) or \
        re.fullmatch(r"(?:brightness|dim(?: the)?(?: screen| display)?)\s*(?:to\s*)?(\d{1,3})\s*%?", c)
    if m and ("bright" in c or "screen" in c or "display" in c or "dim" in c):
        return {"do": "brightness", "value": int(m.group(1))}
    if re.fullmatch(r"dim(?: the)?(?: screen| display| it)?(?: a bit| down)?", c):
        return {"do": "brightness", "value": 30}
    if re.fullmatch(r"(?:brighten|max(?:imum)? brightness|full brightness)(?: the)?(?: screen| display)?(?: up)?", c):
        return {"do": "brightness", "value": 100}
    # mute -----------------------------------------------------------------
    if re.fullmatch(r"(?:mute|silence)(?: the)?(?: sound| audio| volume| speakers| computer| everything)?", c):
        return {"do": "mute", "on": True}
    if re.fullmatch(r"unmute(?: the)?(?: sound| audio| volume| speakers)?", c):
        return {"do": "mute", "on": False}
    # toggles ------------------------------------------------------------
    names = "|".join(sorted(map(re.escape, TOG), key=len, reverse=True))
    m = re.fullmatch(rf"(?:turn|switch|put|set)\s+(on|off)\s+(?:the\s+)?({names})", c) or \
        re.fullmatch(rf"(?:turn|switch|put|set)?\s*(?:the\s+)?({names})\s+(on|off)", c) or \
        re.fullmatch(rf"(enable|disable|activate|deactivate|start|stop)\s+(?:the\s+)?({names})", c)
    if m:
        a, b = m.groups()
        state, name = (a, b) if a in ("on", "off", "enable", "disable", "activate", "deactivate", "start", "stop") else (b, a)
        return {"do": "toggle", "name": TOG[name], "on": state in ("on", "enable", "activate", "start")}
    # media ----------------------------------------------------------------
    if re.fullmatch(r"(?:play|resume|start)(?: the)?(?: some)?(?: music| song| playback| media)?", c):
        return {"do": "media", "cmd": "Play"}
    if re.fullmatch(r"(?:pause|stop)(?: the)?(?: music| song| playback| media)?", c):
        return {"do": "media", "cmd": "Pause"}
    if re.fullmatch(r"(?:next|skip)(?: this)?(?: song| track)?|play(?: the)? next(?: song| track)?", c):
        return {"do": "media", "cmd": "Next"}
    if re.fullmatch(r"(?:previous|prev|last|go back)(?: song| track)?|play(?: the)? previous(?: song| track)?", c):
        return {"do": "media", "cmd": "Previous"}
    # scenes ----------------------------------------------------------------
    for sc in scenes:
        n = sc["name"].lower()
        if re.fullmatch(rf"(?:start |enable |activate |go into |switch to |turn on )?(?:the )?{re.escape(n)}(?: mode| scene)?", c):
            return {"do": "scene", "name": sc["name"]}
    # power now ---------------------------------------------------------------
    m = re.fullmatch(r"(lock|sleep|suspend|shut ?down|power off|restart|reboot|log ?out|sign out)(?: the)?(?: screen| computer| pc| laptop| system| now)?", c)
    if m:
        return {"do": "power", "action": POWER.get(m.group(1).replace("shutdown", "shut down").replace("logout", "log out"), "lock")}
    # audio output ------------------------------------------------------------
    m = re.fullmatch(r"(?:switch|change|set|move|send)\s+(?:the\s+)?(?:audio|sound|output|music)(?:\s+output)?\s+to\s+(?:the\s+|my\s+)?(.+)", c) or \
        re.fullmatch(r"(?:use|play (?:it |sound |audio )?(?:on|through))\s+(?:the\s+|my\s+)?(headphones|earbuds|speakers?|hdmi|tv|monitor|bluetooth)", c)
    if m:
        return {"do": "audio_output", "match": m.group(1).strip()}
    # search ------------------------------------------------------------------
    m = re.fullmatch(r"(?:search|look up|find)\s+(?:for\s+)?(.+?)\s+on\s+(\w+)", c)
    if m and m.group(2) in SITES:
        return {"do": "open_url", "url": SITES[m.group(2)].format(urllib.parse.quote_plus(m.group(1)))}
    m = re.fullmatch(r"play\s+(?:some\s+|me\s+)?(.+?)\s+on\s+youtube", c)
    if m:
        return {"do": "open_url", "url": SITES["youtube"].format(urllib.parse.quote_plus(m.group(1)))}
    m = re.fullmatch(r"(youtube|google|github|reddit|amazon|wikipedia)\s+(.+)", c)
    if m:
        return {"do": "open_url", "url": SITES[m.group(1)].format(urllib.parse.quote_plus(m.group(2)))}
    m = re.fullmatch(r"(?:search(?: the web| google)?|look up|google)\s+(?:for\s+)?(.+)", c)
    if m:
        return {"do": "web", "query": m.group(1)}
    # tasks / notes -------------------------------------------------------------
    m = re.fullmatch(r"(?:add|create|make|new)\s+(?:a\s+)?(?:task|todo|to-do)(?:\s+to)?\s*:?\s+(.+)", c)
    if m:
        return {"do": "task", "text": m.group(1)}
    m = re.fullmatch(r"(?:add|create|make|new|open)\s+(?:a\s+)?note(?:\s+(?:called|named|about))?\s*:?\s+(.+)", c)
    if m:
        return {"do": "note", "name": m.group(1).title()}
    # windows / processes --------------------------------------------------------
    m = re.fullmatch(r"(?:switch|go|jump)\s+to\s+(?:the\s+|my\s+)?(.+?)(?:\s+window)?", c)
    if m:
        return {"do": "focus_window", "match": m.group(1)}
    m = re.fullmatch(r"(?:force\s+)?(?:kill|end)\s+(?:the\s+)?(.+?)(?:\s+process(?:es)?)?", c)
    if m:
        return {"do": "kill", "name": m.group(1)}
    m = re.fullmatch(r"(?:close|quit|exit)\s+(?:the\s+|my\s+)?(.+?)(?:\s+window|\s+app)?", c)
    if m:
        return {"do": "close_window", "match": m.group(1)}
    # open things ------------------------------------------------------------------
    m = re.fullmatch(r"(?:open|launch|start|run|show)\s+(?:the\s+|my\s+|up\s+)?(.+?)(?:\s+folder|\s+app|\s+application)?", c)
    if m:
        x = m.group(1).strip()
        if re.match(r"(a|an|to|me|up|with|about|over|my|your|our|his|her|it|this|that|thinking|talking|working)\b", x) or len(x.split()) > 4:
            return None                                          # "start an agency", "open up to me" = conversation, not apps
        if x in FOLDERS:
            return {"do": "folder", "path": FOLDERS[x]}
        if x.startswith(("~", "/")):
            return {"do": "folder", "path": x}
        if re.fullmatch(r"(https?://)?[\w-]+(\.[\w-]+)+(/\S*)?", x):
            return {"do": "open_url", "url": x if x.startswith("http") else "https://" + x}
        return {"do": "open_app", "name": x}
    return None


def split_clauses(q):
    q = re.sub(r"\s+", " ", q.strip())
    parts = re.split(r"\s*(?:,|;|\band then\b|\bthen\b|\balso\b|\bafter that\b|\band\b)\s*", q, flags=re.I)
    return [p for p in parts if p and p.strip()]


def plan_local(q, scenes):
    """→ (steps, not_understood_clauses)"""
    steps, unknown = [], []
    for c in split_clauses(q):
        st = plan_clause(c, scenes)
        if st is None:
            unknown.append(c)
        elif st:
            steps.append(st)
    return steps, unknown



class LocalAI:
    def __init__(self, cfg):
        self.cfg = cfg
        self._job = 0
        self._warm_t = 0

    @property
    def url(self):
        return self.cfg.get("ollama_url", "http://localhost:11434").rstrip("/")

    @property
    def model(self):
        return self.cfg.get("ai_model", "qwen3.5:2b")

    @property
    def threads(self):
        """Leave one CPU core free so the desktop stays smooth while the model writes."""
        n = int(self.cfg.get("ai_threads") or 0)
        return n if n > 0 else max(1, (os.cpu_count() or 4) // 2 - 1)

    def _post(self, path, body, timeout=300):
        req = urllib.request.Request(self.url + path, json.dumps(body).encode(), {"Content-Type": "application/json"})
        return urllib.request.urlopen(req, timeout=timeout)

    @staticmethod
    def _why(e):
        """Plain-English reason a request to Ollama failed."""
        if isinstance(e, TimeoutError) or "timed out" in str(e):
            return "That took too long and I gave up waiting. Try again (it's quicker once I'm warmed up)."
        return f"Local AI isn't running ({e.__class__.__name__}). Start it: sudo systemctl enable --now ollama"

    def keep(self, model=None):
        """How long Ollama keeps a model loaded. The chat model stays all day so its memory of my instructions survives."""
        return self.cfg.get("ai_keep_alive") or ("30m" if (model or self.model) == self.model else "24h")

    def prefill(self, messages, tools, model=None):
        """Make Ollama read the long system prompt + tool list now, so the next real message only reads the new part.
        Ollama reuses the longest matching prefix of its last request, so this turns a ~5 min first reply into seconds."""
        body = {"model": model or self.model, "messages": messages, "tools": tools, "stream": False, "think": False,
                "keep_alive": self.keep(model),
                "options": {"num_ctx": 8192, "num_predict": 1, "num_thread": self.threads}}
        try:
            self._post("/api/chat", body, 1800).read()
            return True
        except Exception:
            return False

    def warm(self, model=None):
        """Load the model in the background so the first answer starts fast."""
        key = f"_warm_{model or self.model}"
        if time.time() - getattr(self, key, 0) < 240:
            return
        setattr(self, key, time.time())

        def go():
            try:
                self._post("/api/generate", {"model": model or self.model, "keep_alive": self.keep(model), "options": {"num_ctx": 8192, "num_thread": self.threads}}, 120).read()
            except Exception:
                pass
        threading.Thread(target=go, daemon=True).start()

    def chat(self, messages, on_text=None, fmt=None, max_tokens=700, temperature=0.2, model=None):
        """Stream a reply. Returns full text ('!  …' on failure). A newer call cancels an older one."""
        self._job += 1
        job = self._job
        setattr(self, f"_warm_{model or self.model}", time.time())
        body = {"model": model or self.model, "messages": messages, "stream": True, "think": False,
                "keep_alive": self.keep(model),
                "options": {"temperature": temperature, "num_ctx": 8192, "num_predict": max_tokens,
                            "num_thread": self.threads}}
        if fmt:
            body["format"] = fmt
        full, last = "", 0
        try:
            with self._post("/api/chat", body) as r:
                for line in r:
                    if job != self._job:
                        return full                             # superseded
                    try:
                        ev = json.loads(line)
                    except Exception:
                        continue
                    if ev.get("error"):
                        return "!  " + ev["error"]
                    full += (ev.get("message") or {}).get("content", "")
                    if on_text and time.time() - last > 0.25:
                        on_text(full); last = time.time()
                    if ev.get("done"):
                        break
        except urllib.error.HTTPError as e:
            try:
                msg = json.loads(e.read()).get("error", str(e))
            except Exception:
                msg = str(e)
            full = f"!  {msg}" + (f"\n\nInstall the model:  ollama pull {model or self.model}" if "not found" in msg else "")
        except Exception as e:
            full = "!  " + self._why(e)
        if on_text:
            on_text(full)
        return full

    def agent_chat(self, messages, tools, on_text=None, max_tokens=700, temperature=0.4, model=None):
        """One agent step: stream text, collect tool calls. Returns (text, tool_calls, error_or_None). Cancelled → error 'cancelled'."""
        self._job += 1
        job = self._job
        body = {"model": model or self.model, "messages": messages, "tools": tools, "stream": True, "think": False,
                "keep_alive": self.keep(model),
                "options": {"temperature": temperature, "num_ctx": 8192, "num_predict": max_tokens, "num_thread": self.threads}}
        full, calls, last = "", [], 0
        try:
            with self._post("/api/chat", body, 1800) as r:
                for line in r:
                    if job != self._job:
                        return full, [], "cancelled"
                    try:
                        ev = json.loads(line)
                    except Exception:
                        continue
                    if ev.get("error"):
                        return full, [], ev["error"]
                    m = ev.get("message") or {}
                    full += m.get("content", "")
                    calls += m.get("tool_calls") or []
                    if on_text and time.time() - last > 0.25:
                        on_text(full); last = time.time()
                    if ev.get("done"):
                        break
        except urllib.error.HTTPError as e:
            try:
                msg = json.loads(e.read()).get("error", str(e))
            except Exception:
                msg = str(e)
            return full, [], msg + (f"  (install it: ollama pull {model or self.model})" if "not found" in msg else "")
        except Exception as e:
            return full, [], self._why(e)
        if on_text:
            on_text(full)
        return full, calls, None

    def cancel(self):
        self._job += 1
