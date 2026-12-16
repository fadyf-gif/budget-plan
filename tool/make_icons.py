"""Renders assets/branding/icon.svg into the launcher icons committed here.
Needs rsvg-convert and Pillow. Run from the repository root."""
import io, os, subprocess
from PIL import Image

SRC = 'assets/branding/icon.svg'
svg = open(SRC).read()

def render(text, size):
    out = subprocess.run(['rsvg-convert', '-w', str(size), '-h', str(size)],
                         input=text.encode(), capture_output=True, check=True)
    return Image.open(io.BytesIO(out.stdout)).convert('RGBA')

def save(image, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    image.save(path)

save(render(svg, 256), 'assets/branding/icon.png')
os.makedirs('platform/windows', exist_ok=True)
render(svg, 256).save('platform/windows/app_icon.ico',
                      sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])

# Adaptive icons: the symbol alone, inside the central safe area.
import re
mark = re.sub(r'\s*<rect[^>]*/>', '', svg)
mark = re.sub(r'\s*<g clip-path="url\(#plateClip\)">.*?</g>', '', mark, flags=re.S)
mark = mark.replace('viewBox="0 0 512 512"', 'viewBox="-100 -100 712 712"')
res = 'platform/android/res'
for name, k in [('mdpi', 1), ('hdpi', 1.5), ('xhdpi', 2), ('xxhdpi', 3), ('xxxhdpi', 4)]:
    save(render(svg, int(48 * k)), f'{res}/mipmap-{name}/ic_launcher.png')
    save(render(mark, int(108 * k)), f'{res}/mipmap-{name}/ic_launcher_foreground.png')
os.makedirs(f'{res}/mipmap-anydpi-v26', exist_ok=True)
open(f'{res}/mipmap-anydpi-v26/ic_launcher.xml', 'w').write(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    '</adaptive-icon>\n')
os.makedirs(f'{res}/values', exist_ok=True)
open(f'{res}/values/ic_launcher_background.xml', 'w').write(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
    '    <color name="ic_launcher_background">#14263D</color>\n</resources>\n')
