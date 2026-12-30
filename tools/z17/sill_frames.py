"""Compare the same 24 mm lateral camera motion before and after the sill patch."""
from pathlib import Path
import csv
import subprocess
from PIL import Image, ImageDraw
import numpy as np

base = Path(".work/z17")
dest = Path("reports/z17/windows")
dest.mkdir(parents=True, exist_ok=True)
source = [base / tag for tag in ("sill_before", "sill_after")]
for directory in source:
    assert "SILLS_DONE" in directory.with_suffix(".log").read_text(encoding="utf8")
rows = []
video = subprocess.Popen([
    "ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24",
    "-s", "1000x900", "-r", "10", "-i", "-", "-c:v", "libx264", "-crf",
    "15", "-pix_fmt", "yuv420p", str(dest / "windows.mp4")], stdin=subprocess.PIPE)
for i in range(6):
    for aa in (0, 1):
        seq = []
        for frame in range(16):
            imgs = [Image.open(p / f"{i}_{aa}_{frame:02d}.png").convert("RGB") for p in source]
            stack = Image.new("RGB", (1000, 900))
            for j, im in enumerate(imgs):
                stack.paste(im, (0, j * 450))
            seq.append(np.asarray(stack.convert("L")).reshape(2, 450, 1000))
            draw = ImageDraw.Draw(stack)
            for j, text in enumerate(["BEFORE", "AFTER"]):
                y = 450 * j
                draw.rectangle((0, y, 188, y+25), fill="#132035")
                draw.text((8,y+5), f"{text}   VIEW {i}   TAA {aa}   {frame:02}", fill="white")
            video.stdin.write(stack.tobytes())
            if frame == 7:
                stack.save(dest / f"window_{i}_{aa}.png")
        # Same-camera ROI only. Exclude the jamb and the glass above the rail.
        if i == 0:
            signal = np.array(seq, dtype=np.int16)
            yy, xx = np.mgrid[:450, :1000]
            band = (xx > 150) & (xx < 690) & (abs(yy - (323 - .30 * xx)) < 21)
            for j in (0, 1):
                roi = signal[:,j,band]
                rows.append([aa,source[j].name,int((np.ptp(roi,axis=0)>45).sum()),int(band.sum())])
video.stdin.close()
assert video.wait() == 0
with (dest / "residual.csv").open("w", newline="") as out:
    writer = csv.writer(out)
    writer.writerow(["taa","tag","range_over_45","pixels"])
    writer.writerows(rows)
print(rows)
if any(pixels for aa, tag, pixels, total in rows if tag == "sill_after"):
    raise SystemExit("Inspect courtyard sill temporal variation")
