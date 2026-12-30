"""Audit the actual-game suite report and make a visual review sheet from the original photos."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def audit(game, destination):
    inputs = game/"reports"/"lifts"
    logic = inputs/"real_lifts.json"
    visual = inputs/"real_lifts_visual.json"
    full = read(logic)
    shot = read(visual)
    e = full["evidence"]
    report = dict(full_sha256=digest(logic),photo_sha256=digest(visual),engine=full["engine"],
                  physics=full["physics"],render=shot["render"],source=e["access"],photos=[])
    assert full["full_suite"] and not shot["full_suite"] and shot["render"]=="vulkan"
    assert not full["failures"] and not shot["failures"] and not e["recoveries"]
    assert len(e["rides"])==45 and len(e["actions"])==45 and len(e["ray"])==45
    assert len(e["closed_landings"])==len(e["cab_access"])==20 and len(e["hall_press"])==17
    assert len(e["states"])==10 and len(e["screens_seen"])==20
    assert all(e["release"][key+"_gone"] for key in ("manager","platform","state"))
    assert all(item["standing_ticks"]>=315 and item["after"]>=.999 for item in e["obstruction"])
    assert all(item["arrivals"]==[4,2,5,1] for item in e["multi"])
    assert len(e["obstruction"])==len(e["multi"])==4
    assert all(k==v for k,v in e["ray"].items())
    assert len(shot["evidence"]["rides"])==2 and len(shot["evidence"]["photos"])==12
    report.update(rides=len(e["rides"]),buttons=len(e["actions"]),entry_exit=len(e["cab_access"]),
                  actions=e["input_events"],interlock_samples=e["interlocks"],
                  stops=len(e["closed_landings"]),states=len(e["states"]),recoveries=e["recoveries"])
    for key in ("max_height_gap_m","max_relative_step_m","horizontal_slip_m","speed_mps",
                "max_acc_mps2","unsupported_ticks","landing_error_m","rider_error_m"):
        report[key]=max(r[key] for r in e["rides"])
    assert report["unsupported_ticks"]==0 and report["max_height_gap_m"]<.038
    cols,width,height=3,480,270
    sheet=Image.new("RGB",(cols*(width+4),4*(height+24)),"#13263c")
    painter=ImageDraw.Draw(sheet)
    for i,scene in enumerate(shot["evidence"]["photos"]):
        name=scene["path"].removeprefix("res://")
        path=game/name
        assert path.is_file() and path.resolve().is_relative_to((game/"screenshots"/"lifts").resolve())
        with Image.open(path) as image:
            dims=image.size
            panel=image.convert("RGB")
        x,y=i%cols*(width+4),i//cols*(height+24)
        sheet.paste(panel.resize((width,height),Image.Resampling.LANCZOS),(x,y))
        painter.text((x+4,y+height+2),path.stem+"    "+scene["lift"]["state"],font_size=14)
        report["photos"].append(dict(path=name,sha256=digest(path),size=dims,
                            floor=scene["lift"]["floor"],state=scene["lift"]["state"],prompt=scene["prompt"]))
    destination.mkdir(parents=True,exist_ok=True)
    sheet.save(destination/"real_lift_review.jpg",quality=97,subsampling=0)
    (destination/"real_lift_audit.json").write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    print("Physical rides",len(e["rides"]),"buttons",len(e["actions"]),"photos",len(report["photos"]))


if __name__=="__main__":
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--game",type=Path,default=ROOT)
    ap.add_argument("--destination",type=Path,default=ROOT/"reports"/"lifts")
    audit(**vars(ap.parse_args()))

