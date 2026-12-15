"""Logic of the updater window WITHOUT Qt: settings, finding the game folder, the state of the installed co-op, Russian texts.
Kept apart from the window so it can be tested without a screen (tests/test_service.py)."""
import json
import os
import re

from . import __version__, core

APP = "CoopUpdater"


def data_dir():
    base = os.environ.get("APPDATA") or os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, APP)


class Settings:
    """A tiny json file in %APPDATA%\\CoopUpdater (the chosen game folder)."""

    def __init__(self, path=None):
        self.path = path or os.path.join(data_dir(), "settings.json")
        self.d = {}
        try:
            with open(self.path, "r", encoding="utf-8") as f:
                d = json.load(f)
            if isinstance(d, dict):
                self.d = d
        except (OSError, ValueError):
            pass

    def get(self, key, default=None):
        return self.d.get(key, default)

    def set(self, key, value):
        self.d[key] = value
        try:
            os.makedirs(os.path.dirname(self.path), exist_ok=True)
            with open(self.path, "w", encoding="utf-8") as f:
                json.dump(self.d, f, indent=1, ensure_ascii=False)
        except OSError:
            pass


def is_game_dir(p):
    """A folder of the game: Kord's launcher state or the engine exe is there."""
    return bool(p) and os.path.isdir(p) and (os.path.isfile(os.path.join(p, ".launcher", "installed-state.json"))
                                              or os.path.isfile(os.path.join(p, "bin", "xrEngine.exe")))


def find_game(cli_dir=None, settings=None, exe_dir=None):
    """Order: the --game argument, the folder the updater lies in (next to Kord's launcher), the folder chosen last time."""
    for p in (cli_dir, exe_dir, settings.get("game_dir") if settings else None):
        if is_game_dir(p):
            return os.path.abspath(p)
    return None


# ---------------------------------------------------------------- texts

def fmt_size(n):
    if n >= 1 << 20:
        return ("%.1f МБ" % (n / (1 << 20))).replace(".", ",")
    if n >= 1 << 10:
        return "%d КБ" % round(n / 1024)
    return "%d Б" % n


def label_of(release_id, kord_label):
    return "%s (%s)" % (release_id, kord_label) if kord_label else release_id


def human(msg):
    """Core messages are English codes; the window shows them in Russian. The raw text is always in .coop\\update.log."""
    m = str(msg)
    if m == "cancelled":
        return "Отменено. В игре ничего не изменено."
    if m.startswith("another updater"):
        return "В этой папке игры уже работает другой апдейтер. Закройте его и повторите."
    g = re.match(r"game version (\S+), release built for (\S+)", m)
    if g:
        return "Версия игры %s не подходит: этот выпуск собран для %s." % (g.group(1), g.group(2))
    if m.startswith("file is in use"):
        return "Файл занят. Закройте игру и лаунчер Корда и повторите: " + m.split(":", 1)[-1].strip()
    if m.startswith("all sources failed") or m.startswith("network error"):
        return "Не удалось связаться с сервером обновлений. Проверьте интернет: апдейтер уже пробовал и запасные зеркала."
    if m.startswith("not found on the server"):
        return "Файл не найден на сервере (возможно, выпуск ещё публикуется). Повторите позже."
    if m.startswith("corrupted download"):
        return "Файл скачался с ошибкой (не сошлась контрольная сумма). Повторите."
    if m.startswith(("unsafe path", "bad manifest", "unknown manifest", "bad latest", "bad sha256", "bad tool", "bad updater")):
        return "Данные на сервере повреждены или новее этого апдейтера. Ничего не установлено."
    if m.startswith("unexpected:"):
        return "Неожиданная ошибка: " + m[len("unexpected:"):].strip()
    return "Ошибка: " + m


def _dev(label):
    g = re.search(r"dev\.(\d+)", label or "")
    return int(g.group(1)) if g else None


# ---------------------------------------------------------------- state of the installed co-op

def installed_label(inst, releases):
    """'v0.11.0-alpha (dev.148)' for installed.json, or None."""
    if not inst:
        return None
    rid = inst.get("release")
    for r in releases or []:
        if r.get("id") == rid:
            return label_of(rid, r.get("kord_label"))
    g = _dev(inst.get("kord") or "")
    return label_of(rid, "dev.%d" % g if g is not None else None)


def check_status(game_dir, source, runner=None):
    """Everything the window needs, in one dict. Touches nothing in the game; does only reads (and the patcher DRY run).
    state: offline | not_installed | update | ok | repair | patch | patch_problem | mismatch"""
    st = {"state": "offline", "error": "", "kord": core.read_kord_state(game_dir), "installed": core.read_installed(game_dir),
          "releases": [], "latest": None, "manifest": None, "plan": None, "patcher": ("none", ""), "updater": None, "mismatch": None}
    st["installed_label"] = None
    try:
        cat = source.catalog()
        st["releases"] = cat["releases"]
        st["updater"] = core.updater_update(cat, __version__)
        st["installed_label"] = installed_label(st["installed"], st["releases"])
        entry = next((r for r in cat["releases"] if r.get("id") == cat.get("latest")), cat["releases"][0] if cat["releases"] else None)
        if entry is None:
            raise core.UpdaterError("bad latest.json")
        st["latest"] = entry
        man = source.manifest(entry)
        st["manifest"] = man
    except core.UpdaterError as e:
        st["error"] = str(e)
        st["installed_label"] = installed_label(st["installed"], st["releases"])
        return st
    st["latest_label"] = label_of(entry["id"], entry.get("kord_label"))
    compat, have, want = core.check_compat(man, st["kord"])
    if compat != "ok":
        hd, wd = (st["kord"] or {}).get("dev"), _dev(want)
        kind = "unknown" if compat == "unknown" else ("older" if hd is not None and wd is not None and hd < wd else "newer")
        st["mismatch"] = (kind, have, want)
        st["state"] = "mismatch"
        return st
    st["plan"] = core.plan(game_dir, man)
    inst = st["installed"]
    if not inst:
        st["state"] = "not_installed"
    elif inst.get("release") != entry["id"]:
        st["state"] = "update"
    elif st["plan"]["todo"]:
        st["state"] = "repair"
    else:
        st["state"] = "ok"
        if man.get("patcher") and os.path.isfile(os.path.join(game_dir, ".coop", "tools", man["patcher"])):
            try:
                st["patcher"] = core.patcher_status(game_dir, man, runner)
            except OSError:
                st["patcher"] = ("none", "")
            if st["patcher"][0] == "needed":
                st["state"] = "patch"
            elif st["patcher"][0] == "problem":
                st["state"] = "patch_problem"
    return st


def describe(st):
    """Texts and the main button for a state: {title, text, tone ok|warn|bad|info, action install|repair|retry|None, button, restore}."""
    s = st["state"]
    have = st.get("installed_label")
    size = fmt_size(st["plan"]["bytes"]) if st.get("plan") else ""
    new = st.get("latest_label", "")
    if s == "offline":
        return {"title": "Нет связи с сервером обновлений", "tone": "warn", "action": "retry", "button": "Повторить", "restore": False,
                "text": (("Установлено: %s. " % have) if have else "") + "Проверьте интернет и нажмите «Повторить». Апдейтер сам пробует запасные зеркала."}
    if s == "mismatch":
        kind, h, w = st["mismatch"]
        if kind == "older":
            text = "Игра на версии %s, а кооп-аддон собран для %s. Обновите игру лаунчером Корда, затем вернитесь сюда." % (h, w)
        elif kind == "newer":
            text = "Игра на версии %s, а кооп-аддон пока собран для %s. Подождите нового выпуска кооп-аддона: до тех пор устанавливать нельзя, чтобы не сломать игру." % (h, w)
        else:
            text = "Не удаётся определить версию игры (нет файла .launcher\\installed-state.json). Проверьте, что выбрана папка игры, установленной лаунчером Корда."
        return {"title": "Версия игры не подходит", "tone": "bad", "action": None, "button": "Установить", "restore": False, "text": text}
    if s == "not_installed":
        return {"title": "Кооп-аддон не установлен", "tone": "info", "action": "install", "button": "Установить", "restore": False,
                "text": "Будет установлена версия %s. Скачать: %s. Заменяемые файлы игры сохранятся в резервную копию." % (new, size)}
    if s == "update":
        return {"title": "Доступно обновление", "tone": "info", "action": "install", "button": "Обновить", "restore": True,
                "text": "Установлено: %s. Доступно: %s. Скачать: %s." % (have, new, size)}
    if s == "repair":
        return {"title": "Файлы кооп-аддона изменились", "tone": "warn", "action": "repair", "button": "Восстановить", "restore": False,
                "text": "Часть файлов отличается от выпуска (например, их заменил лаунчер Корда). Нажмите «Восстановить»: скачать %s." % size}
    if s == "patch":
        return {"title": "Нужно заново применить патч", "tone": "warn", "action": "repair", "button": "Восстановить", "restore": False,
                "text": "Лаунчер Корда вернул часть его файлов, которые мы меняем. Нажмите «Восстановить»: патч применится заново."}
    if s == "patch_problem":
        return {"title": "Патч не подходит к файлам игры", "tone": "bad", "action": "repair", "button": "Восстановить", "restore": False,
                "text": "Патч не смог проверить файлы игры. Возможно, игра изменилась. Нажмите «Восстановить»; если не поможет, пришлите файл .coop\\update.log."}
    return {"title": "Всё актуально", "tone": "ok", "action": None, "button": "Установить", "restore": True,
            "text": "Установлена последняя версия: %s. Файлы на месте, патч применён." % have}
