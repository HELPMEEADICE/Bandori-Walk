"""Build the offline video chapter guide from the recorded frame offsets."""
from pathlib import Path
import json

p = Path('reports/motion015')
route = json.loads((p/'route.json').read_bytes())
meta = json.loads((p/'video.json').read_bytes())
metrics = json.loads((p/'metrics.json').read_bytes())['all']
feet = json.loads((p/'foot_review.json').read_bytes())['after']
assert route['images'] == int(meta['nb_frames'])
chapters = {
    "walk": ("花咲川", "起步与步行", "观察上身反向旋转和双臂摆动。此段使用 CC0 女性样本转换的 VRM 1.0。"),
    "run": ("花咲川", "加速与急停", "检查跑步步频变化、松开方向后的制动和身体回正。"),
    "turn": ("花咲川", "反向、侧转与跳跃", "先反向输入，再向右转。离地和落地由程序在动捕姿态上分层处理。"),
    "crouch": ("花咲川", "蹲下与起身", "观察膝盖朝向、重心高度和前倾。"),
    "view": ("花咲川", "人称切换与换肩", "角色随镜头靠近而淡出，切回第三人称时从另一侧观察。"),
    "diagnostics": ("花咲川", "骨骼与轨迹", "浅蓝为人物骨骼，薄荷绿为预测轨迹，橙色为匹配轨迹，红色十字为支撑脚。"),
    "HANASAKIGAWA stairs": ("花咲川", "上楼梯", "逐帧检查脚掌、脚跟和台阶边界。碰撞斜面与可见踏板存在高度差。"),
    "door": ("花咲川", "打开体育馆移门", "检查伸手与门体运动。测试开始前将这一扇门设为关闭。"),
    "call": ("羽丘", "呼叫电梯", "换用较高的 CC0 男性 VRM 0.x。对准一楼上行按钮后触发交互。"),
    "enter": ("羽丘", "进轿厢与选层", "狭小空间内跟随距离缩短，角色可能完全淡出。检查按钮可达性。"),
    "ride": ("羽丘", "电梯上行", "从一楼升到二楼，途中环顾轿厢。记录角色相对平台的水平与竖直偏差。"),
    "exit": ("羽丘", "离开电梯", "检查门槛、角色重现和跟随距离恢复。"),
    "TSUKINOMORI stairs": ("月之森", "另一种楼梯坡度", "切换回原始女性 VRM 0.x，观察楼梯顶部的最后几步和停稳。"),
}
items = []
for key, tick, frame in route['chapters']:
    school, title, note = chapters[key]
    items.append([round(frame / 30, 4), school, title, note])
assert len(items) == len(chapters) and items[-1][0] < float(meta['duration'])
template = """<!doctype html>
<html lang="zh-Hans"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>三校动作回放 · 漫步邦多利</title>
<style>
:root{--bg:#f4f5f0;--ink:#183a36;--green:#006953;--dim:#53716d;--line:#cbdad3;--tint:#d9ede3}
*{box-sizing:border-box}body{margin:0;color:var(--ink);background:var(--bg);font:15px/1.6 "Segoe UI","Microsoft YaHei",sans-serif;font-variant-numeric:tabular-nums}
main{max-width:1500px;padding:26px 4vw 42px;margin:auto}header,nav,section,.bar,footer,.stats{display:flex;gap:18px;align-items:center}
header,.bar,footer{justify-content:space-between;flex-wrap:wrap}header{border-bottom:1px solid var(--line);padding-bottom:18px;margin-bottom:22px}
h1,h2,p{margin:0}h1{font-size:clamp(25px,3vw,36px);letter-spacing:.05em}h2{font-size:21px}
small,footer,.meta,#note{color:var(--dim);font-size:13px}a{color:var(--green);text-underline-offset:4px}
section{align-items:stretch;gap:24px}article{min-width:0;flex:1}video{display:block;aspect-ratio:16/9;width:100%;background:#132b28;border-radius:9px}
aside{width:310px}button{cursor:pointer;border:0;background:none;font:inherit;color:inherit}aside button{width:100%;display:grid;grid-template-columns:49px 1fr auto;align-items:center;gap:8px;text-align:left;border-bottom:1px solid var(--line);padding:9px 10px;font-size:14px}
button:hover,button[aria-current=true]{background:var(--tint);color:var(--green)}button[aria-current=true]{box-shadow:inset 3px 0 var(--green);font-weight:600}
time{font:13px Consolas,monospace;color:var(--dim)}.bar{margin:14px 0 5px;gap:8px}nav{flex-wrap:wrap}.bar nav{gap:4px}.bar button{padding:4px 10px;border-radius:5px;border:1px solid var(--line);font-size:13px}
.stats{margin:25px 0 16px;border-block:1px solid var(--line);padding:18px 0;justify-content:space-between;flex-wrap:wrap}
.stats strong{display:block;font-size:25px;font-weight:600}.stats span{font-size:14px;color:var(--dim)}.meta{max-width:1000px}footer{margin-top:18px}#note{min-height:46px}
@media(max-width:920px){section{display:block}aside{margin-top:10px;width:100%;display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr))}.bar nav{gap:2px}.stats>div{min-width:42%}}
</style></head><body><main>
<header><div><h1>三校动作回放</h1><small>漫步邦多利　/　V0.1.5　　Windows · Vulkan · 720p · 30 fps</small></div>
<nav><a href="index.html">步态档案 ↗</a><a href="campus.mp4">原始录像</a><a href="trace.png">轨迹图</a><a href="zh_CN_matching.png">调试页</a></nav></header>
<section><article><video id="film" preload="metadata" poster="walk.png" controls playsinline muted src="campus.mp4"></video>
<div class="bar"><h2 id="title"></h2><nav id="rates" aria-label="播放控制"></nav></div><p id="note"></p>
</article><aside id="chapters" aria-label="录像章节"></aside></section>
<div class="stats">
<div><strong>@@search <span>ms</span></strong><small>三校录像 · 单次搜索 P95</small></div>
<div><strong>@@depth <span>mm</span></strong><small>足部专项 · 鞋底穿地 P95</small></div>
<div><strong>@@slide <span>mm / 帧</span></strong><small>足部专项 · 锁脚位移峰值</small></div>
<div><strong>@@jump <span>° / 帧</span></strong><small>足部专项 · 关节最大角差 P95</small></div></div>
<p class="meta">章节内连续录制，切校与重设起点的等待已省略。录像无声。脚部统计来自独立的 60 Hz 测试，按实际蒙皮后的足部顶点与碰撞地面计算。游戏不附带角色。</p>
<footer><nav><a href="tour.csv">逐帧记录</a><a href="foot_review.json">足部复测</a><a href="ATTRIBUTION.txt">动作数据署名与许可</a></nav><span>© 2022 Bandai Namco Research Inc. · CC BY-NC 4.0</span></footer>
</main><script>
const items=@@chapters, film=document.getElementById("film"),buttons=[],speeds=[];
function control(label,handler,root){
 const b=document.createElement("button");b.type="button";b.textContent=label;b.onclick=handler;document.getElementById(root).append(b);return b
}
items.forEach(([time,school,name,note],i)=>{
 const b=control("",()=>{film.currentTime=time;sync()}, "chapters")
 for(const [tag,value] of [["time",time.toFixed(1)+"s"],["span",name],["small",school]]){
 const e=document.createElement(tag);e.textContent=value;b.append(e)
 }
 buttons.push(b)
})
function sync(){
 let i=0;while(i+1<items.length && items[i+1][0]<=film.currentTime+.001)i++
 buttons.forEach((b,j)=>b.setAttribute("aria-current",String(i===j)))
 document.getElementById("title").textContent=items[i][1]+"　"+items[i][2]
 document.getElementById("note").textContent=items[i][3]
 speeds.forEach(([b,x])=>b.setAttribute("aria-current",String(film.playbackRate===x)))
}
function step(n){film.pause();film.currentTime=Math.max(0,film.currentTime+n/30)}
control("上一帧",()=>step(-1),"rates");control("下一帧",()=>step(1),"rates")
for(const x of [.25,.5,1])speeds.push([control(x+"×",()=>{film.playbackRate=x;sync()},"rates"),x])
for(const evt of ["timeupdate","ratechange","seeked"])film.addEventListener(evt,sync)
sync()
</script></body></html>"""
for key, value in {
    'search': metrics['search_us']['p95']/1000, 'depth': feet['shoe_below_mm']['p95'],
    'slide': feet['locked_slide_mm_tick']['peak'], 'jump': feet['max_local_deg_tick']['p95']
}.items():
    template = template.replace('@@'+key, f'{value:.2f}')
(p/'field.html').write_text(template.replace('@@chapters', json.dumps(items, ensure_ascii=False)), encoding='utf-8')
