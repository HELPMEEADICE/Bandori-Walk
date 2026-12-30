"""Inspect a candidate grade separately. Never update the approved RGB snapshot."""
import argparse
from pathlib import Path
import numpy as np
from audit_references import ROOT,load,save
from comparison_metrics import ColourPair,ssim,psnr
from compare_views import cameras_of,rgb
from source_geometry import sha
from summarize_views import mean,table


def evaluate(manifests,game,base,out,file):
    frames=[]
    for manifest in cameras_of(manifests):
        school=manifest['school']
        for cam in manifest['cameras']:
            folder=Path(school)/cam['id']
            test=game/folder/file
            if not test.is_file():continue
            reference=base/folder/'blender_reference.png'
            a=rgb(reference,cam)
            b=rgb(test,cam)
            pair=ColourPair(a,b)
            original=load(base/folder/'metrics.json')
            rows=dict(school=school,id=cam['id'],area=cam['area'],sha256=sha(test),
                      baseline_delta_e76=original['delta_e76_mean'],baseline_ssim=original['ssim'],
                      delta_e76=float(pair.de.mean()),ssim=ssim(pair.y1,pair.y2),psnr_db=psnr(a,b))
            rows['change_delta_e76']=rows['delta_e76']-rows['baseline_delta_e76']
            frames.append(rows)
    result={}
    for school in sorted(set(r['school'] for r in frames)):
        data=[r for r in frames if r['school']==school]
        result[school]={'count':len(data),'improved':sum(r['change_delta_e76']<0 for r in data),
                        **{key:mean(r[key] for r in data) for key in
                          ['baseline_delta_e76','baseline_ssim','delta_e76','ssim','psnr_db','change_delta_e76']}}
        print(school,result[school])
        for r in sorted(data,key=lambda row:row['change_delta_e76'],reverse=True)[:4]:
            print(r['id'],round(r['baseline_delta_e76'],2),'->',round(r['delta_e76'],2))
    save(out.with_suffix('.json'),dict(candidate=file,summary=result,frames=frames))
    table(out.with_suffix('.csv'),frames)


if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--manifests',type=Path,default=ROOT/'reports'/'cameras')
    ap.add_argument('--game',type=Path,default=ROOT/'reports'/'comparison')
    ap.add_argument('--base',type=Path,default=ROOT/'reports'/'comparison')
    ap.add_argument('--out',type=Path,default=ROOT/'reports'/'review'/'grade')
    ap.add_argument('--file',default='grade_test.png')
    evaluate(**vars(ap.parse_args()))

