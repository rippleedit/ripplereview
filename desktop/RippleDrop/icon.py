# Draws RippleDrop's app icon: the RippleEdit mark from assets/logotype.png on a
# black rounded square with the site's ember glow. Writes an .iconset folder
# for iconutil.  python3 icon.py <logotype.png> <out.iconset>
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

logo_path, out = Path(sys.argv[1]), Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)

# The mark is the logotype's first shape: its bricks have small gaps between
# them, the word "RippleEdit" starts after a wider one.
logo = Image.open(logo_path).convert("RGBA")
alpha = logo.getchannel("A")
w, h = logo.size
filled = [any(alpha.getpixel((x, y)) > 16 for y in range(h)) for x in range(w)]
start = filled.index(True)
end = start
while end < w and (filled[end] or any(filled[end:end + 12])):
    end += 1
mark = logo.crop((start, 0, end, h))
mark = mark.crop(mark.getchannel("A").getbbox())

S = 1024
icon = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# macOS icon grid: an 824 px rounded square, centred.
inset, radius = 100, 185
plate = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(plate).rounded_rectangle((inset, inset, S - inset, S - inset), radius, fill=(10, 10, 10, 255))

# The ember glow from the top, as on the sign-in screen.
glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(glow).ellipse((S * 0.18, -S * 0.22, S * 0.82, S * 0.42), fill=(255, 61, 23, 70))
glow = glow.filter(ImageFilter.GaussianBlur(110))
mask = plate.getchannel("A")
plate = Image.alpha_composite(plate, Image.composite(glow, Image.new("RGBA", (S, S), (0, 0, 0, 0)), mask))
# A hairline edge, like the app's cards.
ImageDraw.Draw(plate).rounded_rectangle((inset, inset, S - inset, S - inset), radius, outline=(255, 255, 255, 22), width=3)
icon = Image.alpha_composite(icon, plate)

# The mark, about 44% of the square's width, centred.
target = int((S - 2 * inset) * 0.44)
scale = target / mark.width
mark = mark.resize((target, int(mark.height * scale)), Image.LANCZOS)
icon.alpha_composite(mark, ((S - mark.width) // 2, (S - mark.height) // 2))

for size in (16, 32, 128, 256, 512):
    icon.resize((size, size), Image.LANCZOS).save(out / f"icon_{size}x{size}.png")
    icon.resize((size * 2, size * 2), Image.LANCZOS).save(out / f"icon_{size}x{size}@2x.png")
print(f"mark {mark.width}x{mark.height} from {end - start}px of logotype")
