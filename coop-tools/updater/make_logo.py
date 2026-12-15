# Builds coopupd/assets/appro_logo.png from the supplied JPEG:
# cut the tagline off, turn brightness into transparency (white-on-black -> white on clear).
import sys
import numpy as np
from PIL import Image

src, dst = sys.argv[1], sys.argv[2]
im = Image.open(src).convert("RGB")
BOX = (20, 28, 184, 82)          # x0, y0, x1, y1: everything above the tagline rule (row 82)
SCALE = 3                        # upscale once here so HiDPI screens downscale instead of stretching
c = im.crop(BOX)
c = c.resize((c.width * SCALE, c.height * SCALE), Image.LANCZOS)
L = np.asarray(c.convert("L")).astype(np.float32)
LO, HI = 26.0, 222.0             # black point kills JPEG noise, white point keeps letters solid
a = np.clip((L - LO) / (HI - LO), 0.0, 1.0)
fade = 6 * SCALE                 # soft bottom edge where the picture was cut
ramp = np.ones(a.shape[0], np.float32)
ramp[-fade:] = np.linspace(1.0, 0.0, fade, dtype=np.float32)
a *= ramp[:, None]
out = np.zeros(a.shape + (4,), np.uint8)
out[..., :3] = 255
out[..., 3] = np.round(a * 255).astype(np.uint8)
Image.fromarray(out, "RGBA").save(dst)
print(dst, out.shape[1], "x", out.shape[0])
