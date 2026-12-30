"""Independent checks for the BNR015 runtime format and archived dataset summaries."""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import zipfile

import numpy as np
from scipy.spatial.transform import Rotation


def check(condition, message):
    if not condition:
        raise ValueError(message)


def max_error(a):
    return float(np.max(np.abs(a)))


def validate_archives(source, inventory):
    datasets = []
    by_name = {row['name']: row for row in inventory['motions']}
    for i in [1, 2]:
        seen, frames = set(), 0
        with zipfile.ZipFile(source / str(i) / 'data.zip') as z:
            for name in z.namelist():
                if not name.endswith('.bvh'):
                    continue
                key = Path(name).stem
                check(key not in seen, f'Duplicate {key}')
                seen.add(key)
                payload = z.read(name)
                rec = by_name[key]
                check(hashlib.sha256(payload).hexdigest() == rec['sha256'], key)
                check(json.loads(z.read(name[:-4]+'.json')) == rec['annotation'], key)
                raw = payload.partition(b'MOTION')[2].strip().splitlines()
                count = int(raw[0].partition(b':')[2].strip())
                check(len(raw)-2 == rec['count'] == count, f'Length {key}')
                check(all(len(line.split()) == 132 for line in raw[2:]), f'Channels {key}')
                frames += count
        check(len(seen) == sum(r['dataset'] == i for r in inventory['motions']), f'Coverage {i}')
        datasets.append({'dataset': i, 'clips': len(seen), 'frames': frames})
    return datasets


def reproject(data, c, errors):
    n = len(data)
    check(np.all(data[:, 157] == np.arange(n)), c['name'])
    check(np.all(data[:, 158] == np.arange(n)[::-1]), c['name'])
    yaw = data[:, 71]
    q = data[:, 72:156].reshape(n, 21, 4)
    errors['quaternion_unit'] = max(errors['quaternion_unit'], max_error(np.linalg.norm(q, axis=2)-1))
    check(np.all((q[1:]*q[:-1]).sum(2) >= 0), c['name']+' discontinuous signs')
    # Reconstruct pelvis, thighs, knees and ankles from canonical humanoid
    # vectors. The source right thigh has a sub-mm nonaxial rest offset.
    r = Rotation.from_quat(q.reshape(-1, 4)).as_matrix().reshape(n, 21, 3, 3)
    hips = data[:, 21:24]
    for i, j, side in ((13, 27, -1), (17, 33, 1)):
        thigh = hips + r[:, 0] @ [side*.0646944, -.0219248, 0]
        knee = thigh + r[:, i] @ [0, -.390811, 0]
        ankle = knee + r[:, i+1] @ [0, -.409854, 0]
        errors['leg_fk_m'] = max(errors['leg_fk_m'], max_error(knee-data[:, j:j+3]),
                                 max_error(ankle-data[:, j+12:j+15]))
    # Recompute horizons and velocity without using the baker's matrix helper.
    for k, ahead in enumerate((6, 12, 18, 30)):
        dx, dz = (data[ahead:, 69:71]-data[:-ahead, 69:71]).T
        a = yaw[:-ahead]
        x = np.cos(a)*dx-np.sin(a)*dz
        z = np.sin(a)*dx+np.cos(a)*dz
        da = yaw[ahead:]-a
        errors['trajectory_m'] = max(errors['trajectory_m'], max_error(
            data[:-ahead, 4*k:4*k+2]-np.column_stack((x, z))))
        errors['facing_unit_vector'] = max(errors['facing_unit_vector'], max_error(
            data[:-ahead, 4*k+2:4*k+4]+np.column_stack((np.sin(da), np.cos(da)))))
    features = data[:, 21:69].reshape(n, 8, 6)
    x, y, z = np.moveaxis(features[:, :, :3], -1, 0)
    co, si = np.cos(yaw)[:, None], np.sin(yaw)[:, None]
    world = np.stack([co*x+si*z+data[:, 69:70], y, co*z-si*x+data[:, 70:71]], axis=-1)
    vx, vy, vz = np.moveaxis(np.gradient(world, axis=0)*30, -1, 0)
    expected = np.stack([co*vx-si*vz, vy, si*vx+co*vz], axis=-1)
    errors['velocity_mps'] = max(errors['velocity_mps'], max_error(features[:, :, 3:]-expected))


def analyze(db, inventory, source):
    catalog = json.loads((db/'catalog.json').read_bytes())
    binary = (db/'db.mm').read_bytes()
    check(catalog['format'] == 'BNR015' and catalog['stride'] == 160 and catalog['fps'] == 30, 'Format')
    check(hashlib.sha256(binary).hexdigest() == catalog['sha256'], 'Invalid SHA-256')
    values = np.frombuffer(binary, '<f4').astype(float).reshape(catalog['frames'], 160)
    check(np.isfinite(values).all(), 'NaN/Inf')
    check(np.isin(values[:, 19:21], [0, 1]).all(), 'Non-binary contact')
    check(np.allclose(values[:, :69].mean(axis=0), catalog['mean']), 'Incorrect means')
    check(np.allclose(np.array(catalog['weights'])/np.square(catalog['std']),
                      catalog['inv_variance']), 'Incorrect distance coefficients')
    inventory = json.loads(inventory.read_bytes())
    check([r['name'] for r in inventory['motions'] if r['use'] == 'in'] ==
          [r['name'] for r in catalog['clips']], 'Selections')
    errors = Counter()
    samples = []
    count = 0
    by_content = {}
    for i, clip in enumerate(catalog['clips']):
        check(clip['style'] == 'feminine' and clip['start'] == count, 'Selection')
        a = values[count:count+clip['count']]
        check(np.all(a[:, 156] == i), clip['name']+' clip index')
        reproject(a, clip, errors)
        by_content.setdefault(clip['content'], []).append(a)
        steps = np.diff(a[:, 19:21], axis=0) > 0
        samples.extend(np.diff(np.nonzero(steps)[0]).tolist())
        count += len(a)
    check(count == len(values), 'Index bounds')
    check(max(errors.values()) < .001, f'Unexpected FK/trajectory mismatch {errors}')
    check(samples and min(samples) >= 5, 'Spurious repeated footfalls')
    summary = {}
    for key, blocks in by_content.items():
        a = np.vstack(blocks)
        summary[key] = dict(clips=len(blocks), frames=len(a),
                            mean_vxz_mps=a[:, 16:18].mean(axis=0).round(4).tolist(),
                            support_fraction=a[:, 19:21].mean(axis=0).round(4).tolist())
    return dict(runtime_sha256=catalog['sha256'], archives=validate_archives(source, inventory),
                by_motion=summary, frame_count=len(values), clips=len(catalog['clips']),
                max_abs_error=dict(errors), min_frames_between_footfalls=min(samples),
                selection=dict(Counter(row['use'] for row in inventory['motions'])),
                inspect=[row['name'] for row in inventory['motions'] if row['use'] == 'inspect'])


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--source', type=Path, default='.work/motion015')
    ap.add_argument('--db', type=Path, default=Path(__file__).resolve().parent/'output')
    ap.add_argument('--inventory', type=Path)
    ap.add_argument('--report', type=Path)
    args = ap.parse_args()
    result = analyze(args.db, args.inventory or args.db/'inventory.json', args.source)
    raw = json.dumps(result, indent=2)
    print(raw)
    (args.report or args.db/'review.json').write_text(raw+'\n', encoding='utf-8')
