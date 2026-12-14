"""sheet.py <dir> [cols=4]: put every f_<n>_<t>.png in <dir> into one grid, <dir>/sheet.png, each frame labelled with its t."""
import glob
import os
import sys

from PIL import Image, ImageDraw

d = sys.argv[1]
cols = int(sys.argv[2]) if len(sys.argv) > 2 else 4
files = sorted(glob.glob(os.path.join(d, 'f_*.png')))
if not files:
    sys.exit('no f_*.png in ' + d)
imgs = [Image.open(f).convert('RGB') for f in files]
w, h = imgs[0].size
rows = (len(imgs) + cols - 1) // cols
sheet = Image.new('RGB', (w * cols, h * rows), (20, 20, 20))
draw = ImageDraw.Draw(sheet)
for i, (f, im) in enumerate(zip(files, imgs)):
    x, y = (i % cols) * w, (i // cols) * h
    sheet.paste(im.resize((w, h)), (x, y))
    t = os.path.splitext(os.path.basename(f))[0].split('_', 2)[2]
    draw.rectangle((x, y, x + 62, y + 18), fill=(0, 0, 0))
    draw.text((x + 4, y + 3), 't=' + t, fill=(255, 255, 255))
out = os.path.join(d, 'sheet.png')
sheet.save(out)
print(out, sheet.size)
