"""Launcher command plug-ins. Each module here may define:
    HELP = [("title", "description", "text to fill into the search box"), ...]
    def prefix(x, t, low): return a list of result items to take over the results, or None
    def merge(x, t, low): return extra items mixed into a normal (non-prefix) search, or []
    def run(x, a, it): handle an item whose action is {"type": "hook", "mod": "<module name>", ...}; return a run result
x is the Extras object (x.s._item builds items, x.sys, x.ai, x.cfg, x.ctx = {name: backend QObject}).
Results must be fast (no subprocess on the UI thread): return a callable instead of a list to run off the UI thread.
"""
import importlib, os, pkgutil, sys, traceback

_mods = None


def mods():
    global _mods
    if _mods is None:
        _mods = []
        for m in sorted(pkgutil.iter_modules([os.path.dirname(__file__)]), key=lambda m: m.name):
            try:
                _mods.append(importlib.import_module(f"cmds.{m.name}"))
            except Exception:
                traceback.print_exc(file=sys.stderr)
    return _mods


def get(name):
    return next((m for m in mods() if m.__name__.split(".")[-1] == name), None)


def help_rows():
    return [row for m in mods() for row in getattr(m, "HELP", [])]


def merge(x, t, low):
    out = []
    for m in mods():
        f = getattr(m, "merge", None)
        if f:
            try:
                out += f(x, t, low) or []
            except Exception:
                traceback.print_exc(file=sys.stderr)
    return out


def prefix(x, t, low):
    for m in mods():
        f = getattr(m, "prefix", None)
        if not f:
            continue
        try:
            r = f(x, t, low)
        except Exception:
            traceback.print_exc(file=sys.stderr)
            continue
        if r is not None:
            return r
    return None
