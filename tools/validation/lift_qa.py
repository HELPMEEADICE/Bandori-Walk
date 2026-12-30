"""Run the four-car Haneoka physical lab against the current runtime scripts and master."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
TEMPLATE = Path(__file__).resolve().with_name("lift_fixture")


def run(args, job, log):
    with log.open("wb") as output:
        result = subprocess.run(list(map(str, args)), stdout=output, stderr=subprocess.STDOUT,
                                cwd=job, timeout=600, check=False)
    body = log.read_text(encoding="utf-8", errors="replace")
    if result.returncode or any(token in body for token in ("SCRIPT ERROR:", "ERROR:", "LIFT_TEST_FAIL", "LIFT_TIMEOUT")):
        raise RuntimeError(f"Review {log}: {body[-1400:]}")
    return body


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def table(report):
    data = json.loads(report.read_text(encoding="utf-8"))
    e = data["evidence"]
    if data["failures"]:
        raise ValueError((report, data["failures"]))
    row = {"report": report.name, "sha256": digest(report), "frames":data["frames"],
           "engine": data["engine"], "physics": data["physics"], "profile": e["access"],
           "rides":len(e["rides"]), "walk_segments":len(e["walks"]), "button_rays":len(e["ray"]),
           "buttons_pressed":len(e["actions"]), "outside_calls":len(e["hall_press"]),
           "closed_gates":len(e["closed_landings"]), "leaf_samples":e["interlocks"],
           "states":len(e["states"]), "anti_trap":len(e["obstruction"]), "queues":len(e["multi"]),
           "release":e["release"], "unsupported_ticks":sum(i["unsupported_ticks"] for i in e["rides"])}
    for field in ("landing_error_m", "rider_error_m", "max_height_gap_m", "max_relative_step_m",
                  "horizontal_slip_m", "speed_mps", "max_acc_mps2"):
        row[field] = max(i[field] for i in e["rides"])
    if report.name.startswith("lift_full"):
        expected = dict(rides=45, closed_gates=20, buttons_pressed=45, button_rays=45,
                        outside_calls=17, states=10, anti_trap=4, queues=4, unsupported_ticks=0)
        for key, value in expected.items():
            if row[key] != value:
                raise ValueError(f"{report} {key} was {row[key]}, expected {value}")
        if any(not row["release"][part + "_gone"] for part in ("manager", "platform", "state")):
            raise ValueError(f"Unreleased lift state in {report}")
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--blender", default="C:/Program Files/Blender Foundation/Blender 5.2/blender.exe")
    parser.add_argument("--godot", default="C:/oss/Godot/Godot_v4.7.2-stable_win64_console.exe")
    parser.add_argument("--master", type=Path,
                        default=Path("C:/oss/Haneoka/Project_Haneoka/blender/master/Haneoka_Master.blend"))
    parser.add_argument("--all", action="store_true", help="Also test short, tall and crouching capsules and different render schedules.")
    parser.add_argument("--visual", action="store_true", help="Include a Vulkan render round-trip.")
    args = parser.parse_args()
    output = ROOT/"reports"/"lifts"
    temp = ROOT/".work"
    output.mkdir(parents=True,exist_ok=True)
    temp.mkdir(exist_ok=True)
    files = [ROOT/"tools"/"blender"/"lift_extract.py", *sorted((ROOT/"scripts"/"interaction").glob("lift_*.gd"))]
    summary = {"master":args.master.as_posix(), "master_sha256":digest(args.master),
               "sources":{str(path.relative_to(ROOT)):digest(path) for path in files}, "cases":[]}
    cases = [("",60)]
    if args.all:
        cases.extend([("small",60),("large",60),("crouch",60),("lowfps",24),("highfps",144)])
    if args.visual:
        cases.append(("photo",60))
    with tempfile.TemporaryDirectory(prefix="lift_test_",dir=temp) as container:
        job = Path(container)
        shutil.copytree(TEMPLATE,job,dirs_exist_ok=True)
        for source in files:
            dest = job/source.relative_to(ROOT)
            dest.parent.mkdir(parents=True,exist_ok=True)
            shutil.copyfile(source,dest)
        (job/"reports").mkdir()
        run([args.blender, "-b", "--factory-startup", "--disable-autoexec", "-t", "6", args.master.resolve(),
             "--python-exit-code", "1", "-P", "tests/build_lift_fixture.py"], job, output/"fixture.log")
        for tag,rate in cases:
            visual = tag=="photo"
            params = ["--rendering-method","forward_plus","--rendering-driver","vulkan","--windowed",
                      "--resolution","1280x800","--disable-vsync"] if visual else ["--headless"]
            flags = ["--photo"] if visual else ["--full"] + (["--"+tag] if tag else [])
            result = run([args.godot,*params,"--path",".","--fixed-fps",rate,"--quit-after","240000",
                          "--",*flags],job,output/f"suite_{tag or 'base'}.log")
            if "LIFT_RESULT failures=0" not in result:
                raise RuntimeError(f"{tag} incomplete")
            report = "lift_visual" if visual else "lift_full" + ("_"+tag if tag else "")
            src = job/"reports"/(report+".json")
            summary["cases"].append(dict(**table(src), render_schedule_fps=rate, visual=visual))
            shutil.copyfile(src, output/src.name)
            if visual:
                for photo in (job/"reports").glob("*.png"):
                    shutil.copyfile(photo, output/photo.name)
            print("PASS",report, flush=True)
    (output/"lift_summary.json").write_text(json.dumps(summary,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")


if __name__ == "__main__":
    main()

