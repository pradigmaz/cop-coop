"""Core of the co-op updater (no UI, stdlib only). All messages are English codes/ASCII; the window translates them.

Layout of the `coop-release` branch (written by publish.py, read here):
  latest.json                  catalog: {"schema":1, "latest":"v0.11.0-alpha",
                                 "mirrors":["https://gitlab.com/.../-/raw/coop-release/", ...] (optional, https only, tried after the built-in bases),
                                 "updater":{"version","name","sha256","size"} (optional),
                                 "releases":[{"id","kord":[full versions supported],"kord_label":"dev.148","manifest":"releases/<id>.json","created","notes"}, ...newest first]}
  releases/<id>.json           manifest of one release: {"schema":1,"id","created","kord":{"supported":[...],"label"},
                                 "files":[{"path":"bin/xrGame.dll","size","sha256"}], "tools":[{"name","size","sha256"}], "patcher":"apply_coop_patch.ps1",
                                 "remove":["old/file", ...] (optional: files of older versions that must go), "notes"}
  blobs/<sha256[:2]>/<sha256>  the bytes of every file/tool/updater exe (content addressed, never changes)
  .gitattributes               "* -text": git must not touch line endings, or the hashes would break
On the player's machine: <game>\\.coop\\installed.json, update.log (JSON lines), update.lock, cache\\<sha256>, backup\\<time>\\<path> (+ _removed\\<path>), tools\\<name>.
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import threading
import time
import urllib.error
import urllib.request

from . import __version__

try:
    import msvcrt  # Windows
    fcntl = None
except ImportError:  # Linux/macOS (tests)
    msvcrt = None
    import fcntl

# Built-in sources, tried in this order. Mirrors for players who cannot reach GitHub are added here or through "mirrors" of latest.json.
# COOP: GitHub first, then the GitLab and Gitea mirrors, so a player who cannot reach GitHub works from the first launch (before any latest.json is read).
DEFAULT_BASES = [
    "https://raw.githubusercontent.com/sirhimus/cop-coop/coop-release/",
    "https://gitlab.com/coop-group3741651/coop-project/-/raw/coop-release/",  # COOP: real GitLab path (the group slug and the project slug differ from their display names)
    "https://gitea.com/sirhimus/cop-coop/raw/branch/coop-release/",
]
UA = "CoopUpdater/1"
CHUNK = 256 * 1024


def raw_base(kind, user, repo, branch="coop-release", host=None):
    """Raw-file base URL of a git host: github | gitlab | codeberg | gitea (any Gitea/Forgejo server: pass its name in `host`, e.g. host='gitea.com')."""
    if kind == "github":
        return "https://raw.githubusercontent.com/%s/%s/%s/" % (user, repo, branch)
    if kind == "gitlab":
        return "https://gitlab.com/%s/%s/-/raw/%s/" % (user, repo, branch)
    if kind in ("codeberg", "gitea"):
        h = host or ("codeberg.org" if kind == "codeberg" else None)
        if not h:
            raise ValueError("gitea needs host=")
        return "https://%s/%s/%s/raw/branch/%s/" % (h, user, repo, branch)
    raise ValueError("unknown host kind: " + kind)


class UpdaterError(Exception):
    """A problem the window shows to the user as text (args[0] is an English code/message)."""


class Cancelled(UpdaterError):
    pass


class Control:
    """Pause / resume / cancel of a running operation. The window owns one; the core calls check() between chunks."""

    def __init__(self):
        self._cancel = threading.Event()
        self._run = threading.Event()
        self._run.set()

    def cancel(self):
        self._cancel.set()
        self._run.set()

    def pause(self):
        self._run.clear()

    def resume(self):
        self._run.set()

    @property
    def paused(self):
        return not self._run.is_set()

    def check(self):
        while not self._run.wait(0.2):
            pass
        if self._cancel.is_set():
            raise Cancelled("cancelled")


class Lock:
    """One operation at a time in a game folder (two windows, or a window and a script)."""

    def __init__(self, game_dir):
        self.path = os.path.join(game_dir, ".coop", "update.lock")
        self.fh = None

    def __enter__(self):
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        fh = open(self.path, "a+b")
        try:
            if fh.seek(0, 2) == 0:
                fh.write(b"0")
                fh.flush()
            fh.seek(0)
            if msvcrt:
                msvcrt.locking(fh.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            fh.close()
            raise UpdaterError("another updater is working in this game folder")
        self.fh = fh
        return self

    def __exit__(self, *a):
        if self.fh:
            try:
                self.fh.seek(0)
                if msvcrt:
                    msvcrt.locking(self.fh.fileno(), msvcrt.LK_UNLCK, 1)
                else:
                    fcntl.flock(self.fh.fileno(), fcntl.LOCK_UN)
            except OSError:
                pass
            self.fh.close()
            self.fh = None


def log_event(game_dir, **kw):
    """One JSON line per event in <game>\\.coop\\update.log (a player sends this file when something does not work). Never raises."""
    try:
        d = os.path.join(game_dir, ".coop")
        os.makedirs(d, exist_ok=True)
        p = os.path.join(d, "update.log")
        if os.path.exists(p) and os.path.getsize(p) > 512 * 1024:
            with open(p, "rb") as f:
                data = f.read()[-256 * 1024:]
            with open(p, "wb") as f:
                f.write(data[data.find(b"\n") + 1:])
        rec = {"timeUtc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "updaterVersion": __version__}
        rec.update(kw)
        with open(p, "a", encoding="utf-8") as f:
            f.write(json.dumps(rec, ensure_ascii=False) + "\n")
    except OSError:
        pass


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def blob_rel(sha):
    return "blobs/%s/%s" % (sha[:2], sha)


def norm_rel(p):
    """Manifest paths are relative, use '/', and must stay inside the game folder."""
    if not isinstance(p, str) or not p:
        raise UpdaterError("unsafe path in manifest: %r" % (p,))
    q = p.replace("\\", "/")
    parts = q.split("/")
    if q.startswith("/") or re.match(r"^[A-Za-z]:", q) or ".." in parts or "" in parts or "." in parts:
        raise UpdaterError("unsafe path in manifest: %r" % (p,))
    return q


def _need(d, key, typ):
    v = d.get(key) if isinstance(d, dict) else None
    if not isinstance(v, typ):
        raise UpdaterError("bad manifest field: %s" % key)
    return v


def check_manifest(m):
    """Validate the manifest shape and every path before anything is written."""
    _need(m, "id", str)
    if _need(m, "schema", int) != 1:
        raise UpdaterError("unknown manifest schema")
    k = _need(m, "kord", dict)
    _need(k, "supported", list)
    for f in _need(m, "files", list):
        norm_rel(f.get("path"))
        _need(f, "size", int)
        if not re.fullmatch(r"[0-9a-f]{64}", str(f.get("sha256", ""))):
            raise UpdaterError("bad sha256 in manifest")
    for t in m.get("tools", []):
        if not re.fullmatch(r"[A-Za-z0-9_.\-]+", str(t.get("name", ""))):
            raise UpdaterError("bad tool name in manifest")
        if not re.fullmatch(r"[0-9a-f]{64}", str(t.get("sha256", ""))):
            raise UpdaterError("bad sha256 in manifest")
    for r in m.get("remove", []):
        norm_rel(r)
    return m


class Source:
    """Where a release comes from: one or more http(s) base URLs (GitHub raw first, mirrors after it).
    Every request goes to the bases in order; the first that answers correctly wins. Files are checked by sha256, so a bad mirror cannot corrupt anything."""

    def __init__(self, bases=None, timeout=20, retries=2):
        if isinstance(bases, str):
            bases = [bases]
        self.bases = []
        for b in (bases or DEFAULT_BASES):
            self.add_base(b)
        self.timeout = timeout
        self.retries = retries
        self.last_base = None

    def add_base(self, b):
        b = b if b.endswith("/") else b + "/"
        if b not in self.bases:
            self.bases.append(b)

    def _open(self, base, rel):
        req = urllib.request.Request(base + rel, headers={"User-Agent": UA, "Cache-Control": "no-cache"})
        return urllib.request.urlopen(req, timeout=self.timeout)

    def _retry(self, what, fn):
        last = None
        for attempt in range(self.retries):
            try:
                return fn()
            except urllib.error.HTTPError as e:
                if e.code in (401, 403, 404):
                    raise UpdaterError("not found on the server: %s (HTTP %d)" % (what, e.code))
                last = e
            except (urllib.error.URLError, OSError, ValueError) as e:
                last = e
            if attempt + 1 < self.retries:
                time.sleep(min(2 ** attempt, 3))
        raise UpdaterError("network error on %s: %s" % (what, last))

    def _each(self, what, fn):
        errs = []
        for base in list(self.bases):
            try:
                r = self._retry(what, lambda: fn(base))
                self.last_base = base
                return r
            except Cancelled:
                raise
            except UpdaterError as e:
                errs.append("%s -> %s" % (base, e))
        raise UpdaterError("all sources failed for %s: %s" % (what, "; ".join(errs)))

    def get_json(self, rel):
        def go(base):
            with self._open(base, rel) as r:
                return json.loads(r.read().decode("utf-8"))
        return self._each(rel, go)

    def get_blob(self, sha, size, dest, progress=None, ctl=None):
        """Download one blob to `dest`, verifying size and sha256. `dest` appears only when it is correct."""
        tmp = dest + ".part"

        def go(base):
            h = hashlib.sha256()
            n = 0
            try:
                with self._open(base, blob_rel(sha)) as r, open(tmp, "wb") as out:
                    while True:
                        if ctl is not None:
                            ctl.check()
                        b = r.read(CHUNK)
                        if not b:
                            break
                        out.write(b)
                        h.update(b)
                        n += len(b)
                        if progress:
                            progress({"type": "bytes", "n": len(b)})
                if n != size or h.hexdigest() != sha:
                    raise ValueError("checksum mismatch")
            except BaseException:
                if progress and n:
                    progress({"type": "bytes", "n": -n})  # this attempt is thrown away: take its bytes back from the progress bar
                raise
            os.replace(tmp, dest)

        try:
            self._each("blob " + sha[:12], go)
        except UpdaterError as e:
            if os.path.exists(tmp):
                os.remove(tmp)
            if not isinstance(e, Cancelled) and "checksum mismatch" in str(e):
                raise UpdaterError("corrupted download (checksum mismatch): " + sha[:12])
            raise

    def catalog(self):
        c = self.get_json("latest.json")
        if not isinstance(c, dict) or c.get("schema") != 1 or not isinstance(c.get("releases"), list):
            raise UpdaterError("bad latest.json")
        for m in c.get("mirrors", []):  # mirrors named by the catalog: https only
            if isinstance(m, str) and m.startswith("https://"):
                self.add_base(m)
        return c

    def manifest(self, entry):
        rel = entry.get("manifest", "")
        if not re.fullmatch(r"releases/[A-Za-z0-9_.\-+]+\.json", rel):
            raise UpdaterError("bad manifest name in catalog")
        return check_manifest(self.get_json(rel))


# ---------------------------------------------------------------- the game

def read_kord_state(game_dir):
    """Kord's launcher keeps the installed game version in .launcher/installed-state.json."""
    try:
        with open(os.path.join(game_dir, ".launcher", "installed-state.json"), "r", encoding="utf-8-sig") as f:
            d = json.load(f)
    except (OSError, ValueError):
        return None
    v = d.get("version") if isinstance(d, dict) else None
    if not isinstance(v, str):
        return None
    m = re.search(r"dev\.(\d+)", v)
    return {"version": v, "dev": int(m.group(1)) if m else None, "label": ("dev." + m.group(1)) if m else v}


def check_compat(manifest, kord):
    """-> ('ok'|'mismatch'|'unknown', installed label, label the release was built for)."""
    want = manifest["kord"].get("label", "?")
    if kord is None:
        return ("unknown", None, want)
    return ("ok" if kord["version"] in manifest["kord"]["supported"] else "mismatch", kord["label"], want)


def _dst(game_dir, rel):
    return os.path.join(game_dir, *rel.split("/"))


def scan(game_dir, manifest):
    """-> [(rel, 'ok'|'missing'|'different', file_entry)] for every file of the release."""
    out = []
    for f in manifest["files"]:
        rel = norm_rel(f["path"])
        p = _dst(game_dir, rel)
        if not os.path.isfile(p):
            st = "missing"
        elif os.path.getsize(p) != f["size"]:
            st = "different"
        else:
            st = "ok" if sha256_file(p) == f["sha256"] else "different"
        out.append((rel, st, f))
    return out


def read_installed(game_dir):
    try:
        with open(os.path.join(game_dir, ".coop", "installed.json"), "r", encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def _gone(game_dir, manifest):
    """Files that must go: installed by an older release and absent from this one (recorded hash), plus the explicit "remove" list. Only those still on disk."""
    newset = set(norm_rel(f["path"]) for f in manifest["files"])
    out = []
    seen = set()
    old = read_installed(game_dir)
    if old and isinstance(old.get("files"), dict):
        for r, h in old["files"].items():
            try:
                r = norm_rel(r)
            except UpdaterError:
                continue
            if r not in newset and r not in seen:
                seen.add(r)
                out.append((r, h))
    for r in manifest.get("remove", []):
        r = norm_rel(r)
        if r not in newset and r not in seen:
            seen.add(r)
            out.append((r, None))
    return [(r, h) for r, h in out if os.path.isfile(_dst(game_dir, r))]


def plan(game_dir, manifest):
    """What an install would do, without doing anything (the window shows the size before it starts)."""
    todo = [(rel, st, f["size"]) for rel, st, f in scan(game_dir, manifest) if st != "ok"]
    return {"todo": todo, "bytes": sum(s for _, _, s in todo), "remove": [r for r, _ in _gone(game_dir, manifest)]}


def default_runner(cmd):
    flags = 0x08000000 if os.name == "nt" else 0  # CREATE_NO_WINDOW
    p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", creationflags=flags)
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def patcher_status(game_dir, manifest, runner=None):
    """Dry run of the Kord-file patcher: 'ok' (Nothing to do) | 'needed' | 'problem' (anchors do not match) | 'none'."""
    name = manifest.get("patcher")
    if not name:
        return "none", ""
    script = os.path.join(game_dir, ".coop", "tools", name)
    code, out = (runner or default_runner)(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script, "-GameDir", game_dir, "-DryRun"])
    if code != 0:
        return "problem", out
    return ("ok" if "Nothing to do" in out else "needed"), out


def _fetch_tools(game_dir, source, manifest, progress, ctl):
    tdir = os.path.join(game_dir, ".coop", "tools")
    os.makedirs(tdir, exist_ok=True)
    for t in manifest.get("tools", []):
        p = os.path.join(tdir, t["name"])
        if os.path.isfile(p) and sha256_file(p) == t["sha256"]:
            continue
        source.get_blob(t["sha256"], t["size"], p, progress, ctl)


def _prune_dirs(root, d):
    root = os.path.abspath(root)
    d = os.path.abspath(d)
    while d != root and d.startswith(root + os.sep):
        try:
            os.rmdir(d)
        except OSError:
            break
        d = os.path.dirname(d)


def install(game_dir, source, manifest, progress=None, ctl=None, runner=None, patch=True, allow_other_version=False):
    """Install (or repair: it is the same thing) one release into the game folder.
    Order: check -> download everything into the cache -> check the files are not in use -> backup -> write/remove -> patcher.
    A network failure therefore never leaves the game half-changed. Everything is written to .coop\\update.log."""
    check_manifest(manifest)
    rid = manifest["id"]
    log_event(game_dir, operation="install", outcome="started", release=rid)
    try:
        with Lock(game_dir):
            res = _install(game_dir, source, manifest, progress or (lambda e: None), ctl, runner, patch, allow_other_version)
    except Cancelled:
        log_event(game_dir, operation="install", outcome="cancelled", release=rid)
        raise
    except UpdaterError as e:
        log_event(game_dir, operation="install", outcome="failed", release=rid, reason=str(e)[:300])
        raise
    log_event(game_dir, operation="install", outcome="completed", release=rid, changed=res["changed"], removed=len(res["removed"]), patcher=res["patcher"])
    return res


def _install(game_dir, source, manifest, emit, ctl, runner, patch, allow_other_version):
    status, have, want = check_compat(manifest, read_kord_state(game_dir))
    if status != "ok" and not allow_other_version:
        raise UpdaterError("game version %s, release built for %s" % (have or "unknown", want))
    state = os.path.join(game_dir, ".coop")
    cache = os.path.join(state, "cache")
    os.makedirs(cache, exist_ok=True)

    todo = [(rel, st, f) for rel, st, f in scan(game_dir, manifest) if st != "ok"]
    gone = _gone(game_dir, manifest)
    emit({"type": "plan", "files": len(todo), "bytes": sum(f["size"] for _, _, f in todo), "remove": len(gone)})
    for rel, st, f in todo:
        cp = os.path.join(cache, f["sha256"])
        if os.path.isfile(cp) and os.path.getsize(cp) == f["size"] and sha256_file(cp) == f["sha256"]:
            emit({"type": "bytes", "n": f["size"]})
            continue
        emit({"type": "download", "path": rel})
        source.get_blob(f["sha256"], f["size"], cp, emit, ctl)
        log_event(game_dir, operation="download", outcome="completed", asset=rel, source=source.last_base)
    _fetch_tools(game_dir, source, manifest, emit, ctl)

    for rel in [r for r, st, _ in todo if st == "different"] + [r for r, _ in gone]:  # a file of a running game cannot be replaced: say so before touching anything
        try:
            open(_dst(game_dir, rel), "r+b").close()
        except OSError:
            raise UpdaterError("file is in use (close the game): " + rel)

    box = {"dir": None}

    def backup_dir():
        if box["dir"] is None:
            box["dir"] = os.path.join(state, "backup", time.strftime("%Y%m%d-%H%M%S"))
        return box["dir"]

    for rel, st, f in todo:
        p = _dst(game_dir, rel)
        if st == "different":
            b = os.path.join(backup_dir(), *rel.split("/"))
            os.makedirs(os.path.dirname(b), exist_ok=True)
            shutil.copy2(p, b)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        tmp = p + ".coop_new"
        shutil.copyfile(os.path.join(cache, f["sha256"]), tmp)
        os.replace(tmp, p)
        emit({"type": "file", "path": rel})

    removed, kept = [], []
    for rel, h in gone:
        p = _dst(game_dir, rel)
        if h is not None and sha256_file(p) != h:
            kept.append(rel)  # the player changed it himself: leave it alone
            continue
        b = os.path.join(backup_dir(), "_removed", *rel.split("/"))
        os.makedirs(os.path.dirname(b), exist_ok=True)
        shutil.move(p, b)
        _prune_dirs(game_dir, os.path.dirname(p))
        removed.append(rel)
        emit({"type": "removed", "path": rel})

    pstat = ("none", "")
    if patch and manifest.get("patcher"):
        emit({"type": "patch"})
        script = os.path.join(state, "tools", manifest["patcher"])
        code, out = (runner or default_runner)(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script, "-GameDir", game_dir])
        pstat = ("ok" if code == 0 else "problem", out)
        log_event(game_dir, operation="patch", outcome="completed" if code == 0 else "failed", reason=out[-300:] if code else "")
    rec = {"release": manifest["id"], "kord": (read_kord_state(game_dir) or {}).get("version"),
           "installed_at": time.strftime("%Y-%m-%dT%H:%M:%S"), "files": dict((norm_rel(f["path"]), f["sha256"]) for f in manifest["files"]),
           "patcher": pstat[0]}
    with open(os.path.join(state, "installed.json"), "w", encoding="utf-8") as fh:
        json.dump(rec, fh, indent=1)
    keep = set(f["sha256"] for f in manifest["files"])
    for n in os.listdir(cache):  # the cache only keeps what the installed release needs
        if n not in keep:
            try:
                os.remove(os.path.join(cache, n))
            except OSError:
                pass
    return {"changed": len(todo), "backup": box["dir"], "removed": removed, "kept": kept, "patcher": pstat[0], "patcher_output": pstat[1]}


# ---------------------------------------------------------------- the updater itself

def parse_ver(s):
    return tuple(int(x) for x in re.findall(r"\d+", s)[:4])


def updater_update(catalog, current):
    """The updater entry of the catalog if it is newer than `current`, else None. Offered to the user, never forced."""
    u = catalog.get("updater")
    if isinstance(u, dict) and u.get("version") and parse_ver(u["version"]) > parse_ver(current):
        return u
    return None


def download_updater(source, u, dest_dir, progress=None, ctl=None):
    if not re.fullmatch(r"[A-Za-z0-9_.\-]+", str(u.get("name", ""))):
        raise UpdaterError("bad updater name")
    os.makedirs(dest_dir, exist_ok=True)
    dest = os.path.join(dest_dir, u["name"] + ".new")
    source.get_blob(u["sha256"], u["size"], dest, progress, ctl)
    return dest


def apply_self_update(current_exe, new_file):
    """Windows lets a running exe be renamed but not overwritten: current -> current.old, new -> current. The window then restarts it."""
    old = current_exe + ".old"
    if os.path.exists(old):
        os.remove(old)
    os.replace(current_exe, old)
    try:
        os.replace(new_file, current_exe)
    except OSError:
        os.replace(old, current_exe)
        raise
    return current_exe


def cleanup_old(current_exe):
    try:
        os.remove(current_exe + ".old")
    except OSError:
        pass


def fresh_process_env(environ):
    """COOP: environment for starting this exe again after a self-update. A onefile PyInstaller exe started with the variables of the running
    one reuses its unpacked folder (_MEI...), and that folder is deleted when the old process exits: in 1.0.1 the new window then had no
    base_library.zip and showed 'no connection' and 'game not found'. These variables make the new exe start as a fresh program."""
    env = {k: v for k, v in environ.items() if not k.upper().startswith("_PYI_") and k.upper() != "_MEIPASS2"}
    env["PYINSTALLER_RESET_ENVIRONMENT"] = "1"
    return env
