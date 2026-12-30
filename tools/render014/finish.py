"""Bake seamless linear micro-relief for named finishes. Verify the Blender material trees.

python -B tools/render014/finish.py
Uses the current geometry-independent Blender extraction and recipe library.
Run again after a material import. No edits to upstream assets.
"""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path

import numpy as np
from scipy.ndimage import gaussian_filter, map_coordinates

N = 256
SCALES = (0.85, 0.70, 0.55, 0.52, 0.65, 0.76)
NAMES = ('authored', 'timber', 'masonry', 'glazed', 'alloy', 'plaster', 'aggregate')
TIMBER = set('''AshTop Cedar Oak Maple Walnut WoodCeiling WoodDoor Dado DadoHoney Plank PanelHoney Pine
PanelOak PanelDeep Parquet Wainscot DojoBoards VarnishedCourt AshWood GymFloor Deck BenchWood
INTAmberPly INTBlackCherry INTMeranti OiledWood WalnutGroove AthDeckTrim StudentTop LecternTop SchoolDesk'''.split())
STONE = set('''Brick BrickWalk WalkBrick RoofBrick HoneyBrick HallBrick LibraryBrick MainBrick
PaleBrick Sunbrick Paver Limestone Plinth PorchFloor Concrete RoofSlab Stone PaleStone LightStone Ashlar
StoneHead Travertine Terrace Mortar Stucco Terracotta Stair GateCeramic RoseCourt ApricotBond venue_LaneBrick'''.split())
GLAZED = set('''Tile Mosaic SeaMosaic StoneTile CoolTile PeachTile SillTile ClubTile Marble Terrazzo
Checker AquaFloor Genkan Lino ShopLino Porcelain AthPoolDeep AthPoolSide AthPoolStripe'''.split())
COATED = set('''Parquet DojoBoards VarnishedCourt GymFloor OiledWood Maple Oak StudentTop
SchoolDesk AquaFloor Lino ShopLino INTSoftLacquer Piano Gallery'''.split())
PLASTER = set('''Plaster Ceiling Wall HallPlaster HallCeiling HallWhite YellowWall CorridorIvory'''.split())
AGGREGATE = set('''Asphalt StaffAsphalt Tarmac Gravel Pebble Sand Soil Yamichi'''.split())


def classify(label, r):
    # Avoid inferring material from albedo. In particular, keep the thousands of
    # unnamed hexadecimal pigments and all printed graphics as authored.
    if r['shader'] not in ('surface', 'corridor') or r.get('lamp'):
        return None
    names = {
        'Hall / Waxed maple': 'Maple',
        'Hall / Mint linoleum': 'Lino',
        'Hall / Painted timber': 'WoodDoor',
        'Hall / Stone aggregate': 'Stone',
        'Hall / Column lime': 'Plaster',
    }
    label = names.get(label, label)
    if label.startswith('Wood:') or label in TIMBER:
        family = 1
    elif label in STONE:
        family = 2
    elif label in GLAZED or label in COATED:
        family = 3
    elif r['surface'][1] >= .25 and label not in ('StudioMirror', 'RubberFoot'):
        family = 4
    elif label in PLASTER:
        family = 5
    elif label in AGGREGATE:
        family = 6
    else:
        return None
    strength = .55 if 'grain_map' in r else .78 if 'normal' in r else 1.
    coat = .115 if label in COATED else .055 if family == 3 else 0.
    rough_delta = -.045 if label in COATED or family == 3 else 0.
    if r['surface'][0] < .24 or 'grain_map' in r:
        rough_delta = 0.
    return [family, strength, coat, rough_delta]


def norm(img):
    return (img - np.mean(img)) / np.std(img)


def relief():
    # Each layer covers a different physical area. Periodic kernels and centred
    # differences keep both heights and slopes continuous across tile boundaries.
    rng = np.random.default_rng(214017)
    y, x = np.mgrid[:N, :N]

    def noise(sigma):
        return norm(gaussian_filter(rng.normal(size=(N, N)), sigma, mode='wrap'))

    def bend(img, warp):
        return map_coordinates(img, [y + warp, x], order=3, mode='grid-wrap')

    fibres = bend(noise((.62, 21.)) + .67 * noise((2., 41.)), 1.5 * noise(30.) + .31 * noise(9.))
    pores = np.maximum(0., noise(1.05) - 1.72)
    h = [
        fibres + .22 * noise((.5, 3.)) + .2 * noise(13.),
        .45 * noise(13.) + .8 * noise(2.1) + .27 * noise(.6) - 1.8 * pores,
        .65 * noise(14.) + .47 * noise(3.) + .19 * noise(.66),
        noise((.4, 43.)) + .34 * noise((.7, 5.)) + .11 * noise(8.),
        .77 * noise(5.) + .34 * noise(.72) - .45 * pores,
        .44 * noise(7.) + .42 * noise(1.6) + .8 * noise(.71) - 1.18 * pores,
    ]
    for i, height in enumerate(h):
        roughness = norm(.52 * noise(19.) + .31 * noise(4.) - .5 * norm(height))
        z = np.clip(.5 + .155 * norm(height), 0., 1.)
        # Convert heights in metres to surface slopes, encoded relative to a
        # +/- 0.25 limit to keep shallow perturbations accurate in RG8.
        depth = (.00058, .00165, .00045, .00025, .00057, .0019)[i]
        def slope(axis):
            return (np.roll(z, 1, axis) - np.roll(z, -1, axis)) * .5 * N * depth / SCALES[i]
        pack = np.stack((.5 + 2 * slope(1), .5 + 2 * slope(0), .5 + .16 * roughness, z), axis=2)
        assert np.isfinite(pack).all()
        yield np.clip(np.rint(pack * 255.), 0, 255).astype('uint8').tobytes(), depth


def load(path):
    return json.loads(path.read_text(encoding='utf8'))


def audit(root, out):
    data = root / 'reports'
    graphs = load(data / 'shader_graphs.json')
    sources = load(data / 'blender_materials.json')
    deps = load(data / 'material_dependencies.json')
    profiles = {}
    report = {}
    for school, trees in graphs.items():
        lib = load(root / 'assets' / 'materials' / school / 'library.json')
        manifest = sources[school]['materials']
        materials = lib['materials']
        assert lib['source_sha256'] == sources[school]['meta']['sha256']
        assert {r['uid'] for r in materials.values()} == set(manifest)
        images = deps[school]['images']
        for img in images.values():
            assert img['asset'].startswith(f'res://assets/materials/{school}/')
            assert sha256((root / img['asset'][6:]).read_bytes()).hexdigest() == img['sha256']
        nodes = [n for t in trees.values() for n in t['nodes'].values()]
        kinds = Counter(n['type'] for n in nodes)
        groups = Counter(n['group'] for n in nodes if n['type'] == 'GROUP')
        assert all(g in trees for g in groups)
        ramps = [n['ramp'] for n in nodes if n['type'] == 'VALTORGB']
        profiles[school] = {}
        counts = Counter()
        slots = Counter()
        shaders = Counter()
        bound = Counter()
        glass = {}
        for label, r in materials.items():
            raw = manifest[r['uid']]
            assert raw['name'] == label and raw['tree'] in trees
            assert r['uid'] in deps[school]['materials']
            shaders[r['shader']] += 1
            for key in ('normal', 'texture', 'grain_map', 'slot', 'alpha_clip', 'paint_key', 'lift_key'):
                bound[key] += int(key in r)
            if r['shader'] == 'glazing':
                glass[label] = dict(technique=r['glass_class'], slots=raw['render_slots'], thin=r['thin'])
            rule = classify(label, r)
            if rule:
                profiles[school][label] = rule
                category = NAMES[rule[0]]
                counts[category] += 1
                slots[category] += raw['render_slots']
        report[school] = dict(
            master=lib['source_sha256'], materials=len(materials), trees=len(trees),
            images_checked=len(images), nodes=len(nodes), types=dict(sorted(kinds.items())),
            links=sum(len(t['links']) for t in trees.values()), groups=groups,
            ramp_points=sum(len(r['elements']) for r in ramps),
            attributes=Counter(n['settings']['attribute_name'] for n in nodes if n['type'] == 'ATTRIBUTE'),
            normal_conventions=Counter(n['settings']['convention'] for n in nodes if n['type'] == 'NORMAL_MAP'),
            recipes=shaders, recipe_bindings=bound, finish_materials=counts,
            finish_render_slots=slots, glass=glass)
        print(school, len(materials), len(nodes), len(profiles[school]), sum(slots.values()))
    assets = out / 'assets'
    assets.mkdir(parents=True, exist_ok=True)
    (assets / 'finish_profiles.bw').write_text(json.dumps(profiles, sort_keys=True, ensure_ascii=False,
                                                         indent=1) + '\n', encoding='utf8')
    maps, layers = [], []
    for i, (pixels, depth) in enumerate(relief()):
        maps.append(pixels)
        layers.append(dict(id=i+1, family=NAMES[i+1], period_m=SCALES[i], amplitude_m=depth,
                           sha256=sha256(pixels).hexdigest()))
    (assets / 'finish014.bw').write_bytes(b''.join(maps))
    report_path = out / 'reports' / 'render014'
    report_path.mkdir(parents=True, exist_ok=True)
    (report_path / 'materials.json').write_text(json.dumps(dict(layers=layers, schools=report),
                                               ensure_ascii=False, indent=2) + '\n', encoding='utf8')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument('--out', type=Path)
    args = parser.parse_args()
    audit(args.root, args.out or args.root)
