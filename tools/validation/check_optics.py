"""Blender self-test, no master edits. Check all actual camera coefficients."""
import bpy
from pathlib import Path
import json
import sys
import math
import argparse

sys.path.insert(0,str(Path(__file__).resolve().parent))
from optics import camera_optics


def check(slots, view, width, height):
    counts={}
    max_err=0.
    worst=''
    for entry in slots:
        lens=entry['camera']
        pose=camera_optics(lens,width,height)
        actual=bpy.context.scene.objects[entry['name']].calc_matrix_camera(
            view,x=width,y=height,scale_x=1.,scale_y=1.)
        error=max(abs(actual[i][j]-pose['matrix'][i][j]) for i in range(4) for j in range(4))
        if error>max_err:
            max_err=error
            worst=entry['name']
        if error>2.e-5:raise ValueError((entry['name'],error,pose['matrix'],str(actual)))
        key=f"{pose['type']}_{lens['sensor_fit']}"
        counts[key]=counts.get(key,0)+1
    return dict(width=width,height=height,counts=counts,maximum_coefficient_error=max_err,worst_camera=worst)


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('raw',type=Path)
    ap.add_argument('--out',type=Path,default=Path(__file__).resolve().parents[2]/'reports'/'projection_tests')
    args=ap.parse_args(sys.argv[sys.argv.index('--')+1:])
    meta=json.loads((args.raw/'master.json').read_text(encoding='utf-8'))
    assert Path(bpy.data.filepath).samefile(meta['input'])
    original=json.loads((args.raw/'members.json').read_text(encoding='utf-8'))
    slots=[item for item in original if item['type']=='CAMERA']
    deps=bpy.context.evaluated_depsgraph_get()
    result=dict(school=args.raw.name,cameras=len(slots),sha256=meta['sha256'],
                engine=bpy.app.version_string,profiles=[check(slots,deps,w,h) for w,h in
                [(800,450),(450,800),(800,800)]])
    args.out.mkdir(parents=True,exist_ok=True)
    (args.out/(args.raw.name+'.json')).write_text(json.dumps(result,indent=2)+'\n',encoding='utf-8')
    print("OPTICS_TEST",result)


if __name__=="__main__":
    main()

