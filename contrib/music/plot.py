"""Render waveform, power spectrum, loudness and join diagnostics from local data."""
from pathlib import Path
import json,os
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import signal
import soundfile as sf

HERE=Path(__file__).resolve().parent
FS=44100
FONT=Path(os.environ.get('WINDIR','C:/Windows'))/'Fonts'/'msyh.ttc'
WHITE='#f3f8ff'
GRAY='#a1b8ce'
MINT='#62dbc6'
GOLD='#ffba77'
BLUE='#8eafff'
RULE='#344861'
INK='#101e31'
BG='#081523'

def render(i,track,seam):
    row=json.loads((HERE/('track_%02d.json'%i)).read_text('utf8'))
    x,_=sf.read(HERE.parents[1]/'music'/(row['title']+'.mp3'),dtype='float32')
    y,_=sf.read(HERE/'runtime'/track['file'],dtype='float32')
    img=Image.new('RGB',(1536,1140),BG)
    d=ImageDraw.Draw(img)
    def label(x,y,s,c=WHITE,size=20,anchor='lm'):
        d.text((x,y),s,c,font=ImageFont.truetype(str(FONT),size),anchor=anchor)
    def line(x,y,x2,y2,c=RULE,w=1):
        d.line((x,y,x2,y2),fill=c,width=w)
    def panel(top,h):
        d.rectangle((left,top,right,top+h),fill=INK)
        for t in range(0,int(row['source_s']),10):
            u=maptime(t)
            line(u,top,u,top+h)
    def trace(xs,ys,c,width=2):
        d.line(list(zip(xs.tolist(),ys.tolist())),fill=c,width=width)
    left,right=122,1470
    width=right-left
    def maptime(t):
        return left+width*t/row['source_s']
    e=row['edit']
    z=row['source']
    spec=row['rhythm_and_spectrum']
    label(54,50,'BANDORI WALK     /     0.1.2     /     MUSIC     /     %02d'%i,MINT,19)
    label(54,108,row['title'],WHITE,40)
    label(1470,58,"%.3f s    ·    44.1 kHz    ·    Stereo    ·    %g BPM"%(row['source_s'],spec['bpm']),GRAY,22,'rm')
    label(1470,110,"%.1f LUFS    ·    %.1f dBTP    ·    %.1f LU LRA"%(z['lufs'],z['dbtp'],z['lra_lu']),WHITE,28,'rm')
    line(54,155,1470,155)
    label(54,190,'原曲波形',WHITE,22)
    a,b=e['original_loop_s']
    label(1470,190,'循环区间  %.3f – %.3f s      /      原曲淡出约 %.2f s 开始'%(a,b,e['original_release_s']),GOLD,20,'rm')
    panel(222,150)
    scale=74
    label(left-16,224,'+1',GRAY,16,'rm')
    label(left-16,297,'0',GRAY,16,'rm')
    label(left-16,372,'–1',GRAY,16,'rm')
    line(left,297,right,297)
    for col,block in enumerate(np.array_split(x,width)):
        line(left+col,297-block.max()*scale,left+col,297-block.min()*scale,MINT if maptime(a)<=left+col<maptime(b) else BLUE)
    for t in (a,b):
        line(maptime(t),218,maptime(t),377,GOLD,2)
    label(54,410,'频谱',WHITE,22)
    label(1470,410,'左右声道均值   /   2048 点 Hann 窗   /   暗至亮为 −90 至 −20 dBFS',GRAY,18,'rm')
    f,t,st=signal.stft(x.mean(1),FS,nperseg=2048,noverlap=1024)
    h=228
    db=20*np.log10(2*abs(st)+1e-8)
    grid=np.geomspace(18000,43,h)
    idx=np.round(grid/f[1]).astype(int)
    pixels=np.array([chunk[idx].max(axis=1) for chunk in np.array_split(db,width,axis=1)]).T
    colors=np.array([[11,22,42],[36,53,107],[41,134,153],[104,215,190],[255,220,149],[255,254,234]])
    lut=np.stack([np.interp(pixels,np.linspace(-90,-20,len(colors)),channel) for channel in colors.T],axis=2)
    img.paste(Image.fromarray(lut.astype('uint8')),(left,444))
    for k in [16000,4000,1000,250,63]:
        label(left-16,444+np.argmin(abs(grid-k)),('%gk'% (k/1000)) if k>999 else str(k),GRAY,16,'rm')
    label(54,708,'短时响度',WHITE,22)
    label(1470,708,'3 秒窗口   /   每 0.1 秒采样   /   LUFS',GRAY,18,'rm')
    panel(744,152)
    for k in (-8,-16,-24,-32,-40):
        v=744+(-8-k)*152/32
        line(left,v,right,v)
        label(left-16,v,str(k),GRAY,16,'rm')
    st=np.array(z['short_term_s_lufs'])
    trace(maptime(st[:,0]),744+np.clip(-8-st[:,1],0,32)*152/32,GOLD,3)
    for t in range(0,int(row['source_s'])+1,10):
        label(maptime(t),918,'%ds'%t,GRAY,16,'mm')
    label(54,968,'运行版循环点前后各 5 ms',WHITE,22)
    label(1470,968,'左声道',MINT,18,'rm')
    label(1375,968,'右声道',BLUE,18,'rm')
    line(left,1052,right,1052)
    n=220
    frames=np.arange(-n,n+1)
    samples=y[track['loop_start']+frames%seam['cycle_frames']]
    u=left+(frames+n)*width/(2*n)
    for j,c in [(1,BLUE),(0,MINT)]:
        trace(u,1052-57*samples[:,j]/abs(samples).max(),c,2)
    line((left+right)/2,992,(left+right)/2,1114,GOLD,2)
    img.save(HERE/('track_%02d.png'%i),optimize=True)

tracks=json.loads((HERE/'runtime'/'tracks.json').read_text('utf8'))
seams=json.loads((HERE/'seams.json').read_text('utf8'))
for i,(row,test) in enumerate(zip(tracks,seams),1):
    render(i,row,test)
