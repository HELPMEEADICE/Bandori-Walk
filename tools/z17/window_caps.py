"""Remove only wall caps under the permanent Hanasakigawa window sills."""
import json
from pathlib import Path
import numpy as np
from repair import cut, planes, read
from joints import Joints

SCHOOL = "hanasakigawa"
SRC = Path(".work/p16") / SCHOOL
WALLS = (4669, 4670, 5301, 5302, 5930, 5931, 6529, 6530, 7204, 7205,
         7689, 7690, 8159, 8160, 8606, 8607, 9145, 9146, 9592, 9593,
         10048, 10049, 10571, 10572)
# Fixed frame meshes only. Moving sashes must never cut the backing wall.
FRAMES = {1768, 1786, 1791, 1796, 2032, 2037, 2042, 2050, 2055, 2423, 2428, 2815}


def rigid(draw):
    assert draw[3] == draw[5] == 0 and len(draw[4]) == 1 and not draw[4][0][0]
    xf = np.array(draw[4][0][1], dtype=float).reshape(3, 4)
    basis = xf[:, :3]
    assert np.allclose(basis.T @ basis, np.eye(3), atol=1e-6)
    assert np.linalg.det(basis) > 0 and np.allclose(basis[1], [0, 1, 0])
    return basis, xf[:, 3]


def original_meshes(ids):
    banks = json.loads((SRC / "banks.json").read_bytes())
    meshes = {}
    for b, bank in enumerate(banks):
        if bank["page"]:
            continue
        first = bank["base"]
        wanted = ids.intersection(range(first, first + bank["count"]))
        if not wanted:
            continue
        with (SRC / f"{b:04d}.stream").open("rb") as stream:
            for mid in range(first, max(wanted) + 1):
                mesh = read(stream)
                if mid in wanted:
                    meshes[mid] = mesh
    assert meshes.keys() == ids
    return meshes


def patch():
    scene = Joints(SCHOOL)
    draws = dict(scene.manifest["draws"])
    originals = original_meshes(FRAMES | {draws[j][0] for j in WALLS})
    footprints = {}
    for batch, draw in draws.items():
        if draw[0] not in FRAMES:
            continue
        basis, origin = rigid(draw)
        slot = draw[1].index(1)
        _, attributes, levels = originals[draw[0]][slot]
        assert len(levels) == 1
        vertices = attributes[0]
        # Lowest broad upward face is the sill, even on meshes sharing a
        # palette slot with mullions and head rails.
        faces = [(key[1], i) for key, i, poly in planes(vertices, levels[0][1])
                 if key[0] == 1 and key[2] < 0 and poly.area > .25]
        height = min(y for y, _ in faces)
        assert abs(height - vertices[:, 1].min() - .044) < 1e-5
        ids = [i for y, i in faces if y == height]
        top = vertices[levels[0][1][ids]].reshape(-1, 3)
        assert np.ptp(top[:, 2]) > .32
        footprints[batch] = top @ basis.T + origin

    covered = set()
    for batch in WALLS:
        draw = draws[batch]
        basis, origin = rigid(draw)
        wall = scene.surface(batch, 0, "Wall")
        # Start at the immutable wall each time, preserving other bank edits.
        source = originals[draw[0]][0]
        assert source[0] == 0
        verts = source[1][0]
        pieces = []
        for window, world in footprints.items():
            local = (world - origin) @ basis
            if np.any(local.max(0) < verts.min(0) - 1e-5) or np.any(local.min(0) > verts.max(0) + 1e-5):
                continue
            heights = verts[:, 1]
            h = heights[np.argmin(abs(heights - local[0, 1]))]
            if abs(h - local[0, 1]) > 1e-5:
                continue
            local[:, 1] = h  # align only the clipping mask, never the render mesh
            pieces.append(local)
            assert window not in covered
            covered.add(window)
        mask = np.vstack(pieces).astype("f")
        indices = np.arange(len(mask), dtype="<u4").reshape(-1, 3)
        changes = cut(source, [0, [mask], [(0, indices)]], np.zeros(3, "f"))
        assert changes and changes[0][1] == 2 * len(pieces) and changes[0][2] == 0, (batch, changes, len(pieces))
        wall[:] = source
        scene.log.append([batch, 0, changes])
        print(batch, len(pieces), changes)
    assert covered == footprints.keys(), sorted(footprints.keys() - covered)
    scene.save()
    Path("reports/z17/sills.json").write_text(json.dumps(scene.log))
    print("Window caps:", len(covered))


if __name__ == "__main__":
    patch()
