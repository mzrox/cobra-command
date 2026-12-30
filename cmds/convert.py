"""Launcher: `convert` opens the Convert page (backend convert.py, ctx `conv`). Units stay with the calculator: `5 km to mi`."""
import re

HELP = [("convert", "Turn files into another format: pictures, video, music, documents, archives", "convert")]


def prefix(x, t, low):
    if not re.match(r"^(conv|convert|converter|convert files?)$", low) or (getattr(x, "ctx", None) or {}).get("conv") is None:
        return None
    return [x.s._item("view", "Convert files", "Pictures, video, music, documents, PDFs, archives · all on this laptop", "document-export", {"type": "view", "arg": "convert"}, "Convert", 100, key="view:convert")]
