"""Pair equal camera samples and show a temporal residual. No inference of a defect from RGB alone."""
from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
import csv,subprocess,numpy as np,json,sys
base=Path('.work/z17')
out=Path('reports/z17')
tags=['before',sys.argv[1] if len(sys.argv)>1 else 'last']
left,right=[list(csv.reader(open(base/t/'frames.csv')))[1:] for t in tags]
assert len(left)==len(right)==3234 and all(x[:7]==y[:7] for x,y in zip(left,right))
font=ImageFont.truetype('C:/Windows/Fonts/arial.ttf',18)
def frame(tag,key):
 return Image.open(base/tag/key).convert('RGB').resize((480,270),Image.Resampling.BILINEAR)
def heat(a):
 # Temporal second difference suppresses linear intensity drift.
 e=np.abs(np.diff(np.asarray(a,dtype='f'),n=2,axis=0)).mean((0,3))
 v=np.clip(e/32.,0,1)
 return Image.fromarray(np.stack([255*v,195*v**2,45*(1-v)],-1).astype('u1')),round(float((e>18).mean()),6)
video=subprocess.Popen(['ffmpeg','-v','error','-y','-f','rawvideo','-pix_fmt','rgb24','-s','960x600','-r','12','-i','-','-c:v','libx264','-crf','17','-pix_fmt','yuv420p',str(out/'comparison.mp4')],stdin=subprocess.PIPE)
metrics=[]
sheet=Image.new('RGB',(960,3*300))
for k,s in enumerate(['hanasakigawa','haneoka','tsukinomori']):
 for aa in [0,1]:
  for i in range(100):
   n=18 if i in [0,8,12] else 5
   seq=[[frame(t,f'{s}_{aa}_{i:03}_{j:02}.jpg') for j in range(n)] for t in tags]
   h=[heat(x) for x in seq]
   metrics.append([s,aa,i,*[v for _,v in h],round(float(np.asarray(seq[1][0].convert('L')).std()),2)])
   if i not in [0,8,12] and not (k==1 and i in [10,20,48,68,88]) and not (k==0 and i in [78,88]):continue
   im=Image.new('RGB',(960,600),'#111a2b')
   draw=ImageDraw.Draw(im)
   for l in range(2):
    im.paste(h[l][0],(480*l,330))
    draw.text((10+480*l,4),f'{s}   {i:03}   TAA {aa}     '+['BEFORE','AFTER'][l],font=font)
    draw.text((10+480*l,304),f'Temporal RGB residual   {h[l][1]:.2%} over threshold',font=font)
   for j in range(n):
    for l in range(2):im.paste(seq[l][j],(480*l,30))
    video.stdin.write(im.tobytes()*(3 if n==5 else 1))
    if not aa and j==min(8,n//2):
     im.save(out/f'{s}_{i}.jpg',quality=94)
     if i==[12,48,0][k]:sheet.paste(im.crop((0,0,960,300)),(0,300*k))
video.stdin.close()
assert not video.wait()
sheet.save(out/'comparison.jpg',quality=93)
with open(out/'temporal.csv','w',newline='') as f:
 w=csv.writer(f);w.writerow(['school','taa','station','before','after','after_std']);w.writerows(metrics)
print('low variance',sum(x[-1]<5 for x in metrics))
for aa in range(2):print(aa,sorted((x for x in metrics if x[1]==aa and x[2]%10 in (0,8)),key=lambda x:-x[4])[:4])
