"""Recompute 0.1.1 motion measures from physics and render traces without Godot."""
import csv
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "reports"
OUT = ROOT / "movement"
SCHOOLS = ("hanasakigawa", "haneoka", "tsukinomori")


def load(name):
    return json.loads((ROOT / name).read_text(encoding="utf8"))


def trace(name):
    with (OUT / (name + ".csv")).open() as stream:
        return [{k: float(v) for k, v in row.items() if k != "stage"}
                for row in csv.DictReader(stream)]


def second_difference(y):
    return max(abs(a - 2*b + c) for a, b, c in zip(y, y[1:], y[2:]))


def compare(school, rates):
    ref = trace(f"matrix_{school}_60")
    trials = {}
    for hz in (30, 60, 120, 144):
        key = f"matrix_{school}_{hz}"
        rows = trace(key)
        rendered = trace(key + "_render")
        assert len(ref) == len(rows) == 444 and rates[key]["impacts"] == 1
        assert len(rendered) == rates[key]["frames"]
        assert abs(rates[key]["fps"] - hz) < hz * .025
        assert all(math.isfinite(x) for row in rows + rendered for x in row.values())
        deviation = {k: max(abs(a[k] - b[k]) for a, b in zip(rows, ref))
                     for k in ("x", "y", "z", "eye_y", "roll", "pitch", "fov")}
        assert max(deviation[k] for k in ("x", "y", "z", "eye_y")) < .001
        assert max(deviation[k] for k in ("roll", "pitch", "fov")) < .01
        # A high refresh rate should show distinct positions between fixed steps.
        moving = [r["z"] for r in rendered if 20 <= r["tick"] < 56]
        assert all(a > b for a, b in zip(moving, moving[1:]))
        assert max(abs(r["vz"]) for r in rows) <= 4.801
        assert min(r["impact"] for r in rows) < -.02
        assert all(abs(r["phase"]-q["phase"]) < 1e-5 for r,q in zip(rows,rows[1:])
                   if not r["floor"] and not q["floor"])
        trials[hz] = {"measured_fps": rates[key]["fps"], "max_diff_vs_60": deviation,
                      "render_walk_samples": len(moving)}
    stairs = {}
    for direction in ("up", "down"):
        samples = trace(f"film_{school}_{direction}")
        feet = [r["y"] for r in samples]
        eye = [r["y"] + r["eye_y"] for r in samples]
        assert abs(feet[-1] - feet[0]) > 1.7
        assert second_difference(eye) < second_difference(feet)
        stairs[direction] = {"feet_d2_m":second_difference(feet), "camera_d2_m":second_difference(eye)}
    return {"rates":trials, "stairs":stairs,
            "walk_seconds":next(i+1 for i,r in enumerate(ref) if -r["vz"]>=1.799)/60,
            "brake_seconds":next(i+1 for i,r in enumerate(ref[108:]) if abs(r["vz"])<.001)/60,
            "brake_m":ref[107]["z"]-ref[149]["z"], "peak_fov":max(r["fov"] for r in ref),
            "impact_m":min(r["impact"] for r in ref)}


def door_issues(tag):
    data = load(f"interaction/doors_{tag}.json")
    assert data["checked"] == 774
    return {school+"/"+row["key"]:row["errors"] for school,record in data["schools"].items()
            for row in record["probes"] if not row["pass_"]}


if __name__ == "__main__":
    matrix = load("movement/matrix.json")
    film = load("movement/film.json")
    assert not matrix["errors"] and not film["errors"]
    assert sum(row["frames"] for row in film["results"].values()) == film["images"]
    result = {s:compare(s, matrix["results"]) for s in SCHOOLS}
    rides = load("lifts/motion_full.json")
    assert not rides["failures"] and len(rides["evidence"]["rides"]) == 45
    assert all(r["false_impacts"] == 0 and r["max_gait"] < .001 for r in rides["evidence"]["rides"])
    routes = load("navigation/motion_final.json")
    paths = [r for s in SCHOOLS for r in routes[s]["paths"]]
    assert len(paths) == 13 and all(r["returned"] and r["pass_"] for r in paths)
    result["routes"] = {"metres":sum(p["length_m"] for p in paths),
                        "actions":sum(len(p["activated"]) for p in paths)}
    result["door_issues"] = door_issues("011")
    assert result["door_issues"] == door_issues("02")
    (OUT / "analysis.json").write_text(json.dumps(result, indent=2), encoding="utf8")
    print("Compared 12 runs, six stair flights, 13 paths, 45 rides and both door inventories.")
