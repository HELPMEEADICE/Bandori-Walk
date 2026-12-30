"""Select actual unshifted, perspective camera rigs from the three read-only masters.

Source geometry is unchanged. Frame all cameras at the shared 16:9 output aspect and
convert only world coordinates, keeping the camera's optical basis untouched.
"""
from __future__ import annotations

import argparse
import json
import math
import pathlib
from optics import camera_optics

ROOT = pathlib.Path(__file__).resolve().parents[2]
W,H=800,450

# Ordered by coverage. The suffix stays stable if a failed candidate is retired.
SELECTION = {
    "hanasakigawa": """Walk gate 校门外人行道
AerialSE panorama 校园全景
Forecourt facade 前庭与正立面
Arrival entrance 入口挑檐与门厅外侧
Genkan lobby 昇降口
Footwear lockers 玄关鞋柜
Hallway corridor 主楼走廊
QA.N2-Hall.2 north_corridor 北楼二层走廊
QA.E3-Hall.3 east_corridor 东翼三层走廊
Class classroom 普通教室
WindowSeat window 教室窗边
Door door 教室滑门
MDesk desk 办公桌与柜体近景
Stair stair 楼梯间
StairDay landing 楼梯梯段与采光
Roof rooftop 屋顶
Library library 图书室
Council council 学生会室
SpecialE41800 music 东楼四层音乐教室
QA.E2-000.2 music_second 东楼二层音乐教室
Garden court 中庭铺地与绿化
UnderTree shade 树下阴影
LunchReverse lawn 草地与午餐区
Bench bench 中庭长椅
Flowers vegetation 花坛与中庭铺地
Arcade arcade 连廊透玻璃望向中庭
Gym gym 体育馆
Hall hall 礼堂
Canteen cafe 食堂
Pool pool 游泳馆
Archery archery 弓道场
Bike cycles 自行车棚
Yard yard 校舍侧步道与树荫
Street street 校外街道
EaveSight eaves 檐下视线
Window glass 窗框与玻璃
Courts courts 网球场
Casement casement 窗扇近景
HutchMatch hutch 兔舍""",
    "haneoka": """MD-F104-05660 gate 校门与主楼
MD-T01 panorama 主楼前庭俯瞰
Entry.Walk facade 校门内至主楼
GB-bg00371 entrance 教学楼门厅内望向玻璃门
Shoe.Aisle lobby 昇降口鞋柜
Inside threshold 门厅过渡
MD-T06 corridor 一年A班走廊
W.1A.Door door 西翼班级入口
MD-F104-05890 classroom 一年A班
Class.Window window 窗边回望教室后门与告示栏
Class.Day glass 教室窗台下墙裙及插座
Class.Seats desk 课桌细部
Wstairs stair 西翼楼梯
Cstairs club_stair 部活楼梯
Roof.Wide rooftop 屋面与天际线
GB-bg00404 council 学生会室
MD-F101-19680 astronomy 天文部室
GB-bg01023 music 东翼音乐室
Detail.Marimba instrument 乐器近景
MD-T02 court 中庭水景与平台
Garden garden 庭园与玻璃
Ground.Garden vegetation 植被近景
Walkway.A shade 连桥阴影
Glass.Walk glazing 走廊玻璃门与后方楼体
GB-bg00140 gym 体育馆
ER-S208-A321 hall 礼堂
Cafe cafe 食堂外圆形座椅与玻璃幕墙
Swimming pool 游泳馆
Lift.A elevator 主楼双电梯
Lift.North west_lift 西翼双电梯
Bike.East cycles 校内车棚
Ground.Sports sports 运动场外步道
Club.Outside club 部活楼室内走廊
C2Door astronomy_door 文艺部与天文部室门前
Avenue.West street 校园西侧林荫道
MD-T03 music_wide 音乐准备室入口
Detail.Balance lab 理科室仪器
Roof.Tank tank 屋顶设备
Park.Van van 停车区
Entry.Return entry_canopy 教学楼入口雨篷与坡道
Doors.Court courtyard_entry 中庭玻璃入口
Glass.Upper glass_upper 二层玻璃连廊
Window.4 sill 透过窗框向下望网球场
MD-F205-25830 entry_door 回望校门与校外街区
Class.Gallery class_glass 从走廊隔窗望向教室""",
    "tsukinomori": """Entry gate 铃拱校门
Site panorama 薄雾中的全校鸟瞰
AFront facade 本馆正立面
Name inscription 校名牌原字
Bell bell 钟架近景
MainEntry entrance 本馆入口
Lobby lobby 门厅
Corridor corridor 拱窗走廊
A302 classroom 本馆普通教室透窗望向校门
INT.A302.Window window 普通教室黑板与窗边座席
INT.B207.HallGlazing glass 北教学楼走廊窗
Hinge hinge 窗扇五金
Stair stair 楼梯间
HalfLanding landing 楼梯半层
Deck rooftop 屋面检修平台
INT.W102.Reading library 图书与阅读区
W206 council 学生会室窗帘与盆栽
Music_Band music 合奏室
Music_Keys instrument 乐器与键盘
Music_Choir choir 合唱室
Court court 庭院俯视
PavGarden garden 亭前庭园
UnderArch shade 拱廊阴影
Arcade arcade 音乐楼入口
MFront music_facade 音乐楼立面
HHead hall_facade 讲堂山墙
Gym gym 体育馆球场与采光
Hall hall 讲堂
Music_StageSide stage 舞台侧面与合唱梯
Pool pool 游泳馆
Field sports 运动场
Cycle cycles 自行车棚
StreetApproach street 临校街道
PavApproach vegetation 庭园白色凉亭与花坛边缘
GInside gym_inside 体育馆栏窗细节
INT.A103.Diagonal threshold 门厅斜向过渡
INT.D101.In dining 食堂
StairTrim stair_detail 楼梯扶手
Music_Percussion percussion 打击乐区域
INT.A302.Teaching teaching 教室后排望向黑板
INT.W206.Layout council_room 学生会室家具布置
StreetRooftops roofscape 校园屋顶与街景
INT.A302.Overview classroom_wide 普通教室座位与后排橱柜""",
}


def godot_col(matrix, column):
    return [matrix[0][column], matrix[2][column], -matrix[1][column]]


def build(raw, school, excluded):
    source = raw/school
    meta = json.loads((source/'master.json').read_text(encoding='utf-8'))
    objects = json.loads((source/'members.json').read_text(encoding='utf-8'))
    sun = next(o for o in objects if o.get("lamp",{}).get("kind")=="SUN")
    hour = {"hanasakigawa":12., "haneoka":9.60, "tsukinomori":9.58}[school]
    if school == "tsukinomori":
        hour = float(meta["state"]["time_hours"])
    elif school == "haneoka":
        cfg = pathlib.Path(meta["input"]).parents[2]/'config'/'weather.json'
        preset = next(p for p in json.loads(cfg.read_text(encoding='utf-8'))['presets'] if p['id']=='morning')
        a,b=map(int,preset['time'].split(':'))
        hour=a+b/60
    record = dict(school=school, width=W, height=H, source=meta["input"], sha256=meta["sha256"],
                  version=meta["version"], hour=hour, weather='clear', season=meta['state']['season'],
                  sun_direction=godot_col(sun['matrix'],2), lamp=sun['lamp'],
                  blender_view=meta['view'], cameras=[])
    byname = {o["name"]:o for o in objects if o["type"]=="CAMERA"}
    for i,line in enumerate(SELECTION[school].splitlines(),1):
        key, slug, zh = line.split(maxsplit=2)
        name = ('Cam.' if school == 'haneoka' else 'CAM.')+key
        if name in excluded:
            continue
        assert name in byname, name
        obj = byname[name]
        cam = obj["camera"]
        assert cam['kind']=='PERSP' and not any(cam['shift']), name
        mat = obj['matrix']
        basis = [godot_col(mat,j) for j in range(3)]
        origin = godot_col(mat,3)
        assert all(abs(math.hypot(*v)-1.) < .00001 for v in basis)
        optics = camera_optics(cam,W,H)
        vfov = optics['fov']
        assert 1.<vfov<170.
        row = dict(id=f'{i:02}_{slug}', camera=name, area=zh, type='perspective', origin=origin,
                   basis=basis, fov=vfov, near=cam['near'], far=cam['far'], shift=cam['shift'],
                   lens_mm=cam['lens'], sensor_mm=[cam['sensor_width'],cam['sensor_height']],
                   sensor_fit=cam['sensor_fit'], optics=optics, hour=hour, weather='clear',
                   frame_aspect=W/H, width=W, height=H, reference_ids=obj.get('reference_ids',''))
        record['cameras'].append(row)
    assert len(set(item['id'] for item in record['cameras']))==len(record['cameras'])>=30
    return record


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", type=pathlib.Path, default=ROOT/"reports"/"raw")
    ap.add_argument("--out", type=pathlib.Path, default=ROOT/"reports"/"cameras")
    ap.add_argument("--candidates", action="store_true",help="Include cameras rejected by visual review")
    args=ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    retired=pathlib.Path(__file__).with_name('camera_exclusions.json')
    excluded = {} if args.candidates or not retired.exists() else json.loads(retired.read_text(encoding="utf-8"))
    for school in SELECTION:
        manifest = build(args.raw,school,excluded.get(school,{}))
        (args.out/(school+".json")).write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
        print(school,len(manifest['cameras']),manifest['hour'],manifest['sun_direction'])


if __name__ == '__main__':
    main()

