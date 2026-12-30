"""COBRA: small PDFs made on this laptop (invoices from Payments, hand-over sheets from client jobs).

render(html, images) → PDF bytes. Qt's own text engine + QPdfWriter: no new packages, nothing leaves the laptop.
deliver(owner, name, data, toast) puts the PDF in a private temp folder ($XDG_RUNTIME_DIR/cobra-out, 0700, files 0600),
opens it in the PDF viewer and puts it on the clipboard as a file (paste it into an email or a chat). The temp copy is
removed after an hour and when COBRA quits; the PDF can be made again at any time with the same content and number.
Both functions run on the UI thread.
"""
import glob, html, os, secrets, shutil, subprocess

from PySide6.QtCore import QBuffer, QByteArray, QCoreApplication, QIODevice, QMarginsF, QMimeData, QRectF, QSizeF, QTimer, QUrl
from PySide6.QtGui import QFont, QGuiApplication, QImage, QPageLayout, QPageSize, QPainter, QPdfWriter, QTextDocument

OUT = os.environ.get("HUD_PDF_OUT_DIR") or os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/cobra-{os.getuid()}", "cobra-out")
TTL = 3600
DRY = bool(os.environ.get("HUD_DOCS_DRY"))          # tests: never launch the viewer
FONT = "Inter"
INK, INK2, INK3, LINE, ACCENT = "#16181d", "#4a4f5a", "#8a909c", "#e3e5ea", "#3d5afe"
_hooked = False


def esc(s):
    """Plain text → safe HTML, line breaks kept."""
    return html.escape(str(s or "")).replace("\n", "<br>")


def render(body, images=None, title=""):
    """HTML → PDF bytes (A4, 18 mm margins). images: {name: bytes} referenced as <img src="img:name">."""
    doc = QTextDocument()
    f = QFont(FONT)
    f.setPointSizeF(9.5)
    doc.setDefaultFont(f)
    doc.setDocumentMargin(0)
    doc.setDefaultStyleSheet(f"body {{ color: {INK}; }} td {{ vertical-align: top; }} .mut {{ color: {INK3}; }} .sub {{ color: {INK2}; }}")
    for name, data in (images or {}).items():
        img = QImage.fromData(data)
        if not img.isNull():
            if img.width() > 1600:
                img = img.scaledToWidth(1600)
            doc.addResource(QTextDocument.ImageResource, QUrl(f"img:{name}"), img)
    doc.setHtml(f"<html><body>{body}</body></html>")
    buf = QBuffer()
    buf.open(QIODevice.WriteOnly)
    w = QPdfWriter(buf)
    w.setTitle(title or "COBRA")
    w.setCreator("COBRA Command")
    w.setPageLayout(QPageLayout(QPageSize(QPageSize.A4), QPageLayout.Portrait, QMarginsF(18, 18, 18, 18), QPageLayout.Millimeter))
    w.setResolution(96)
    r = w.pageLayout().paintRectPixels(96)
    pw, ph = r.width(), r.height()
    doc.setPageSize(QSizeF(pw, ph))                        # lays out in pages (no line is cut in half); no page numbers
    pa = QPainter(w)
    for i in range(doc.pageCount()):
        if i:
            w.newPage()
        pa.save()
        pa.translate(0, -i * ph)
        doc.drawContents(pa, QRectF(0, i * ph, pw, ph))
        pa.restore()
    pa.end()
    del w
    buf.close()
    return bytes(buf.data())


def safe(name):
    n = "".join(c if c.isalnum() or c in " .,_-()&" else " " for c in name).strip()
    return (" ".join(n.split()) or "document")[:120] + ("" if n.lower().endswith(".pdf") else ".pdf")


def _drop(sub):
    if os.path.realpath(sub).startswith(os.path.realpath(OUT) + os.sep):
        shutil.rmtree(sub, ignore_errors=True)


def _wipe_all():
    for sub in glob.glob(os.path.join(glob.escape(OUT), "*")):
        _drop(sub)


def deliver(owner, name, data, toast=None, what="PDF"):
    """UI thread: temp file → viewer + clipboard (as a file). Returns the path."""
    global _hooked
    if not _hooked:
        app = QCoreApplication.instance()
        if app is not None:
            app.aboutToQuit.connect(_wipe_all)
        _hooked = True
        _wipe_all()                                       # leftovers from a crash
    os.makedirs(OUT, mode=0o700, exist_ok=True)
    os.chmod(OUT, 0o700)
    sub = os.path.join(OUT, secrets.token_hex(8))
    os.mkdir(sub, 0o700)
    p = os.path.join(sub, safe(name))
    fd = os.open(p, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "wb") as f:
        f.write(data)
    md = QMimeData()
    url = QUrl.fromLocalFile(p)
    md.setUrls([url])
    md.setData("x-special/gnome-copied-files", QByteArray(b"copy\n" + url.toEncoded().data()))
    QGuiApplication.clipboard().setMimeData(md)
    QTimer.singleShot(TTL * 1000, owner, lambda: _drop(sub))
    if not DRY:
        subprocess.Popen(["xdg-open", p], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
    if toast is not None:
        toast.emit(f"{what} opened · also copied, paste it into an email or chat")
    return p
