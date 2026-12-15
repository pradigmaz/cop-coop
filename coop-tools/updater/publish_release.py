"""Publish a co-op release to the `coop-release` branch (runs on the developer PC, needs git).
Example:
  python publish_release.py --pack B:\\dev\\coop-out\\coop-pack --id v0.11.0-alpha --kord 2026.12.14-dev.148 --notes "alpha 11" --no-push
Without --no-push it also pushes: ONE orphan commit replaces the branch (force push), so old binaries never pile up in the history.
The working tree of the branch is kept in --tree (default B:\\dev\\coop-out\\release-tree) so the next publish knows the previous releases."""
import argparse
import os
import shutil
import stat
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from coopupd.publish import build_release  # noqa: E402

TRAILERS = ("Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>\n"
            "Claude-Session: https://claude.ai/code/session_01GZF3ujh3tgefectnjjohit\n")


def git(args, cwd, check=True):
    r = subprocess.run(["git", "-c", "core.autocrlf=false", "-c", "core.safecrlf=false"] + args, cwd=cwd, capture_output=True, text=True)
    if check and r.returncode != 0:
        raise SystemExit("git %s failed:\n%s%s" % (" ".join(args), r.stdout, r.stderr))
    return r


def identity():
    """COOP: the temporary repository of a publish has no git identity (a fresh `git init` knows nothing, and the PC may have no global one).
    Take the author of the developer repository this script lies in; the global git config of the PC is never touched."""
    here = os.path.dirname(os.path.abspath(__file__))
    out = []
    for key in ("user.name", "user.email"):
        value = git(["config", key], here, check=False).stdout.strip()
        if not value:
            raise SystemExit("git has no %s for the repository around %s. Set it there (git config %s \"...\") and run again." % (key, here, key))
        out.append("%s=%s" % (key, value))
    return out


def _rm(func, path, exc):
    os.chmod(path, stat.S_IWRITE)
    func(path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--pack", required=True)
    ap.add_argument("--id", required=True)
    ap.add_argument("--kord", required=True, help="full Kord version, e.g. 2026.12.14-dev.148")
    ap.add_argument("--extra-kord", nargs="*", default=[], help="other Kord versions this release is known to work with")
    ap.add_argument("--notes", default="")
    ap.add_argument("--keep", type=int, default=8)
    ap.add_argument("--tree", default=r"B:\dev\coop-out\release-tree")
    ap.add_argument("--remote", action="append", help="git remote URL to push to; repeat for mirrors (the first one is also where the published branch is read from). Default: GitHub")
    ap.add_argument("--mirror-base", action="append", help="raw-file base URL of a mirror, written into latest.json for the updater; repeat. Keeps the old list when not given")
    ap.add_argument("--remove", nargs="*", default=[], help="paths (relative to the game folder) of files of older versions that must be removed")
    ap.add_argument("--updater-exe")
    ap.add_argument("--updater-version")
    ap.add_argument("--no-push", action="store_true")
    a = ap.parse_args()
    remotes = a.remote or ["https://github.com/sirhimus/cop-coop.git"]
    up = {"version": a.updater_version, "exe": a.updater_exe} if a.updater_exe else None
    if up and not up["version"]:
        raise SystemExit("--updater-exe needs --updater-version")
    if not os.path.isfile(os.path.join(a.tree, "latest.json")):  # first run on this PC: take what is already published
        tmp = tempfile.mkdtemp()
        r = git(["clone", "--depth", "1", "--branch", "coop-release", remotes[0], os.path.join(tmp, "c")], tmp, check=False)
        if r.returncode == 0:
            shutil.rmtree(os.path.join(tmp, "c", ".git"), onerror=_rm)
            shutil.copytree(os.path.join(tmp, "c"), a.tree, dirs_exist_ok=True)
            print("took the published branch as the starting point")
        else:
            print("no coop-release branch yet: starting empty")
        shutil.rmtree(tmp, onerror=_rm)
    s = build_release(a.pack, a.tree, a.id, a.kord, a.notes, a.keep, up, a.extra_kord, a.remove, a.mirror_base)
    print("tree: %s" % a.tree)
    print("files in release: %(files)d, new blobs: %(new_blobs)d (%(new_bytes)d bytes), removed blobs: %(removed_blobs)d" % s)
    print("kept releases: %s; dropped: %s; tree size: %.1f MB" % (", ".join(s["kept_releases"]), ", ".join(s["dropped_releases"]) or "-", s["tree_bytes"] / 1048576.0))
    if a.no_push:
        print("--no-push: nothing sent. Look at the tree, then run again without --no-push.")
        return
    ident = identity()  # before any work is done: a missing identity must stop the run early and say why
    work = tempfile.mkdtemp()
    try:
        shutil.copytree(a.tree, work, dirs_exist_ok=True)
        git(["init", "-b", "coop-release"], work)
        git(["add", "-A"], work)
        git(["-c", ident[0], "-c", ident[1], "commit", "-m", "coop-release: %s (%s)\n\n%s" % (a.id, a.kord, TRAILERS)], work)
        failed = []
        for rem in remotes:
            r = git(["push", "--force", rem, "HEAD:refs/heads/coop-release"], work, check=False)
            if r.returncode == 0:
                print("PUSHED to %s: coop-release now holds one commit with %s" % (rem, ", ".join(s["kept_releases"])))
            else:
                failed.append(rem)
                print("PUSH FAILED to %s:\n%s%s" % (rem, r.stdout, r.stderr))
        if failed:
            raise SystemExit("not pushed: " + ", ".join(failed))
    finally:
        shutil.rmtree(work, onerror=_rm)


if __name__ == "__main__":
    main()
