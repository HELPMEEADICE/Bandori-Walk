"""Run the application UI against the real settings in a distinct Godot project.

The source tree is read only. Imports, logs, screenshots and temporary user data
are kept in .work/ui-qa/<run>. The QA background contains no game artwork.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
RUNS = ("settings", "matrix", "actions", "loops")
ERRORS = re.compile(r"(?:^|\n)\s*(?:SCRIPT ERROR:|ERROR:|UI_WARNING |WARNING:|CrashHandlerException)", re.M)


def write(path: Path, data: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(data, encoding="utf-8", newline="\n")


def write_json(path, obj):
    write(path, json.dumps(obj, ensure_ascii=False, indent=2) + "\n")


def stage(work: Path, host: Path) -> dict:
    """Only UI assets, settings code, light defaults and labels enter the fixture."""
    sources = {}
    fixture = HERE / "fixture"
    for folder in ("scripts/ui", "localization", "assets/fonts"):
        source = ROOT / folder
        for file in sorted(source.iterdir()):
            if file.suffix in {".gd", ".uid", ".ttf", ".import", ".po", ".txt", ".json"}:
                target = work / folder / file.name
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(file, target)
                if file.suffix in {".gd", ".po", ".ttf"}:
                    sources[folder + "/" + file.name] = hashlib.sha256(file.read_bytes()).hexdigest()
    for name in ("project.godot", "ui_harness.gd", "ui_matrix.gd", "ui_matrix.tscn"):
        dest = work if name == "project.godot" else work / "tests"
        content = (fixture / (name + ".in")).read_text(encoding="utf-8")
        if name == "ui_matrix.gd":
            content += "\n\n" + (fixture / "settings.gd.in").read_text(encoding="utf-8")
        write(dest / name, content)

    def read_host(path):
        data = (host / path).read_bytes()
        sources[str(path)] = hashlib.sha256(data).hexdigest()
        return data.decode("utf-8-sig")

    prefs = read_host("scripts/core/preferences.gd")
    write(work / "tests/host_preferences.gd", prefs)
    source = read_host("scripts/rendering/atmosphere.gd")
    keys = re.search(r"(?ms)^const KEYS\s*:=\s*\{.*?^\}", source)
    main = read_host("scripts/core/main.gd")
    inspector = re.search(r'"inspector_modes"\s*:\s*return\s*(\[[\s\d,]+\])', main)
    if not keys or not inspector:
        raise RuntimeError("Check current host light defaults and inspector modes before updating the fixture")
    # Use a data-only script to avoid loading renderers, game singletons or the main scene.
    write(work / "tests/host_light.gd", "extends RefCounted\n" + keys[0] + "\nconst INSPECTOR_MODES := " + inspector[1] + "\n")
    places = {}
    for school in ("hanasakigawa", "haneoka", "tsukinomori"):
        content = json.loads(read_host(f"resources/schools/{school}_places.json"))
        places[school.upper()] = [{k: row[k] for k in ("id", "name", "code") if k in row} for row in content]
    write_json(work / "tests/places.json", places)
    return sources


def main():
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("--godot", default=os.getenv("GODOT4", "godot"))
    options.add_argument("--host-root", type=Path, default=ROOT)
    options.add_argument("--headless", action="store_true", help="Do logic checks only. No visual validation or PNG files.")
    options.add_argument("--quick", action="store_true", help="Check fewer menu routes in matrix mode.")
    options.add_argument("--skip-png", action="store_true")
    options.add_argument("--runs", nargs="+", choices=RUNS, default=RUNS)
    options.add_argument("--output", type=Path, help="Optional additional path to the summary JSON")
    args = options.parse_args()
    engine = shutil.which(args.godot)
    if not engine:
        raise FileNotFoundError(args.godot)
    now = datetime.now(timezone.utc)
    work = ROOT / ".work/ui-qa" / now.strftime("%Y%m%dT%H%M%S.%fZ")
    qa = work / "qa"
    qa.mkdir(parents=True)
    write(work.parent / ".gdignore", "")
    print(f"Fixture in {work}", flush=True)
    report = {
        "utc":now.isoformat(), "scope":"isolated Godot UI, no campus scene, no host input processing",
        "mode":"logic only" if args.headless else "Vulkan SubViewport using canvas_items and expand",
        "quick":args.quick, "sources":stage(work, args.host_root.resolve()), "results":{}, "failures":[],
    }
    env = dict(os.environ)
    for name in ("APPDATA", "LOCALAPPDATA", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME"):
        location = work / ".runtime" / name.lower()
        location.mkdir(parents=True, exist_ok=True)
        env[name] = str(location)
    args_common = [engine, "--path", str(work), "--audio-driver", "Dummy", "--log-file", str(qa / "engine.log")]

    def run(name, extra):
        print(f"Running {name}", flush=True)
        try:
            result = subprocess.run(
                args_common + extra, cwd=work, env=env, timeout=360,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace"
            )
            output = result.stdout
            ok = result.returncode == 0 and not ERRORS.search(output)
            if name != "import":
                ok = ok and "MATRIX_END " + name in output
            write(qa / (name + ".log"), output)
            for line in output.splitlines():
                if line.startswith(("Godot Engine", "Vulkan ", "MATRIX_", "HOST_AUDIT")):
                    print(line, flush=True)
            if not ok:
                print(output[:2400], file=sys.stderr)
            return ok
        except subprocess.TimeoutExpired:
            print(f"{name} exceeded 360s", file=sys.stderr)
            return False

    if not run("import", ["--headless", "--import"]):
        report["failures"].append("import")
    else:
        for name in args.runs:
            mode = ["--headless"] if args.headless else ["--rendering-driver", "vulkan", "--resolution", "860x484"]
            command = mode + ["--quit-after", "6500", "--", name]
            if name != "matrix":
                command.append(name)
            if args.quick:
                command.append("fast")
            if args.skip_png:
                command.append("skip_png")
            if not run(name, command):
                report["failures"].append(name)
            path = qa / name / "matrix.json"
            if path.exists():
                entry = json.loads(path.read_text(encoding="utf-8"))
                if name != "settings":
                    entry.pop("settings_probe", None)
                report["results"][name] = entry
            elif name not in report["failures"]:
                report["failures"].append(name)
    write_json(qa / "summary.json", report)
    if args.output:
        write_json(args.output, report)
    print(f"Report in {qa / 'summary.json'}", flush=True)
    return int(bool(report["failures"]))


if __name__ == "__main__":
    raise SystemExit(main())

