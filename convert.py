"""Convert: any file format to any other that makes sense, on this laptop. (context property `conv`, sidebar → Convert)

Engines   images ImageMagick + rsvg · video/audio/subtitles ffmpeg · documents/sheets/slides LibreOffice (its own profile, so your open windows are left
          alone) · PDF poppler + ghostscript · archives bsdtar (streamed, nothing is unpacked to disk) · data and e-books plain Python.
Safety    the original is only ever read. Output is written to a hidden folder next to where it will go and renamed when complete, under a free name,
          so nothing is overwritten and a cancelled job leaves nothing behind. Tools see a plain link (in.jpg), never an odd file name.
Load      nothing runs until you press Convert; then one big job at a time (two for images), at low priority. No network.
add a format: FORMATS (what it is) + TARGETS (what its kind can become) + a branch in Job.run if no engine knows it yet.
"""
import base64, csv, html as H, io, json, os, re, shutil, signal, subprocess, threading, time, urllib.parse, uuid, zipfile

from PySide6.QtCore import QCoreApplication, QObject, QTimer, Signal, Slot

from system import HOME, sh, spawn

CONF_DIR = os.environ.get("HUD_CONF_DIR") or f"{HOME}/.config/hud-command"
CONF = f"{CONF_DIR}/convert.json"
WORK = os.environ.get("HUD_CONV_WORK") or f"{HOME}/.cache/hud-command/convert"
DRY = bool(os.environ.get("HUD_DOCS_DRY"))
MAX_FILES = 500

IMAGE = "jpg png webp avif heic jxl gif bmp tiff ico pdf svg psd tga jp2 qoi eps"
RAW = "cr2 cr3 nef arw dng raf orf rw2 pef srw"
VIDEO = "mp4 mkv mov webm avi wmv flv mpg m4v 3gp ogv ts mts m2ts vob asf f4v"
AUDIO = "mp3 m4a wav flac ogg opus aac aiff wma ac3 amr mka caf ape wv"
DOC = "docx doc odt rtf txt md html epub"
SHEET = "xlsx xls ods csv tsv json jsonl toml"
SLIDE = "pptx ppt odp"
ARCHIVE = "zip 7z tar.gz tar.xz tar.zst tar.bz2 tar rar iso cpio"
SUBS = "srt vtt ass"
FONT = "ttf otf woff woff2"
KIND = {e: k for k, l in (("image", IMAGE + " " + RAW + " xcf apng"), ("video", VIDEO), ("audio", AUDIO), ("doc", DOC), ("sheet", SHEET), ("slide", SLIDE), ("archive", ARCHIVE), ("subs", SUBS),
                          ("font", FONT)) for e in l.split()}
KIND["pdf"] = "pdf"
ALIAS = {"jpeg": "jpg", "jpe": "jpg", "jfif": "jpg", "tif": "tiff", "heif": "heic", "hif": "heic", "svgz": "svg", "mpeg": "mpg", "mpe": "mpg", "divx": "avi", "oga": "ogg", "aif": "aiff", "m4b": "m4a",
         "htm": "html", "xhtml": "html", "markdown": "md", "text": "txt", "log": "txt", "dotx": "docx", "docm": "docx", "xlsm": "xlsx", "ndjson": "jsonl", "ppsx": "pptx", "pps": "ppt", "tgz": "tar.gz",
         "txz": "tar.xz", "tbz2": "tar.bz2", "tzst": "tar.zst", "j2k": "jp2", "ssa": "ass"}
OUT_IMG = ["jpg", "png", "webp", "avif", "heic", "jxl", "gif", "bmp", "tiff", "ico"]
OUT_IMG2 = ["pdf", "psd", "tga", "jp2", "qoi", "eps"]
OUT_VID = ["mp4", "webm", "mkv", "mov", "avi", "wmv", "flv", "mpg", "3gp", "ogv", "ts"]
OUT_AUD = ["mp3", "m4a", "wav", "flac", "ogg", "opus", "aac", "aiff", "wma", "ac3"]
# kind → [(heading, formats)], most wanted first
TARGETS = {
    "image": [("Image", OUT_IMG), ("Other", OUT_IMG2)],
    "video": [("Video", OUT_VID), ("Moving picture", ["gif", "webp"]), ("Sound only", OUT_AUD), ("One picture", ["jpg", "png"])],
    "audio": [("Audio", OUT_AUD)],
    "doc": [("Document", ["pdf", "docx", "odt", "doc", "rtf", "txt", "md", "html", "epub"]), ("Picture of each page", ["png", "jpg", "webp"])],
    "sheet": [("Spreadsheet", ["xlsx", "csv", "ods", "xls", "tsv"]), ("Data", ["json", "jsonl"]), ("Document", ["pdf", "html"])],
    "slide": [("Slides", ["pdf", "pptx", "odp", "ppt"]), ("Picture of each slide", ["png", "jpg", "webp"])],
    "pdf": [("Picture of each page", ["jpg", "png", "webp", "tiff"]), ("Document", ["docx", "odt", "txt", "html", "md", "epub"]), ("Drawing", ["svg"])],
    "archive": [("Archive", ["zip", "7z", "tar.gz", "tar.xz", "tar.zst", "tar"])],
    "subs": [("Subtitles", ["srt", "vtt", "ass"]), ("Text", ["txt"])],
    "font": [("Font", ["ttf", "otf", "woff2", "woff"])],
}
AGAIN = {"jpg", "png", "webp", "avif", "mp4", "webm", "mkv", "mp3", "m4a", "pdf", "opus"}      # same format again = a smaller copy
FIRST = {"image": ["webp", "jpg"], "video": ["mp4", "webm"], "audio": ["mp3", "m4a"], "doc": ["pdf", "docx"], "sheet": ["xlsx", "csv"], "slide": ["pdf", "pptx"], "pdf": ["jpg"], "archive": ["zip", "tar.gz"],
         "subs": ["srt", "vtt"], "font": ["woff2", "ttf"]}
NAMES = {"image": "image", "video": "video", "audio": "audio", "doc": "document", "sheet": "spreadsheet", "slide": "slides", "pdf": "PDF", "archive": "archive", "subs": "subtitles", "font": "font"}


class Fail(Exception):
    """A reason the person can read."""


class Cancelled(Exception):
    pass


def ext_of(path):
    n = os.path.basename(path).lower()
    for e in ("tar.gz", "tar.xz", "tar.zst", "tar.bz2"):
        if n.endswith("." + e):
            return e
    e = n.rpartition(".")[2] if "." in n.strip(".") else ""
    return ALIAS.get(e, e)


_MIME = {"jpeg": "jpg", "svg+xml": "svg", "x-matroska": "mkv", "quicktime": "mov", "mpeg": "mp3", "x-wav": "wav", "plain": "txt", "x-msvideo": "avi", "x-7z-compressed": "7z", "vnd.rar": "rar", "gzip": "tar.gz"}


def sniff(path):
    """Extension from the contents, for files whose name doesn't say."""
    m = sh("file", "-b", "--mime-type", "--", path)
    top, _, sub = m.partition("/")
    e = _MIME.get(sub, sub)
    return e if e in KIND else "txt" if top == "text" else ""


def groups_for(kind, ext):
    """What this file can become → [(heading, [formats])]."""
    out = [(h, [f for f in fs if f != ext]) for h, fs in TARGETS.get(kind, [])]
    if kind == "image" and ext == "svg":
        out = [("Image", OUT_IMG), ("Other", OUT_IMG2)]
    if kind == "image" and ext in ("gif", "webp", "apng"):
        out.append(("Video, if it moves", ["mp4", "webm"]))
    if kind == "font" and not fonts_ok():
        return []
    if ext in AGAIN:
        out.append(("Same format, smaller", [ext]))
    return [(h, fs) for h, fs in out if fs]


_fonts = None


def fonts_ok():
    global _fonts
    if _fonts is None:
        import importlib.util as u
        _fonts = bool(u.find_spec("fontTools") and u.find_spec("brotli"))
    return _fonts


def human(n):
    for u in ("B", "KB", "MB", "GB"):
        if n < 1000 or u == "GB":
            return f"{n:.0f} {u}" if u in ("B", "KB") or n >= 100 else f"{n:.1f} {u}"
        n /= 1000


def size_of(p):
    return sum(os.path.getsize(os.path.join(d, f)) for d, _, fs in os.walk(p) for f in fs) if os.path.isdir(p) else os.path.getsize(p)


def free_name(folder, stem, ext):
    """Never on top of something: photo.webp, photo (2).webp …"""
    dot = "." + ext if ext else ""
    n, p = 1, os.path.join(folder, stem + dot)
    while os.path.lexists(p):
        n += 1
        p = os.path.join(folder, f"{stem} ({n}){dot}")
    return p


# quality: small · normal · best
Q_IMG = {"jpg": (68, 85, 95), "webp": (62, 82, 93), "avif": (45, 60, 80), "heic": (42, 58, 80), "jxl": (65, 85, 95), "jp2": (35, 50, 80), "pdf": (70, 88, 95)}
CRF = {"x264": (28, 23, 18), "vp9": (38, 32, 24)}
ABR = {"mp3": ("128k", "192k", "320k"), "m4a": ("112k", "160k", "256k"), "aac": ("112k", "160k", "256k"), "ogg": ("96k", "160k", "256k"), "opus": ("64k", "112k", "192k"), "wma": ("96k", "160k", "192k"), "ac3": ("192k", "256k", "448k")}
ACODEC = {"mp3": ["libmp3lame"], "m4a": ["aac"], "aac": ["aac"], "wav": ["pcm_s16le"], "flac": ["flac"], "ogg": ["libvorbis"], "opus": ["libopus"], "aiff": ["pcm_s16be"], "wma": ["wmav2"], "ac3": ["ac3"]}
# containers that can take the streams as they are (then converting is only repacking: seconds, no quality lost)
COPY = {"mp4": ({"h264", "hevc", "av1"}, {"aac", "mp3", "ac3"}), "mov": ({"h264", "hevc"}, {"aac", "mp3", "ac3", "pcm_s16le"}), "webm": ({"vp8", "vp9", "av1"}, {"opus", "vorbis"}),
        "ts": ({"h264", "hevc", "mpeg2video"}, {"aac", "mp3", "ac3"}), "mkv": (None, None), "flv": ({"h264"}, {"aac", "mp3"}), "3gp": ({"h264"}, {"aac"})}
LO_OUT = {"docx": "docx:MS Word 2007 XML", "doc": "doc:MS Word 97", "odt": "odt:writer8", "rtf": "rtf:Rich Text Format", "txt": "txt:Text (encoded):UTF8", "md": "md:Markdown",
          "html": "html:HTML (StarWriter):EmbedImages", "pdf": "pdf",
          "xlsx": "xlsx:Calc MS Excel 2007 XML", "xls": "xls:MS Excel 97", "ods": "ods:calc8", "pptx": "pptx:Impress MS PowerPoint 2007 XML", "ppt": "ppt:MS PowerPoint 97", "odp": "odp:impress8"}
_lo = threading.Lock()


class Job:
    """One file → one result. run() returns the finished path; raises Fail / Cancelled."""

    def __init__(self, src, ext, to, dest, opt, progress=None):
        self.src, self.ext, self.to, self.dest, self.opt = src, ext, to, dest, opt
        self._report, self._top = progress or (lambda p: None), 0
        self.kind = KIND.get(ext, "")
        self.q = {"small": 0, "normal": 1, "best": 2}.get(opt.get("quality"), 1)
        self.max = int(opt.get("max") or 0)
        self.proc, self.stop = None, False
        self.id = uuid.uuid4().hex[:10]

    def progress(self, p):                                                    # never backwards
        if p > self._top:
            self._top = p
            self._report(p)

    def cancel(self):
        self.stop = True
        p = self.proc
        if p and p.poll() is None:
            try:
                os.killpg(p.pid, signal.SIGKILL)                          # the half-made file is thrown away anyway; asked nicely, encoders finish first
            except OSError:
                pass

    # ── running tools ────────────────────────────────────────────────────
    def call(self, *cmd, timeout=1800, line=None, ok=(0,), env=None):
        if self.stop:
            raise Cancelled
        self.proc = p = subprocess.Popen(["nice", "-n", "12", *cmd], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace",
                                         start_new_session=True, cwd=self.work, env={**os.environ, "LC_ALL": "C.UTF-8", **(env or {})})
        if self.stop:
            self.cancel()
        kill = threading.Timer(timeout, lambda: os.killpg(p.pid, signal.SIGKILL) if p.poll() is None else None) if timeout else None
        if kill:
            kill.daemon = True
            kill.start()
        tail = []
        for ln in p.stdout:
            if line and line(ln):
                continue
            if ln.strip():
                tail = (tail + [ln.strip()])[-12:]
        p.wait()
        if kill:
            kill.cancel()
        if self.stop:
            raise Cancelled
        if p.returncode not in ok:
            raise Fail(self.why(tail))
        return tail

    @staticmethod
    def why(tail):
        s = "\n".join(tail)
        for pat, msg in ((r"No space left", "The disk is full"), (r"(?i)passphrase|password|encrypted", "It is protected with a password"), (r"(?i)permission denied", "This folder can't be written to"),
                         (r"(?i)invalid data found|no decode delegate|not a (jpeg|png)|improper image|corrupt|moov atom|could not be loaded|unrecognized archive|damaged|insufficient image data|xref table|syntax error",
                          "The file is damaged, or isn't what its name says"),
                         (r"(?i)does not contain any stream|matches no streams", "There is no sound in this file"), (r"(?i)exceeds limit|cache resources", "The picture is too large")):
            if re.search(pat, s):
                return msg
        return (re.sub(r"/\S*/", "", tail[-1])[:140] if tail else "") or "It didn't work"

    def out(self, ext=None, stem="out"):
        return os.path.join(self.tmp, f"{stem}.{ext or self.to}")

    def run(self):
        if not os.path.isfile(self.src):
            raise Fail("The file isn't there any more")
        self.work = os.path.join(WORK, self.id)
        self.tmp = os.path.join(self.dest, f".cobra-{self.id}")
        os.makedirs(self.work, mode=0o700)
        try:
            with open(os.path.join(self.work, "tmp"), "w") as f:              # so a crash can be cleaned up later
                f.write(self.tmp)
            try:
                os.mkdir(self.tmp, 0o700)
            except OSError:
                raise Fail("This folder can't be written to")
            self.inp = os.path.join(self.work, "in." + self.ext)
            os.symlink(os.path.abspath(self.src), self.inp)
            res = getattr(self, "from_" + self.kind)()
            res = [p for p in (res if isinstance(res, list) else [res]) if os.path.exists(p) and os.path.getsize(p)]
            if not res:
                raise Fail("It didn't work, nothing came out")
            if self.stop:
                raise Cancelled
            if self.to == self.ext and os.path.getsize(res[0]) >= os.path.getsize(self.src) * .98:
                raise Fail("It is already as small as it gets")
            stem = os.path.basename(self.src)
            stem = stem[:-len(self.ext) - 1] if stem.lower().endswith("." + self.ext) else os.path.splitext(stem)[0] or stem
            um = os.umask(0)
            os.umask(um)
            for p in res:
                os.chmod(p, 0o666 & ~um)
            if len(res) == 1:
                final = free_name(self.dest, stem + (" (smaller)" if self.to == self.ext else ""), self.to)
                os.rename(res[0], final)
            else:                                                             # many pages / sheets → a folder
                final = free_name(self.dest, f"{stem} {self.to}", "")
                d = os.path.join(self.tmp, "all")
                os.mkdir(d, 0o777 & ~um)
                for p in res:
                    os.rename(p, os.path.join(d, re.sub(r"^out(?=[ -])", lambda m: stem, os.path.basename(p))))
                os.rename(d, final)
            return final
        except FileNotFoundError as e:
            raise Fail(f"A tool is missing: {os.path.basename(str(e.filename or ''))}")
        except OSError as e:
            raise Fail("The disk is full" if e.errno == 28 else e.strerror or "It didn't work")
        finally:
            shutil.rmtree(self.tmp, ignore_errors=True)
            shutil.rmtree(self.work, ignore_errors=True)

    # ── images ───────────────────────────────────────────────────────────
    def magick(self, src, dst, ext, many=False):
        a = ["magick", "-limit", "thread", "4", src if many else src + "[0]", "-auto-orient"]
        if many and self.to in ("gif", "webp"):
            a += ["-coalesce"]
        if self.max and ext != "ico":
            a += ["-resize", f"{self.max}x{self.max}>"]
        if ext in ("jpg", "bmp", "eps", "pdf", "jp2"):
            a += ["-background", "white", "-alpha", "remove", "-alpha", "off"]
        if ext == "ico":
            a += ["-resize", "256x256>", "-background", "none", "-gravity", "center", "-extent", "%[fx:max(w,h)]x%[fx:max(w,h)]", "-define", "icon:auto-resize=256,128,64,48,32,16"]
        if ext in Q_IMG:
            a += ["-quality", str(Q_IMG[ext][self.q])]
        if ext == "jpg":
            a += ["-interlace", "JPEG", *(["-sampling-factor", "4:2:0"] if self.q < 2 else [])]
        if ext == "png" and self.q == 0:
            a += ["-colors", "256", "-define", "png:compression-level=9"]
        if ext == "tiff":
            a += ["-compress", "LZW"]
        if ext == "gif" and many:
            a += ["-layers", "optimize"]
        if ext == "webp" and self.q == 2 and self.ext in ("png", "bmp", "gif", "tiff", "qoi", "tga"):
            a += ["-define", "webp:lossless=true"]
        self.call(*a, f"{'png' if ext == 'apng' else ext}:{dst}" if ext != "ico" else f"ico:{dst}")
        return dst

    def svg_png(self):
        """A drawing has no pixels of its own: draw it big enough (or at the size asked for)."""
        p = os.path.join(self.work, "draw.png")
        n = str(self.max or 2048)
        self.call("rsvg-convert", "-a", "-w", n, "-h", n, "-o", p, self.inp)
        return p

    def moves(self):
        try:
            from PIL import Image
            with Image.open(self.src) as im:
                return getattr(im, "n_frames", 1) > 1
        except Exception:
            return False

    def from_image(self):
        src = self.inp
        if self.ext == "svg":
            if self.to in ("pdf", "eps"):
                self.call("rsvg-convert", "-f", self.to, "-o", self.out(), src)
                return self.out()
            src = self.svg_png()
        if self.to in ("mp4", "webm"):
            if not self.moves():
                raise Fail("This picture doesn't move, so there is no video in it")
            if self.ext != "gif":
                g = os.path.join(self.work, "anim.gif")
                self.call("magick", src, "-coalesce", g)
                src = g
            return self.video(src, self.to, sound=False)
        many = (self.to in ("gif", "webp") and self.ext in ("gif", "webp", "apng") and self.moves()) or (self.to == "pdf" and self.ext == "tiff")
        if self.ext == "apng" and many:
            src = "apng:" + src
        return self.magick(src, self.out(), self.to, many)

    # ── video and audio ──────────────────────────────────────────────────
    def probe(self, src):
        r = subprocess.run(["ffprobe", "-v", "error", "-protocol_whitelist", "file", "-show_entries", "format=duration:stream=codec_type,codec_name,width,height,pix_fmt:stream_disposition=attached_pic", "-of", "json",
                            "file:" + src], capture_output=True, text=True, timeout=60)
        try:
            d = json.loads(r.stdout)
        except ValueError:
            d = {}
        st = d.get("streams", [])
        if not st:
            raise Fail("The file is damaged, or isn't what its name says")
        v = next((s for s in st if s["codec_type"] == "video" and not s.get("disposition", {}).get("attached_pic")), None)
        a = next((s for s in st if s["codec_type"] == "audio"), None)
        try:
            dur = float(d.get("format", {}).get("duration") or 0)
        except ValueError:
            dur = 0
        return v, a, dur

    def ffmpeg(self, src, args, dst, dur=0, pre=()):
        def line(ln):
            m = re.match(r"out_time_us=(\d+)", ln)
            if m and dur:
                self.progress(min(.99, int(m[1]) / 1e6 / dur))
            return bool(re.match(r"[a-z0-9_]+=", ln))
        self.call("ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-progress", "pipe:1", "-stats_period", "0.5", *pre, "-protocol_whitelist", "file,pipe", "-i", "file:" + src, *args, "file:" + dst,
                  line=line, timeout=0)
        return dst

    def scale(self, n=0, even=True):
        n = n or self.max
        if n:
            return f"scale='if(gte(iw,ih),min(iw,{n}),-2)':'if(gte(iw,ih),-2,min(ih,{n}))'" + (",scale=trunc(iw/2)*2:trunc(ih/2)*2" if even else "")
        return "scale=trunc(iw/2)*2:trunc(ih/2)*2"

    def video(self, src, to, sound=True):
        v, a, dur = self.probe(src)
        if not v:
            raise Fail("There is no picture in this file, only sound")
        a = a if sound else None
        out, q = self.out(to), self.q
        if not self.max and to != self.ext and to in COPY:                    # the same film in another box
            vs, as_ = COPY[to]
            if vs is None or (v["codec_name"] in vs and (not a or a["codec_name"] in as_) and (v["codec_name"] != "h264" or v.get("pix_fmt", "yuv420p") in ("yuv420p", "yuvj420p"))):
                m = ["-map", "0:v:0", "-map", "0:a?"] + (["-map", "0:s?"] if to == "mkv" and self.ext in ("webm",) else [])
                try:
                    return self.ffmpeg(src, [*m, "-c", "copy", *(["-tag:v", "hvc1"] if v["codec_name"] == "hevc" and to in ("mp4", "mov") else []), *(["-movflags", "+faststart"] if to in ("mp4", "mov") else [])], out, dur)
                except Fail:
                    pass                                                      # odd stream: do it the long way
        x264 = ["-c:v", "libx264", "-preset", ("veryfast", "veryfast", "medium")[q], "-crf", str(CRF["x264"][q]), "-pix_fmt", "yuv420p"]
        br = ABR["m4a"][q]
        aac = ["-c:a", "aac", "-b:a", br, "-ac", "2"]
        c = {"mp4": x264 + aac + ["-movflags", "+faststart"], "mov": x264 + aac + ["-movflags", "+faststart"], "mkv": x264 + aac, "flv": x264 + aac + ["-ar", "44100"], "ts": x264 + aac, "3gp": x264 + aac,
             "webm": ["-c:v", "libvpx-vp9", "-crf", str(CRF["vp9"][q]), "-b:v", "0", "-row-mt", "1", "-tile-columns", "2", "-deadline", "good", "-cpu-used", ("5", "5", "3")[q], "-pix_fmt", "yuv420p", "-c:a", "libopus", "-b:a", ABR["opus"][q], "-ac", "2"],
             "avi": ["-c:v", "mpeg4", "-vtag", "xvid", "-q:v", ("7", "4", "2")[q], "-pix_fmt", "yuv420p", "-c:a", "libmp3lame", "-b:a", ABR["mp3"][q], "-ac", "2"],
             "wmv": ["-c:v", "wmv2", "-q:v", ("7", "4", "2")[q], "-pix_fmt", "yuv420p", "-c:a", "wmav2", "-b:a", ABR["wma"][q], "-ac", "2", "-ar", "44100"],
             "mpg": ["-c:v", "mpeg2video", "-q:v", ("7", "4", "2")[q], "-pix_fmt", "yuv420p", "-r", "25", "-c:a", "mp2", "-b:a", "192k", "-ar", "48000", "-ac", "2"],
             "ogv": ["-c:v", "libtheora", "-q:v", ("5", "7", "9")[q], "-pix_fmt", "yuv420p", "-c:a", "libvorbis", "-q:a", "5", "-ac", "2"]}[to]
        if not a:
            i = c.index("-c:a")
            c = c[:i] + (["-movflags", "+faststart"] if "-movflags" in c else []) + ["-an"]
        fmt = {"mkv": "matroska", "mpg": "mpeg", "ts": "mpegts", "ogv": "ogg", "wmv": "asf"}.get(to, to)
        return self.ffmpeg(src, ["-map", "0:v:0", *(["-map", "0:a:0"] if a else []), "-vf", self.scale(), *c, "-sn", "-dn", "-f", fmt], out, dur)

    def from_video(self):
        if self.to in OUT_VID:
            return self.video(self.inp, self.to)
        if self.to in OUT_AUD:
            return self.from_audio()
        v, a, dur = self.probe(self.inp)
        if not v:
            raise Fail("There is no picture in this file, only sound")
        if self.to in ("jpg", "png"):                                         # a moment a little way in, where it isn't black yet
            return self.ffmpeg(self.inp, ["-map", "0:v:0", "-frames:v", "1", "-update", "1", "-vf", self.scale(even=False) if self.max else "null", *(["-q:v", "2"] if self.to == "jpg" else [])], self.out(),
                               pre=["-ss", f"{min(dur * .1, 5):.2f}"] if dur > 1 else [])
        n, fps = self.max or (480, 640, 960)[self.q], (10, 12, 15)[self.q]
        sc = f"fps={fps}," + self.scale(n, even=False) + ":flags=lanczos"
        if self.to == "gif":
            return self.ffmpeg(self.inp, ["-filter_complex", f"[0:v:0]{sc},split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4", "-loop", "0"], self.out(), dur)
        return self.ffmpeg(self.inp, ["-map", "0:v:0", "-vf", sc, "-c:v", "libwebp_anim", "-q:v", str((50, 70, 88)[self.q]), "-loop", "0", "-an"], self.out(), dur)

    def from_audio(self):
        _, a, dur = self.probe(self.inp)
        if not a:
            raise Fail("There is no sound in this file")
        to = self.to
        c = ["-c:a", *ACODEC[to]] + (["-b:a", ABR[to][self.q]] if to in ABR else [])
        if to == "wma":
            c += ["-ar", "44100", "-ac", "2"]
        if to != self.ext and a["codec_name"] == {"mp3": "mp3", "m4a": "aac", "aac": "aac", "flac": "flac", "opus": "opus", "ogg": "vorbis", "ac3": "ac3"}.get(to) and self.q == 1:
            c = ["-c:a", "copy"]                                              # already that sound: take it out untouched
        c += ["-f", {"m4a": "ipod", "aac": "adts", "wma": "asf"}.get(to, to)]
        if self.kind == "audio" and to in ("mp3", "flac", "m4a"):             # keep the album picture
            try:
                return self.ffmpeg(self.inp, ["-map", "0:a:0", "-map", "0:v?", "-c:v", "copy", "-disposition:v", "attached_pic", *c], self.out(), dur)
            except Fail:
                pass
        return self.ffmpeg(self.inp, ["-map", "0:a:0", "-vn", "-sn", "-dn", *c], self.out(), dur)

    def from_subs(self):
        if self.to == "txt":
            s = self.ffmpeg(self.inp, [], os.path.join(self.work, "t.srt"))
            keep = [re.sub(r"<[^>]+>|\{\\[^}]*\}", "", x).strip() for x in open(s, encoding="utf-8", errors="replace") if not re.match(r"\s*\d+\s*$|.*-->", x)]
            with open(self.out(), "w") as f:
                f.write("\n".join(x for x in keep if x) + "\n")
            return self.out()
        return self.ffmpeg(self.inp, ["-f", {"vtt": "webvtt"}.get(self.to, self.to)], self.out())

    # ── documents, sheets, slides ────────────────────────────────────────
    def office(self, src, to, infilter="", filt=""):
        """LibreOffice, one at a time, with a profile of its own."""
        d = os.path.join(self.tmp, "lo-" + uuid.uuid4().hex[:6])
        os.mkdir(d)
        while not _lo.acquire(timeout=.3):
            if self.stop:
                raise Cancelled
        try:
            self.call("soffice", f"-env:UserInstallation=file://{urllib.parse.quote(WORK)}/lo-profile", "--headless", "--norestore", "--nolockcheck", *([f"--infilter={infilter}"] if infilter else []),
                      "--convert-to", filt or LO_OUT[to], "--outdir", d, src, timeout=400)
        finally:
            _lo.release()
        r = sorted((os.path.join(d, f) for f in os.listdir(d) if f.endswith("." + to)), key=natural)
        if not r:
            raise Fail("LibreOffice couldn't read this file")
        return r

    def text_in(self):
        """Documents LibreOffice can't open itself, or opens badly, as something it can."""
        if self.ext == "epub":
            p = os.path.join(self.work, "book.html")
            with open(p, "w", encoding="utf-8") as f:
                f.write(epub_html(self.src))
            return p, "HTML (StarWriter)"
        if self.ext == "html":
            return self.inp, "HTML (StarWriter)"
        if self.ext == "txt":
            return self.inp, "Text (encoded):UTF8"
        return self.inp, "Markdown" if self.ext == "md" else ""

    def from_doc(self):
        if self.to in ("png", "jpg", "webp"):
            src, inf = self.text_in()
            return self.pages(self.office(src, "pdf", inf)[0])
        src, inf = self.text_in()
        if self.to == "epub":
            h = src if src.endswith(".html") else self.office(src, "html", inf)[0]
            return self.epub(h)
        if self.to == "html" and self.ext == "epub":
            return self.moved(src)
        if self.to == "html" and self.ext == "md":
            import markdown
            with open(self.src, encoding="utf-8", errors="replace") as f:
                body = markdown.markdown(f.read(), extensions=["extra", "sane_lists"])
            return self.write(f'<!doctype html>\n<html><head><meta charset="utf-8"><title>{H.escape(os.path.splitext(os.path.basename(self.src))[0])}</title>\n'
                              '<style>body{font:16px/1.6 system-ui,sans-serif;max-width:46rem;margin:3rem auto;padding:0 1rem}table{border-collapse:collapse}td,th{border:1px solid #ccc;padding:.3rem .6rem}'
                              'pre{overflow:auto;background:#f5f5f5;padding:1rem}</style></head>\n<body>\n' + body + "\n</body></html>\n")
        return self.moved(self.office(src, self.to, inf)[0])

    def write(self, text):
        with open(self.out(), "w", encoding="utf-8") as f:
            f.write(text)
        return self.out()

    def moved(self, p):
        shutil.move(p, self.out())
        return self.out()

    def epub(self, page):
        with open(page, encoding="utf-8", errors="replace") as f:
            write_epub(self.out(), f.read(), os.path.splitext(os.path.basename(self.src))[0])
        return self.out()

    def from_slide(self):
        if self.to in ("png", "jpg", "webp"):
            return self.pages(self.office(self.inp, "pdf")[0])
        return self.moved(self.office(self.inp, self.to)[0])

    def from_sheet(self):
        data = {"json", "jsonl", "toml"}
        if self.ext in data:
            t = read_data(self.src, self.ext)
            if self.to in ("json", "jsonl"):
                return self.write(dump_data(t, self.to))
            tab = table(t)
            if self.to in ("csv", "tsv"):
                return self.write(csv_text(tab, self.to))
            x = os.path.join(self.work, "data.xlsx")
            write_xlsx(x, tab)
            return self.moved(x) if self.to == "xlsx" else self.moved(self.office(x, self.to, filt="html:HTML (StarCalc)" if self.to == "html" else "")[0])
        if self.ext in ("csv", "tsv"):
            rows = read_csv(self.src)
            if self.to in ("csv", "tsv"):
                return self.write(csv_text(rows, self.to))
            if self.to in ("json", "jsonl"):
                return self.write(dump_data(records(rows), self.to))
            x = os.path.join(self.work, "data.xlsx")
            write_xlsx(x, rows)
            return self.moved(x) if self.to == "xlsx" else self.moved(self.office(x, self.to, filt="html:HTML (StarCalc)" if self.to == "html" else "")[0])
        if self.to in ("csv", "tsv", "json", "jsonl"):                        # a file per sheet when there are several
            rs = self.office(self.inp, "csv", filt="csv:Text - txt - csv (StarCalc):44,34,76,1,,0,false,true,false,false,false,-1")
            out = []
            for p in rs:
                rows = read_csv(p)
                name = "out" if len(rs) == 1 else "out - " + re.sub(r"^in-", "", os.path.basename(p)[:-4])
                o = self.out(stem=name)
                with open(o, "w", encoding="utf-8", newline="") as f:
                    f.write(csv_text(rows, self.to) if self.to in ("csv", "tsv") else dump_data(records(rows), self.to))
                out.append(o)
            return out
        return self.moved(self.office(self.inp, self.to, filt="html:HTML (StarCalc)" if self.to == "html" else "")[0])

    # ── PDF ──────────────────────────────────────────────────────────────
    def pages(self, pdf):
        """A picture of every page; one page → one file, more → a folder."""
        dpi = str((100, 150, 250)[self.q])
        a = ["pdftoppm", "-r", dpi] + (["-scale-to", str(self.max)] if self.max else [])
        if self.to == "jpg":
            self.call(*a, "-jpeg", "-jpegopt", f"quality={Q_IMG['jpg'][self.q]}", pdf, os.path.join(self.tmp, "out"))
        else:
            self.call(*a, "-png", pdf, os.path.join(self.tmp, "out"))
        r = sorted((os.path.join(self.tmp, f) for f in os.listdir(self.tmp) if f.startswith("out-")), key=natural)
        if self.to not in ("jpg", "png"):
            mx, self.max, n = self.max, 0, len(r)
            for i, p in enumerate(r):
                self.magick(p, p[:-3] + self.to, self.to)
                os.remove(p)
                r[i] = p[:-3] + self.to
                self.progress((i + 1) / n)
            self.max = mx
        return r

    def from_pdf(self):
        if self.to in ("jpg", "png", "webp", "tiff"):
            return self.pages(self.inp)
        if self.to == "pdf":                                                  # smaller
            self.call("gs", "-q", "-dSAFER", "-dBATCH", "-dNOPAUSE", "-sDEVICE=pdfwrite", "-dCompatibilityLevel=1.6", "-dPDFSETTINGS=" + ("/screen", "/ebook", "/printer")[self.q], f"-sOutputFile={self.out()}", self.inp)
            return self.out()
        if self.to == "svg":
            n = int(next((x.split()[1] for x in sh("pdfinfo", self.inp).splitlines() if x.startswith("Pages:")), 1))
            out = []
            for i in range(1, n + 1):
                p = self.out(stem="out" if n == 1 else f"out-{i:0{len(str(n))}}")
                self.call("pdftocairo", "-svg", "-f", str(i), "-l", str(i), self.inp, p)
                out.append(p)
                self.progress(i / n)
            return out
        if self.to == "txt":
            self.call("pdftotext", "-layout", self.inp, self.out())
            with open(self.out(), errors="replace") as f:
                if not f.read().strip():
                    raise Fail("This PDF is only pictures, there is no text in it")
            return self.out()
        if self.to in ("docx", "odt"):                                        # keeps the look: text boxes where they were
            return self.moved(self.office(self.inp, self.to, "writer_pdf_import")[0])
        page = os.path.join(self.work, "page")
        self.call("pdftohtml", "-s", "-noframes", "-dataurls", "-enc", "UTF-8", self.inp, page) if self.to == "html" else self.call("pdftohtml", "-noframes", "-i", "-enc", "UTF-8", self.inp, page)
        if self.to == "html":
            return self.moved(page + ".html")
        if self.to == "epub":
            return self.epub(page + ".html")
        return self.moved(self.office(page + ".html", "md", "HTML (StarWriter)")[0])

    # ── archives, fonts ──────────────────────────────────────────────────
    def from_archive(self):
        self.call("bsdtar", "-a", "-cf", self.out(), "@" + self.inp, timeout=0)
        return self.out()

    def from_font(self):
        from fontTools.ttLib import TTFont
        f = TTFont(self.src)
        cff = "CFF " in f or "CFF2" in f
        if self.to in ("ttf", "otf") and (self.to == "otf") != cff:
            raise Fail("The letters inside are drawn the " + ("OTF" if cff else "TTF") + f" way, so it can only become {'otf' if cff else 'ttf'}, woff or woff2")
        f.flavor = {"woff": "woff", "woff2": "woff2"}.get(self.to)
        f.save(self.out())
        return self.out()


# ── small format helpers (plain Python) ──────────────────────────────────
def natural(p):
    return [int(x) if x.isdigit() else x for x in re.split(r"(\d+)", os.path.basename(p))]


def read_csv(path):
    with open(path, encoding="utf-8-sig", errors="replace", newline="") as f:
        s = f.read()
    try:
        d = "\t" if path.endswith(".tsv") else csv.Sniffer().sniff(s[:20000], ",;\t|").delimiter
    except csv.Error:
        d = ","
    csv.field_size_limit(1 << 28)
    return [r for r in csv.reader(io.StringIO(s), delimiter=d) if r]


def csv_text(rows, to):
    b = io.StringIO()
    csv.writer(b, delimiter="\t" if to == "tsv" else ",", lineterminator="\n").writerows([["" if c is None else c for c in r] for r in rows])
    return b.getvalue()


def num(s):
    """'12' → 12, '3.5' → 3.5; codes like 007, phone numbers and long ids stay text."""
    if isinstance(s, str) and re.fullmatch(r"-?(0|[1-9]\d{0,14})(\.\d{1,10})?", s):
        return float(s) if "." in s else int(s)
    return s


def records(rows):
    if not rows:
        return []
    head, seen = [], {}
    for i, h in enumerate(rows[0]):
        h = str(h).strip() or f"column {i + 1}"
        seen[h] = seen.get(h, 0) + 1
        head.append(h if seen[h] == 1 else f"{h} {seen[h]}")
    return [{h: num(r[i]) if i < len(r) else "" for i, h in enumerate(head)} for r in rows[1:]]


def read_data(path, ext):
    try:
        if ext == "toml":
            import tomllib
            with open(path, "rb") as f:
                return json.loads(json.dumps(tomllib.load(f), default=str))
        with open(path, encoding="utf-8-sig") as f:
            return [json.loads(x) for x in f if x.strip()] if ext == "jsonl" else json.load(f)
    except ValueError as e:
        raise Fail(f"The file has a mistake in it: {str(e)[:90]}")


def dump_data(d, to):
    if to == "jsonl":
        return "".join(json.dumps(x, ensure_ascii=False) + "\n" for x in (d if isinstance(d, list) else [d]))
    return json.dumps(d, ensure_ascii=False, indent=2) + "\n"


def table(d):
    """Any JSON → rows with a header line. Nested things become a.b columns, lists inside a cell stay JSON."""
    if isinstance(d, dict):
        ls = [v for v in d.values() if isinstance(v, list) and v and all(isinstance(x, dict) for x in v)]
        d = ls[0] if len(ls) == 1 else [d]                                    # {"items": [{…}, …]} means the list
    if not isinstance(d, list):
        d = [d]

    def flat(x, pre=""):
        out = {}
        for k, v in x.items():
            if isinstance(v, dict) and v:
                out.update(flat(v, f"{pre}{k}."))
            else:
                out[f"{pre}{k}"] = json.dumps(v, ensure_ascii=False) if isinstance(v, (list, dict)) else v
        return out
    if d and all(isinstance(x, list) for x in d):
        return [[json.dumps(c, ensure_ascii=False) if isinstance(c, (list, dict)) else c for c in r] for r in d]
    rs = [flat(x) if isinstance(x, dict) else {"value": x} for x in d]
    head = list(dict.fromkeys(k for r in rs for k in r))
    return [head] + [[r.get(h) for h in head] for r in rs]


def write_xlsx(path, rows):
    import openpyxl
    from openpyxl.cell import WriteOnlyCell
    wb = openpyxl.Workbook(write_only=True)
    ws = wb.create_sheet("Sheet1")
    bad = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f]")
    for r in rows[:1048576]:
        line = []
        for v in r:
            v = bad.sub("", v)[:32767] if isinstance(v, str) else v
            c = WriteOnlyCell(ws, value=num(v))
            if isinstance(v, str) and v.startswith("="):
                c.data_type = "s"                                             # text from a data file is never a live formula
            line.append(c)
        ws.append(line)
    wb.save(path)


def _xml(html):
    import lxml.html
    return lxml.html.document_fromstring(html)


def epub_html(path):
    """A book → one page: chapters in reading order, pictures inside."""
    import lxml.etree as E
    try:
        z = zipfile.ZipFile(path)
        ps = E.XMLParser(resolve_entities=False, no_network=True, recover=True)
        opf = E.fromstring(z.read("META-INF/container.xml"), ps).find(".//{*}rootfile").get("full-path")
        root, base = E.fromstring(z.read(opf), ps), os.path.dirname(opf)
        items = {i.get("id"): (i.get("href"), i.get("media-type") or "") for i in root.iterfind(".//{*}manifest/{*}item")}
        spine = [items[r.get("idref")][0] for r in root.iterfind(".//{*}spine/{*}itemref") if r.get("idref") in items]
    except (zipfile.BadZipFile, KeyError, AttributeError, E.XMLSyntaxError):
        raise Fail("The book is damaged or copy-protected")
    title = root.findtext(".//{http://purl.org/dc/elements/1.1/}title") or "Book"
    types = {os.path.normpath(os.path.join(base, urllib.parse.unquote(h))): t for h, t in items.values()}
    out, names = [], set(z.namelist())
    import lxml.html
    for h in spine:
        p = os.path.normpath(os.path.join(base, urllib.parse.unquote(h)))
        if p not in names:
            continue
        doc = _xml(z.read(p))
        for s in doc.xpath("//script|//style|//link"):
            s.drop_tree()
        for im in doc.xpath("//img[@src]"):
            q = os.path.normpath(os.path.join(os.path.dirname(p), urllib.parse.unquote(im.get("src"))))
            if q in names:
                im.set("src", f"data:{types.get(q) or 'image/png'};base64,{base64.b64encode(z.read(q)).decode()}")
        b = doc.find("body")
        out.append("".join(lxml.html.tostring(c, encoding="unicode") for c in b) if b is not None else "")
    return f'<!doctype html>\n<html><head><meta charset="utf-8"><title>{H.escape(title)}</title></head>\n<body>\n' + "\n<hr>\n".join(out) + "\n</body></html>\n"


def write_epub(path, page, title):
    """One HTML page → EPUB 3, a chapter per top heading; pictures become files of the book."""
    import lxml.etree as E
    doc = _xml(page)
    for s in doc.xpath("//script|//style|//link|//meta|//comment()"):
        s.drop_tree()
    pics = []
    for im in doc.xpath("//img"):
        m = re.match(r"data:(image/[\w.+-]+);base64,(.+)", im.get("src") or "", re.S)
        if not m:
            im.drop_tree()
            continue
        n = f"img{len(pics) + 1}.{ {'jpeg': 'jpg', 'svg+xml': 'svg'}.get(m[1][6:], m[1][6:])}"
        pics.append((n, m[1], base64.b64decode(m[2])))
        im.set("src", n)
        im.set("alt", im.get("alt") or "")
    body = doc.find("body")
    top = next((h for h in ("h1", "h2") if len(body.findall(".//" + h)) > 1), "")
    kids = list(body) if not (len(body) == 1 and body[0].tag == "div") else list(body[0])
    chaps, cur = [], [title, []]
    if body.text and body.text.strip():
        p = E.Element("p")
        p.text = body.text
        cur[1].append(p)
    for k in kids:
        if top and k.tag == top and cur[1]:
            chaps.append(cur)
            cur = [title, []]
        if top and k.tag == top:
            cur[0] = " ".join(k.text_content().split()) or title
        if k.tail and k.tail.strip():
            t = E.Element("p")
            t.text, k.tail = k.tail, None
            cur[1] += [k, t]
        else:
            cur[1].append(k)
    chaps.append(cur)
    esc, uid = H.escape, "urn:uuid:" + str(uuid.uuid4())
    ok = {"abbr", "a", "b", "bdo", "big", "blockquote", "body", "br", "caption", "center", "code", "col", "colgroup", "dd", "del", "div", "dl", "dt", "em", "figcaption", "figure", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "i",
          "img", "ins", "li", "ol", "p", "pre", "q", "s", "section", "small", "span", "strong", "sub", "sup", "table", "tbody", "td", "tfoot", "th", "thead", "tr", "u", "ul"}
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("mimetype", "application/epub+zip", zipfile.ZIP_STORED)
        z.writestr("META-INF/container.xml", '<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book/book.opf" '
                   'media-type="application/oebps-package+xml"/></rootfiles></container>')
        for i, (t, els) in enumerate(chaps, 1):
            x = E.Element("body")
            for e in els:
                x.append(e)
            for e in list(x.iter()):
                if e is x:
                    continue
                if e.tag not in ok:
                    e.tag = "span"
                for a in list(e.attrib):
                    if a not in ("href", "src", "alt", "colspan", "rowspan", "id", "start"):
                        del e.attrib[a]
                e.tag = {"big": "span", "center": "div"}.get(e.tag, e.tag)
            s = E.tostring(x, encoding="unicode")
            z.writestr(f"book/c{i}.xhtml", f'<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n<html xmlns="http://www.w3.org/1999/xhtml"><head><title>{esc(t)}</title></head>{s}</html>')
        for n, mt, d in pics:
            z.writestr("book/" + n, d)
        toc = "".join(f'<li><a href="c{i}.xhtml">{esc(t)}</a></li>' for i, (t, _) in enumerate(chaps, 1))
        z.writestr("book/nav.xhtml", '<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head>'
                   f'<body><nav epub:type="toc"><ol>{toc}</ol></nav></body></html>')
        man = "".join(f'<item id="c{i}" href="c{i}.xhtml" media-type="application/xhtml+xml"/>' for i in range(1, len(chaps) + 1)) + "".join(f'<item id="p{i}" href="{n}" media-type="{mt}"/>' for i, (n, mt, _) in enumerate(pics))
        z.writestr("book/book.opf", f'<?xml version="1.0" encoding="utf-8"?>\n<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
                   f'<dc:identifier id="id">{uid}</dc:identifier><dc:title>{esc(title)}</dc:title><dc:language>en</dc:language><meta property="dcterms:modified">{time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}</meta></metadata>'
                   f'<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>{man}</manifest><spine>{"".join(f"<itemref idref=%sc{i}%s/>" % (chr(34), chr(34)) for i in range(1, len(chaps) + 1))}</spine></package>')


# ── the page ─────────────────────────────────────────────────────────────
class Convert(QObject):
    changed = Signal()
    toast = Signal(str)
    _ui = Signal(object)                     # worker → run this on the UI thread

    def __init__(self, x):
        super().__init__()
        self.x = x
        import concurrent.futures as cf
        self._heavy = cf.ThreadPoolExecutor(max_workers=1, thread_name_prefix="convert")         # video, documents: one at a time
        self._light = cf.ThreadPoolExecutor(max_workers=2, thread_name_prefix="convert-img")
        self._aux = cf.ThreadPoolExecutor(max_workers=1, thread_name_prefix="convert-add")
        self._items, self._jobs, self._seen, self._swept, self._round = [], {}, False, False, [0, 0]
        try:
            with open(CONF) as f:
                self._conf = json.load(f)
        except (OSError, ValueError):
            self._conf = {}
        self._ui.connect(lambda fn: fn())
        self._slow = QTimer(self)                                             # progress reaches the page at most 4 times a second
        self._slow.setSingleShot(True)
        self._slow.setInterval(250)
        self._slow.timeout.connect(self.changed)
        app = QCoreApplication.instance()
        if app is not None:
            app.aboutToQuit.connect(self._quit)

    def _save(self):
        try:
            os.makedirs(CONF_DIR, exist_ok=True)
            with open(CONF + ".tmp", "w") as f:
                json.dump(self._conf, f)
            os.replace(CONF + ".tmp", CONF)
        except OSError:
            pass

    def _quit(self):
        for j in list(self._jobs.values()):
            j.cancel()
        for p in (self._heavy, self._light, self._aux):
            p.shutdown(wait=True, cancel_futures=True)

    def _sweep(self):
        """Leftovers of a crash: half-made results and work folders."""
        for d in os.listdir(WORK) if os.path.isdir(WORK) else ():
            p = os.path.join(WORK, d)
            if d == "lo-profile" or d in {j.id for j in self._jobs.values()}:
                continue
            try:
                with open(os.path.join(p, "tmp")) as f:
                    t = f.read()
                if os.path.basename(t) == ".cobra-" + d:
                    shutil.rmtree(t, ignore_errors=True)
            except OSError:
                pass
            shutil.rmtree(p, ignore_errors=True)

    def _it(self, i):
        return next((x for x in self._items if x["id"] == i), None)

    @Slot(result=str)
    def state(self):
        o = self._opt()
        d = self._conf.get("dest") or ""
        pub = [{k: x[k] for k in ("id", "name", "ext", "kind", "to", "state", "pct", "left", "msg", "size", "outSize", "saved", "where", "thumb")} for x in self._items]
        return json.dumps({"items": pub, "quality": o["quality"], "max": o["max"], "dest": d, "destName": "Next to the original" if not d else os.path.basename(d.rstrip("/")) or d,
                           "busy": sum(x["state"] in ("queued", "working") for x in self._items)})

    def _opt(self):
        return {"quality": self._conf.get("quality", "normal"), "max": int(self._conf.get("max") or 0)}

    # ── adding files ─────────────────────────────────────────────────────
    @Slot(str)
    def add(self, urls):
        def go():
            if not self._swept:
                self._swept = True
                self._sweep()
            paths = []
            for u in json.loads(urls):
                p = urllib.parse.unquote(urllib.parse.urlsplit(u).path) if u.startswith("file:") else u
                if os.path.isdir(p):
                    for d, ds, fs in os.walk(p):
                        ds[:] = sorted(x for x in ds if not x.startswith("."))
                        paths += [os.path.join(d, f) for f in sorted(fs) if not f.startswith(".")]
                        if len(paths) > MAX_FILES:
                            break
                elif os.path.isfile(p):
                    paths.append(p)
            new = []
            for p in paths[:MAX_FILES]:
                e = ext_of(p)
                if e not in KIND:
                    e = sniff(p)
                k = KIND.get(e, "")
                g = groups_for(k, e)
                fm = [f for _, fs in g for f in fs]
                last = self._conf.get("last", {}).get(k)
                to = last if last in fm and last != e else next((f for f in FIRST.get(k, []) if f in fm and f != e), fm[0] if fm else "")
                try:
                    n = os.path.getsize(p)
                except OSError:
                    continue
                new.append({"id": uuid.uuid4().hex[:8], "path": p, "name": os.path.basename(p), "ext": e or (os.path.splitext(p)[1][1:].lower()[:8]), "kind": k, "to": to, "state": "ready" if fm else "no", "pct": 0, "left": "",
                            "msg": "" if fm else "Fonts need two small extras: python-fonttools and python-brotli" if k == "font" else "Nothing on this laptop can convert this type", "size": human(n), "bytes": n, "outSize": "", "saved": "",
                            "out": "", "where": os.path.dirname(p).replace(HOME, "~", 1), "t0": 0,
                            "thumb": "file://" + urllib.parse.quote(p) if e in ("jpg", "png", "webp", "gif", "bmp", "svg") and n < 40e6 else "image://icon/mime:" + urllib.parse.quote(p)})

            def ui():
                have = {x["path"] for x in self._items if x["state"] in ("ready", "queued", "working")}
                fresh = [x for x in new if x["path"] not in have]
                self._items += fresh
                if len(paths) > MAX_FILES:
                    self.toast.emit(f"added the first {MAX_FILES} files")
                elif not new:
                    self.toast.emit("!  no files in there")
                self.changed.emit()
            self._ui.emit(ui)
        self._aux.submit(go)

    @Slot()
    def pick(self):
        def go():
            r = subprocess.run(["zenity", "--file-selection", "--multiple", "--separator=\n", "--title=Choose files to convert", f"--filename={self._conf.get('from') or HOME}/"], capture_output=True, text=True,
                               env={**os.environ, "GTK_USE_PORTAL": "1"})
            p = [p for p in r.stdout.strip().splitlines() if p]
            if p:
                def ui():
                    self._conf["from"] = os.path.dirname(p[0])
                    self._save()
                    self.add(json.dumps(p))
                self._ui.emit(ui)
        threading.Thread(target=go, daemon=True).start()

    @Slot(result=bool)
    def paste(self):
        app = QCoreApplication.instance()
        md = app.clipboard().mimeData() if app is not None and hasattr(app, "clipboard") else None
        us = [u.toString() for u in md.urls() if u.isLocalFile()] if md and md.hasUrls() else []
        if us:
            self.add(json.dumps(us))
        return bool(us)

    @Slot(str)
    def remove(self, i):
        x = self._it(i)
        if x:
            if i in self._jobs:
                self._jobs[i].cancel()
            self._items.remove(x)
            self.changed.emit()

    @Slot()
    def clearDone(self):
        self._items = [x for x in self._items if x["state"] != "done"]
        self.changed.emit()

    @Slot()
    def clear(self):
        for j in list(self._jobs.values()):
            j.cancel()
        self._items = []
        self.changed.emit()

    # ── choosing ─────────────────────────────────────────────────────────
    @Slot(str, result=str)
    def formats(self, i):
        """[[heading, [formats]]] this file can become."""
        x = self._it(i)
        return json.dumps(groups_for(x["kind"], x["ext"]) if x else [])

    @Slot(str, str, bool)
    def setTo(self, i, to, alike):
        """alike: also every other waiting file of the same kind that can become this."""
        me = self._it(i)
        if not me:
            return
        for x in self._items:
            if (x is me or (alike and x["kind"] == me["kind"] and to != x["ext"])) and x["state"] in ("ready", "failed") and any(to in fs for _, fs in groups_for(x["kind"], x["ext"])):
                x.update(to=to, state="ready", msg="")
        if to != me["ext"]:
            self._conf.setdefault("last", {})[me["kind"]] = to
        self._save()
        self.changed.emit()

    @Slot(str, str)
    def setOpt(self, k, v):
        self._conf[k] = int(v) if k == "max" else v
        self._save()
        self.changed.emit()

    @Slot()
    def pickDest(self):
        def go():
            r = subprocess.run(["zenity", "--file-selection", "--directory", "--title=Where to save converted files", f"--filename={self._conf.get('dest') or HOME}/"], capture_output=True, text=True,
                               env={**os.environ, "GTK_USE_PORTAL": "1"})
            if r.stdout.strip():
                self._ui.emit(lambda: self.setOpt("dest", r.stdout.strip()))
        threading.Thread(target=go, daemon=True).start()

    # ── working ──────────────────────────────────────────────────────────
    @Slot(bool)
    def seen(self, on):
        self._seen = on

    @Slot(str)
    def start(self, i=""):
        """Convert everything that is waiting ('' ) or one file."""
        xs = [x for x in self._items if (x["id"] == i if i else True) and x["state"] in ("ready", "failed")]
        if not self._jobs:
            self._round = [0, 0]
        for x in xs:
            dest = self._conf.get("dest") or os.path.dirname(x["path"])
            if not os.path.isdir(dest):
                x.update(state="failed", msg="The folder to save in isn't there any more")
                continue
            j = self._jobs[x["id"]] = Job(x["path"], x["ext"], x["to"], dest, self._opt(), lambda p, x=x: self._pct(x, p))
            x.update(state="queued", pct=0, left="", msg="", t0=0)
            light = x["kind"] == "image" and x["to"] not in OUT_VID
            (self._light if light else self._heavy).submit(self._work, x, j)
        self.changed.emit()

    def _pct(self, x, p):
        def ui():
            x["pct"] = p
            el = time.monotonic() - x["t0"]
            if p > .03 and el > 3:
                s = el / p * (1 - p)
                x["left"] = f"{round(s / 60)} min left" if s > 90 else "1 min left" if s > 45 else f"{max(5, round(s / 5) * 5)} s left"
            if not self._slow.isActive():
                self._slow.start()
        self._ui.emit(ui)

    def _work(self, x, j):
        def begin():
            if x["state"] == "queued":
                x.update(state="working", t0=time.monotonic())
                self.changed.emit()
        res, err = "", ""
        if not j.stop:
            self._ui.emit(begin)
            try:
                res = j.run()
            except Cancelled:
                pass
            except Fail as e:
                err = str(e)
            except Exception as e:
                err = f"It didn't work ({e.__class__.__name__})"

        def end():
            self._jobs.pop(x["id"], None)
            if res:
                n = size_of(res)
                d = 1 - n / x["bytes"] if x["bytes"] else 0
                x.update(state="done", pct=1, out=res, outSize=human(n), saved=f"{round(d * 100)}% smaller" if d >= .03 and not os.path.isdir(res) else "", msg="", left="")
                self._round[0] += 1
            elif err:
                x.update(state="failed", msg=err, pct=0, left="")
                self._round[1] += 1
            else:
                x.update(state="ready", pct=0, left="")
            self.changed.emit()
            if not self._jobs and sum(self._round) and not self._seen and not DRY:
                a, b = self._round
                spawn("notify-send", "-a", "COBRA", "-i", "dialog-ok", f"{a} file{'s' if a != 1 else ''} converted" if a else "Nothing was converted", f"{b} didn't work, open COBRA to see why" if b else "")
        self._ui.emit(end)

    @Slot(str)
    def cancel(self, i):
        x = self._it(i)
        if i in self._jobs:
            self._jobs[i].cancel()
            if x and x["state"] == "queued":
                x.update(state="ready")
                self.changed.emit()

    @Slot()
    def cancelAll(self):
        for i in list(self._jobs):
            self.cancel(i)

    @Slot(str)
    def open(self, i):
        x = self._it(i)
        if x and x["out"] and not DRY:
            spawn("xdg-open", x["out"])

    @Slot(str)
    def show(self, i):
        x = self._it(i)
        if x and x["out"] and not DRY:
            spawn("dolphin", "--select", x["out"]) if shutil.which("dolphin") else spawn("xdg-open", os.path.dirname(x["out"]))
