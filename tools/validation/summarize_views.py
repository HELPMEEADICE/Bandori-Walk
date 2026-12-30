"""Validate complete comparison outputs and rebuild the offline index."""
import argparse
import csv
import json
from pathlib import Path
from collections import defaultdict

from audit_references import ROOT, load, save
from source_geometry import sha

NAMES={'hanasakigawa':'花咲川','haneoka':'羽丘','tsukinomori':'月之森'}
ZONES={'outside':'室外','threshold':'门窗与内外过渡','inside':'室内'}
GROUPS={'surface':'常规表面','corridor':'走廊材质','glazing':'玻璃','foliage':'枝叶',
        'water':'水面','sky':'天空','sun_exposed':'太阳可见面','sun_occluded':'太阳被遮挡面',
        'highlights':'参考高亮处','dark':'参考暗部'}
CORE=['ssim','psnr_db','delta_e76_mean','rgb_mae','luma_reference','luma_godot',
      'luminance_reference','luminance_godot']


def table(path,rows):
    if not rows:return
    with path.open('w',encoding='utf-8-sig',newline='') as stream:
        w=csv.DictWriter(stream,fieldnames=list(rows[0]))
        w.writeheader()
        for row in rows:
            w.writerow({k:round(v,7) if isinstance(v,float) else v for k,v in row.items()})


def mean(rows):
    valid=[v for v in rows if v is not None]
    return sum(valid)/len(valid) if valid else None


def weighted(rows,key,weight):
    valid=[r for r in rows if r.get(key) is not None and r.get(weight)]
    pixels=sum(r[weight] for r in valid)
    return sum(r[key]*r[weight] for r in valid)/pixels if pixels else None


def describe(records):
    def depth(key):
        return mean(r['depth'][key]['f1'] for r in records)
    shared=[r['depth']['all_shared'] for r in records]
    opaque=[r['depth']['opaque_interior'] for r in records]
    ids=[r['id_agreement'] for r in records]
    return dict(count=len(records),**{key:mean(r[key] for r in records) for key in CORE},
                id_matched=weighted(ids,'fraction','expected'),
                depth_within_one_percent=weighted(shared,'below_1pct','pixels'),
                opaque_interior_within_one_percent=weighted(opaque,'below_1pct','pixels'),
                ordering=weighted([r['depth']['ordering'] for r in records],'correct_fraction','pairs'),
                depth_edges_f1=depth('depth_boundaries'),opaque_edges_f1=depth('opaque_boundaries'),
                building_edges_f1=depth('building_boundaries'),
                scenes_with_building_edges=sum(r['depth']['building_boundaries']['f1'] is not None for r in records),
                luma_edges_f1=mean(r['luma_edges']['f1'] for r in records),
                camera_position_max_m=max(r['godot']['camera_position_error_m'] for r in records),
                camera_forward_max=max(r['godot']['forward_error'] for r in records),
                sun_error_max=max(r['godot']['sun_vector_error'] for r in records),
                fov_error_max_deg=max(abs(r['godot']['fov']-r['source_measurement']['vertical_fov']) for r in records),
                rgb_difference=[mean(r['rgb_godot'][j]-r['rgb_reference'][j] for r in records) for j in range(3)])


def material_summary(records):
    items=defaultdict(list)
    for frame in records:
        for material in frame['materials']:
            items[(frame['school'],material['name'])].append(material)
    result=[]
    for (school,name),rows in items.items():
        count=sum(r['pixels'] for r in rows)
        total=sum(r['source_pixels'] for r in rows)
        def channel(key,j):
            return sum(r[key][j]*r['pixels'] for r in rows if r['pixels'])/count if count else None
        m=dict(school=school,material=name,shader=rows[0]['shader'],views=len(rows),expected=total,
               common_pixels=count,common_fraction=count/total,
               common_delta_e76=weighted(rows,'delta_e76','pixels'),
               footprint_delta_e76=weighted(rows,'projected_delta_e76','source_pixels'))
        for field in ['reference_rgb','godot_rgb']:
            for j,letter in enumerate('rgb'):
                m[field[:-3]+letter]=channel(field,j)
        result.append(m)
    return sorted(result,key=lambda r:(r['school'],-r['expected']))


def group_summary(records):
    result={}
    for tag in GROUPS:
        rows=[r['groups'][tag] for r in records if r['groups'].get(tag,{}).get('pixels')]
        if rows:
            result[tag]=dict(pixels=sum(r['pixels'] for r in rows),
                    views=len(rows),**{k:weighted(rows,k,'pixels') for k in
                    ['mean_delta_e76','reference_luma','godot_luma','reference_luminance','godot_luminance','mean_rgb_error']})
    return result


def view(index):
    m=index
    return dict(school=m['school'],id=m['id'],area=m['area'],environment=m['environment'],
                source_camera=m['camera']['camera'],time_hours=m['camera']['hour'],
                vertical_fov=m['camera']['fov'],**{k:m[k] for k in CORE},
                colour_p95=m['delta_e76_p95'],
                id_agreement=m['id_agreement'].get('fraction'),
                depth_lt_one_pct=m['depth']['all_shared']['below_1pct'],
                opaque_lt_one_pct=m['depth']['opaque_interior']['below_1pct'],
                depth_edges=m['depth']['depth_boundaries']['f1'],
                building_edges=m['depth']['building_boundaries']['f1'],
                ordering=m['depth']['ordering']['correct_fraction'],
                luma_edges=m['luma_edges']['f1'],glass=m['groups']['glazing'].get('mean_delta_e76'),
                foliage=m['groups']['foliage'].get('mean_delta_e76'),
                exposed=m['groups']['sun_exposed'].get('mean_delta_e76'),
                occluded=m['groups']['sun_occluded'].get('mean_delta_e76'),
                reference_sha256=m['input_sha256']['blender_reference.png'],
                capture_sha256=m['input_sha256']['godot_render.png'])


def validate(root,manifests):
    frames=[]
    for path in sorted(manifests.glob('*.json')):
        manifest=load(path)
        school=manifest['school']
        for camera in manifest['cameras']:
            folder=root/school/camera['id']
            metrics=load(folder/'metrics.json')
            assert camera==metrics['camera'] and metrics['school']==school
            assert set(metrics['outputs'])=={'side_by_side.png','difference.png','overlay.png',
                                           'surface_groups.png','depth_error.png'}
            for name,digest in {**metrics['input_sha256'],**metrics['outputs']}.items():
                if sha(folder/name)!=digest:raise ValueError(f"Stale comparison in {folder} near {name}")
            frames.append(metrics)
    return frames


def f(value):
    return '—' if value is None else f'{value:.3f}'


def per(value):
    return '—' if value is None else f'{value:.2%}'


def write_report(folder,summary,materials):
    rows=['# 三校固定机位复核','',
          f"本轮共 {summary['overall']['count']} 对原始 800 × 450 图像。Blender 5.2.2 LTS 使用原工程 Cycles 日光及色彩管理，Godot 4.7.2 Forward+ 实机截图来自同名 3D 校园的第一人称相机。每校保留本校晴天时刻与太阳方向。",
          '', '[交互查看器](index.html) · [逐镜头数据](frames.csv) · [逐材质数据](materials.csv) · [计算约定](methods.json) · [拍摄快照](snapshot.json)','',
          '| 校园 | 机位 | SSIM | PSNR / dB | ΔE76 | 材质 ID 一致 | 共有深度误差 <1% | 建筑边线 F1 | 前后次序一致 |',
          '|---|---:|---:|---:|---:|---:|---:|---:|---:|']
    for school,title in {**NAMES,'overall':'全体'}.items():
        rec=summary[school]['all'] if school!='overall' else summary['overall']
        rows.append(f"| {title} | {rec['count']} | {f(rec['ssim'])} | {f(rec['psnr_db'])} | {f(rec['delta_e76_mean'])} | {per(rec['id_matched'])} | {per(rec['depth_within_one_percent'])} | {f(rec['building_edges_f1'])} | {per(rec['ordering'])} |")
    a=summary['overall']
    rows.extend(['', '## 判读范围','',
        f"摄影视点相对设定坐标的最大运行时位置误差为 {a['camera_position_max_m']:.8f} m，前向单位向量误差为 {a['camera_forward_max']:.8f}。相对 Blender 实测投影矩阵，垂直视角的最大差为 {a['fov_error_max_deg']:.8f}°。太阳单位向量最大差为 {a['sun_error_max']:.8f}。",
        '',
        'SSIM 以编码后的 Rec.709 亮度计算，采用 11 × 11、σ = 1.5 的完整有效窗口。PSNR 用全部 RGB 像素。色差是 D65 白点下的 CIE76。所有通道均使用原始输出，未重新曝光、对齐、裁切或平滑。离线环境缺少 LPIPS 权重，该项留空。',
        '',
        '几何比较从 Blender 求值后的原始网格独立投射，使用同一相机和像素中心。玻璃、水体不写入参考不透明深度，Godot 读取不透明阶段的实际深度缓冲。细栏杆、网格、树叶风动及多重采样的覆盖率可能不同。深度顺序比较水平与垂直相距 8 像素、参考深度相差超过 10 厘米且超过 3% 的点对。',
        '',
        f"建筑边线在原始结构、墙体、门窗等类别周边 2 像素内比较深度突变，匹配半径 2 像素。共有 {a['scenes_with_building_edges']} 景两侧都存在此类边线。表中 SSIM、PSNR、色差、F1 为有定义镜头的算术平均，材质、深度及次序按对应像素或点对数加权。其余边线和无效区域另见每景 metrics.json。",
        '',
        '材质的同像素匹配使用单独的 Godot ID 调试通道，允许每个 sRGB 通道有 2 级量化差异。撞色和亚像素遮挡会影响匹配，因此另给出原始覆盖范围的全量色差。玻璃分组反映可见复合色。太阳可见性采用 300 米范围的正交深度、0.19 米偏移估算，不能分离天光、室内灯具、反射和间接光。',
        '', '## 室内与室外','',
        '| 校园 | 环境 | 景数 | SSIM | PSNR / dB | ΔE76 | 原图 Y′ | 实拍 Y′ |',
        '|---|---|---:|---:|---:|---:|---:|---:|'])
    for school,title in NAMES.items():
        for tag,name in ZONES.items():
            r=summary[school]['zones'][tag]
            rows.append(f"| {title} | {name} | {r['count']} | {f(r['ssim'])} | {f(r['psnr_db'])} | {f(r['delta_e76_mean'])} | {f(r['luma_reference'])} | {f(r['luma_godot'])} |")
    rows.extend(['','## 材质、遮挡与高光','',
        '每个分组按其参考覆盖像素加权。亮暗分组使用原图编码亮度 Y′ 的 0.90 和 0.18 界限。各分组可重叠。','',
        '| 校园 | 类别 | 景数 | 像素 | ΔE76 | 原图 Y′ | 实拍 Y′ |',
        '|---|---|---:|---:|---:|---:|---:|'])
    for school,title in NAMES.items():
        for tag,r in summary[school]['groups'].items():
            rows.append(f"| {title} | {GROUPS[tag]} | {r['views']} | {r['pixels']:,} | {f(r['mean_delta_e76'])} | {f(r['reference_luma'])} | {f(r['godot_luma'])} |")
    rows.extend(['','## 可回看的差异','',
                 '下列各校每项选取平均色差较高的五景。点击名称可查看原分辨率并排图。画质以画面与场景行为共同判断。',''])
    for school,title in NAMES.items():
        rows.extend([f'### {title}',''])
        for item in summary[school]['highest_colour_difference']:
            rows.append(f"- [{item['id']} · {item['area']}]({school}/{item['id']}/side_by_side.png)　ΔE76 {f(item['delta_e76_mean'])}，SSIM {f(item['ssim'])}。")
        rows.extend(['','同材质匹配超过十万像素的类型中，以下五项的平均色差偏高。','',
                   '| 原材质名称 | 同点像素 | ΔE76 | Blender RGB | Godot RGB |',
                   '|---|---:|---:|---|---|'])
        candidates=[m for m in materials if m['school']==school and m['common_pixels']>=100000]
        for r in sorted(candidates,key=lambda x:-x['common_delta_e76'])[:5]:
            def col(prefix):return ' · '.join(str(round(r[prefix+'_'+j])) for j in 'rgb')
            rows.append(f"| {r['material']} | {r['common_pixels']:,} | {f(r['common_delta_e76'])} | {col('reference')} | {col('godot')} |")
        rows.append('')
    (folder/'comparison_report.md').write_text('\n'.join(rows)+'\n',encoding='utf-8')


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--manifests',type=Path,default=ROOT/'reports'/'cameras')
    ap.add_argument('--root',type=Path,default=ROOT/'reports'/'comparison')
    args=ap.parse_args()
    frames=validate(args.root,args.manifests)
    records=[view(r) for r in frames]
    materials=material_summary(frames)
    summary=dict(overall=describe(frames))
    for school in NAMES:
        active=[r for r in frames if r['school']==school]
        assert len(active)>=30
        summary[school]=dict(all=describe(active),groups=group_summary(active),zones={
            zone:describe([r for r in active if r['environment']==zone]) for zone in ZONES},
            highest_colour_difference=[view(r) for r in sorted(active,key=lambda r:-r['delta_e76_mean'])[:5]])
    save(args.root/'summary.json',summary)
    table(args.root/'frames.csv',records)
    table(args.root/'materials.csv',materials)
    write_report(args.root,summary,materials)
    template=Path(__file__).with_name('review_template.html')
    if template.exists():
        payload=dict(frames=records,summary=summary,names=NAMES,zones=ZONES)
        embedded=json.dumps(payload,ensure_ascii=False,allow_nan=False,separators=(',',':')).replace('<','\\u003c')
        document=template.read_text(encoding='utf-8').replace('__REVIEW_DATA__',embedded)
        (args.root/'index.html').write_text(document,encoding='utf-8')
    print(summary['overall'])


if __name__=='__main__':
    main()

