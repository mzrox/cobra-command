"""Voice commands: `say <text>` speaks it, `dictate` starts push-to-talk, `shh` stops her talking, `voice` shows status."""
import re

HELP = [
    ("say <text>", "speak text aloud with the local voice (Kokoro · natural)", "say "),
    ("dictate", "push-to-talk dictation (local Whisper) · or press Meta+H anywhere, again to stop", "dictate"),
    ("Meta+H", "dictate into any app: speak, press again → text is typed / copied", "dictate"),
    ("voice", "voice status · autospeak replies on/off · stop speaking", "voice"),
]


def _v(x):
    return x.ctx.get("voice")


def prefix(x, t, low):
    v = _v(x)
    if v is None:
        return None
    I = x.s._item
    m = re.match(r"^say\s+(.+)$", t, re.I | re.S)
    if m:
        txt = m.group(1).strip()
        return [I("voice", f"Say: {txt[:80]}", "speak it aloud · local voice", "audio-speakers",
                  {"type": "hook", "mod": "voice", "do": "say", "text": txt}, "Voice", 100, key="voice:say")]
    if low in ("dictate", "dictation", "listen", "push to talk", "ptt", "voice type"):
        busy = v.state == "listening"
        return [I("voice", "Stop & type it" if busy else "Dictate", f"speak, then press Enter again (or {v.hotkey}) · text is typed / copied",
                  "audio-input-microphone", {"type": "hook", "mod": "voice", "do": "toggle"}, "Voice", 100, key="voice:dictate")]
    if low in ("shh", "shut up", "stop talking", "stop speaking", "quiet", "silence"):
        return [I("voice", "Stop speaking", "", "audio-volume-muted", {"type": "hook", "mod": "voice", "do": "shutup"}, "Voice", 100, key="voice:shh")]
    if low in ("voice", "voices", "tts", "speech", "autospeak", "voice settings"):
        out = []
        if not v.installed:
            out.append(I("voice", "Voice isn't installed", v.installHint, "dialog-warning",
                         {"type": "hook", "mod": "voice", "do": "copyhint"}, "Voice", 100, key="voice:install"))
        out += [
            I("voice", "Dictate", f"{v.hotkey} anywhere · {v.latency or 'local Whisper base.en'}", "audio-input-microphone",
              {"type": "hook", "mod": "voice", "do": "toggle"}, "Voice", 99, key="voice:dictate"),
            I("voice", ("Turn off" if v.autospeak else "Turn on") + " spoken replies", "read every AI reply aloud (autospeak)",
              "audio-speakers", {"type": "hook", "mod": "voice", "do": "autospeak"}, "Voice", 98, key="voice:auto"),
            I("voice", "Stop speaking", "or: shh", "audio-volume-muted", {"type": "hook", "mod": "voice", "do": "shutup"}, "Voice", 97, key="voice:shh"),
        ]
        return out
    return None


def run(x, a, it):
    v = _v(x)
    do = a.get("do")
    if do == "say":
        v.speak(a.get("text", ""), "say")
        x.s.toast.emit("🔊  speaking…  (shh to stop)")
        return "wait"
    if do == "toggle":
        listening = v.state == "listening"
        v.toggle("type")
        return "wait" if listening else "hide"                # hide so the text lands in the app you came from
    if do == "shutup":
        v.stopSpeaking()
        return "wait"
    if do == "autospeak":
        v.setAutospeak(not v.autospeak)
        x.s.toast.emit("🔊  spoken replies " + ("on" if v.autospeak else "off"))
        return "wait"
    if do == "copyhint":
        x.sys.copy(v.installHint)
        x.s.toast.emit("⧉  install command copied")
        return "wait"
    return "wait"
