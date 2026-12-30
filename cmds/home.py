"""Home tab commands: briefing, phone (KDE Connect), edit the Home layout."""
import json, os, re

HELP = [
    ("brief", "Morning briefing (Enter reads it aloud)", "brief"),
    ("ring phone", "Find my phone: make it ring (KDE Connect)", "ring phone"),
    ("send to phone <path>", "Send a file to your phone", "send to phone "),
    ("sms <number> <text>", "Send an SMS through your phone", "sms "),
    ("edit home", "Rearrange, hide or add Home cards", "edit home"),
]

PHONE_ICON = "kdeconnect"


def _hook(op, **kw):
    return {"type": "hook", "mod": "home", "op": op, **kw}


def prefix(x, t, low):
    I = x.s._item
    ctx = getattr(x, "ctx", None) or {}
    brief, phone = ctx.get("brief"), ctx.get("phone")

    if low in ("brief", "briefing", "morning briefing", "my day", "daily briefing") and brief is not None:
        brief.refresh()
        d = json.loads(brief.data() or "{}")
        speak = brief.canSpeak()
        act = _hook("speak") if speak else {"type": "view", "arg": "home"}
        sub = "Enter reads it aloud" if speak else "open Home"
        lines = d.get("lines") or ["Gathering your briefing…"]
        out = []
        if speak:
            out.append(I("brief", "Read my briefing aloud", " · ".join(lines[:2]), "audio-speakers", act, "Briefing", 100, key="brief:speak"))
        for i, line in enumerate(lines):
            out.append(I("brief", line, sub, "weather-few-clouds" if i == 0 else "office-calendar", act, "Briefing", 99 - i, key=f"brief:{i}"))
        return out

    if low in ("edit home", "edit layout", "customize home", "customise home", "home layout", "edit home layout"):
        return [I("view", "Edit the Home layout", "drag cards · hide · add · reset", "configure", _hook("edit"), "Home", 100, key="home:edit")]

    if re.fullmatch(r"(ring|find)( my)? phone", low):
        return [I("phone", "Ring my phone", _phone_sub(phone), PHONE_ICON, _hook("ring"), "Phone", 100, key="phone:ring")]

    m = re.match(r"^send (?:to|2) phone\s*(.*)$", t, re.I)
    if m:
        path = os.path.expanduser(m.group(1).strip().strip("'\""))
        if not path:
            return [I("phone", "Pick a file to send to my phone…", _phone_sub(phone), PHONE_ICON, _hook("pick"), "Phone", 100, key="phone:pick")]
        ok = os.path.exists(path)
        return [I("phone", f"Send {os.path.basename(path.rstrip('/')) or path} to my phone" if ok else f"No such file: {path}",
                  _phone_sub(phone) if ok else "type a full path, e.g. send to phone ~/Downloads/file.pdf",
                  PHONE_ICON if ok else "dialog-warning", _hook("send", path=path) if ok else {"type": "noop"}, "Phone", 100, key="phone:send")]

    m = re.match(r"^sms\s+(\+?[\d\-()]+(?:\s[\d\-()]+)*)\s+(\S.*)$", t, re.I | re.S)    # number = leading digit groups
    if m:
        num = re.sub(r"[\s\-()]", "", m.group(1))
        text = m.group(2).strip()
        return [I("phone", f"SMS {num}: {text[:60]}", "Enter twice to send · " + _phone_sub(phone), PHONE_ICON,
                  _hook("sms", number=num, text=text), "Phone", 100, key="phone:sms", confirm=True)]
    if low in ("sms", "text phone") or (low.startswith("sms ") and not m):
        return [I("phone", "sms <number> <message>", "e.g.  sms +44 7700 900123 running 5 min late", PHONE_ICON,
                  {"type": "fill", "text": "sms "}, "Phone", 100, key="phone:smshelp")]

    if low in ("phone", "my phone", "kde connect", "kdeconnect") and phone is not None:
        phone.refreshAsync()
        return [I("phone", "Ring my phone", _phone_sub(phone), PHONE_ICON, _hook("ring"), "Phone", 100, key="phone:ring"),
                I("phone", "Send clipboard to my phone", "text or link", PHONE_ICON, _hook("clip"), "Phone", 99, key="phone:clip"),
                I("phone", "Send a file to my phone…", "file picker", PHONE_ICON, _hook("pick"), "Phone", 98, key="phone:pick"),
                I("phone", "Pair / open KDE Connect", "pair a new phone", PHONE_ICON, _hook("settings"), "Phone", 97, key="phone:settings")]
    return None


def _phone_sub(phone):
    if phone is None:
        return "phone link unavailable"
    st = json.loads(phone.state())
    if st.get("checked") and not st.get("installed"):
        return "KDE Connect isn't installed · sudo pacman -S kdeconnect"
    devs = [d for d in st.get("devices", []) if d.get("paired")]
    if not devs:
        return "no paired phone yet · pair it in KDE Connect"
    d = next((d for d in devs if d.get("reachable")), devs[0])
    return d["name"] + ("" if d.get("reachable") else " · offline") + (f" · {d['battery']}%" if d.get("battery", -1) >= 0 else "")


def run(x, a, it):
    ctx = getattr(x, "ctx", None) or {}
    brief, phone = ctx.get("brief"), ctx.get("phone")
    op = a.get("op")
    if op == "speak" and brief is not None:
        brief.speak()
        return "wait"
    if op == "edit" and brief is not None:
        x.s.viewRequest.emit("home")
        brief.requestEdit()
        return "clear"
    if phone is None:
        x.s.toast.emit("phone link unavailable")
        return "wait"
    if op == "ring":
        phone.ring()
    elif op == "pick":
        phone.pickAndSend()
        return "hide"
    elif op == "send":
        phone.sendFile(a.get("path", ""))
    elif op == "clip":
        phone.sendClipboard()
    elif op == "sms":
        if phone.sendSms(a.get("number", ""), a.get("text", "")):
            return "clear"
    elif op == "settings":
        phone.openSettings()
        return "hide"
    return "wait"
