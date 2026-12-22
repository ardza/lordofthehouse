# Derives the candidate tree textures from the Stylized Nature MegaKit originals.
# Usage: python3 -I textures.py <out dir> <MegaKit Textures dir>
# (The birch glTFs were made by repointing CommonTree_3/5 images at these.)
import sys, random
from PIL import Image, ImageEnhance, ImageOps, ImageDraw, ImageFilter
D, T = sys.argv[1], sys.argv[2]
b = Image.open(T + '/Bark_NormalTree.png').convert('RGB').resize((1024, 1024), Image.LANCZOS)
nb = ImageEnhance.Brightness(ImageEnhance.Color(b).enhance(0.45)).enhance(0.78)
r, g, bb = nb.split()
Image.merge('RGB', (r.point(lambda v: v * 0.95), g, bb.point(lambda v: min(255, v * 1.05)))).save(D + '/Bark_NormalTree.png', optimize=True)
grey = ImageOps.autocontrast(ImageOps.grayscale(b), cutoff=2).point(lambda v: 175 + v * 0.30)
birch = Image.merge('RGB', (grey, grey.point(lambda v: v * 0.985), grey.point(lambda v: v * 0.95)))
dr = ImageDraw.Draw(birch); rng = random.Random(7)
for i in range(260):
    x = rng.randint(0, 1023); y = rng.randint(0, 1023); w = rng.randint(12, 70); h = rng.randint(2, 6)
    c = rng.randint(25, 70); dr.ellipse((x, y, x + w, y + h), fill=(c, c - 4, c - 8))
for i in range(22):
    x = rng.randint(0, 1023); y = rng.randint(0, 1023); s = rng.randint(14, 34)
    dr.polygon([(x, y), (x + s, y + s // 3), (x + s * 2, y), (x + s, y + s // 2)], fill=(30, 28, 26))
birch.filter(ImageFilter.GaussianBlur(0.8)).save(D + '/Bark_Birch.png', optimize=True)
lv = Image.open(T + '/Leaves_NormalTree_C.png').convert('RGBA')
r, g, bb, a = lv.split()
Image.merge('RGBA', (r.point(lambda v: min(255, v * 1.35 + 18)), g.point(lambda v: min(255, v * 1.3 + 22)), bb.point(lambda v: v + 8), a)).save(D + '/Leaves_Birch_C.png', optimize=True)
# Bush: the pack's red twisted-tree leaves shifted to a deep green (Leaves_Bush_C.png),
# referenced by Bush_Common.gltf in place of Leaves_TwistedTree_C.png.
lv = Image.open(T + '/Leaves_TwistedTree_C.png').convert('RGBA')
r, g, bb, a = lv.split()
Image.merge('RGBA', (r.point(lambda v: v * 0.36), r.point(lambda v: v * 0.62), r.point(lambda v: v * 0.16), a)).save(D + '/Leaves_Bush_C.png', optimize=True)
