"""Launcher: the ME tab's document locker (backend docs.py, ctx `docs`).

`docs` / `doc <query>` → matching documents (Enter opens a temporary decrypted copy · Ctrl+Enter copies the file)
`cv` → open your CV · `portfolio` → portfolio documents · `passport`, `id card` / `cnic`, `degree` → quick finds · `me` → open the tab.
When the locker is behind the Brain PIN, nothing about the documents is shown — only a way to the tab.
"""
import re

HELP = [("doc <query>", "Find a document in your encrypted locker  ·  Enter opens  ·  Ctrl+Enter copies the file", "doc "),
        ("docs", "All locker documents (ME tab, Ctrl+8)", "docs"),
        ("cv", "Open your CV  ·  Ctrl+Enter copies it", "cv"),
        ("portfolio", "Your portfolio documents + projects", "portfolio"),
        ("passport · cnic · degree", "Quick finds in the locker", "passport"),
        ("me", "Open the ME tab (documents · CV · portfolio)", "me")]

# shortcut word → (category, title words that must match one of)
QUICK = {"passport": ("identity", ["passport"]), "id card": ("identity", ["id card", "cnic", "identity", "id "]),
         "cnic": ("identity", ["cnic", "id card", "nicop"]),
         "degree": ("education", ["degree", "bachelor", "master", "bs", "ms", "diploma"]), "degrees": ("education", [])}
GLYPH_ICON = {"pdf": "application-pdf", "image": "image-x-generic", "doc": "x-office-document", "sheet": "x-office-spreadsheet",
              "text": "text-x-generic", "file": "text-x-generic"}


def _docs(x):
    return x.ctx.get("docs") if getattr(x, "ctx", None) else None


def _view(I, title="Open the ME tab", sub="documents · CV · portfolio  ·  Ctrl+8", score=100):
    return I("view", title, sub, "contact-new", {"type": "view", "arg": "me"}, "Me", score, key="view:me")


def _row_item(I, r, score):
    exp = ""
    if r.get("expState") == "expired":
        exp = f"  ·  EXPIRED {r['expiryLabel']}"
    elif r.get("expState") == "soon":
        exp = f"  ·  expires in {r['days']} d"
    return I("file", r["title"], f"{r['catLabel']}  ·  {r['ext']} {r['size']}{exp}  ·  Enter opens · Ctrl+Enter copies the file",
             GLYPH_ICON.get(r["kind"], "text-x-generic"), {"type": "hook", "mod": "me", "op": "open", "id": r["id"]}, "Documents", score,
             key="doc:" + r["id"], ctrl={"label": "Copy file", "type": "hook", "mod": "me", "op": "copy", "id": r["id"]},
             alt={"label": "Save a copy as…", "type": "hook", "mod": "me", "op": "save", "id": r["id"]})


def prefix(x, t, low):
    low = low.strip()
    m = re.match(r"^(?:docs?|documents?|locker)(?:\s+(.*))?$", low)
    kind = q = None
    if low in ("me", "me tab", "my documents", "personal"):
        kind = "me"
    elif m:
        kind, q = "docs", (m.group(1) or "").strip()
    elif low in ("cv", "resume", "my cv"):
        kind = "cv"
    elif low in ("portfolio", "my portfolio"):
        kind = "portfolio"
    elif low in QUICK:
        kind, q = "quick", low
    if kind is None:
        return None
    d = _docs(x)
    if d is None:
        return None
    I = x.s._item
    if kind == "me":
        return [_view(I)]

    def build():
        if not d.ensure_loaded():
            return [_view(I, "Documents are locked", "open the ME tab and enter your Brain PIN", 100)]
        if kind == "cv":
            rows = [r for r in d.find("") if "cv" in r["tags"].split(", ")]
            if not rows:
                return [_view(I, "No CV set yet", "ME tab → CV → Set CV…", 100)]
            r = rows[0]
            return [I("file", f"Open CV: {r['title']}", f"{r['ext']} {r['size']}  ·  set {r['added']}  ·  Ctrl+Enter copies the file",
                      GLYPH_ICON.get(r["kind"], "text-x-generic"), {"type": "hook", "mod": "me", "op": "open", "id": r["id"]}, "CV", 100,
                      key="doc:cv", ctrl={"label": "Copy file", "type": "hook", "mod": "me", "op": "copy", "id": r["id"]},
                      alt={"label": "Save a copy as…", "type": "hook", "mod": "me", "op": "save", "id": r["id"]}),
                    _view(I, "CV tab", "replace · version history · about me", 50)]
        if kind == "portfolio":
            rows = [r for r in d.find("") if "portfolio" in r["tags"].split(", ")]
            out = [_row_item(I, r, 99 - i) for i, r in enumerate(rows[:10])]
            out.append(_view(I, "Portfolio tab", "projects · featured · portfolio documents", 50 if out else 100))
            return out
        if kind == "quick":
            cat, words = QUICK[q]
            rows = d.find("", cat)
            hits = [r for r in rows if any(w in (r["title"] + " " + r["filename"] + " ").lower() for w in words)] if words else rows
            rows = hits or rows
        else:
            rows = d.find(q)
        out = [_row_item(I, r, 99 - i * 0.1) for i, r in enumerate(rows[:30])]
        if not out:
            out.append(_view(I, f"No document matches “{q}”" if q else "Your locker is empty", "ME tab → + Add documents  ·  drag files in", 10))
        else:
            out.append(_view(I, "Open the locker", f"{len(rows)} match(es)  ·  ME tab", 1))
        return out
    return build                                            # loading the index decrypts: off the UI thread


def merge(x, t, low):
    """Normal search: locker documents by title / file name / tags / notes. Nothing while the Brain PIN gate is closed."""
    d = _docs(x)
    if len(low) < 3 or d is None:
        return []
    rows = d.find(low)
    if rows is None:
        if not d._is_locked():
            d.activate()                                       # load the index in its worker; the next keystroke has results
        return []
    I = x.s._item
    return [_row_item(I, r, (68 if r["title"].lower().startswith(low) else 60) - i * 0.1) for i, r in enumerate(rows[:6])]


def run(x, a, it):
    d = _docs(x)
    if d is None:
        return "wait"
    op = a.get("op")
    if op == "open":
        d.open(a["id"])
        return "hide"
    if op == "copy":
        d.copyFile(a["id"])
        return "keep"
    if op == "save":
        d.saveAs(a["id"])
        return "hide"
    return "wait"
