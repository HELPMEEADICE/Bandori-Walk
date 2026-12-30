"""Build reports/render014/{comparison.json,index.html} from all three fixed-camera runs.

Run from the workspace with python -X utf8 tools/rendering/gallery.py.
The output contains relative image URLs and embedded measurements, no local server.
"""
from __future__ import annotations

import csv
import datetime as dt
import hashlib
import json
import math
import os
from pathlib import Path
import re
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image

ROOT = next(d for d in Path(__file__).resolve().parents if (d / "tools/validation/comparison_metrics.py").is_file())
REPORTS = ROOT / "reports"
REFERENCE = REPORTS / "comparison"
OUT = REPORTS / "render014"
sys.path.insert(0, str(ROOT / "tools/validation"))
from audit_references import check_reference
from comparison_metrics import ColourPair, average, ssim

SCHOOLS = {"hanasakigawa": "花咲川", "haneoka": "羽丘", "tsukinomori": "月之森"}
COUNTS = {"hanasakigawa": 35, "haneoka": 39, "tsukinomori": 38}
VERSIONS = {"v013": "0.1.3", "v014": "0.1.4"}
LIMITS = dict(position_m=1e-4, basis=1e-5, sun=1e-5, fov_deg=5e-5, near_m=1e-6, far_m=.0002)
FIELDS = ("delta_e76", "ssim", "luminance", "abs_luminance_error", "mean_abs_luminance_error", "bright_fraction", "dark_fraction")
SPACES = {"outside": "室外", "inside": "室内", "threshold": "过渡区"}


def read(path):
    return json.loads(path.read_text(encoding="utf8"))


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def require(ok, message):
    if not ok:
        raise ValueError(message)


def vector(text, shape):
    raw = re.findall(r"[-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?", text, re.I)
    return np.array(raw, dtype=np.float64).reshape(shape)


def norm(value):
    return float(np.linalg.norm(value))


def validate(errors, label):
    for field, limit in LIMITS.items():
        require(0 <= errors[field] <= limit, f"{label}: {field} = {errors[field]} exceeds {limit}")


def read_camera(path, school, camera, version, target_sun):
    m = read(path)
    require((m["school"], m["id"], m["version"]) == (school, camera["id"], version), f"{path}: wrong capture metadata")
    require(m["render_driver"] == "vulkan", f"{path}: expected actual Vulkan capture")
    matrix = vector(m["world"], (4, 3))
    sun = vector(m["sun"], (3,))
    errors = dict(
        position_m=norm(matrix[3] - camera["origin"]), basis=norm(matrix[:3] - camera["basis"]),
        sun=norm(sun - target_sun), fov_deg=abs(m["fov"] - camera["fov"]),
        near_m=abs(m["near"] - camera["near"]), far_m=abs(m["far"] - camera["far"]))
    validate(errors, path)
    for field, key in (("camera_position_error_m", "position_m"), ("forward_error", "basis"), ("sun_error", "sun")):
        require(0 <= m[field] <= LIMITS[key], f"{path}: {field} = {m[field]}")
    return dict(
        version=m["version"], engine=m["engine"], driver=m["render_driver"],
        camera_file_sha256=sha(path), transform=matrix.tolist(), sun=sun.tolist(),
        sun_error=m["sun_error"], camera_position_error_m=m["camera_position_error_m"],
        forward_error=m["forward_error"], fov=m["fov"], near=m["near"], far=m["far"],
        against_manifest=errors)


def compare_poses(a, b, label):
    difference = np.subtract(a["transform"], b["transform"])
    errors = dict(
        position_m=norm(difference[3]), basis=norm(difference[:3]),
        sun=norm(np.subtract(a["sun"], b["sun"])),
        fov_deg=abs(a["fov"] - b["fov"]), near_m=abs(a["near"] - b["near"]),
        far_m=abs(a["far"] - b["far"]))
    validate(errors, label)
    return errors


def load_png(path, size):
    with Image.open(path) as image:
        require(image.format == "PNG" and image.size == size and image.mode == "RGB", f"{path}: expected original RGB PNG {size}")
        return np.array(image)


def measure(reference, sample):
    # Compute every metric on the original arrays. No remapping, crop or fitted exposure.
    pair = ColourPair(reference, sample)
    luminance = average(pair.lum2)
    ref_luminance = average(pair.lum1)
    return ref_luminance, dict(
        delta_e76=average(pair.de), ssim=ssim(pair.y1, pair.y2), luminance=luminance,
        abs_luminance_error=abs(luminance - ref_luminance),
        mean_abs_luminance_error=average(np.abs(pair.lum2 - pair.lum1)),
        bright_fraction=average(pair.y2 >= .90), dark_fraction=average(pair.y2 <= .18))


def evaluate(job):
    manifest, camera, baseline = job
    school = manifest["school"]
    shot = camera["id"]
    label = f"{school}/{shot}"
    size = (camera["width"], camera["height"])
    require(camera["type"] == "perspective" and camera["shift"] == [0., 0.], f"{label}: unexpected camera type")
    ref = check_reference(REFERENCE, manifest, camera)
    require(baseline["reference_sha256"] == ref["sha256"], f"{label}: reference differs from sealed frame")
    target_sun = np.array(manifest["sun_direction"])
    target_sun /= norm(target_sun)
    cams = {key: read_camera(OUT / key / label / "godot_camera.json", school, camera, version, target_sun)
            for key, version in VERSIONS.items()}
    difference = compare_poses(cams["v013"], cams["v014"], label)
    paths = {"blender": REFERENCE / label / "blender_reference.png",
             **{key: OUT / key / label / "view.png" for key in VERSIONS}}
    hashes = {key: sha(path) for key, path in paths.items()}
    require(hashes["blender"] == ref["sha256"], f"{label}: Blender SHA-256 mismatch")
    reference = load_png(paths["blender"], size)
    row = dict(school=school, id=shot, area=camera["area"], space=baseline["environment"],
               size=list(size), hour=camera["hour"], weather=camera["weather"],
               lens_mm=camera["lens_mm"], fov=camera["fov"], source_camera=camera["camera"],
               images={key: Path(os.path.relpath(path, OUT)).as_posix() for key, path in paths.items()},
               sha256=hashes, identical_captures=hashes["v013"] == hashes["v014"],
               camera=dict(blender=ref["measured"], **cams, pair_error=difference))
    for key in VERSIONS:
        lum, result = measure(reference, load_png(paths[key], size))
        row[key] = result
    row["blender_luminance"] = lum
    row["change"] = {field: row["v014"][field] - row["v013"][field] for field in FIELDS}
    return row


def summarize(rows):
    def mean(field):
        return math.fsum(field(row) for row in rows) / len(rows)

    values = {key: {field: mean(lambda row: row[key][field]) for field in FIELDS}
              for key in (*VERSIONS, "change")}
    improved = {}
    for field, direction in (("delta_e76", -1), ("ssim", 1), ("abs_luminance_error", -1), ("mean_abs_luminance_error", -1)):
        values_by_view = [direction*r["change"][field] for r in rows]
        improved[field] = dict(improved=sum(v > 0 for v in values_by_view), unchanged=sum(v == 0 for v in values_by_view),
                               worsened=sum(v < 0 for v in values_by_view))
    return dict(count=len(rows), blender_luminance=mean(lambda r: r["blender_luminance"]),
                identical_captures=sum(r["identical_captures"] for r in rows), **values, comparison=improved)


def build():
    require(__debug__, "Use normal Python mode, reference checks require assertions.")
    with (REFERENCE / "frames.csv").open(encoding="utf-8-sig", newline="") as f:
        archived = {(r["school"], r["id"]): r for r in csv.DictReader(f)}
    manifests = {school: read(REPORTS / "cameras" / f"{school}.json") for school in SCHOOLS}
    jobs = []
    for school, manifest in manifests.items():
        require(manifest["school"] == school and len(manifest["cameras"]) == COUNTS[school], f"{school}: count mismatch")
        ids = {c["id"] for c in manifest["cameras"]}
        require(len(ids) == COUNTS[school] and ids == {i for s, i in archived if s == school}, f"{school}: camera ID mismatch")
        for cam in manifest["cameras"]:
            jobs.append((manifest, cam, archived[(school, cam["id"])]))
    with ThreadPoolExecutor(max_workers=4) as workers:
        rows = list(workers.map(evaluate, jobs))
    for key in ("blender", *VERSIONS):
        require(len(set(r["sha256"][key] for r in rows)) == len(rows), f"{key}: duplicate frame")
    by_school = {s: summarize([r for r in rows if r["school"] == s]) for s in SCHOOLS}
    by_space = {s: summarize([r for r in rows if r["space"] == s]) for s in SPACES}
    max_errors = {}
    for key in VERSIONS:
        max_errors[key] = {field: max(r["camera"][key][field] for r in rows)
                           for field in ("sun_error", "camera_position_error_m", "forward_error")}
        max_errors[key]["against_manifest"] = {f: max(r["camera"][key]["against_manifest"][f] for r in rows) for f in LIMITS}
    max_errors["between_versions"] = {f: max(r["camera"]["pair_error"][f] for r in rows) for f in LIMITS}
    return dict(generated_utc=dt.datetime.now(dt.timezone.utc).isoformat(),
                method=dict(
                    reference="Original Blender Cycles PNG and measured projection, checked against blender.json, frames.csv and reports/cameras.",
                    scope="All pixels of each fixed-camera PNG. No crop, resampling, registration or exposure fitting. Arithmetic means give each camera equal weight.",
                    luminance="Mean relative luminance after sRGB decoding, Rec.709 weights. abs_luminance_error measures the absolute difference of frame means. mean_abs_luminance_error averages per-pixel absolute differences.",
                    delta_e76="Mean per-pixel CIE76 Lab distance, sRGB D65.",
                    ssim="SSIM on Rec.709 weighted sRGB code values, 11x11 Gaussian sigma=1.5, valid centres only. K1=.01, K2=.03.",
                    fractions="bright_fraction and dark_fraction count sRGB luma >= 0.90 and <= 0.18.",
                    camera="Euclidean/Frobenius differences of recorded vectors/matrices. sun_error is the direct renderer reading, against_manifest.sun uses rounded exported vectors.",
                    change="V0.1.4 minus V0.1.3. Lower delta_e76, higher ssim and lower absolute luminance error are closer to Blender on that metric."),
                schools=SCHOOLS, spaces=SPACES, limits=LIMITS, max_error=max_errors,
                source_sha256={s: m["sha256"] for s, m in manifests.items()},
                overall=summarize(rows), by_school=by_school, by_space=by_space, frames=rows)

PAGE = r"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>三校同机位对照 · 漫步邦多利 0.1.4</title>
<link rel="icon" href="../../assets/crest.svg">
<style>
:root{color-scheme:dark;--bg:#101724;--panel:#1a2434;--line:#334258;--text:#f2f4f7;--soft:#b2bfd1;--mint:#88e6cf;--gold:#efc689;--pink:#f09cb7}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font:14px/1.6 "Segoe UI","Microsoft YaHei",sans-serif;font-variant-numeric:tabular-nums}
main{width:min(94vw,1770px);margin:0 auto 60px}
button,select,a{color:inherit;font:inherit}a{text-decoration:none}a:hover{color:var(--mint)}
button,select{border:1px solid var(--line);border-radius:6px;padding:7px 12px;background:var(--panel);cursor:pointer}
select{max-width:100%;text-overflow:ellipsis}button:hover,select:hover{border-color:var(--mint)}
button[aria-pressed=true]{background:var(--mint);color:#102b32;border-color:var(--mint);font-weight:650}
button:focus-visible,select:focus-visible,a:focus-visible,input:focus-visible{outline:3px solid var(--gold);outline-offset:3px}
button:disabled{opacity:.45;cursor:default}
header,.row,.cluster,figcaption,.title,.switch,summary span,.zoom-head,.zoom-tools{display:flex;align-items:center;gap:10px}
header,.row,figcaption,.title,.zoom-head{justify-content:space-between}
header{padding:19px 0 17px;border-bottom:1px solid var(--line)}header strong{font-size:17px;letter-spacing:.1em}
small,.muted,.meta,footer{color:var(--soft)}small{font-size:12px}
header small{padding:0 9px;border-left:1px solid var(--line);margin-left:5px;letter-spacing:.06em}
h1{font:600 clamp(24px,2.2vw,38px)/1.4 "Microsoft YaHei",sans-serif;letter-spacing:.035em;margin:0}
h2{font-size:17px;letter-spacing:.04em;margin:0}
.title{margin:25px 0 21px}.title div>small{display:block;margin-bottom:4px;color:var(--mint);font:600 12px/1.5 Consolas,monospace;letter-spacing:.15em}
.title select{max-width:29ch}
#schools{gap:5px;flex-shrink:0}#schools button{border-color:transparent;background:transparent;padding:6px 13px;border-radius:20px;font-size:15px}
#schools button[aria-pressed=true]{color:var(--mint);background:#1b343b;border-color:#33585c}
#schools small{font-size:11px;margin-left:5px;opacity:.8;color:inherit}
.toolbar{display:flex;align-items:center;justify-content:space-between;gap:15px;border-top:1px solid var(--line);padding:14px 0}
.switch{gap:4px}.switch button{background:transparent;color:var(--soft);border:0;padding:6px 10px}
.switch button[aria-pressed=true]{background:#2d4055;color:#fff}
.grid{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:10px}
figure{margin:0;min-width:0}figcaption{padding:10px 1px 8px;gap:5px}
figcaption span:first-child, .mark{font-weight:600}
.mark:before{display:inline-block;width:9px;height:9px;margin-right:7px;content:"";border-radius:50%;background:var(--gold)}
.v013:before{background:#a7bcec}.v014:before{background:var(--mint)}
.photo{padding:0;display:block;border:0;cursor:zoom-in;width:100%;background:var(--panel)}
.photo img,.viewer img{display:block;width:100%;height:auto;aspect-ratio:16/9;border-radius:5px}
.readout{display:flex;gap:16px;font-size:13px;align-items:center;color:var(--soft);margin:2px 0 0;flex-wrap:wrap}
.readout b{color:var(--text);font-weight:500;margin-left:5px}
.viewer{width:min(100%,1150px,116vh);margin:0 auto;position:relative;--at:50%}
.wipe{position:relative;isolation:isolate}
.wipe img+img{position:absolute;inset:0;clip-path:inset(0 calc(100% - var(--at)) 0 0)}
.wipe input{position:absolute;inset:0;width:100%;height:100%;opacity:0;cursor:ew-resize;margin:0;touch-action:pan-y}
.wipe:focus-within{outline:2px solid var(--mint)}
#divider{position:absolute;top:0;bottom:0;left:var(--at);width:2px;background:white;pointer-events:none;box-shadow:0 0 6px #0008}
#divider:after{content:"↔";position:absolute;font-size:22px;top:50%;left:50%;transform:translate(-50%,-50%);text-align:center;line-height:36px;width:36px;background:#101724e0;color:white;border-radius:50%;border:1px solid white}
#marker{font-family:Consolas,monospace;color:var(--soft)}
.strip-head{margin-top:25px;padding-top:18px;border-top:1px solid var(--line)}
.film{margin-top:10px;display:grid;grid-template-columns:repeat(8,minmax(0,1fr));gap:9px}
.film button{text-align:left;padding:4px;overflow:hidden;background:none;border-color:transparent}
.film img{border-radius:3px;aspect-ratio:16/9;width:100%;display:block}
.film b{display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-size:12px;font-weight:500;padding:4px 1px 0;color:var(--soft)}
.film button[aria-pressed=true]{border-color:var(--mint);color:var(--mint);background:#20383e}
.film button:hover{border-color:var(--mint)}.film button[aria-pressed=true] b{color:var(--mint)}
.stats{display:grid;grid-template-columns:1.15fr 1fr;gap:5%;margin-top:22px;padding-top:22px;border-top:1px solid var(--line)}
.scroll{overflow:auto}table{border-collapse:collapse;width:100%;white-space:nowrap;margin-top:10px;font-size:13px;text-align:right}
th,td{font-weight:400;border-bottom:1px solid var(--line);padding:7px 8px}th:first-child,td:first-child{text-align:left;padding-left:0}th{color:var(--soft)}
.good{color:var(--mint)}.bad{color:var(--pink)}
details{margin-top:22px;padding:12px 0;color:var(--soft)}summary{cursor:pointer;color:var(--text)}
footer{font-size:13px;padding-top:15px;border-top:1px solid var(--line);display:flex;gap:12px;flex-wrap:wrap;justify-content:space-between}
dialog{max-width:none;max-height:none;width:100vw;height:100dvh;padding:0 16px 15px;background:#0a111c;color:var(--text);border:0}
dialog[open]{display:flex;flex-direction:column}
.zoom-head{padding:12px 0;flex-wrap:wrap}.zoom-tools{gap:5px}.zoom-tools button{padding:6px 10px}
#large{display:grid;place-items:safe center;overflow:auto;min-height:0;flex:1}
#large img{display:block;max-width:none;aspect-ratio:16/9;user-select:none}#large:not(.fit) img{cursor:grab}#large.panning img{cursor:grabbing}#large.fit img{width:min(95vw,calc((100dvh - 104px)*16/9))}
[hidden]{display:none!important}
@media(max-width:1080px){
.toolbar,.title{flex-wrap:wrap}.readout{gap:6px 12px}.film{grid-template-columns:repeat(4,minmax(0,1fr))}.stats{grid-template-columns:1fr;gap:22px}
}
@media(max-width:760px){
main{width:92vw}header,.row,.cluster,.switch{flex-wrap:wrap}header{gap:14px;padding:14px 0}header strong{font-size:15px}
#schools{width:100%;justify-content:space-between}#schools button{padding:5px 9px}
.title{margin:15px 0}.title .cluster{display:grid;width:100%;grid-template-columns:auto minmax(0,1fr) auto;gap:5px}.title select{width:100%;max-width:none}
.grid{grid-template-columns:1fr;gap:15px}.film{grid-template-columns:repeat(2,minmax(0,1fr))}
.switch button{font-size:12px;padding:6px 8px}.meta{font-size:12px}.toolbar{gap:8px}.viewer{width:100%}
#large.fit img{width:92vw}.zoom-tools{flex-wrap:wrap}.zoom-head{gap:5px}.zoom-tools button{padding:4px 6px}
}
</style>
</head>
<body>
<main>
<header>
<div class="cluster"><img src="../../assets/crest.svg" alt="" width="36" height="36"><strong>漫步邦多利</strong><small>0.1.4 &nbsp; / &nbsp; 三校同机位对照</small></div>
<nav id="schools" class="cluster" aria-label="校园"></nav>
</header>
<div class="title">
<div><small id="index"></small><h1 id="area" aria-live="polite"></h1></div>
<div class="cluster"><button id="back" title="上一机位（←）" aria-label="上一机位">←</button><select id="view" aria-label="机位"></select><button id="next" title="下一机位（→）" aria-label="下一机位">→</button></div>
</div>
<div class="toolbar">
<div class="switch" id="modes" aria-label="比较方式">
<button data-mode="">三图并排</button><button data-mode="v013,v014">0.1.3 ↔ 0.1.4</button>
<button data-mode="blender,v014">Blender ↔ 0.1.4</button><button data-mode="blender,v013">Blender ↔ 0.1.3</button>
</div>
<div id="settings" class="meta"></div>
</div>
<div class="grid" id="grid"></div>
<section id="viewer" class="viewer" hidden>
<div class="row"><span id="left" class="mark"></span><span id="marker"></span><span id="right" class="mark"></span></div>
<div class="wipe"><img id="bottom" alt=""><img id="top" alt=""><div id="divider"></div><input type="range" min="0" max="100" value="50" id="split" aria-label="左右分隔位置"></div>
<div class="row"><button id="openLeft">放大左图</button><button id="center">居中</button><button id="openRight">放大右图</button></div>
</section>
<div class="row strip-head">
<h2 id="position"></h2>
<div class="cluster">
<select id="space" aria-label="场景"><option value="">全部场景</option></select>
<select id="sort" aria-label="排序">
<option value="">按机位编号</option><option value="gain">色差降幅最大</option><option value="loss">色差增幅最大</option><option value="structure">SSIM 降幅最大</option><option value="light">亮度偏差最大</option>
</select>
</div>
</div>
<nav id="film" class="film" aria-label="相邻机位"></nav>
<section class="stats">
<div class="scroll"><h2>当前机位与 Blender 的差异</h2><table id="metrics"></table></div>
<div class="scroll"><h2>全部固定机位的平均值</h2><table id="totals"></table></div>
</section>
<details>
<summary>摄影机核对与指标说明</summary>
<p id="audit"></p>
<p>两次实机采集各自对照同一张 Blender Cycles 原图。逐张核对 SHA-256、投影和镜头参数。指标按原始大小计算，全画面保留天空、玻璃、植被和阴影。未做配准、裁切、降噪或曝光匹配。实机亮度用 sRGB 解码后的线性相对亮度，亮度偏差为实机与 Blender 的全图均值之差取绝对值。</p>
<p>ΔE76 是 D65 的 CIELAB 逐像素色差均值，越低越接近原图。SSIM 在 sRGB 码值加权的亮度通道采用 11 × 11 高斯窗，仅统计完整窗口，越高越接近原图。变化量为 0.1.4 减 0.1.3。每个机位等权计入汇总。上述指标描述与原图的接近程度，无法单独评价运动中的稳定性或美术质量。</p>
</details>
<footer><span>点击画面放大，方向键切换机位，数字键 1–3 查看对应原图。</span><a href="field.html">天气、转向与摄影 ↗</a><a href="comparison.json">逐景测量与校验数据 &nbsp; ↗</a></footer>
</main>
<dialog id="zoom" aria-label="大图对照">
<div class="zoom-head">
<div class="zoom-tools" id="zoomSource"></div>
<div class="zoom-tools"><button id="fit">适应屏幕</button><button id="one">100%</button><button id="two">200%</button><a id="raw" target="_blank" rel="noopener">原图 ↗</a><button id="close" aria-label="关闭大图">✕</button></div>
</div>
<div id="large" class="fit"><img alt="" id="big"></div>
</dialog>
<script>
const data=__GALLERY_DATA__
const $=id=>document.getElementById(id)
const names={blender:'Blender',v013:'0.1.3',v014:'0.1.4'}
const keys=Object.keys(names)
const versions=['v013','v014']
const pad=n=>String(n).padStart(2,'0')
const fixed=(x,d=3)=>x.toFixed(d)
const measured=(x,d)=>x===0?'0':x.toExponential(d)
const label=key=>names[key]+(key==='blender'?' · Cycles':' · Godot')
const selected=(node,value)=>node.setAttribute('aria-pressed',String(value))
const button=(txt,fn)=>{let b=document.createElement('button');b.textContent=txt;b.onclick=fn;return b}
const hash=location.hash.slice(1)
const first=data.frames.find(row=>row.school+'/'+row.id===hash)||data.frames[0]
let school=first.school, shot=first, available=[], mode='', active='v014', magnification=0
function updateSchools(){
 $('schools').replaceChildren()
 Object.keys(data.schools).forEach(key=>{
  let b=button(data.schools[key],()=>{school=key;refresh()})
  b.insertAdjacentHTML('beforeend','<small>'+data.by_school[key].count+'</small>')
  selected(b,key===school)
  $('schools').append(b)
 })
}
function refresh(preferred){
 available=data.frames.filter(r=>r.school===school&&(!$('space').value||r.space===$('space').value))
 let compare={gain:(a,b)=>a.change.delta_e76-b.change.delta_e76,loss:(a,b)=>b.change.delta_e76-a.change.delta_e76,
   structure:(a,b)=>a.change.ssim-b.change.ssim,light:(a,b)=>b.v014.abs_luminance_error-a.v014.abs_luminance_error}[$('sort').value]
 if(compare)available.sort(compare)
 $('view').replaceChildren(...available.map(r=>new Option(r.id.slice(0,2)+'　'+r.area,r.id)))
 updateSchools()
 display(available.find(r=>r.id===preferred)||available[0])
}
function shift(delta){display(available[(available.indexOf(shot)+delta+available.length)%available.length])}
function display(r){
 shot=r
 $('view').value=r.id
 $('index').textContent=r.school.toUpperCase()+'　 /　 '+r.id.replace('_','  ').toUpperCase()
 $('area').textContent=r.area
 let m=Math.round(r.hour*60)
 $('settings').textContent=[data.spaces[r.space],pad(Math.floor(m/60))+':'+pad(m%60),r.weather==='clear'?'晴':r.weather,'垂直视场 '+fixed(r.fov,2)+'°',r.size.join(' × ')].join('　·　')
 $('position').textContent=data.schools[school]+'　'+pad(available.indexOf(r)+1)+' / '+available.length
 let start=Math.max(0,Math.min(available.length-8,available.indexOf(r)-3))
 $('film').replaceChildren()
 available.slice(start,start+8).forEach(t=>{
  let b=button('',()=>display(t)), img=new Image(), title=document.createElement('b')
  img.alt='';img.src=t.images.v014
  title.textContent=t.id.slice(0,2)+'　'+t.area
  b.title=t.area
  b.append(img,title);selected(b,t===shot);$('film').append(b)
 })
 comparison()
 metrics()
 if($('zoom').open) showLarge(active)
 location.replace('#'+school+'/'+r.id)
}
function comparison(){
 document.querySelectorAll('#modes button').forEach(b=>selected(b,b.dataset.mode===mode))
 $('viewer').hidden=!mode
 $('grid').hidden=!!mode
 if(!mode){
  $('grid').replaceChildren()
  keys.forEach(k=>{
   let fig=document.createElement('figure'), el=button('',()=>showLarge(k)), img=new Image()
   el.className='photo';el.title='放大 '+names[k]
   img.src=shot.images[k];img.alt=shot.area+' · '+label(k);el.append(img);fig.append(el)
   let cap=document.createElement('figcaption')
   cap.innerHTML='<span class="mark '+k+'">'+label(k)+'</span><a target="_blank" rel="noopener" href="'+shot.images[k]+'">原图 ↗</a>'
   fig.append(cap)
   let info=document.createElement('div');info.className='readout'
   let values=k==='blender'?{'亮度':fixed(shot.blender_luminance,4),'焦距':fixed(shot.lens_mm,1)+' mm'}:
   {'亮度':fixed(shot[k].luminance,4),'ΔE76':fixed(shot[k].delta_e76,2),'SSIM':fixed(shot[k].ssim,3)}
   for(let [field,n] of Object.entries(values))info.insertAdjacentHTML('beforeend','<span>'+field+'<b>'+n+'</b></span>')
   fig.append(info);$('grid').append(fig)
  })
 }else{
  let [a,b]=mode.split(',')
  for(let [k,tag,node] of [[a,'left','top'],[b,'right','bottom']]){
   $(tag).textContent=label(k);$(tag).className='mark '+k;$(node).src=shot.images[k];$(node).alt=label(k)
  }
  $('openLeft').onclick=()=>showLarge(a);$('openRight').onclick=()=>showLarge(b)
  slide()
 }
}
function slide(){
 let value=$('split').value+'%'
 $('viewer').style.setProperty('--at',value);$('marker').textContent=value
}
function metrics(){
 let table='<tr><th>指标</th><th>0.1.3</th><th>0.1.4</th><th>变化</th></tr>'
 for(let [field,title,d,sign] of [['delta_e76','ΔE76 ↓',2,-1],['ssim','SSIM ↑',4,1],['luminance','平均亮度',4,0],['abs_luminance_error','亮度偏差 ↓',4,-1]]){
  let delta=shot.change[field], rounded=Number(fixed(delta,d)), style=rounded*sign>0?'good':rounded*sign<0?'bad':''
  table+='<tr><td>'+title+'</td>'+versions.map(k=>'<td>'+fixed(shot[k][field],d)+'</td>').join('')+'<td class="'+style+'">'+(rounded>0?'+':'')+fixed(rounded,d)+'</td></tr>'
 }
 $('metrics').innerHTML=table
 let summary='<tr><th>学校</th><th>机位</th><th>ΔE76 ↓</th><th>SSIM ↑</th></tr>'
 for(let [key,stats] of Object.entries({...data.by_school,all:data.overall})){
  summary+='<tr><td>'+(data.schools[key]||'三校')+'</td><td>'+stats.count+'</td><td>'+versions.map(k=>fixed(stats[k].delta_e76,2)).join(' → ')+'</td><td>'+versions.map(k=>fixed(stats[k].ssim)).join(' → ')+'</td></tr>'
 }
 $('totals').innerHTML=summary
 let e=shot.camera.pair_error
 $('audit').textContent='本机位两个版本的记录差异为位置 '+measured(e.position_m,2)+' m、基向量 '+measured(e.basis,2)+'、垂直视场 '+measured(e.fov_deg,2)+'°。太阳单位方向相对固定基准的误差依次为 '+versions.map(k=>measured(shot.camera[k].sun_error,2)).join(' 和 ')+'。'
}
function sizeLarge(z){
 let area=$('large'),previous=magnification
 let cx=(area.scrollLeft+area.clientWidth/2)/Math.max(1,area.scrollWidth)
 let cy=(area.scrollTop+area.clientHeight/2)/Math.max(1,area.scrollHeight)
 magnification=z
 $('large').classList.toggle('fit',!z)
 $('big').style.width=z?shot.size[0]*z+'px':''
 if(z&&z!==previous){
   area.scrollLeft=cx*area.scrollWidth-area.clientWidth/2
   area.scrollTop=cy*area.scrollHeight-area.clientHeight/2
 }
 for(let [n,id] of ['fit','one','two'].entries())selected($(id),n===z)
}
function showLarge(key){
 active=key
 $('big').src=$('raw').href=shot.images[key]
 $('big').alt=shot.area+' · '+label(key)
 $('zoomSource').querySelectorAll('button').forEach((b,i)=>selected(b,keys[i]===key))
 if(!$('zoom').open)$('zoom').showModal()
 sizeLarge(magnification)
}
Object.entries(data.spaces).forEach(([k,v])=>$('space').add(new Option(v,k)))
$('space').onchange=$('sort').onchange=()=>refresh()
$('view').onchange=()=>display(available.find(r=>r.id===$('view').value))
$('next').onclick=()=>shift(1);$('back').onclick=()=>shift(-1)
document.querySelectorAll('#modes button').forEach(b=>b.onclick=()=>{mode=b.dataset.mode;comparison()})
$('split').oninput=slide;$('center').onclick=()=>{$('split').value=50;slide()}
keys.forEach(k=>$('zoomSource').append(button(names[k],()=>showLarge(k))))
$('close').onclick=()=>$('zoom').close()
for(let [i,id] of ['fit','one','two'].entries())$(id).onclick=()=>sizeLarge(i)
document.addEventListener('keydown',e=>{
 if(e.altKey||e.ctrlKey||e.metaKey||['INPUT','SELECT'].includes(e.target.tagName))return
 if(e.key==='ArrowLeft'||e.key==='ArrowRight'){e.preventDefault();shift(e.key==='ArrowLeft'?-1:1)}
 if(['1','2','3'].includes(e.key))showLarge(keys[+e.key-1])
})
let drag
$('big').draggable=false
$('large').onpointerdown=e=>{
 if(!magnification||e.pointerType!=='mouse'||e.button!==0)return
 let area=$('large')
 drag=[e.clientX+area.scrollLeft,e.clientY+area.scrollTop]
 area.classList.add('panning')
 area.setPointerCapture(e.pointerId)
}
$('large').onpointermove=e=>{
 if(!drag)return
 $('large').scrollTo(drag[0]-e.clientX,drag[1]-e.clientY)
}
$('large').onlostpointercapture=()=>{drag=null;$('large').classList.remove('panning')}
refresh(first.id)
</script>
</body></html>
"""


def html(report):
    payload = json.dumps(report, ensure_ascii=False, allow_nan=False, separators=(",", ":")).replace("<", r"\u003c")
    return PAGE.replace("__GALLERY_DATA__", payload)


def main():
    data = build()
    page = html(data)
    (OUT / "comparison.json").write_text(json.dumps(data, indent=2, ensure_ascii=False, allow_nan=False)+"\n", encoding="utf8")
    (OUT / "index.html").write_text(page, encoding="utf8")
    print(json.dumps(dict(overall=data["overall"], max_error=data["max_error"]), indent=2))


if __name__ == "__main__":
    main()
