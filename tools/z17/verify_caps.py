"""Check loaded wall/sill interfaces independently of overall candidate totals."""
from pathlib import Path
import json
import sys
import numpy as np
import stats
from window_caps import WALLS, FRAMES, SCHOOL, SRC


def check(tag):
    assert tag.isidentifier()
    stats.root = Path(".work/z17") / tag
    table, materials, hits = stats.load(SCHOOL)
    manifest = json.loads((SRC / "manifest.json").read_bytes())
    windows = {j: draw for j, draw in manifest["draws"] if draw[0] in FRAMES}
    ids = {int(row[0].split("/")[-1][5:]): i for i, row in enumerate(table)
           if row[0].split("/")[-1].startswith("Batch")}
    assert len(windows) == 278 and (set(windows) | set(WALLS)) <= ids.keys()
    mask = np.zeros(len(table), dtype=bool)
    mask[[ids[j] for j in WALLS]] = True
    sill = np.full(len(table), -1, dtype=np.int32)
    for batch, draw in windows.items():
        slot = draw[1].index(1)
        assert materials[table[ids[batch]][3][slot]][0] == "__palette__"
        sill[ids[batch]] = slot
    # Do not count internal contacts with steel rails or the underside of the lintel.
    candidates = hits[(hits["cos"] > .999998) & (hits["gap"] <= .00002)
                      & (hits["n"][:, 1] < -.999998) & (hits["area"] > .0001)]
    found = {}
    for a, b, slot in [("a", "b", "t"), ("b", "a", "s")]:
        for row in candidates[mask[candidates[a]] & (sill[candidates[b]] == candidates[slot])]:
            key = table[row[b]][0].split("/")[-1]
            found[key] = found.get(key, 0.) + float(row["area"])
    print(tag, "window groups", len(windows), "overlapping", len(found),
          "area m²", round(sum(found.values()), 5))
    return found


if __name__ == "__main__":
    conflicts = check(sys.argv[1] if len(sys.argv) > 1 else "rescan")
    if conflicts:
        raise SystemExit(f"Wall and sill still overlap: {list(conflicts)[:10]}")
