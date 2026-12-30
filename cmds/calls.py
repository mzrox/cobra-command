"""Launcher: call notes (backend calls.py, ctx `calls`). `call` → start / stop recording, open the notes."""

HELP = [("call", "Record a meeting or call → transcript, summary and to-dos (local)", "call")]


def prefix(x, t, low):
    if low not in ("call", "calls", "record call", "call notes", "meeting", "record meeting", "stop call"):
        return None
    c = (getattr(x, "ctx", None) or {}).get("calls")
    if c is None:
        return None
    I, st = x.s._item, c.state
    out = []
    if st == "recording":
        out.append(I("call", "Stop and make the notes", "transcript · summary · to-dos, on this laptop", "media-playback-stop",
                     {"type": "hook", "mod": "calls", "op": "stop"}, "Call notes", 100, key="call:stop"))
        out.append(I("call", "Throw this recording away", "nothing is kept", "edit-delete", {"type": "hook", "mod": "calls", "op": "cancel"},
                     "Call notes", 50, key="call:cancel", confirm=True))
    elif st == "idle":
        out.append(I("call", "Start recording a call", "your mic = Me, what the laptop plays = Them  ·  tell the others", "media-record",
                     {"type": "hook", "mod": "calls", "op": "start"}, "Call notes", 100, key="call:start"))
    else:
        out.append(I("info", "Making the notes…", "they open in Planner › Calls when ready", "view-refresh", {"type": "noop"}, "Call notes", 100))
    out.append(I("view", "Open call notes", "Planner › Calls", "phone", {"type": "hook", "mod": "calls", "op": "open"}, "Call notes", 10, key="call:open"))
    return out


def run(x, a, it):
    c = x.ctx.get("calls")
    op = a.get("op")
    if op == "start":
        c.start()
        return "hide"
    if op == "stop":
        c.stop()
        return "hide"
    if op == "cancel":
        c.cancel()
        return "hide"
    if op == "open":
        x.s.viewRequest.emit("calls:open")
        return "clear"
    return "wait"
