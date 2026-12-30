"""Check both material slots on each inspected plane after actual Godot import."""
import sys
from pathlib import Path
import numpy as np
import stats
from facade import JOBS, PANELS


def check(tag):
    assert tag.isidentifier()
    stats.root = Path('.work/z17') / tag
    total = 0
    for school, jobs in JOBS.items():
        rows, mats, hits = stats.load(school)
        batch = np.array([int(row[0].split("Batch")[-1]) for row in rows])
        hits = hits[(hits['cos'] > .999998) & (hits['gap'] <= .00002) & (hits['area'] > .0001)]
        for target, owner, axis, plane in jobs:
            def matches(surface, obj, slot):
                number, index, name = surface
                ids = np.flatnonzero(batch == number)
                assert len(ids) and all(mats[rows[i][3][index]][0] == name for i in ids)
                return (batch[hits[obj]] == number) & (hits[slot] == index)
            mask = ((matches(target,'a','s') & matches(owner,'b','t')) |
                    (matches(target,'b','t') & matches(owner,'a','s')))
            mask &= (abs(hits['n'][:,axis]) > .999998) & (abs(hits['p'][:,axis]-plane) < .00004)
            found = hits[mask]
            if len(found):
                print(school, target, owner, plane, len(found), float(found['area'].sum()))
                total += len(found)
        if school == "tsukinomori":
            assert PANELS <= set(batch)
            mask = np.isin(batch[hits['a']],list(PANELS)) & (hits['a']==hits['b'])
            mask &= ((hits['s']==0)&(hits['t']==1)) | ((hits['s']==1)&(hits['t']==0))
            print(tag, len(PANELS), 'panel batches, residual pairs', int(mask.sum()))
            total += int(mask.sum())
    print(tag, len(sum(JOBS.values(), [])), 'joints, residual pairs', total)
    return total


if __name__ == '__main__':
    sys.exit(int(check(sys.argv[1]) != 0))
