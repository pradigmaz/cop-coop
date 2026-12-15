"""The window of the co-op updater (PySide6 / Qt). Everything that decides something lives in service.py and core.py;
this file only draws it and runs the long jobs in a thread. Nothing is installed or downloaded without a click on a button."""
import collections
import os
import subprocess
import sys
import tempfile
import time
import traceback

from PySide6.QtCore import QLockFile, QSize, QThread, Qt, QTimer, QUrl, Signal
from PySide6.QtGui import QDesktopServices, QPainter, QPixmap
from PySide6.QtWidgets import (QApplication, QButtonGroup, QFileDialog, QFrame, QGridLayout, QHBoxLayout, QLabel, QListWidget,
                               QListWidgetItem, QMessageBox, QProgressBar, QPushButton, QSizePolicy, QStackedWidget, QVBoxLayout, QWidget)

from . import NAME, THREAD_URL, __version__, core, icon, service

TITLE = "Chronicles of Pripyat: Co-op Updater"

QSS = """
* { font-family: "Segoe UI", "Lato", sans-serif; font-size: 13px; color: #e4e6eb; }
QWidget#root { background: #14161b; }
QFrame#nav { background: #0f1115; border: none; }
QLabel#brand { font-size: 17px; font-weight: 700; color: #f1f2f4; }
QLabel#brandsub { color: #7d8390; font-size: 11px; }
QPushButton#navbtn { text-align: left; padding: 11px 18px; border: none; border-left: 3px solid transparent; background: transparent; color: #9aa0ac; border-radius: 0; }
QPushButton#navbtn:hover { background: #171a20; color: #e4e6eb; }
QPushButton#navbtn:checked { background: #1b1f27; border-left: 3px solid #d9a441; color: #ffffff; font-weight: 600; }
QLabel#title { font-size: 22px; font-weight: 700; color: #ffffff; }
QLabel#h2 { font-size: 19px; font-weight: 700; color: #ffffff; }
QLabel#hd { font-size: 15px; font-weight: 700; color: #ffffff; }
QLabel#muted { color: #8c92a0; }
QLabel#key { color: #7d8390; }
QFrame#card { background: #1a1d24; border: 1px solid #272b35; border-radius: 10px; }
QFrame#banner { background: #2b2412; border: 1px solid #6e5720; border-radius: 8px; }
QLabel#st_ok { font-size: 20px; font-weight: 700; color: #62c370; }
QLabel#st_info { font-size: 20px; font-weight: 700; color: #e7b64f; }
QLabel#st_warn { font-size: 20px; font-weight: 700; color: #e7b64f; }
QLabel#st_bad { font-size: 20px; font-weight: 700; color: #ec6b62; }
QLabel#err { color: #ec6b62; }
QPushButton { background: #252932; border: 1px solid #343a47; padding: 9px 18px; border-radius: 6px; }
QPushButton:hover { background: #2d323d; }
QPushButton:disabled { background: #1d2027; color: #5d6370; border: 1px solid #272b35; }
QPushButton#primary { background: #d9a441; border: 1px solid #d9a441; color: #15171c; font-weight: 700; padding: 10px 26px; }
QPushButton#primary:hover { background: #e6b350; }
QPushButton#outline { background: transparent; border: 1px solid #d9a441; color: #e7b64f; padding: 10px 26px; }
QPushButton#outline:hover { background: #2b2412; }
QPushButton#outline:disabled { border: 1px solid #3a3d45; color: #6b707b; }
QFrame#sep { background: #272b35; }
QPushButton#primary:disabled { background: #3a3d45; border: 1px solid #3a3d45; color: #80858f; }
QProgressBar { background: #252932; border: none; border-radius: 5px; min-height: 10px; max-height: 10px; }
QProgressBar::chunk { background: #d9a441; border-radius: 5px; }
QListWidget { background: #1a1d24; border: 1px solid #272b35; border-radius: 8px; padding: 4px; outline: none; }
QListWidget::item { padding: 10px 12px; border-radius: 6px; }
QListWidget::item:selected { background: #2a2f3a; color: #ffffff; }
QMessageBox, QDialog { background: #1a1d24; }
"""


def crash_log(text):
    try:
        d = service.data_dir()
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "crash.log"), "a", encoding="utf-8") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + text + "\n")
    except OSError:
        pass


BANNER_H = 170      # COOP: comfortable height of the home banner (logical px)
BANNER_MIN_H = 72   # COOP: the banner shrinks to this when the window is low
BANNER_MAX_H = 230  # COOP: and grows to this in a tall window


class Banner(QWidget):
    """COOP: the picture of the project on the home page. Always centred, scaled to the free space with its proportions kept
    (never larger than the file itself), redrawn at the real pixel size of the screen so it is sharp at 125-200% Windows scaling."""

    def __init__(self, pixmap, text):
        super().__init__()
        self._src = pixmap
        self._cache = (None, None)
        self.setMinimumHeight(BANNER_MIN_H)
        self.setMaximumHeight(BANNER_MAX_H)
        self.setSizePolicy(QSizePolicy.Expanding, QSizePolicy.Expanding)
        self.setToolTip(text)
        self.setAccessibleName(text)

    def sizeHint(self):
        return QSize(int(BANNER_H * self._src.width() / self._src.height()), BANNER_H)

    def target_size(self):
        k = min(self.width() / self._src.width(), self.height() / self._src.height(), 1.0)
        return max(1, int(self._src.width() * k)), max(1, int(self._src.height() * k))

    def paintEvent(self, _event):
        tw, th = self.target_size()
        dpr = self.devicePixelRatioF()
        key = (tw, th, dpr)
        if self._cache[0] != key:
            pm = self._src.scaled(max(1, int(tw * dpr)), max(1, int(th * dpr)), Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
            pm.setDevicePixelRatio(dpr)
            self._cache = (key, pm)
        p = QPainter(self)
        p.drawPixmap((self.width() - tw) // 2, (self.height() - th) // 2, self._cache[1])
        p.end()


def asset(name):
    """A picture bundled with the program: coopupd/assets/<name> (inside the exe PyInstaller unpacks it to _MEIPASS)."""
    if getattr(sys, "_MEIPASS", None):
        return os.path.join(sys._MEIPASS, "coopupd", "assets", name)
    return os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets", name)


class Worker(QThread):
    """Runs one job (check, install, download of the updater) off the window thread and reports back by signals."""
    event = Signal(object)
    done = Signal(object)
    failed = Signal(str)

    def __init__(self, fn, parent=None):
        super().__init__(parent)
        self.fn = fn

    def run(self):
        try:
            res = self.fn(self.event.emit)
        except core.Cancelled:
            self.failed.emit("cancelled")
        except core.UpdaterError as e:
            self.failed.emit(str(e))
        except Exception as e:  # a bug or an OS error: the window must not die silently
            crash_log(traceback.format_exc())
            self.failed.emit("unexpected: %s: %s" % (type(e).__name__, e))
        else:
            self.done.emit(res)


def label(text="", name=None, wrap=False):
    w = QLabel(text)
    if name:
        w.setObjectName(name)
    w.setWordWrap(wrap)
    return w


class WrapLabel(QLabel):
    """COOP: a word-wrapped label inside a card that is centred by alignment was squeezed below the height its text needs
    (the last line was clipped on a laptop whose font breaks the lines differently). It keeps the height needed at its real width."""
    def resizeEvent(self, e):
        super().resizeEvent(e)
        h = self.heightForWidth(self.width())
        if h > 0 and h != self.minimumHeight():
            self.setMinimumHeight(h)


def wrap_label(text="", name=None, wrap=True):  # COOP: label() for text that must never be clipped
    w = WrapLabel(text)
    if name:
        w.setObjectName(name)
    w.setWordWrap(wrap)
    return w


class MainWindow(QWidget):
    def __init__(self, game_dir, source, settings, runner=None, exe_path=None):
        super().__init__()
        self.setObjectName("root")
        self.setWindowTitle(TITLE)
        self.resize(900, 600)  # COOP: the home banner made the page taller (was 900x580, minimum 780x520)
        self.setMinimumSize(780, 560)
        self.game, self.source, self.settings, self.runner = game_dir, source, settings, runner
        self.exe_path = exe_path  # set only when running as the built exe (self-update works only then)
        self.release_instance = lambda: None  # run() puts the single-instance unlock here: the new exe must be able to start
        self.st = None
        self.worker = None
        self.ctl = None
        self.writing = False
        self.job = None  # "check" | "install" | "updater"
        self.later = False  # the player pressed "later" on the updater banner
        self.samples = collections.deque(maxlen=40)
        self.total = self.done_bytes = 0
        self.current_file = ""
        self._build()
        self.render()

    # ------------------------------------------------------------ layout
    def _build(self):
        outer = QHBoxLayout(self)
        outer.setContentsMargins(0, 0, 0, 0)
        outer.setSpacing(0)

        nav = QFrame()
        nav.setObjectName("nav")
        nav.setFixedWidth(200)
        nl = QVBoxLayout(nav)
        nl.setContentsMargins(0, 22, 0, 14)
        nl.setSpacing(2)
        head = QVBoxLayout()
        head.setContentsMargins(18, 0, 18, 18)
        head.addWidget(label("CoP Co-op", "brand"))
        head.addWidget(label("Chronicles of Pripyat", "brandsub"))
        nl.addLayout(head)
        self.pages = QStackedWidget()
        group = QButtonGroup(self)
        group.setExclusive(True)
        self.nav_buttons = []
        for i, name in enumerate(("Главная", "Версии", "Настройки", "О проекте")):
            b = QPushButton(name)
            b.setObjectName("navbtn")
            b.setCheckable(True)
            b.setCursor(Qt.PointingHandCursor)
            group.addButton(b, i)
            nl.addWidget(b)
            self.nav_buttons.append(b)
        self.nav_buttons[0].setChecked(True)
        group.idClicked.connect(self.pages.setCurrentIndex)
        nl.addStretch(1)
        nl.addWidget(self._pad(label("Апдейтер %s" % __version__, "brandsub"), 18))
        outer.addWidget(nav)

        self.pages.addWidget(self._home())
        self.pages.addWidget(self._versions())
        self.pages.addWidget(self._settings())
        self.pages.addWidget(self._about())
        outer.addWidget(self.pages, 1)

    @staticmethod
    def _pad(w, left):
        box = QWidget()
        lay = QHBoxLayout(box)
        lay.setContentsMargins(left, 0, 0, 0)
        lay.addWidget(w)
        return box

    def _home(self):
        page = QWidget()
        lay = QVBoxLayout(page)
        lay.setContentsMargins(30, 26, 30, 26)
        lay.setSpacing(14)

        self.banner = QFrame()
        self.banner.setObjectName("banner")
        bl = QHBoxLayout(self.banner)
        bl.setContentsMargins(14, 10, 14, 10)
        self.banner_text = label("", wrap=True)
        bl.addWidget(self.banner_text, 1)
        self.btn_upd = QPushButton("Обновить апдейтер")
        self.btn_upd.clicked.connect(self.start_updater_update)
        self.btn_later = QPushButton("Позже")
        self.btn_later.clicked.connect(self._banner_later)
        bl.addWidget(self.btn_upd)
        bl.addWidget(self.btn_later)
        lay.addWidget(self.banner)

        # COOP: the banner of the forum thread replaces the text title; the text stays as the tooltip and as the fallback if the file is missing
        self.home_title_text = "Неофициальный кооператив для Chronicles of Pripyat"
        banner_pm = QPixmap(asset("coop_banner.png"))
        if not banner_pm.isNull():
            self.home_title = Banner(banner_pm, self.home_title_text)
        else:
            self.home_title = label(self.home_title_text, "title", wrap=True)
            self.home_title.setAlignment(Qt.AlignHCenter)
        lay.addWidget(self.home_title, 6)
        sub = label("Играйте в Припяти вместе с друзьями.", "muted")
        sub.setAlignment(Qt.AlignHCenter)
        lay.addWidget(sub)

        card = QFrame()
        card.setObjectName("card")
        cl = QVBoxLayout(card)
        cl.setContentsMargins(22, 20, 22, 20)
        cl.setSpacing(10)
        grid = QGridLayout()
        grid.setHorizontalSpacing(18)
        grid.setVerticalSpacing(5)
        self.v_coop, self.v_game, self.v_dir = label(), label(), label()
        self.v_dir.setTextInteractionFlags(Qt.TextSelectableByMouse)
        for r, (k, v) in enumerate((("Кооп-аддон", self.v_coop), ("Игра (лаунчер Корда)", self.v_game), ("Папка игры", self.v_dir))):
            grid.addWidget(label(k, "key"), r, 0)
            grid.addWidget(v, r, 1)
        grid.setColumnStretch(1, 1)
        cl.addLayout(grid)
        line = QFrame()
        line.setFixedHeight(1)
        line.setStyleSheet("background:#272b35;")
        cl.addSpacing(4)
        cl.addWidget(line)
        cl.addSpacing(4)
        self.st_title = label("", "st_info")
        self.st_text = label("", "muted", wrap=True)
        cl.addWidget(self.st_title)
        cl.addWidget(self.st_text)
        self.bar = QProgressBar()
        self.bar.setRange(0, 1000)
        self.bar.setTextVisible(False)
        self.prog_text = label("", "muted", wrap=True)
        cl.addSpacing(6)
        cl.addWidget(self.bar)
        cl.addWidget(self.prog_text)
        self.err = label("", "err", wrap=True)
        cl.addWidget(self.err)
        row = QHBoxLayout()
        row.setSpacing(10)
        self.btn_main = QPushButton("Установить")
        self.btn_main.setObjectName("primary")
        self.btn_main.setCursor(Qt.PointingHandCursor)
        self.btn_main.clicked.connect(self._main_clicked)
        self.btn_pause = QPushButton("Пауза")
        self.btn_pause.clicked.connect(self._pause_clicked)
        self.btn_cancel = QPushButton("Отмена")
        self.btn_cancel.clicked.connect(self._cancel_clicked)
        self.btn_restore = QPushButton("Восстановить")
        self.btn_restore.setToolTip("Заново поставить файлы кооп-аддона и применить патч")
        self.btn_restore.clicked.connect(lambda: self.start_install(self.st["latest"]) if self.st and self.st.get("latest") else None)
        for b in (self.btn_main, self.btn_pause, self.btn_cancel, self.btn_restore):
            row.addWidget(b)
        row.addStretch(1)
        cl.addSpacing(6)
        cl.addLayout(row)
        lay.addWidget(card)
        lay.addStretch(1)  # COOP: weak next to the banner (stretch 6): free height goes to the banner first
        return page

    def _versions(self):
        page = QWidget()
        lay = QVBoxLayout(page)
        lay.setContentsMargins(30, 26, 30, 26)
        lay.setSpacing(12)
        lay.addWidget(label("Версии кооп-аддона", "title"))
        lay.addWidget(label("Здесь можно поставить любой из последних выпусков, в том числе предыдущий, если новый не нравится.", "muted", wrap=True))
        self.vlist = QListWidget()
        self.vlist.currentRowChanged.connect(self._version_selected)
        lay.addWidget(self.vlist, 1)
        self.v_note = label("", "muted", wrap=True)
        lay.addWidget(self.v_note)
        row = QHBoxLayout()
        self.btn_ver = QPushButton("Установить выбранную версию")
        self.btn_ver.clicked.connect(self._install_selected)
        row.addWidget(self.btn_ver)
        row.addStretch(1)
        lay.addLayout(row)
        return page

    def _settings(self):
        page = QWidget()
        lay = QVBoxLayout(page)
        lay.setContentsMargins(30, 26, 30, 26)
        lay.setSpacing(14)
        lay.addWidget(label("Настройки", "title"))
        card = QFrame()
        card.setObjectName("card")
        cl = QVBoxLayout(card)
        cl.setContentsMargins(22, 18, 22, 18)
        cl.setSpacing(8)
        cl.addWidget(label("Папка игры", "key"))
        self.s_dir = label("", wrap=True)
        self.s_dir.setTextInteractionFlags(Qt.TextSelectableByMouse)
        cl.addWidget(self.s_dir)
        b = QPushButton("Выбрать другую папку…")
        b.clicked.connect(self.choose_game)
        cl.addWidget(b, 0, Qt.AlignLeft)
        cl.addSpacing(8)
        cl.addWidget(label("Серверы обновлений (первый, потом запасные)", "key"))
        self.s_src = label("", "muted", wrap=True)
        cl.addWidget(self.s_src)
        cl.addSpacing(8)
        cl.addWidget(label("Если что-то не работает", "key"))
        cl.addWidget(label("Пришлите файл .coop\\update.log из папки игры. В нём записано, что делал апдейтер и почему остановился.", "muted", wrap=True))
        row = QHBoxLayout()
        b1 = QPushButton("Открыть журнал")
        b1.clicked.connect(lambda: self._open(os.path.join(self.game or "", ".coop", "update.log")))
        b2 = QPushButton("Открыть папку резервных копий")
        b2.clicked.connect(lambda: self._open(os.path.join(self.game or "", ".coop", "backup")))
        b3 = QPushButton("Проверить обновления")
        b3.clicked.connect(self.refresh)
        for x in (b1, b2, b3):
            row.addWidget(x)
        row.addStretch(1)
        cl.addLayout(row)
        lay.addWidget(card)
        lay.addStretch(1)
        return page

    def _about(self):
        page = QWidget()
        outer = QVBoxLayout(page)
        outer.setContentsMargins(30, 26, 30, 26)
        outer.addStretch(1)
        card = QFrame()
        card.setObjectName("card")
        card.setFixedWidth(470)  # COOP: fixed width. A card sized by its content was 300-470 px wide depending on the font, and the wrapped note was clipped
        cl = QVBoxLayout(card)
        cl.setContentsMargins(26, 20, 26, 22)
        cl.setSpacing(10)
        cl.addWidget(label("О проекте", "hd"))
        cl.addWidget(self._sep())
        for text, name in ((NAME, "h2"), ("IX-Ray · Апдейтер %s" % __version__, "muted")):
            w = label(text, name)
            w.setAlignment(Qt.AlignHCenter)
            cl.addWidget(w)
        cl.addWidget(self._sep())
        logo = QLabel()
        logo.setAlignment(Qt.AlignHCenter)
        pm = QPixmap(asset("appro_logo.png"))  # COOP: forum picture shipped in assets (text fallback if the file is missing)
        if not pm.isNull():
            logo.setPixmap(pm.scaledToHeight(64, Qt.SmoothTransformation))
        else:
            logo.setText("АП-ПРО")
            logo.setObjectName("h2")
        cl.addWidget(logo)
        t = label("Тема %s" % NAME, "muted")
        t.setAlignment(Qt.AlignHCenter)
        cl.addWidget(t)
        row = QHBoxLayout()
        row.addStretch(1)
        self.btn_thread = QPushButton("Открыть тему ↗")
        self.btn_thread.setObjectName("outline")
        self.btn_thread.setCursor(Qt.PointingHandCursor)
        ok = THREAD_URL.startswith("https://")
        self.btn_thread.setEnabled(ok)
        if not ok:
            self.btn_thread.setToolTip("Ссылка на тему ещё не задана")
        self.btn_thread.clicked.connect(lambda: QDesktopServices.openUrl(QUrl(THREAD_URL)))
        row.addWidget(self.btn_thread)
        row.addStretch(1)
        cl.addLayout(row)
        cl.addWidget(self._sep())
        note = wrap_label("Неофициальный кооперативный аддон для мода Chronicles of Pripyat. Разрабатывается отдельно от автора мода. "
                     "Для игры нужен сам мод: его ставит и обновляет лаунчер Корда, а этот апдейтер ставит только файлы кооператива.", "muted", wrap=True)
        note.setAlignment(Qt.AlignTop | Qt.AlignLeft)
        cl.addWidget(note)
        outer.addWidget(card, 0, Qt.AlignHCenter)
        outer.addStretch(2)
        return page

    @staticmethod
    def _sep():
        f = QFrame()
        f.setObjectName("sep")
        f.setFixedHeight(1)
        return f

    # ------------------------------------------------------------ helpers
    def _open(self, path):
        if os.path.exists(path):
            QDesktopServices.openUrl(QUrl.fromLocalFile(path))
        else:
            QMessageBox.information(self, TITLE, "Пока нечего открывать: %s" % path)

    def _banner_later(self):
        self.later = True
        self.banner.setVisible(False)

    def choose_game(self):
        d = QFileDialog.getExistingDirectory(self, "Папка игры (где лежит ChroniclesLauncher.exe)", self.game or "")
        if not d:
            return
        if not service.is_game_dir(d):
            QMessageBox.warning(self, TITLE, "Это не похоже на папку игры: нет ни .launcher\\installed-state.json, ни bin\\xrEngine.exe.")
            return
        self.game = os.path.abspath(d)
        self.settings.set("game_dir", self.game)
        self.st = None
        self.refresh()

    # ------------------------------------------------------------ render
    def render(self):
        st = self.st
        running = self.worker is not None and self.worker.isRunning()
        self.s_dir.setText(self.game or "не выбрана")
        self.v_dir.setText(self.game or "не найдена")
        self.s_src.setText("\n".join(self.source.bases))
        busy = running and self.job in ("install", "updater")
        self.btn_main.setVisible(not busy)
        if busy:
            self.st_title.setObjectName("st_info")
            self.st_title.setText("Идёт установка…" if self.job == "install" else "Скачиваю обновление апдейтера…")
            self.st_text.setText("Не закрывайте окно. Пока файлы скачиваются, можно поставить паузу или отменить: в игре при этом ничего не меняется.")
            self.btn_restore.setVisible(False)
            self.banner.setVisible(False)
            self._restyle(self.st_title)
            self._progress_visible(True)
            self._buttons_for_job(True)
            return
        if st is None:
            kord = core.read_kord_state(self.game) if self.game else None
            inst = core.read_installed(self.game) if self.game else None
            self.v_coop.setText(service.installed_label(inst, []) or "не установлен")
            self.v_game.setText(kord["label"] if kord else "не определена")
            if not self.game:
                self.st_title.setObjectName("st_bad")
                self.st_title.setText("Папка игры не найдена")
                self.st_text.setText("Положите апдейтер в папку игры (рядом с ChroniclesLauncher.exe) или выберите папку вручную.")
                self.btn_main.setText("Выбрать папку игры…")
                self.btn_main.setEnabled(not running)
            else:
                self.st_title.setObjectName("st_info")
                self.st_text.setText("Идёт проверка…")
                self.btn_main.setText("Проверка…")
                self.btn_main.setEnabled(False)
            self.btn_restore.setVisible(False)
            self.banner.setVisible(False)
            self._restyle(self.st_title)
            self._progress_visible(running and self.job != "check")
            self._buttons_for_job(running)
            return
        d = service.describe(st)
        self.v_coop.setText(st.get("installed_label") or "не установлен")
        self.v_game.setText(st["kord"]["label"] if st["kord"] else "не определена")
        self.st_title.setObjectName("st_" + d["tone"])
        self.st_title.setText(d["title"])
        self.st_text.setText(d["text"])
        self.btn_main.setText(d["button"])
        self.btn_main.setVisible(d["action"] is not None)
        self.btn_main.setEnabled(d["action"] is not None and not running)
        self.btn_restore.setVisible(d["restore"])
        self.btn_restore.setEnabled(not running)
        self._restyle(self.st_title)
        u = st.get("updater")
        if u and not self.later:
            self.banner_text.setText("Доступна новая версия апдейтера: %s. Она скачается только после вашего согласия." % u["version"])
            self.banner.setVisible(True)
            self.btn_upd.setEnabled(not running)
        else:
            self.banner.setVisible(False)
        self._progress_visible(running and self.job != "check")
        self._buttons_for_job(running)
        self._fill_versions()

    def _restyle(self, w):
        w.style().unpolish(w)
        w.style().polish(w)

    def _progress_visible(self, on):
        self.bar.setVisible(on)
        self.prog_text.setVisible(on)

    def _buttons_for_job(self, running):
        show = running and self.job in ("install", "updater")
        self.btn_pause.setVisible(show)
        self.btn_cancel.setVisible(show)
        if show:
            self.btn_main.setEnabled(False)
            self.btn_restore.setEnabled(False)
        self.btn_pause.setEnabled(show and not self.writing)
        self.btn_cancel.setEnabled(show and not self.writing)

    def _fill_versions(self):
        st = self.st
        cur = self.vlist.currentRow()
        self.vlist.blockSignals(True)
        self.vlist.clear()
        inst_id = (st.get("installed") or {}).get("release") if st else None
        for r in (st["releases"] if st else []):
            lab = service.label_of(r["id"], r.get("kord_label"))
            tag = "   [установлена]" if r["id"] == inst_id else ("   [последняя]" if r["id"] == st.get("latest", {}).get("id") else "")
            note = (r.get("notes") or "").strip().splitlines()[0] if (r.get("notes") or "").strip() else ""
            it = QListWidgetItem("%s%s\n%s  %s" % (lab, tag, (r.get("created") or "")[:10], note))
            it.setData(Qt.UserRole, r)
            self.vlist.addItem(it)
        self.vlist.blockSignals(False)
        if self.vlist.count():
            self.vlist.setCurrentRow(cur if 0 <= cur < self.vlist.count() else 0)
        self._version_selected(self.vlist.currentRow())

    def _version_selected(self, row):
        it = self.vlist.item(row) if row >= 0 else None
        self.btn_ver.setEnabled(False)
        if it is None:
            self.v_note.setText("Список версий не загружен (нет связи с сервером).")
            return
        r = it.data(Qt.UserRole)
        kord = (self.st or {}).get("kord")
        running = self.worker is not None and self.worker.isRunning()
        if kord and kord["version"] in r.get("kord", []):
            self.v_note.setText("Подходит к вашей игре (%s). Заменяемые файлы сохранятся в резервную копию." % kord["label"])
            self.btn_ver.setEnabled(not running)
        else:
            self.v_note.setText("Этот выпуск собран для игры %s, а у вас %s. Установить его нельзя." % (r.get("kord_label", "?"), kord["label"] if kord else "неизвестная версия"))

    # ------------------------------------------------------------ jobs
    def _start(self, job, fn):
        self.job = job
        self.writing = False
        self.err.setText("")
        self.ctl = core.Control()
        self.samples.clear()
        self.total = self.done_bytes = 0
        self.current_file = ""
        self.bar.setValue(0)
        self.prog_text.setText("")
        self.worker = Worker(fn, self)
        self.worker.event.connect(self._on_event)
        self.worker.done.connect(self._on_done)
        self.worker.failed.connect(self._on_failed)
        self.worker.finished.connect(self._after_job)
        self.worker.start()
        self.render()

    def refresh(self):
        if self.worker is not None and self.worker.isRunning():
            return
        if not self.game:
            self.render()
            return
        self.later = False
        game, source, runner = self.game, self.source, self.runner

        self._start("check", lambda emit: service.check_status(game, source, runner))

    def _main_clicked(self):
        if not self.game:
            self.choose_game()
            return
        a = service.describe(self.st)["action"] if self.st else None
        if a == "retry":
            self.refresh()
        elif a in ("install", "repair") and self.st.get("latest"):
            self.start_install(self.st["latest"])

    def _install_selected(self):
        it = self.vlist.currentItem()
        if it is None:
            return
        r = it.data(Qt.UserRole)
        inst = (self.st.get("installed") or {}).get("release") if self.st else None
        lab = service.label_of(r["id"], r.get("kord_label"))
        if inst and r["id"] != inst and self.st.get("latest") and r["id"] != self.st["latest"]["id"]:
            if QMessageBox.question(self, TITLE, "Поставить более старую версию %s?\nНовые файлы заменятся, старые сохранятся в резервную копию." % lab) != QMessageBox.Yes:
                return
        self.pages.setCurrentIndex(0)
        self.nav_buttons[0].setChecked(True)
        self.start_install(r)

    def start_install(self, entry):
        if self.worker is not None and self.worker.isRunning():
            return
        game, source, runner, win = self.game, self.source, self.runner, self

        def fn(emit):
            man = source.manifest(entry)
            return core.install(game, source, man, progress=emit, ctl=win.ctl, runner=runner)

        self._start("install", fn)

    def start_updater_update(self):
        u = (self.st or {}).get("updater")
        if not u or (self.worker is not None and self.worker.isRunning()):
            return
        if not self.exe_path:
            QMessageBox.information(self, TITLE, "Обновление апдейтера работает только в собранной программе (CoopUpdater.exe).")
            return
        game, source, win = self.game, self.source, self

        def fn(emit):
            emit({"type": "plan", "files": 1, "bytes": int(u.get("size", 0)), "remove": 0})
            emit({"type": "download", "path": u["name"]})
            return core.download_updater(source, u, os.path.join(game, ".coop", "updater"), emit, win.ctl)

        self._start("updater", fn)

    def _pause_clicked(self):
        if self.ctl is None:
            return
        if self.ctl.paused:
            self.ctl.resume()
            self.btn_pause.setText("Пауза")
        else:
            self.ctl.pause()
            self.btn_pause.setText("Продолжить")
            self.prog_text.setText("Пауза. Нажмите «Продолжить».")
            self.samples.clear()

    def _cancel_clicked(self):
        if self.ctl is not None:
            self.ctl.cancel()
            self.btn_cancel.setEnabled(False)
            self.prog_text.setText("Отменяю…")

    # ------------------------------------------------------------ worker answers
    def _on_event(self, e):
        t = e.get("type")
        if t == "plan":
            self.total = e["bytes"]
        elif t == "bytes":
            self.done_bytes = max(0, self.done_bytes + e["n"])
            self.samples.append((time.monotonic(), self.done_bytes))
        elif t == "download":
            self.current_file = e["path"]
        elif t in ("file", "removed", "patch") and not self.writing:
            self.writing = True  # from here on the game folder is being changed: pause and cancel are off
            self.btn_pause.setEnabled(False)
            self.btn_cancel.setEnabled(False)
        if t == "patch":
            self.prog_text.setText("Применяю патч к файлам игры…")
            return
        if self.writing:
            self.bar.setValue(1000)
            if t != "patch":
                self.prog_text.setText("Записываю файлы…")
            return
        if self.ctl is not None and self.ctl.paused:
            return
        frac = min(1.0, self.done_bytes / self.total) if self.total else 0.0
        self.bar.setValue(int(frac * 1000))
        speed = ""
        if len(self.samples) >= 2 and self.samples[-1][0] - self.samples[0][0] > 0.4:
            bps = (self.samples[-1][1] - self.samples[0][1]) / (self.samples[-1][0] - self.samples[0][0])
            if bps > 0:
                speed = " · %s/с" % service.fmt_size(int(bps))
                if self.total > self.done_bytes:
                    speed += " · осталось ~%d с" % max(1, round((self.total - self.done_bytes) / bps))
        self.prog_text.setText("%s из %s%s\n%s" % (service.fmt_size(min(self.done_bytes, self.total)), service.fmt_size(self.total), speed, self.current_file))

    def _on_done(self, res):
        if self.job == "check":
            self.st = res
            if res["state"] == "offline" and res.get("error"):
                self.err.setText(service.human(res["error"]))
                core.log_event(self.game, operation="check", outcome="failed", reason=res["error"][:300])
            return
        if self.job == "install":
            msg = "Готово. Изменено файлов: %d." % res["changed"]
            if res["removed"]:
                msg += " Убрано устаревших: %d." % len(res["removed"])
            if res["patcher"] == "problem":
                self.err.setText("Файлы установлены, но патч к файлам Корда не применился. Пришлите файл .coop\\update.log.")
            elif res["backup"]:
                msg += " Старые файлы сохранены в резервную копию."
            self.prog_text.setText(msg)
            self.st = None
        elif self.job == "updater":
            self._finish_self_update(res)

    def _on_failed(self, msg):
        self.err.setText(service.human(msg))
        if self.job == "check":
            self.st = {"state": "offline", "error": msg, "kord": core.read_kord_state(self.game), "installed": core.read_installed(self.game),
                       "releases": [], "latest": None, "installed_label": None, "plan": None, "updater": None}
            self.st["installed_label"] = service.installed_label(self.st["installed"], [])

    def _after_job(self):
        job = self.job
        keep_err = self.err.text()
        keep_msg = self.prog_text.text() if job == "install" and not keep_err else ""
        self.worker = None
        self.writing = False
        self.btn_pause.setText("Пауза")
        self.job = None
        self.render()
        if job in ("install", "updater"):
            self.refresh()
            self.err.setText(keep_err)
            if keep_msg:
                self.prog_text.setText(keep_msg)
                self.prog_text.setVisible(True)
            return
        self.err.setText(keep_err if job == "check" else self.err.text())

    def _finish_self_update(self, new_file):
        try:
            core.apply_self_update(self.exe_path, new_file)
        except OSError as e:
            self.err.setText("Не удалось заменить программу: %s" % e)
            return
        core.log_event(self.game, operation="updater", outcome="completed", release=(self.st or {}).get("updater", {}).get("version"))
        QMessageBox.information(self, TITLE, "Апдейтер обновлён. Сейчас он перезапустится.")
        self.release_instance()
        subprocess.Popen([self.exe_path], close_fds=True, env=core.fresh_process_env(os.environ))  # COOP: a fresh process, not a child of our unpacked folder
        QApplication.quit()

    def closeEvent(self, ev):
        if self.worker is not None and self.worker.isRunning():
            if self.writing:
                QMessageBox.information(self, TITLE, "Сейчас записываются файлы. Подождите несколько секунд и закройте окно.")
                ev.ignore()
                return
            if self.ctl is not None:
                self.ctl.cancel()
            if not self.worker.wait(3000):  # a stuck network check: it only reads, so it is safe to drop
                self.worker.terminate()
                self.worker.wait(1000)
        ev.accept()


def run(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    cli_game, bases = None, []
    i = 0
    while i < len(argv):
        if argv[i] == "--game" and i + 1 < len(argv):
            cli_game = argv[i + 1]
            i += 1
        elif argv[i] == "--base" and i + 1 < len(argv):  # for tests: another source of releases
            bases.append(argv[i + 1])
            i += 1
        i += 1
    frozen = bool(getattr(sys, "frozen", False))
    exe_path = os.path.abspath(sys.executable) if frozen else None
    sys.excepthook = lambda t, v, tb: crash_log("".join(traceback.format_exception(t, v, tb)))
    app = QApplication(sys.argv[:1])
    app.setStyleSheet(QSS)
    app.setWindowIcon(icon.qicon())
    lock = QLockFile(os.path.join(tempfile.gettempdir(), "coop_updater.lock"))
    if not lock.tryLock(300):
        QMessageBox.information(None, TITLE, "Апдейтер уже запущен.")
        return 0
    settings = service.Settings()
    game = service.find_game(cli_game, settings, os.path.dirname(exe_path) if exe_path else None)
    if game:
        settings.set("game_dir", game)
    if exe_path:
        core.cleanup_old(exe_path)
        for ms in (3000, 15000):  # COOP: right after a self-update the old exe is still closing, so the first attempt fails: try again a bit later
            QTimer.singleShot(ms, lambda p=exe_path: core.cleanup_old(p))
    w = MainWindow(game, core.Source(bases or None), settings, exe_path=exe_path)
    w.release_instance = lock.unlock
    w.show()
    QTimer.singleShot(0, w.refresh)
    code = app.exec()
    lock.unlock()
    return code
