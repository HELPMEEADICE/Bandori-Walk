"""Offline listening index next to the unedited Godot captures."""
from pathlib import Path
import json
P=Path("reports/audio")
read=lambda f:json.loads((P/(f+".json")).read_text(encoding='utf8'))
m=read("mix")
s=read("session")
a=m["walk"]
pages=[]
def section(title,file,rows):
    buttons=''.join(f'<button data-t="{t:.3f}"><span>{int(t)//60:02}:{int(t)%60:02}</span> {label}</button>' for t,label in rows)
    pages.append(f'<section><h2>{title}</h2><audio controls preload="metadata" src="{file}.wav"></audio><div>{buttons}</div></section>')
if (P/"summer.json").exists():
    section("夏日午后　从窗边到走廊","summer",[(0,"教室"),(2.35,"开窗"),(6,"电车经过"),(11,"穿过课桌"),(15.4,"推门进入走廊")])
section("羽丘 S3-C　窗户对照","window",[(0,"晴天关窗"),(3.55,"开窗听蝉鸣"),(7.42,"雨落庭院"),(11.2,"关窗听雨")])
school={"hanasakigawa":"花咲川","haneoka":"羽丘","tsukinomori":"月之森"}
event={"gate":"步行与跑跳","class":"夏日教室","lift":"电梯","eaves":"屋檐","hallway":"走廊","stairs0":"上下楼","storm":"积水","night":"夜间庭院"}
section("三校实录　移动与交互","walk",[(max(0.,t-{"hallway":1.3,"stairs0":2.6,"eaves":1.7,"storm":2.,"night":1.6}.get(k,0)),school[which]+" "+event[k]) for t,which,k,*_ in s["stamps"] if k in event])
section("四首单曲　接缝前后","seams",[(q["boundary_s"]-1.6,q["title"]) for q in m["seams"]["tracks"]])
section("自动切歌与关闭","transitions",[(0,"随机"),(5.8,"顺序"),(11.6,"点播"),(23,"关闭音乐")])
if (P/"surfaces.json").exists():
    section("大空间　无背景音乐","surfaces",[(max(t-1.4,0),school[k]+" "+{"GYM":"体育馆","HALL":"礼堂","MUSIC":"音乐教室"}[e]) for t,k,e,*_ in read("surfaces")["zones"]])
(P/"index.html").write_text(f"""<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>漫步邦多利 · 试听室</title>
<style>body{{background:#0d1828;color:#e9f3ff;font:16px/1.65 system-ui,sans-serif;max-width:1040px;margin:auto;padding:5vw}}small,span{{color:#7ddece;font-variant-numeric:tabular-nums}}h1{{font-size:clamp(26px,4vw,46px);margin:.5em 0}}h2{{font-size:21px}}p{{color:#adc2d9}}img,audio{{width:100%}}section{{padding:18px 0 28px;border-top:1px solid #374458}}div{{display:flex;flex-wrap:wrap;gap:9px;margin-top:14px}}button{{color:inherit;background:#192b42;border:1px solid #314863;border-radius:7px;cursor:pointer;padding:9px 14px;font:inherit}}button:hover,button:focus{{border-color:#7ddece}}span{{margin-right:7px}}</style>
<small>漫步邦多利　 /　 0.1.2　 /　 48 kHz</small>
<h1>校园试听室</h1><p>三校漫游录音长 {a["seconds"]:.1f} 秒，综合响度 {a["LUFS"]} LUFS，真峰值 {a["dBTP"]} dBTP。请从较低音量开始，点击时间点直接试听。</p>
<p>录音来自游戏主总线。各测试点之间有传送。单曲检查会快进到每首结尾前两秒，快进产生的跳转不属于循环接缝。</p>
{''.join(pages)}<img alt="实录波形与频谱" src="mix.png">
<script>
const players=[...document.querySelectorAll('audio')];
for(const a of players) a.onplay=()=>players.forEach(b=>{{if(b!==a)b.pause()}});
for(const b of document.querySelectorAll('button')) b.onclick=()=>{{const a=b.closest('section').querySelector('audio');a.currentTime=+b.dataset.t;a.play()}};
</script></html>""",encoding='utf8')
