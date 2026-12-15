"""Core of the co-op updater (no UI, stdlib only). All messages are English codes/ASCII; the window translates them.

Layout of the `coop-release` branch (written by publish.py, read here):
  latest.json                  catalog: {"schema":1, "latest":"v0.11.0-alpha",
                                 "updater":{"version","name","sha256","size"} (optional),
                                 "releases":[{"id","kord":[full versions supported],"kord_label":"dev.148","manifest":"releases/<id>.json","created","notes"}, ...newest first]}
  releases/<id>.json           manifest of one release: {"schema":1,"id","created","kord":{"supported":[...],"label"},
                                 "files":[{"path":"bin/xrGame.dll","size","sha256"}], "tools":[{"name","size","sha256"}], "patcher":"apply_coop_patch.ps1","notes"}
  blobs/<sha256[:2]>/<sha256>  the bytes of every file/tool/updater exe (content addressed, never changes)
  .gitattributes               "* -text": git must not touch line endings, or the hashes would break
On the player's machine: <game>\\.coop\\installed.json, cache\\<sha256>, backup\\<time>\\<path>, tools\\<name>.
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import time
import urllib.error
import urllib.request

DEFAULT_BASE = "https://raw.githubusercontent.com/sirhimus/cop-coop/coop-release/"
UA = "CoopUpdater/1"
CHUNK = 256 * 1024


class UpdaterError(Exception):
    """A problem the window shows to the user as text (args[0] is an English code/message)."""


class Cancelled(UpdaterError):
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
    return m


class Source:
    """Where the release comes from: an http(s) base URL (GitHub raw by default)."""

    def __init__(self, base=DEFAULT_BASE, timeout=30, retries=3):
        self.base = base if base.endswith("/") else base + "/"
        self.timeout = timeout
        self.retries = retries

    def _open(self, rel):
        req = urllib.request.Request(self.base + rel, headers={"User-Agent": UA, "Cache-Control": "no-cache"})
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
                time.sleep(min(2 ** attempt, 4))
        raise UpdaterError("network error on %s: %s" % (what, last))

    def get_json(self, rel):
        def go():
            with self._open(rel) as r:
                return json.loads(r.read().decode("utf-8"))
        return self._retry(rel, go)

    def get_blob(self, sha, size, dest, progress=None, cancel=None):
        """Download one blob to `dest`, verifying size and sha256. `dest` appears only when it is correct."""
        tmp = dest + ".part"

        def go():
            h = hashlib.sha256()
            n = 0
            with self._open(blob_rel(sha)) as r, open(tmp, "wb") as out:
                while True:
                    if cancel is not None and cancel.is_set():
                        raise Cancelled("cancelled")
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
            os.replace(tmp, dest)

        try:
            self._retry("blob " + sha[:12], go)
        except UpdaterError as e:
            if os.path.exists(tmp):
                os.remove(tmp)
            if "checksum mismatch" in str(e):
                raise UpdaterError("corrupted download (checksum mismatch): " + sha[:12])
            raise
        except Cancelled:
            if os.path.exists(tmp):
                os.remove(tmp)
            raise

    def catalog(self):
        c = self.get_json("latest.json")
        if not isinstance(c, dict) or c.get("schema") != 1 or not isinstance(c.get("releases"), list):
            raise UpdaterError("bad latest.json")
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


def default_runner(cmd):
    flags = 0x08000000 if os.name == "nt" else 0  # CREATE_NO_WINDOW
    p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", creationflags=flags)
    return p.returncode, (p.stdout or "") + (p.stderr or "")


def patcher_status(game_dir, manifest, runner=None):
    """Dry run of Kord-file patcher: 'ok' (Nothing to do) | 'needed' | 'problem' (anchors do not match) | 'none'."""
    name = manifest.get("patcher")
    if not name:
        return "none", ""
    script = os.path.join(game_dir, ".coop", "tools", name)
    code, out = (runner or default_runner)(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script, "-GameDir", game_dir, "-DryRun"])
    if code != 0:
        return "problem", out
    return ("ok" if "Nothing to do" in out else "needed"), out


def _fetch_tools(game_dir, source, manifest, progress, cancel):
    tdir = os.path.join(game_dir, ".coop", "tools")
    os.makedirs(tdir, exist_ok=True)
    for t in manifest.get("tools", []):
        p = os.path.join(tdir, t["name"])
        if os.path.isfile(p) and sha256_file(p) == t["sha256"]:
            continue
        source.get_blob(t["sha256"], t["size"], p, progress, cancel)


def install(game_dir, source, manifest, progress=None, cancel=None, runner=None, patch=True, allow_other_version=False):
    """Install (or repair: it is the same thing) one release into the game folder.
    Order: check -> download everything into the cache -> check the files are not in use -> backup -> write -> patcher.
    A network failure therefore never leaves the game half-changed."""
    emit = progress or (lambda e: None)
    check_manifest(manifest)
    status, have, want = check_compat(manifest, read_kord_state(game_dir))
    if status != "ok" and not allow_other_version:
        raise UpdaterError("game version %s, release built for %s" % (have or "unknown", want))
    state = os.path.join(game_dir, ".coop")
    cache = os.path.join(state, "cache")
    os.makedirs(cache, exist_ok=True)

    todo = [(rel, st, f) for rel, st, f in scan(game_dir, manifest) if st != "ok"]
    emit({"type": "plan", "files": len(todo), "bytes": sum(f["size"] for _, _, f in todo)})
    for rel, st, f in todo:
        cp = os.path.join(cache, f["sha256"])
        if os.path.isfile(cp) and os.path.getsize(cp) == f["size"] and sha256_file(cp) == f["sha256"]:
            emit({"type": "bytes", "n": f["size"]})
            continue
        emit({"type": "download", "path": rel})
        source.get_blob(f["sha256"], f["size"], cp, emit, cancel)
    _fetch_tools(game_dir, source, manifest, emit, cancel)

    for rel, st, f in todo:  # a DLL of a running game cannot be replaced: say so before touching anything
        p = _dst(game_dir, rel)
        if st == "different":
            try:
                open(p, "r+b").close()
            except OSError:
                raise UpdaterError("file is in use (close the game): " + rel)
    bdir = None
    for rel, st, f in todo:
        p = _dst(game_dir, rel)
        if st == "different":
            if bdir is None:
                bdir = os.path.join(state, "backup", time.strftime("%Y%m%d-%H%M%S"))
            b = os.path.join(bdir, *rel.split("/"))
            os.makedirs(os.path.dirname(b), exist_ok=True)
            shutil.copy2(p, b)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        tmp = p + ".coop_new"
        shutil.copyfile(os.path.join(cache, f["sha256"]), tmp)
        os.replace(tmp, p)
        emit({"type": "file", "path": rel})

    pstat = ("none", "")
    if patch and manifest.get("patcher"):
        emit({"type": "patch"})
        script = os.path.join(state, "tools", manifest["patcher"])
        code, out = (runner or default_runner)(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script, "-GameDir", game_dir])
        pstat = ("ok" if code == 0 else "problem", out)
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
    return {"changed": len(todo), "backup": bdir, "patcher": pstat[0], "patcher_output": pstat[1]}


def read_installed(game_dir):
    try:
        with open(os.path.join(game_dir, ".coop", "installed.json"), "r", encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


# ---------------------------------------------------------------- the updater itself

def parse_ver(s):
    return tuple(int(x) for x in re.findall(r"\d+", s)[:4])


def updater_update(catalog, current):
    """The updater entry of the catalog if it is newer than `current`, else None. Offered to the user, never forced."""
    u = catalog.get("updater")
    if isinstance(u, dict) and u.get("version") and parse_ver(u["version"]) > parse_ver(current):
        return u
    return None


def download_updater(source, u, dest_dir, progress=None, cancel=None):
    if not re.fullmatch(r"[A-Za-z0-9_.\-]+", str(u.get("name", ""))):
        raise UpdaterError("bad updater name")
    os.makedirs(dest_dir, exist_ok=True)
    dest = os.path.join(dest_dir, u["name"] + ".new")
    source.get_blob(u["sha256"], u["size"], dest, progress, cancel)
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
