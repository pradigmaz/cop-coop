"""Publisher (runs on the developer PC): turns the output of make_coop_pack.ps1 into the tree of the `coop-release` branch.
Format of the tree: see the docstring of coopupd/core.py. The tree keeps the last `keep` releases (default 8); blobs nobody uses are removed."""
import json
import os
import re
import shutil
import time

from .core import blob_rel, norm_rel, sha256_file

ID_RE = re.compile(r"^v\d+\.\d+\.\d+(-[A-Za-z0-9.]+)?$")


def kord_label(version):
    m = re.search(r"dev\.(\d+)", version)
    return ("dev." + m.group(1)) if m else version


def _put_blob(tree, src):
    sha = sha256_file(src)
    dst = os.path.join(tree, *blob_rel(sha).split("/"))
    new = not os.path.isfile(dst)
    if new:
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copyfile(src, dst)
    return sha, os.path.getsize(src), new


def _read_json(p, default):
    try:
        with open(p, "r", encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def _write_json(p, d):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8", newline="\n") as f:
        json.dump(d, f, indent=1, ensure_ascii=False)
        f.write("\n")


def build_release(pack_dir, tree, release_id, kord_version, notes="", keep=8, updater=None, extra_kord=(), remove=(), mirrors=None):
    """pack_dir: <pack>\\game\\... (files for the game folder) and <pack>\\<patcher>.ps1. tree: the working folder of the branch.
    updater: {"version": "1.0.0", "exe": path} to publish a new updater exe, or None to keep the old entry.
    remove: files of older versions that must disappear from the game (relative paths). mirrors: https raw base URLs of the mirrors, or None to keep the old list."""
    if not ID_RE.match(release_id):
        raise ValueError("release id must look like v0.11.0-alpha: %r" % release_id)
    game = os.path.join(pack_dir, "game")
    if not os.path.isdir(game):
        raise ValueError("no game folder in the pack: " + game)
    os.makedirs(tree, exist_ok=True)
    added = 0
    added_bytes = 0
    files = []
    for dp, dn, fn in os.walk(game):
        for n in sorted(fn):
            full = os.path.join(dp, n)
            rel = norm_rel(os.path.relpath(full, game).replace(os.sep, "/"))
            sha, size, new = _put_blob(tree, full)
            files.append({"path": rel, "size": size, "sha256": sha})
            added += new
            added_bytes += size if new else 0
    files.sort(key=lambda f: f["path"])
    tools = []
    patcher = None
    p = os.path.join(pack_dir, "apply_coop_patch.ps1")
    if os.path.isfile(p):
        sha, size, new = _put_blob(tree, p)
        tools.append({"name": "apply_coop_patch.ps1", "size": size, "sha256": sha})
        patcher = "apply_coop_patch.ps1"
        added += new
        added_bytes += size if new else 0
    supported = [kord_version] + [v for v in extra_kord if v != kord_version]
    remove = [norm_rel(r) for r in remove]
    if mirrors is not None and any(not str(m).startswith("https://") for m in mirrors):
        raise ValueError("mirrors must be https URLs")
    created = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    manifest = {"schema": 1, "id": release_id, "created": created, "notes": notes,
                "kord": {"supported": supported, "label": kord_label(kord_version)},
                "files": files, "tools": tools, "patcher": patcher}
    if remove:
        manifest["remove"] = remove
    _write_json(os.path.join(tree, "releases", release_id + ".json"), manifest)

    cat = _read_json(os.path.join(tree, "latest.json"), {"schema": 1, "releases": []})
    entry = {"id": release_id, "kord": supported, "kord_label": kord_label(kord_version),
             "manifest": "releases/%s.json" % release_id, "created": created, "notes": notes}
    rel = [e for e in cat.get("releases", []) if e.get("id") != release_id]
    rel.insert(0, entry)
    dropped = rel[keep:]
    rel = rel[:keep]
    cat.update({"schema": 1, "latest": rel[0]["id"], "releases": rel})
    for e in dropped:
        try:
            os.remove(os.path.join(tree, "releases", e["id"] + ".json"))
        except OSError:
            pass
    if mirrors is not None:
        cat["mirrors"] = list(mirrors)
    if updater:
        sha, size, new = _put_blob(tree, updater["exe"])
        cat["updater"] = {"version": updater["version"], "name": os.path.basename(updater["exe"]), "size": size, "sha256": sha}
        added += new
        added_bytes += size if new else 0
    _write_json(os.path.join(tree, "latest.json"), cat)
    with open(os.path.join(tree, ".gitattributes"), "w", newline="\n") as f:
        f.write("* -text\n")  # blobs are hashed byte for byte: git must never change line endings

    used = set()
    for e in rel:
        m = _read_json(os.path.join(tree, "releases", e["id"] + ".json"), {})
        used.update(x["sha256"] for x in m.get("files", []) + m.get("tools", []))
    if cat.get("updater"):
        used.add(cat["updater"]["sha256"])
    removed = 0
    broot = os.path.join(tree, "blobs")
    for dp, dn, fn in os.walk(broot):
        for n in fn:
            if n not in used:
                os.remove(os.path.join(dp, n))
                removed += 1
    for d in os.listdir(broot) if os.path.isdir(broot) else []:
        dd = os.path.join(broot, d)
        if os.path.isdir(dd) and not os.listdir(dd):
            os.rmdir(dd)
    total = sum(os.path.getsize(os.path.join(dp, n)) for dp, _, fn in os.walk(tree) for n in fn)
    return {"files": len(files), "new_blobs": added, "new_bytes": added_bytes, "removed_blobs": removed,
            "kept_releases": [e["id"] for e in rel], "dropped_releases": [e["id"] for e in dropped], "tree_bytes": total}
