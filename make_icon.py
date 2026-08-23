#!/usr/bin/env python3
"""Generate Cleaner.app icon: dark rounded shell + white cleaning ring and dot."""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 1024

# Vertical gradient background -> shape (S, S, 3)
top = np.array([56, 62, 74], dtype=float)
bot = np.array([16, 18, 24], dtype=float)
yy = np.linspace(0.0, 1.0, S)[:, None, None]   # (S, 1, 1)
grad = top + (bot - top) * yy                   # (S, 1, 3)
grad = np.repeat(grad, S, axis=1)               # (S, S, 3)
bg = np.zeros((S, S, 4), dtype=np.uint8)
bg[..., :3] = grad.astype(np.uint8)
bg[..., 3] = 255
bg_img = Image.fromarray(bg, "RGBA")

# Rounded-rect mask (macOS style shell)
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([0, 0, S, S], radius=int(S * 0.22), fill=255)
bg_img.putalpha(mask)

# Foreground: white cleaning ring + center dot
fg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
fd = ImageDraw.Draw(fg)
cx = cy = S // 2
ring_r = int(S * 0.26)
lw = max(8, int(S * 0.075))
fd.ellipse([cx - ring_r, cy - ring_r, cx + ring_r, cy + ring_r],
           outline=(240, 244, 248, 255), width=lw)
dot_r = int(S * 0.095)
fd.ellipse([cx - dot_r, cy - dot_r, cx + dot_r, cy + dot_r],
           fill=(240, 244, 248, 255))
# Soft top-left highlight for a bit of depth
hl = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(hl).ellipse([int(S * 0.18), int(S * 0.16), int(S * 0.5), int(S * 0.42)],
                           fill=(255, 255, 255, 38))
hl = hl.filter(ImageFilter.GaussianBlur(int(S * 0.04)))
fg = Image.alpha_composite(fg, hl)

out = Image.alpha_composite(bg_img, fg)

# Emit full iconset
os.makedirs("Cleaner.iconset", exist_ok=True)
specs = {
    "icon_16x16.png": 16, "icon_16x16@2x.png": 32,
    "icon_32x32.png": 32, "icon_32x32@2x.png": 64,
    "icon_128x128.png": 128, "icon_128x128@2x.png": 256,
    "icon_256x256.png": 256, "icon_256x256@2x.png": 512,
    "icon_512x512.png": 512, "icon_512x512@2x.png": 1024,
}
for name, sz in specs.items():
    out.resize((sz, sz), Image.Resampling.LANCZOS).save(f"Cleaner.iconset/{name}")
print("iconset generated")
