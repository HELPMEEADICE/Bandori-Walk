"""Link each material recipe to the captured GPU card and largest camera sample.

This report stage is separate from compilation to make refreshes independent of
the very large raw Blender material caches.
"""
from pathlib import Path
import json, re, sys

def make_links(root, out=None):
    reports=root/'reports'
    path=reports/'material_conversion_report.md'
    index=reports/'material_views.json'
    if not path.exists() or not index.exists():return
    info=json.loads(index.read_text(encoding='utf-8'))
    if info.get('source_filename')!='godot_render.png':
        raise ValueError('The published audit must cite final godot_render.png frames.')
    catalog={}
    for slug,s in info['schools'].items():
        lib=json.loads((root/'assets'/'materials'/slug/'library.json').read_text(encoding='utf8'))
        if lib['source_sha256']!=s['source_sha256']:
            raise ValueError(f'Stale audit for {slug}, re-run GPU swatches and index_views.py')
        for k,r in s['materials'].items():
            if lib['materials'][k]['uid']!=r['uid']:raise ValueError(f'Unknown label: {slug}/{k}')
            catalog[r['uid']]=(slug,r)
    raw=path.read_text(encoding='utf-8')
    raw=re.sub(r'<!-- evidence:start -->.*?<!-- evidence:end -->\n*','',raw,flags=re.S)
    first,body=raw.split('\n',1)
    intro=['<!-- evidence:start -->',
        '## 查阅实机证据','',
        '试片由 Godot 4.7.2 Forward+ 使用各校原材质、UV 和默认对象属性在独立圆角试板上绘制，按左上起算的行、列定位。所有条目都是运行时自定义 Shader，未将光影烘进底色。校内实景另用相同机位的非抗锯齿材质 ID 图索引。若同一原材质有多个对象属性变体，取可见像素最多的一帧。透过玻璃的区域包含后方场景和反射。只记录单帧至少八个相同 ID 像素的样本。台账包含[逐镜头数据](material_views.json)。','',
        '表中 MAE 是该帧材质遮罩区域内，实机 RGB 与 Blender 同机位 RGB 逐通道绝对差的平均，量程 0–255。它包含轮廓、遮挡、采样、风动画和间接光的差别。试片成功或命中遮罩仅说明有可复核的渲染样本，尚不能证明跨引擎逐材质一致。未被当前相机看到的材质须通过其他机位复查。','',
        '|校园|试片|实景中可定位的原材质|已检查的机位|','|---|---:|---:|---:|']
    for slug,s in info['schools'].items():
        intro.append(f"|{slug}|{s['exact_swatches']}|{s['materials_confirmed_in_views']}|{len(s['views'])}|")
    intro+=['','<!-- evidence:end -->','']
    output=[]
    found=set()
    for line in body.lstrip().splitlines():
        if line.startswith('|'):
            columns=line.split('|')
            uid=columns[1]
            if uid in catalog:
                slug,r=catalog[uid]
                tile=f"material_swatches/{slug}/{r['tile']}"
                samples=r['views']
                note=f"[试片 {r['row']} 行 {r['column']} 列]({tile})"
                if samples:
                    v=samples[0]; k=v['camera']; p=f'comparison/{slug}/{k}'
                    note+=f" · [{k} 实机]({p}/godot_render.png) / [原图]({p}/blender_reference.png) / [遮罩]({p}/godot_id.png)，{v['pixels']} px，MAE {v['mean_absolute_rgb8']:.1f}，一致性待复核"
                else:
                    note+=' · 无活跃对象槽' if '无活跃对象槽' in columns[-2] else ' · 实景缺少足够像素，待补机位'
                columns[-2]=note
                line='|'.join(columns)
                found.add(uid)
        output.append(line)
    if len(found)!=len(catalog):raise RuntimeError(f'Only {len(found)} of {len(catalog)} recipes resolved')
    with open(out or path,'w',encoding='utf-8',newline='\n') as f:
        f.write(first+'\n\n'+'\n'.join(intro)+'\n'+'\n'.join(output)+'\n')
    print(f'Linked {len(found)} GPU material cards')

if __name__=='__main__':
    make_links(Path(sys.argv[1]).resolve() if len(sys.argv)>1 else Path(__file__).resolve().parents[2])

