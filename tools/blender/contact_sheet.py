"""Tile every PNG in a folder into contact_sheet.png (4 across), labelled by file name."""
import glob
import os
import sys

from PIL import Image, ImageDraw

d = sys.argv[1]
files = sorted(f for f in glob.glob(os.path.join(d, "*.png")) if not f.endswith("contact_sheet.png"))
tile = 360
cols = 4
rows = (len(files) + cols - 1) // cols
sheet = Image.new("RGB", (tile * cols, tile * rows), (40, 40, 40))
draw = ImageDraw.Draw(sheet)
for i, f in enumerate(files):
    x, y = (i % cols) * tile, (i // cols) * tile
    sheet.paste(Image.open(f).convert("RGB").resize((tile, tile)), (x, y))
    draw.text((x + 8, y + 8), os.path.basename(f)[:-4], fill=(255, 255, 255))
sheet.save(os.path.join(d, "contact_sheet.png"))
print("contact sheet:", len(files), "views")
