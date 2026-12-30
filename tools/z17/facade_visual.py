"""Rebuild side-by-side frame evidence from zfacade.gd captures."""
from pathlib import Path
import csv
import subprocess
import numpy as np
from PIL import Image, ImageDraw, ImageFont

root = Path('.work/z17')
out = Path('reports/z17/facade')
out.mkdir(exist_ok=True,parents=True)
font = ImageFont.truetype('arial.ttf',18) if Path('C:/Windows/Fonts/arial.ttf').exists() else ImageFont.load_default()
tags = ['facade_before','facade_final']
metrics = []
video = subprocess.Popen(['ffmpeg','-v','error','-y','-f','rawvideo','-pix_fmt','rgb24',
    '-s','1280x600','-r','10','-i','-','-c:v','libx264','-crf','16','-pix_fmt','yuv420p',
    str(out/'comparison.mp4')],stdin=subprocess.PIPE)
for school, name in enumerate(['Hanasakigawa','Haneoka','Tsukinomori']):
    for i in range([4,11,8][school]):
        for aa in [0,1]:
            key = f'{school}_{i:02}_{aa}'
            canvas = Image.new('RGB',(1280,600),'#111a2b')
            draw = ImageDraw.Draw(canvas)
            frames = []
            valid = (school,i) != (2,7)
            row = [name,i,aa]
            for side,tag in enumerate(tags):
                seq = [Image.open(root/tag/f'{key}_{j:02}.png').convert('RGB') for j in range(12)]
                frames.append(seq)
                # RGB second difference includes legitimate motion, especially on edges.
                e = np.abs(np.diff(np.asarray(seq,dtype='f'),n=2,axis=0)).mean((0,3))
                v = np.clip(e/32,0,1)
                heat = Image.fromarray(np.stack([255*v,195*v**2,45*(1-v)],-1).astype('u1'))
                score = float((e>18).mean())
                row.append(score)
                x = side*640
                canvas.paste(heat.resize((320,180)),(x,420))
                draw.text((x+12,4),f'{name}   {i:02}    TAA {aa}    '+['BEFORE','AFTER'][side],font=font)
                draw.text((x+335,480),f'RGB residual > 18    {score:.3%}',font=font)
            if valid:
                metrics.append(row)
            else:
                draw.text((360,535),'Camera intersects geometry. Excluded.',font=font)
            for j in range(12):
                for side in [0,1]:
                    canvas.paste(frames[side][j],(side*640,36))
                video.stdin.write(canvas.tobytes())
                if j == 5:
                    canvas.save(out/f'{key}.png')
video.stdin.close()
assert video.wait()==0
with (out/'temporal.csv').open('w',newline='') as f:
    writer = csv.writer(f)
    writer.writerow(['school','station','taa','before','after'])
    writer.writerows(metrics)


if (root/'porch').is_dir():
    for aa in [0,1]:
        sheet = Image.new('RGB',(1280,1800))
        for i in range(10):
            frame = Image.open(root/'porch'/f'2_{i:02}_{aa}_05.png')
            sheet.paste(frame,(640*(i%2),360*(i//2)))
        sheet.save(out/f'porch_{aa}.jpg',quality=95)
