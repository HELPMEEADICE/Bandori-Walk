"""Bake both Bandai Namco Research datasets into the campus walk search format."""
from __future__ import annotations

import argparse
import base64
import collections
import hashlib
import json
import re
import struct
import zipfile
from pathlib import Path

import numpy as np
from scipy.ndimage import gaussian_filter1d, median_filter
from scipy.spatial.transform import Rotation

FPS, STRIDE = 30, 160
JOINTS = ('joint_Root Hips Spine Chest Neck Head Shoulder_L UpperArm_L LowerArm_L Hand_L '
          'Shoulder_R UpperArm_R LowerArm_R Hand_R UpperLeg_L LowerLeg_L Foot_L Toes_L '
          'UpperLeg_R LowerLeg_R Foot_R Toes_R').split()
PARENT = [-1, 0, 1, 2, 3, 4, 3, 6, 7, 8, 3, 10, 11, 12, 1, 14, 15, 16, 1, 18, 19, 20]
BONES = ('hips spine chest neck head leftShoulder leftUpperArm leftLowerArm leftHand '
         'rightShoulder rightUpperArm rightLowerArm rightHand leftUpperLeg leftLowerLeg '
         'leftFoot leftToes rightUpperLeg rightLowerLeg rightFoot rightToes').split()
FEATURE_JOINTS = [1, 15, 19, 16, 20, 3, 9, 13]
LOCOMOTION = ['walk', 'walk-turn-left', 'walk-turn-right', 'run', 'walk-back',
              'walk-left', 'walk-right', 'dash']
SOURCE = 'https://github.com/BandaiNamcoResearchInc/Bandai-Namco-Research-Motiondataset'
COPYRIGHT = '© 2022 Bandai Namco Research Inc. All Rights Reserved.'
LICENSE = 'https://creativecommons.org/licenses/by-nc/4.0/'
BASE = Path(__file__).resolve().parent


def parse_bvh(payload):
    # Both BNR variants have 6 channels on *every* joint. Non-root positions
    # are absolute parent-space translations. Adding OFFSET would double them.
    header, motion = payload.decode('ascii').split('MOTION')
    declared = re.findall(r'(?:ROOT|JOINT)\s+(\w+)', header)
    channels = re.findall(r'CHANNELS[^\r\n]+', header)
    parents, stack = [], []
    for token in re.findall(r'ROOT|JOINT|End Site|}', header):
        if token == '}':
            stack.pop()
        elif token == 'End Site':
            stack.append(None)
        else:
            parents.append(stack[-1] if stack else -1)
            stack.append(len(parents)-1)
    if declared != JOINTS or parents != PARENT or stack:
        raise ValueError('Unexpected hierarchy')
    signature = 'CHANNELS 6 Xposition Yposition Zposition Zrotation Xrotation Yrotation'.split()
    if len(channels) != len(JOINTS) or any(row.split() != signature for row in channels):
        raise ValueError('Unexpected channels')
    length, timing, values = motion.strip().split('\n', 2)
    frames = int(length.split(':')[-1])
    dt = float(timing.split(':')[-1])
    if abs(dt * FPS - 1) > 1e-4 or frames < 3:
        raise ValueError(f'Frame time {dt} / count {frames}')
    if len(values.splitlines()) != frames:
        raise ValueError('Inconsistent line count')
    tracks = np.fromstring(values, dtype=np.float64, sep=' ').reshape((frames, len(JOINTS), 6))
    if not np.isfinite(tracks).all():
        raise ValueError('Invalid channels')
    p = tracks[:, :, :3] * .01
    r = Rotation.from_euler('ZXY', tracks[:, :, 3:].reshape(-1, 3), degrees=True)
    r = r.as_matrix().reshape(frames, len(JOINTS), 3, 3)
    for b in range(1, len(JOINTS)):
        a = PARENT[b]
        p[:, b] = p[:, a] + np.einsum('nij,nj->ni', r[:, a], p[:, b])
        r[:, b] = r[:, a] @ r[:, b]
    return p, r


def rest_inverse(dataset):
    # Rows here are the BVH axes of each bone in a canonical Godot T pose
    # (right +X, forward -Z). Inverse of a basis is its transpose.
    x, y, z = np.eye(3)
    body = [[y, x, -z]] + [[y, -z, -x]] * 4
    arms, legs = [], []
    foot_pitch = np.radians(39 if dataset == 1 else 35)
    toe_pitch = np.radians(20 if dataset == 1 else 25)
    for side in (1, -1):
        arm = np.array([-x, side*y, -side*z])
        # The terminal hand bases in BNR are pitched by ~30/45 degrees
        # relative to the forearms. Use a fixed bind correction for each rig.
        wrist = Rotation.from_euler('Z', 30 if dataset == 1 else 45, degrees=True)
        arms.extend([arm, arm, arm, wrist.as_matrix().T @ arm])
        legs.extend([[-side*y, -x, -side*z]] * 2)
        for pitch in (foot_pitch, toe_pitch):
            forward = -side * (np.sin(pitch)*y + np.cos(pitch)*z)
            legs.append([forward, -x, np.cross(forward, -x)])
    result = np.array(body + arms + legs)
    if not np.allclose(np.linalg.det(result), 1):
        raise ValueError('Invalid bind bases')
    return result


def rot_y(angle):
    return Rotation.from_euler('Y', angle[:, None]).as_matrix()


def derivatives(data):
    return np.gradient(data, axis=0) * FPS


def root_motion(p, r, content):
    # Remove cyclic hip sway from the horizontal reference path. Extrapolate
    # linearly at the ends so clipped takes don't look like braking animations.
    hips = p[:, 1, :].copy()
    hips[:, 1] = 0
    pad = 22
    span = min(9, len(hips)-1)
    start = hips[0] + np.arange(-pad, 0)[:, None] * (hips[span]-hips[0]) / span
    end = hips[-1] + np.arange(1, pad+1)[:, None] * (hips[-1]-hips[-1-span]) / span
    smooth = gaussian_filter1d(np.vstack((start, hips, end)), 5.5, axis=0)[pad:-pad]
    velocity = derivatives(smooth)
    forward = r[:, 1, :, 2] + r[:, 3, :, 1]
    facing = np.unwrap(np.arctan2(-forward[:, 0], -forward[:, 2]))
    yaw = gaussian_filter1d(facing, 6, mode='nearest')
    if content in LOCOMOTION:
        # In the side-step takes, shoulders and hips are partially turned into
        # travel. Keep this look in the joints while matching a lateral path.
        offset = {'walk-left': -np.pi/2, 'walk-right': np.pi/2, 'walk-back': np.pi}
        travel = np.arctan2(-velocity[:, 0], -velocity[:, 2]) + offset.get(content, 0)
        difference = np.angle(np.exp(1j*(travel-yaw)))
        reliability = np.clip((np.linalg.norm(velocity, axis=1)-.12) / .27, 0, 1)
        mix = .96 if content in offset else .53
        yaw += mix * gaussian_filter1d(difference*reliability, 6, mode='nearest')
    return smooth, velocity, yaw


def contact(p):
    # Estimate the stance interval independently for each leg, admitting toe
    # support during push-off and heel-only support when first landing.
    ankle = p[:, [16, 20]]
    toe = p[:, [17, 21]]
    speed_a = np.linalg.norm(derivatives(ankle), axis=-1)
    speed_t = np.linalg.norm(derivatives(toe), axis=-1)
    height_a = ankle[:, :, 1] - np.quantile(ankle[:, :, 1], .04, axis=0)
    height_t = toe[:, :, 1] - np.quantile(toe[:, :, 1], .04, axis=0)
    stance = ((height_a < .03) & (speed_a < .43)) | (
        (height_t < .025) & (speed_t < .55) & (height_a < .047))
    return median_filter(stance.astype(np.uint8), size=(3, 1), mode='nearest')


def encode(p, r, path, velocity, yaw, contacts, dataset, clip):
    n = len(p)
    frames = np.arange(n)
    data = np.zeros((n, STRIDE), dtype='<f4')
    local = rot_y(-yaw)
    for i, advance in enumerate((6, 12, 18, 30)):
        target = frames + advance
        end = np.minimum(target, n-1)
        future = path[end] + (target-end)[:, None] * velocity[-1] / FPS
        offset = np.einsum('nij,nj->ni', local, future-path)
        direction = -rot_y(yaw[end]-yaw)[:, :, 2]
        data[:, 4*i:4*i+4] = np.column_stack([offset[:, [0, 2]], direction[:, [0, 2]]])
    data[:, 16:18] = np.einsum('nij,nj->ni', local, velocity)[:, [0, 2]]
    data[:, 18] = derivatives(yaw)
    data[:, 19:21] = contacts
    positions = p[:, FEATURE_JOINTS]
    relative = np.einsum('nij,nkj->nki', local, positions-path[:, None, :])
    speeds = np.einsum('nij,nkj->nki', local, derivatives(positions))
    data[:, 21:69] = np.concatenate((relative, speeds), axis=2).reshape(n, -1)
    data[:, 69:72] = np.column_stack((path[:, 0], path[:, 2], yaw))
    basis = local[:, None] @ r[:, 1:] @ rest_inverse(dataset)
    q = Rotation.from_matrix(basis.reshape(-1, 3, 3)).as_quat().reshape(n, -1, 4)
    flip = np.sum(q[1:] * q[:-1], axis=-1) < 0
    q[1:] *= np.cumprod(np.where(flip, -1, 1), axis=0)[:, :, None]
    data[:, 72:156] = q.reshape(n, -1)
    data[:, 156] = clip
    data[:, 157] = frames
    data[:, 158] = n-1-frames
    return data


def statistics(db):
    # Features stay in physical units for debugging and runtime playback.
    # Store normalized distance coefficients as well as raw means and scales.
    features = db[:, :69].astype(float)
    std = features.std(axis=0)
    weight = []
    for index, horizon in enumerate((.2, .4, .6, 1.)):
        o = 4 * index
        std[o:o+2] = max(std[o:o+2].max(), horizon * .8)
        std[o+2:o+4] = max(std[o+2:o+4].max(), .55)
        multiplier = [1., 1.2, 1., .65][index]
        weight.extend(np.array([.85, .85, .26, .26]) * multiplier)
    std[16:19] = np.maximum(std[16:19], [.8, .8, 1.])
    std[19:21] = 1
    weight.extend([1.4, 1.4, .16, .65, .65])
    for index, j in enumerate(FEATURE_JOINTS):
        o = 21 + 6 * index
        std[o:o+6] = np.maximum(std[o:o+6], [.075, .065, .1, .6, .5, 1.])
        importance = {16: 1., 20: 1., 15: .45, 19: .45, 1: .55, 3: .35}.get(j, .21)
        weight.extend(np.array([.08, .09, .14, .045, .055, .065]) * importance)
    return dict(mean=features.mean(axis=0).round(8).tolist(), std=std.round(8).tolist(),
                weights=np.round(weight, 7).tolist(), inv_variance=(weight/std**2).round(8).tolist())


def classify(content, style, movement, angle, jump, contacts):
    if content not in LOCOMOTION:
        return 'gesture'
    if movement < .4 or jump > 90 or contacts.sum(axis=0).min() < 2:
        return 'inspect'
    if ('turn-left' in content and angle < 32) or ('turn-right' in content and angle > -32):
        return 'inspect'
    if style != 'feminine':
        return 'alternate'
    return 'in'


def preview(p, path, yaw, contacts):
    # Independent of db.mm: 10 Hz quantized FK preview of every original take,
    # root trajectory in centimetres, and one support bit per foot.
    values = np.rint((p[::3, 1:] - p[::3, 1:2])*100)
    body = np.clip(values, -127, 127).astype(np.int8)
    relative = np.rint((path[::3]-path[0])*100)
    blocks = bytearray()
    for i, b in enumerate(body):
        x, _, z = relative[i]
        blocks.extend(struct.pack('<hhhhB', int(x), int(z), int(round(100*p[3*i, 1, 1])),
                                  int(round(1000*np.angle(np.exp(1j*yaw[3*i])))),
                                  int(contacts[3*i, 0]+2*contacts[3*i, 1])))
        blocks.extend(b.tobytes())
    return base64.b64encode(blocks).decode('ascii')


def read_archive(source, dataset, folder):
    with zipfile.ZipFile(source/str(dataset)/'data.zip') as archive:
        names = archive.namelist()
        files = sorted(member for member in names if member.endswith('.bvh'))
        if not files or set(names) != set(files+[m[:-4]+'.json' for m in files]) or len(names) != 2*len(files):
            raise ValueError(f'Missing BVH or annotation in archive {dataset}')
        for member in files:
            bvh = archive.read(member)
            metadata = archive.read(member[:-4]+'.json')
            filename = Path(member).name
            unpacked = folder/'data'/filename
            if unpacked.is_file():
                if bvh.replace(b'\r\n', b'\n') != unpacked.read_bytes().replace(b'\r\n', b'\n'):
                    raise ValueError(f'Raw take differs from cloned data at {filename}')
                if json.loads(metadata) != json.loads(unpacked.with_suffix('.json').read_bytes()):
                    raise ValueError(f'Annotation differs from cloned data at {filename}')
            yield filename, bvh, json.loads(metadata)


def bake(source, output, html):
    output.mkdir(parents=True, exist_ok=True)
    records, db, clips, manifests = [], [], [], []
    frames = 0
    licenses = []
    for dataset in (1, 2):
        folder = source / 'bnr' / 'dataset' / f'Bandai-Namco-Research-Motiondataset-{dataset}'
        labels = {}
        for key in ('style', 'content'):
            cfg = folder/'cfg'/f'{key}_label.txt'
            labels[key] = [s.strip() for s in cfg.read_text(encoding='utf-8').splitlines() if s]
        licenses.append((folder/'LICENSE').read_text(encoding='utf-8'))
        digest = hashlib.sha256()
        counts = collections.Counter()
        for f, payload, annotation in read_archive(source, dataset, folder):
            name = f[:-4]
            ds, content, style, take = name.split('_')
            for key, field in [('content', content), ('style', style)]:
                if labels[key][annotation[key]] != ds+'_'+field:
                    raise ValueError(f'Inconsistent {key} label in {f}')
            p, r = parse_bvh(payload)
            n = len(p)
            path, velocity, yaw = root_motion(p, r, content)
            contacts = contact(p)
            speed = np.linalg.norm(velocity, axis=1)
            distance = np.linalg.norm(np.diff(path, axis=0), axis=1).sum()
            angle = np.degrees(yaw[-1]-yaw[0])
            trace = np.sum(r[1:]*r[:-1], axis=(2, 3))
            jump = np.degrees(np.arccos(np.clip((trace.min()-1)*.5, -1, 1)))
            use = classify(content, style, distance, angle, jump, contacts)
            row = dict(name=name, dataset=dataset, content=content, style=style,
                       annotation=annotation, count=n, seconds=round(n/FPS, 2),
                       distance=round(float(distance), 3), turn=round(float(angle), 1),
                       speed=round(float(speed.mean()), 3), peak=round(float(speed.max()), 3),
                       max_angle_step=round(float(jump), 2), contacts=contacts.sum(axis=0).tolist(),
                       steps=(np.diff(contacts.astype(int), axis=0) > 0).sum(axis=0).tolist(),
                       use=use, sha256=hashlib.sha256(payload).hexdigest())
            digest.update((name+':'+row['sha256']+'\n').encode())
            if use == 'in':
                data = encode(p, r, path, velocity, yaw, contacts, dataset, len(clips))
                db.append(data)
                clips.append(dict(name=name, dataset=dataset, content=content, style=style,
                                  start=frames, count=n, speed=row['speed']))
                frames += n
                counts['db_frames'] += n
            if html:
                row['samples'] = preview(p, path, yaw, contacts)
            records.append(row)
            counts['frames'] += n
            counts[use] += 1
        total = sum(v for key,v in counts.items() if key not in ('frames', 'db_frames'))
        print(dataset, total, dict(counts), flush=True)
        archive_hash = hashlib.sha256((source/str(dataset)/'data.zip').read_bytes()).hexdigest()
        manifests.append(dict(dataset=dataset, files=total, data_zip_sha256=archive_hash,
                              sha256=digest.hexdigest(), **counts))
    if len(set(licenses)) != 1:
        raise ValueError('Licenses differ')
    db = np.vstack(db)
    if not np.isfinite(db).all() or db.shape != (frames, STRIDE):
        raise ValueError('Corrupt database')
    db.tofile(output/'db.mm')
    metadata = dict(format='BNR015', fps=FPS, stride=STRIDE, frames=frames, clips=clips, bones=BONES,
                    feature_bones=[BONES[j-1] for j in FEATURE_JOINTS], source=SOURCE, license=LICENSE,
                    copyright=COPYRIGHT, sha256=hashlib.sha256(db.tobytes()).hexdigest(),
                    **statistics(db))
    (output/'catalog.json').write_text(json.dumps(metadata, ensure_ascii=False, indent=2), encoding='utf-8')
    (output/'LICENSE.txt').write_text(licenses[0], encoding='utf-8')
    (output/'ATTRIBUTION.txt').write_text((BASE/'ATTRIBUTION.txt').read_text(encoding='utf-8'), encoding='utf-8')
    if html:
        template = (BASE/'viewer.html').read_text(encoding='utf-8')
        page = template.replace('/*RECORDS*/[]', json.dumps(records, separators=(',', ':')))
        (output/'index.html').write_text(page, encoding='utf-8')
        for row in records:
            row.pop('samples')
    inventory = dict(datasets=manifests, motions=records)
    (output/'inventory.json').write_text(json.dumps(inventory, indent=2), encoding='utf-8')
    print(db.shape, metadata['sha256'])


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--source', type=Path, default='.work/motion015')
    ap.add_argument('--out', type=Path, default=BASE/'output')
    ap.add_argument('--no-html', action='store_true')
    args = ap.parse_args()
    bake(args.source, args.out, not args.no_html)
