"""Reproduce a 69-dimensional matcher audit in a standalone Godot logic-only test."""
from pathlib import Path
from collections import defaultdict
import argparse
import hashlib
import json
import shutil
import subprocess

import numpy as np
from scipy.spatial.distance import cdist


def inspect(source, out, engine):
    target = out/'logic'
    files = target/'assets/motion'
    files.mkdir(parents=True, exist_ok=True)
    for filename in ('db.mm','catalog.json','search.mm'):
        shutil.copyfile(source/'assets/motion'/filename, files/filename)
    shutil.copyfile(source/'scripts/avatar/matcher.gd', target/'matcher.gd')
    shutil.copyfile(Path(__file__).with_name('search_probes.gd'), target/'search_probes.gd')
    (target/'project.godot').write_text('config_version=5\n[application]\nconfig/name="BNR015 review"\n', encoding='utf-8')
    command = [engine, '--path', str(target), '--headless', '--log-file', str(target/'audit.log'), '--script', 'res://search_probes.gd']
    subprocess.run(command, check=True, timeout=60)
    trials = json.loads((target/'queries.json').read_text(encoding='utf-8'))
    db = np.fromfile(files/'db.mm','<f4').reshape(-1,160).astype(float)
    with (files/'search.mm').open('rb') as f:
        n, frames = np.fromfile(f,'<i4',2)
        scale = np.fromfile(f,'<f4',69)
        centers = np.fromfile(f,'<f4',69*n).reshape(-1,69)
        clusters = [np.fromfile(f,'<i4', np.fromfile(f,'<i4',1)[0]) for _ in range(n)]
        tail=f.read()
        assert len(tail) in (0, 69*4*len(db))
        if tail:
            actual=np.frombuffer(tail,'<f4').reshape(-1,69)
            expected=db[:,:69].astype('<f4')*scale
            assert np.array_equal(actual,expected), 'Index belongs to a different database'
    assert len(db)==frames
    ids = np.flatnonzero(db[:,158]>=6)
    assert np.array_equal(np.sort(np.concatenate(clusters)),ids)
    mapped = np.full(frames,-1,dtype=int)
    for k, member in enumerate(clusters):
        mapped[member]=k
    points=db[:,:69]*scale
    centroid_error = np.array([np.linalg.norm(points[m].mean(axis=0)-centers[j]) for j,m in enumerate(clusters)])
    nearest = cdist(points[ids],centers,'sqeuclidean').argmin(axis=1)
    reassigned = int((nearest!=mapped[ids]).sum())
    scores = defaultdict(list)
    costs = []
    perf = []
    duplicate = 0
    for trial in trials:
        old = trial['frame']
        query=np.array(trial['query'])*scale
        tw,pw,fw=trial['weights']
        w=np.array([tw]*19+[fw]*2+[pw]*48)
        full=cdist(points,query[None,:],metric='sqeuclidean',w=w).ravel()
        base=full.copy()
        full+=.28+np.where(db[:,158]<11,.45,0)
        full[db[:,158]<6]=np.inf
        if old>=0:
            full[(db[:,156]==db[old,156])&(np.abs(np.arange(frames)-old)<9)]=np.inf
            if db[old,158]>=2:
                full[old]=base[old]*.71
        winner=int(np.argmin(full))
        costs.extend(np.abs(full[trial['ids']]-trial['costs']).tolist())
        duplicate += int(len(set(trial['ids']))!=len(trial['ids']))
        assert trial['choice'] == trial['ids'][0] and trial['costs'] == sorted(trial['costs'])
        for variant, nprobe in [('actual',0),('fixed',4),('fixed',6),('fixed',8),('fixed',12),('fixed',16)]:
            if variant=='actual':
                choice=trial['choice']
                tested=trial['tested']
            else:
                ranked=np.argsort(((centers-query)**2*w).sum(1))[:nprobe]
                pool=np.concatenate([clusters[k] for k in ranked])
                if old>=0 and db[old,158]>=2:pool=np.append(pool,old)
                choice=int(pool[np.argmin(full[pool])])
                tested=len(pool)
            metric=(int(choice==winner),float(full[choice]-full[winner]),
                    float((full[choice]-full[winner])/max(.1,full[winner])),tested)
            key='actual' if nprobe==0 else f'weighted_{nprobe}'
            scores[key].append(metric)
            if variant=='actual':
                group='default' if tw==pw==fw==1 else 'alternative'
                scores[group].append(metric)
                scores[['start','end','turn','run_turn','brake','strafe'][trial['mode']]].append(metric)
                if winner!=old:scores['excluding_continuations'].append(metric)
        perf.append(trial['us'])
    def result(s):
        a=np.array(s)
        return dict(count=len(a),exact=int(a[:,0].sum()),recall=float(a[:,0].mean()),
                    mean_extra_cost=float(a[:,1].mean()),max_extra_cost=float(a[:,1].max()),
                    p95_relative_regret=float(np.quantile(a[:,2],.95)),
                    mean_candidates=float(a[:,3].mean()))
    assert max(costs)<1e-4, 'Incorrect distance scores'
    assert not duplicate, 'Duplicate candidates'
    return dict(test='Synthetic probes, isolated Godot 4.7 logic only, no visual or live-player verdict',
        search_sha256=hashlib.sha256((files/'search.mm').read_bytes()).hexdigest(),
        matcher_sha256=hashlib.sha256((target/'matcher.gd').read_bytes()).hexdigest(),
        groups=int(n), indexed=len(ids), excluded_tails=len(db)-len(ids),
        max_centroid_error=float(centroid_error.max()), assigned_to_non_nearest_center=reassigned,
        candidate_cost_max_abs_error=max(costs), duplicate_top4=duplicate,
        query_us_p50_p95_p99=np.round(np.percentile(perf,[50,95,99]),2).tolist(),
        results={k:result(v) for k,v in scores.items()})


if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--project',default=Path.cwd(),type=Path)
    p.add_argument('--out',default=Path('.work/motion015/search_review'),type=Path)
    p.add_argument('--engine',default='C:/oss/Godot/Godot_v4.7.2-stable_win64_console.exe')
    args=p.parse_args()
    result=inspect(args.project.resolve(),args.out.resolve(),args.engine)
    report=json.dumps(result,indent=2)
    print(report)
    (args.out/'search_review.json').write_text(report+'\n',encoding='utf-8')
