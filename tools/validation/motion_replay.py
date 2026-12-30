"""Pair exported viewport sequence with nearest 60 Hz motion samples for offline playback."""
import csv
import json
import math
from pathlib import Path

root = Path(__file__).resolve().parents[2]
folder = root / "reports/movement"
data = json.loads((folder/"film.json").read_text())
clips = []
labels = dict(walk="起步与步行", run="奔跑", brake="急停", right="横移", reverse="反向",
              jump="跳跃与落地", land="跳跃与落地", duck="蹲行", rise="起身", turn="转向", rest="回正")
for school, name in zip(["hanasakigawa", "haneoka", "tsukinomori"], ["花咲川", "羽丘", "月之森"]):
    for suffix, section in zip(["30", "up", "down"], ["校门", "上楼", "下楼"]):
        key = school+"_"+suffix
        n = data["results"][("film_" if suffix=="30" else "")+key]["frames"]
        with (folder/("film_"+key+".csv")).open() as f:
            rows = list(csv.DictReader(f))
        samples = []
        for i in range(n):
            r = rows[min(2*i,len(rows)-1)]
            vals = [math.hypot(float(r["vx"]),float(r["vz"])), float(r["eye_y"]),
                    float(r["roll"]), float(r["fov"])]
            samples.append([labels.get(r["stage"],section),*[round(v,4) for v in vals]])
        clips.append([name,section,samples])
assert sum(len(c[2]) for c in clips)==data["images"]
page = """<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>漫步邦多利 · 移动实测 0.1.1</title>
<style>
*{box-sizing:border-box}body{background:#0e1929;color:#edf4ff;margin:0 auto;max-width:1320px;padding:3vw;font:15px/1.55 system-ui,'Microsoft YaHei',sans-serif}
header,nav,section,article{display:flex;align-items:center;gap:10px;flex-wrap:wrap}header{justify-content:space-between}h1{margin:0;font-size:clamp(21px,3vw,32px);letter-spacing:.04em}small,footer{color:#a0b6cf}small{letter-spacing:.08em}
nav{margin:24px 0 16px;gap:6px}button{border:1px solid #334661;background:#15243a;color:#dceaff;padding:8px 14px;border-radius:8px;cursor:pointer;font:inherit}button:hover{border-color:#79ded3}button.on{color:#0e1929;background:#84e6d6;border-color:transparent;font-weight:600}
main{display:grid;grid-template-columns:minmax(0,2.2fr) minmax(255px,1fr);gap:22px}
video{display:block;border-radius:13px;width:100%;background:#08101a}aside{display:grid;gap:9px}
article{background:#17283e;border-radius:12px;padding:12px 16px;justify-content:space-between;gap:4px}
strong{font-size:19px;font-variant-numeric:tabular-nums}svg{display:block;width:100%;height:48px;cursor:crosshair}
section{margin:14px 0;justify-content:space-between}section b{font-size:19px;color:#84e6d6}footer{font-size:13px;margin-top:18px;border-top:1px solid #344359;padding-top:16px}
#actions button{padding:6px 10px;font-size:13px}#actions{display:flex;gap:6px;flex-wrap:wrap}
@media(max-width:850px){main{display:block}aside{margin-top:16px;grid-template-columns:1fr 1fr}button{padding:6px 9px}article{padding:10px}}
</style>
<header><h1>漫步邦多利 · 移动实测</h1><small>0.1.1　/　VULKAN　/　720P　30 FPS</small></header>
<nav></nav><main><div><video controls playsinline preload="auto" src="../../screenshots/movement/BandoriWalk-0.1.1.mp4"></video>
<section><b></b><small id="stamp"></small></section><div id="actions"></div></div>
<aside></aside></main>
<footer>自然模式 · 选择学校和片段，点击曲线可定位到对应帧。每段单独绘制，眼高相对脚底。数值取自 60 Hz 物理记录，画面包含渲染插值。<br>各校校门、上楼与下楼分别从独立起点录制。楼梯段在平台切换方向。视频没有音轨。</footer>
<script>
const clips=DATA, video=document.querySelector('video'), nav=document.querySelector('nav'), panels=document.querySelector('aside'), actions=document.querySelector('#actions');
const fields=[['水平速度',' m/s','#81e5d3',2],['眼高',' m','#ffce8c',3],['侧倾','°','#b7b4ff',2],['视野','°','#84c8ff',2]];
let total=0,active=-1;
function addButton(parent,title,frame){let b=document.createElement('button');b.textContent=title;b.onclick=()=>{video.currentTime=frame/30};parent.append(b);return b}
for(let c of clips){c.offset=total;c.tab=addButton(nav,c[0]+' · '+c[1],total);total+=c[2].length}
for(let [name,unit,color] of fields){let card=document.createElement('article');card.innerHTML='<span>'+name+'</span><strong style="color:'+color+'"></strong><svg viewBox="0 0 400 54" preserveAspectRatio="none"><path fill="none" stroke="'+color+'" stroke-width="2"/><path stroke="#fff" d="M0 0V54"/></svg>';panels.append(card);
card.lastChild.onclick=e=>{let c=clips[active];video.currentTime=(c.offset+Math.floor(e.offsetX/card.lastChild.clientWidth*c[2].length))/30}}
function draw(){
 const f=Math.min(total-1,Math.floor(video.currentTime*30+.001)),i=clips.findIndex(c=>f<c.offset+c[2].length),c=clips[i],samples=c[2],idx=f-c.offset,row=samples[idx];
 if(i!==active){
 active=i;clips.forEach((v,j)=>v.tab.classList.toggle('on',i===j));actions.replaceChildren();
 samples.forEach((v,j)=>{if(!j||samples[j-1][0]!==v[0])addButton(actions,v[0],c.offset+j)});
 fields.forEach((item,k)=>{let values=samples.map(v=>v[k+1]),lo=Math.min(...values),hi=Math.max(...values),span=Math.max(hi-lo,[.1,.04,.1,.5][k]);
 panels.children[k].querySelector('path').setAttribute('d',values.map((v,j)=>(j?'L':'M')+(400*j/(values.length-1))+','+(27-23*(v-(lo+hi)/2)/span)).join(''))})
 }
 document.querySelector('b').textContent=c[0]+'　'+row[0];document.getElementById('stamp').textContent=(f+1)+' / '+total+' 帧';
 fields.forEach(([name,unit,color,d],k)=>{let p=panels.children[k];p.querySelector('strong').textContent=row[k+1].toFixed(d)+unit;p.querySelector('path:last-child').setAttribute('transform','translate('+(400*idx/(samples.length-1))+',0)')});
}
function loop(){draw();if(!video.paused&&!video.ended)requestAnimationFrame(loop)}
video.onplay=loop;video.onseeked=video.ontimeupdate=draw;draw();
</script></html>"""
(folder/"replay.html").write_text(page.replace("=DATA,", "="+json.dumps(clips, ensure_ascii=False)+","),encoding="utf8")
