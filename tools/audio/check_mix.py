"""Inspect actual post-limiter Godot WAVs. Windows, Python 3, ffmpeg, scipy, soundfile, pillow."""
from pathlib import Path
import json, subprocess, re
import numpy as np
from scipy import signal
import soundfile as sf
from PIL import Image,ImageFont,ImageDraw
P=Path("reports/audio")
session=json.loads((P/"session.json").read_text())
data={}
def meter(path):
    log=subprocess.run(['ffmpeg','-hide_banner','-i',str(path),'-af','ebur128=peak=true','-f','null','-'],capture_output=True).stderr.decode(errors='replace')
    tail=log.split("Summary:")[-1]
    get=lambda key:float(re.search(key+r':\s+(-?[\d.]+)',tail)[1])
    return dict(LUFS=get('I'),dBTP=get('Peak'),LRA=get("LRA"),seconds=sf.info(path).duration)
for name in ['walk','seams','transitions','window','summer','surfaces']:
    data[name if name!='window' else 'window_take']=meter(P/(name+'.wav'))
x,fs=sf.read(P/'walk.wav')
def band(x):
    y=signal.sosfilt(signal.butter(5,[3200,11500],fs=fs,btype='band',output='sos'),x,axis=0)
    return dict(rms_dBFS=round(10*np.log10(np.mean(x*x)),2),high_dBFS=round(10*np.log10(np.mean(y*y)),2))
idx={row[2]:row[0] for row in session['stamps'] if row[1]=='haneoka'}
for name in ['class','window','rain_open','shut']:
    t=idx[name]+.25
    data[name]=band(x[round(t*fs):round((t+1.85)*fs)])
data['rain_delta_db']=round(data['rain_open']['high_dBFS']-data['shut']['high_dBFS'],2)
data['day_delta_db']=round(data['window']['high_dBFS']-data['class']['high_dBFS'],2)
limits=json.loads((P/"limits.json").read_text())
window,rate=sf.read(P/"window.wav")
match={}
for row in limits["stamps"]:
    t=row[0]+.12
    match[row[2]]=band(window[int(t*rate):int((t+1.97)*rate)])
for tag in ["clear","rain"]:
    match[tag+"_delta_db"]=round(match[tag+"_open"]["high_dBFS"]-match[tag+"_closed"]["high_dBFS"],2)
data["controlled"]=match
gaps=json.loads(Path("contrib/music/game_seams.json").read_text())
data['seams']['tracks']=[{k:v for k,v in r.items() if k!='probes'} for r in gaps['tracks']]
(P/'mix.json').write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf8')
print(json.dumps({**data,"seams":len(gaps['tracks'])},indent=1))
length=len(x)/fs
W=1480
im=Image.new('RGB',(W+160,840),'#0d1828')
d=ImageDraw.Draw(im)
def label(x,y,v,n=19,fill='#daebfa'):
    d.text((x,y),v,font=ImageFont.truetype('C:/Windows/Fonts/msyh.ttc',n),fill=fill)
label(64,30,'校园混音    /    0.1.2',34)
label(64,92,'Godot 4.7.2    ·    WASAPI    ·    48 kHz    ·    Stereo    ·    Master',20,'#80dcca')
r=data['walk']
label(870,48,f"{r['LUFS']} LUFS      {r['dBTP']} dBTP      {r['LRA']} LU LRA",29)
label(870,96,'羽丘教室开窗后，雨声段 3.2–11.5 kHz 能量变化  %+.1f dB'%match['rain_delta_db'],19,'#80dcca')
left=92
for y,ch in [(253,0),(410,1)]:
    label(36,y-12,'LR'[ch],22)
    for j,q in enumerate(np.array_split(x[:,ch],W)):
        d.line((j+left,y-83*q.max(),j+left,y-83*q.min()),fill='#68dbc9' if ch==0 else '#82b7ff')
mono=x.mean(1)
win=np.hanning(4096)
freq=np.fft.rfftfreq(len(win),1/fs)
freqs=np.geomspace(16000,45,230)
lookup=[]
for q in np.linspace(0,len(x)-len(win),W,dtype=int):
    fft=20*np.log10(np.abs(np.fft.rfft(mono[q:q+len(win)]*win))/win.sum()+1e-8)
    lookup.append(np.interp(freqs,freq,fft))
v=np.array(lookup).T
palette=np.array([[12,22,39],[30,53,92],[37,112,158],[47,188,183],[250,220,133],[255,131,98]])
rgb=np.stack([np.interp(v,[-108,-86,-70,-54,-40,-24],c) for c in palette.T],axis=-1)
im.paste(Image.fromarray(rgb.astype(np.uint8)),(left,509))
for hz,y in [(16000,503),(1000,611),(50,715)]:label(14,y,str(hz),17)
for i in range(0,int(length),10):
    px=left+int(i*W/length)
    label(px,746,str(i)+' s',16)
for school,tag,name in [('hanasakigawa','gate','花咲川'),('haneoka','after_switch','羽丘'),('haneoka','class','教室'),('haneoka','rain_open','雨天'),('haneoka','lift','电梯'),('tsukinomori','after_switch','月之森'),('tsukinomori','eaves','屋檐')]:
    t=next((r[0] for r in session['stamps'] if r[1:3]==[school,tag]),None)
    if t is None:continue
    px=left+int(t*W/length)
    d.line((px,173,px,739),fill='#9bb6cb')
    label(px+5,145,name,18)
label(90,792,'上方为左右声道波形，下方为单声道频谱（Hz，对数频率，亮色能量较高）。各场景之间含测试传送。',17,'#8ca9c7')
im.save(P/'mix.png')
