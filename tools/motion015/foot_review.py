"""Reproduce the CPU skinning check separately from the Vulkan video."""
from pathlib import Path
import csv, json, hashlib
import numpy as np

root = Path("reports/motion015")

def read(name):
    with (root / (name + ".csv")).open(encoding="utf-8") as f:
        return list(csv.DictReader(f))

def describe(xs):
    xs = np.asarray(list(xs), float)
    assert xs.size and np.isfinite(xs).all()
    return {"n": len(xs), "p50": float(np.median(xs)),
            "p95": float(np.percentile(xs, 95)), "peak": float(xs.max())}

def summary(samples, logs):
    depths = [float(v["depth_mm"]) for v in samples]
    return {
        "frames": len(logs),
        "foot_events": sum(float(r["touch"]) != 0 for r in logs),
        "vertex_rays_hit": sum(int(v["vertices"]) for v in samples),
        "shoe_below_mm": describe(max(0, x) for x in depths),
        "over_5_mm": sum(x > 5 for x in depths),
        "locked_gap_mm": describe(max(0, -float(v["depth_mm"])) for v in samples if v["locked"] == "1"),
        "locked_slide_mm_tick": describe(float(r[k]) for r in logs for k in ("Lslide_mm", "Rslide_mm") if float(r[k]) >= 0),
        "max_local_deg_tick": describe(float(r["rotation_deg"]) for r in logs),
    }

early, final = read("before_skin"), read("skin")
before, after = read("before_soles"), read("soles")
check = json.loads((root / 'soles.json').read_bytes())
assert not check["failures"] and len(before) == len(after) == check["frames"]
assert [(x["stage"], x["tick"]) for x in before] == [(x["stage"], x["tick"]) for x in after]
key = lambda r: (r["tick"], r["side"], r["model"], r["stage"])
paired = [row for row in final if (int(row["tick"]) + 1) % 3 == 0]
assert list(map(key, early)) == list(map(key, paired))
assert len(final) == 2 * sum(v["grounded"] == "1" for v in after)
data = {
    "rig_sha256": hashlib.sha256(Path("scripts/avatar/rig.gd").read_bytes()).hexdigest(),
    "test": "headless CPU foot and toe skinning against collision floors, every third grounded sample in baseline, every grounded tick in final",
    "before": summary(early, before), "after_same_ticks": summary(paired, after), "after": summary(final, after),
    "stages": {k: summary([r for r in final if r["stage"] == k], [r for r in after if r["stage"] == k])
               for k in ("walk", "sprint", "brake", "reverse", "stairs", "open", "passage")},
    "worst": max(final, key=lambda row: float(row["depth_mm"])),
}
for key in ("before", "after_same_ticks", "after"):
    print(key, data[key])
(root / "foot_review.json").write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
