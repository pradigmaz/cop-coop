"""The icon of the updater, drawn in code: no picture files, nothing borrowed. The classic radiation trefoil (the public ISO 361 shape,
built from its standard proportions) in the palette of the window, on a worn steel plate: chipped paint, scratches, rust stains.
Small sizes (below 40 px) get a clean trefoil, the wear would only be noise there. make_icon.py writes coop_updater.ico from this drawing;
the window uses the same drawing for its title bar."""
import math
import random
import struct

from PySide6.QtCore import QBuffer, QByteArray, QIODevice, QPointF, QRectF, Qt
from PySide6.QtGui import (QBrush, QColor, QIcon, QImage, QLinearGradient, QPainter, QPainterPath, QPen, QPixmap,
                           QRadialGradient)

SIZES = (16, 24, 32, 48, 64, 128, 256)
RUST = (158, 76, 28)
LOOKS = {"A": dict(rust=0.7, chips=0.8, seed=11),   # lighter wear
         "B": dict(rust=1.4, chips=1.3, seed=5)}    # heavier rust
LOOK = "A"


def _plate(s):
    pad = s * 0.04
    path = QPainterPath()
    path.addRoundedRect(QRectF(pad, pad, s - 2 * pad, s - 2 * pad), s * 0.2, s * 0.2)
    return path


def _trefoil(s):
    """ISO 361 proportions: a centre disc of radius r and three blades (60 degrees each) between 1.5 r and 5 r, one pointing up."""
    c = QPointF(s / 2, s * 0.5)
    r = s * 0.078
    path = QPainterPath()
    path.addEllipse(c, r, r)
    outer = QRectF(c.x() - 5 * r, c.y() - 5 * r, 10 * r, 10 * r)
    inner = QRectF(c.x() - 1.5 * r, c.y() - 1.5 * r, 3 * r, 3 * r)
    for mid in (90, 210, 330):
        a0 = mid - 30
        b = QPainterPath()
        b.arcMoveTo(outer, a0)
        b.arcTo(outer, a0, 60)
        b.arcTo(inner, a0 + 60, -60)
        b.closeSubpath()
        path.addPath(b)
    return path


def _soft_spot(p, x, y, rad, rgb, alpha):
    g = QRadialGradient(QPointF(x, y), rad)
    g.setColorAt(0, QColor(rgb[0], rgb[1], rgb[2], alpha))
    g.setColorAt(1, QColor(rgb[0], rgb[1], rgb[2], 0))
    p.setPen(Qt.NoPen)
    p.setBrush(g)
    p.drawEllipse(QPointF(x, y), rad, rad)


def draw(size, look=None):
    """The icon as a QImage size x size. `look` is a key of LOOKS (rust and chips: how rusty and how chipped; the seed keeps the wear the same at every size)."""
    rust, chips, seed = (LOOKS[look or LOOK][k] for k in ("rust", "chips", "seed"))
    s = float(size)
    wear = 0.0 if size < 40 else (0.55 if size < 96 else 1.0)
    rnd = random.Random(seed)
    img = QImage(size, size, QImage.Format_ARGB32)
    img.fill(Qt.transparent)
    p = QPainter(img)
    p.setRenderHint(QPainter.Antialiasing, True)

    plate = _plate(s)
    g = QLinearGradient(0, 0, 0, s)
    g.setColorAt(0, QColor("#343a46"))
    g.setColorAt(1, QColor("#13151a"))
    p.fillPath(plate, QBrush(g))
    if wear:
        p.save()
        p.setClipPath(plate)
        for _ in range(int(150 * wear)):  # grain of the metal
            x, y = rnd.random() * s, rnd.random() * s
            p.setPen(QPen(QColor(255, 255, 255, 14) if rnd.random() < 0.5 else QColor(0, 0, 0, 40), max(1.0, s * 0.006)))
            p.drawPoint(QPointF(x, y))
        for _ in range(int(7 * wear)):  # long faint scratches on the plate
            x, y, a, ln = rnd.random() * s, rnd.random() * s, rnd.random() * 3.1416, s * (0.15 + rnd.random() * 0.3)
            dx, dy = ln * 0.5 * math.cos(a), ln * 0.5 * math.sin(a)
            p.setPen(QPen(QColor(255, 255, 255, 26), max(1.0, s * 0.004)))
            p.drawLine(QPointF(x - dx, y - dy), QPointF(x + dx, y + dy))
        for _ in range(int(11 * rust * wear) + 1):  # rust creeping from the edges of the plate
            side, t = rnd.randrange(4), rnd.random()
            e = s * (0.04 + rnd.random() * 0.05)
            x, y = ((t * s, e), (t * s, s - e), (e, t * s), (s - e, t * s))[side]
            _soft_spot(p, x, y, s * (0.07 + rnd.random() * 0.16), RUST, int(120 * min(1.4, rust)))
        p.restore()
    p.setBrush(Qt.NoBrush)
    p.setPen(QPen(QColor(255, 255, 255, 46), max(1.0, s * 0.012)))
    p.drawPath(plate)  # bright rim of the plate

    tre = _trefoil(s)
    ag = QLinearGradient(0, s * 0.1, 0, s * 0.9)
    ag.setColorAt(0, QColor("#efbe5a"))
    ag.setColorAt(1, QColor("#c78a2a"))
    p.fillPath(tre, QBrush(ag))
    if wear:
        p.save()
        p.setClipPath(tre)
        steel = QColor(30, 34, 42)
        for _ in range(int(34 * chips * wear)):  # chipped paint: the bare plate shows through
            a = rnd.random() * 6.283
            d = s * (0.05 + rnd.random() * 0.34)
            x, y = s / 2 + d * math.cos(a), s * 0.5 + d * math.sin(a)
            w, h = s * (0.006 + rnd.random() * 0.03), s * (0.006 + rnd.random() * 0.018)
            p.setPen(Qt.NoPen)
            p.setBrush(steel)
            p.save()
            p.translate(x, y)
            p.rotate(rnd.random() * 180)
            p.drawEllipse(QPointF(0, 0), w, h)
            p.restore()
        for _ in range(int(9 * chips * wear)):  # scratches through the paint
            x, y, a, ln = rnd.random() * s, rnd.random() * s, rnd.random() * 3.1416, s * (0.08 + rnd.random() * 0.2)
            dx, dy = ln * 0.5 * math.cos(a), ln * 0.5 * math.sin(a)
            p.setPen(QPen(QColor(30, 34, 42, 200), max(1.0, s * (0.004 + rnd.random() * 0.006))))
            p.drawLine(QPointF(x - dx, y - dy), QPointF(x + dx, y + dy))
        for _ in range(int(13 * rust * wear) + 1):  # rust stains on the paint
            a = rnd.random() * 6.283
            d = s * (0.04 + rnd.random() * 0.36)
            _soft_spot(p, s / 2 + d * math.cos(a), s * 0.5 + d * math.sin(a), s * (0.03 + rnd.random() * 0.07), RUST, int(170 * min(1.4, rust)))
        p.restore()
    p.setBrush(Qt.NoBrush)
    p.setPen(QPen(QColor(0, 0, 0, 90), max(1.0, s * 0.006)))
    p.drawPath(tre)
    p.end()
    return img


def qicon(look=None):
    ic = QIcon()
    for n in SIZES:
        ic.addPixmap(QPixmap.fromImage(draw(n, look)))
    return ic


def _png(img):
    ba = QByteArray()
    buf = QBuffer(ba)
    buf.open(QIODevice.WriteOnly)
    img.save(buf, "PNG")
    buf.close()
    return bytes(ba)


def write_ico(path, look=None):
    """A Windows .ico with PNG-compressed entries (Windows Vista and newer; the exe icon of PyInstaller takes it as is)."""
    parts = [_png(draw(n, look)) for n in SIZES]
    head = struct.pack("<HHH", 0, 1, len(parts))
    off = 6 + 16 * len(parts)
    dirs = b""
    for n, data in zip(SIZES, parts):
        dirs += struct.pack("<BBBBHHII", n % 256, n % 256, 0, 0, 1, 32, len(data), off)
        off += len(data)
    with open(path, "wb") as f:
        f.write(head + dirs + b"".join(parts))
