"""Check camera projection coefficients against Godot CPU unprojection in a temporary project."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from optics import camera_optics
from audit_references import ROOT,load,save


def samples(raw):
    cameras=[]
    formats=[(800,450),(450,800),(800,800)]
    for folder in sorted(raw.iterdir()):
        if not (folder/'members.json').exists(): continue
        for c in load(folder/'members.json'):
            if c['type']=='CAMERA':
                for w,h in formats:
                    cameras.append([c['name'],w,h,camera_optics(c['camera'],w,h)])
    assert cameras
    count_source=len(cameras)
    for kind in ['ORTHO','PERSP']:
        for fit in ['AUTO','HORIZONTAL','VERTICAL']:
            for w,h in formats:
                lens=dict(kind=kind,scale=16.,sensor_width=36.,sensor_height=24.,sensor_fit=fit,
                          shift=[.091,-.073],near=.04,far=500.,lens=28.)
                cameras.append(['synthetic',w,h,camera_optics(lens,w,h)])
    return cameras,count_source


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--raw',type=Path,default=ROOT/'reports'/'raw')
    ap.add_argument('--out',type=Path,default=ROOT/'reports'/'projection_tests'/'godot.json')
    ap.add_argument('--godot',default="C:/oss/Godot/Godot_v4.7.2-stable_win64_console.exe")
    args=ap.parse_args()
    temp=ROOT/'.work'
    temp.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=temp,prefix='projection_test_') as job:
        root=Path(job)
        for name in ['apply_lens.gd','project_test.gd']:
            shutil.copyfile(Path(__file__).with_name(name),root/name)
        (root/'project.godot').write_text('config_version=5\n[application]\nconfig/name="Lens coefficients"\n',encoding='utf-8')
        cameras,num=samples(args.raw)
        (root/'samples.json').write_text(json.dumps(cameras),encoding='utf-8')
        subprocess.run([args.godot,'--headless','--path',str(root),'--script','res://project_test.gd'],
                       cwd=root,check=True,timeout=90)
        result=load(root/'results.json')
        assert result['profiles']==len(cameras) and not result['failures']
        result.update(source_profiles=num,synthetic_profiles=len(cameras)-num,points_each=3,
                      mode='Godot mathematical camera projection, headless, no visual judgement')
        save(args.out,result)


if __name__=='__main__':
    main()
