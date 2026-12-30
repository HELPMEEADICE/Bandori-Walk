"""Read the actual Haneoka lift drivers, proxies and labelled panels without editing the file.

Call extract(bpy.context.scene) from the campus converter. Dynamic visual names and
their non-actuated attachments must stay independent; fixed stations remain static.
All vectors in the exported records use Godot world or parent-local (X, Z, -Y) metres.
"""
from __future__ import annotations

import collections
import json
import math
import pathlib
import sys


def _check(condition, detail):
    if not condition:
        raise ValueError(f"Lift asset contract changed: {detail}")


def _vec(v):
    return [round(v[0], 6), round(v[2], 6), round(-v[1], 6)]


def _origin(ob):
    return _vec(ob.matrix_world.translation)


def _boxes(ob):
    result = []
    for centre, size, angles, role in json.loads(ob["local_proxy"]):
        _check(not any(abs(a) > 1e-5 for a in angles), f"rotated local shape {ob.name}")
        result.append([_vec(centre), [abs(x) for x in _vec(size)], role])
    return result


def _points(ob, material):
    """Local vertices in the requested material slot, no source mutation or bmesh conversion."""
    mesh = ob.data
    i = mesh.materials.find(material)
    if i == -1:
        return []
    return [mesh.vertices[j].co[:] for j in sorted({j for p in mesh.polygons
                                                    if p.material_index == i for j in p.vertices})]


def _middle(points):
    return [(min(a) + max(a)) * 0.5 for a in zip(*points)]


def _car_panel(car, labels, stops):
    controls = []
    inverse = car.matrix_world.inverted()
    outlines = {"開": ("open", "Pistachio"), "閉": ("close", "White")}
    for ob in labels:
        if ob.type != "FONT":
            continue
        label = ob.data.body.strip()
        if not label.isdigit() and label not in outlines:
            continue
        _, y, z = inverse @ ob.matrix_world.translation
        kind, mat = outlines.get(label, ("floor", "Porcelain"))
        index = int(label) if label.isdigit() else 0
        face = [p for p in _points(car, mat) if abs(p[1] - y) < 0.042 and abs(p[2] - z) < 0.036]
        _check(len(face) >= 4, f"button cap for {ob.name}")
        px = max(p[0] for p in face)
        centre = _middle([p for p in face if abs(p[0] - px) < 1e-5])
        _check(abs(centre[1] - y) < .001 and abs(centre[2] - z) < .005, f"button label {ob.name}")
        controls.append(dict(id=car.name + "." + (f"F{index}" if index else kind.title()),
                             kind=kind, floor=index, centre=_vec(centre), label=ob.name))
    _check(sorted(p["floor"] for p in controls) == [0, 0] + list(range(1, len(stops) + 1)),
           f"missing, duplicate or unknown control at {car.name}")
    return sorted(controls, key=lambda p: p["id"])


def _hall_panel(station, floor, n, well, bank):
    # Only the slim push buttons have LiftJamb rings in this local height band.
    # There are two dedicated ground-floor call stations in S, all others are
    # common to a pair of cars. Infer common vs individual from the panel centre.
    points = [p for p in _points(station, "LiftJamb") if .94 < p[2] < 1.24 and p[1] > .14]
    if not points:
        return []
    front = max(p[1] for p in points)
    points = [p for p in points if abs(p[1] - front) < 1e-5]
    rows = [("up", points)] if floor == 1 else [("down", points)]
    if 1 < floor < n:
        mid = _middle(points)[2]
        rows = [("down", [p for p in points if p[2] < mid]), ("up", [p for p in points if p[2] > mid])]
    result = []
    for direction, row in rows:
        _check(len(row) >= 10, f"hall button ring {station.name}")
        x, y, z = _middle(row)
        radii = [math.hypot(v[0] - x, v[2] - z) for v in row]
        _check(min(radii) > .027 and max(radii) < .041, f"hall panel outline {station.name}")
        # The edge of the arrow is just in front of the metal ring.
        candidates = _points(station, "LiftScreen") + _points(station, "White")
        front = max((p[1] for p in candidates if abs(p[0]-x) < .03 and abs(p[2]-z) < .03), default=y)
        common = abs(x) > .95
        result.append(dict(id=station.name + "." + direction.title(), kind=direction, floor=floor,
                           centre=_vec([x, front, z]), cars=bank if common else [well]))
    return result


def extract(scene):
    """Return the JSON-compatible lift dataset. Empty campuses have no generated rides."""
    objects = [o for o in scene.objects if o.get("category") == "Lifts" and not o.hide_render]
    actions = {o.name: json.loads(o["interaction"]) for o in objects
               if o.get("interaction_type") in ("lift", "lift_door")}
    visuals = sorted(actions)
    followers = {o.name: o.parent.name for o in objects
                 if o.parent and o.parent.name in actions and o.name not in actions}
    result = dict(version=1, visuals=visuals, followers=followers, cars={}, buttons=[])
    if not actions:
        return result
    banks = collections.defaultdict(list)
    for o in objects:
        action = actions.get(o.name, {})
        if action.get("interaction_type") == "lift":
            banks[o["building_id"]].append(action["well"])
    for name in visuals:
        action = actions[name]
        if action["interaction_type"] != "lift":
            continue
        car = scene.objects[name]
        key = action["well"]
        block = car["building_id"]
        stops = list(map(float, action["stops"]))
        _check(len(stops) == int(action["level_count"]) >= 2, name)
        _check(all(a < b for a, b in zip(stops, stops[1:])), f"unordered stops {name}")
        _check(abs(stops[-1] - stops[0] - action["travel"]) < 1e-4, f"travel {name}")
        _check(stops == json.loads(car["stops_m"]), f"car driver vs. station table {name}")
        pos = _origin(car)
        _check(abs(pos[1] - stops[0]) < .0001 and car.get("HNK_open", 0) == 0,
               f"non-rest capture {name}")
        sign = int(round(car.matrix_world[0][0]))
        _check(sign in (-1, 1) and abs(car.matrix_world[1][1] - sign) < 1e-5,
               f"unexpected lift orientation {name}")
        labels = [scene.objects[n] for n, parent in followers.items() if parent == name]
        buttons = _car_panel(car, labels, stops)
        for button in buttons:
            button["cars"] = [key]
        leaves = []
        stations = []
        for obj in objects:
            if obj.get("room_id") != car["room_id"] or obj.type != "MESH":
                continue
            if ".Station." in obj.name:
                floor = int(obj.name.rsplit(".", 1)[-1])
                station = _origin(obj)
                _check(max(abs(station[k] - pos[k]) for k in (0, 2)) < .0001, f"portal {obj.name}")
                _check(abs(station[1] - stops[floor - 1]) < .0001, f"landing {obj.name}")
                sill = [b for b in _boxes(obj) if b[2] == "floor"]
                _check(len(sill) == 1 and abs(sill[0][0][1] + .5 * sill[0][1][1]) < .0001,
                       f"non-flush landing {obj.name}")
                stations.append(dict(name=obj.name, floor=floor, origin=station))
                buttons.extend(_hall_panel(obj, floor, len(stops), key, sorted(banks[block])))
                continue
            leaf = actions.get(obj.name)
            if not leaf or leaf["interaction_type"] != "lift_door":
                continue
            floor = int(leaf["interlock"])
            _check(leaf["axis"] == "X" and leaf["well"] == key and
                   bool(leaf["follow_car"]) == (floor == 0), obj.name)
            _check(abs(_origin(obj)[1] - stops[max(floor-1, 0)]) < .0001, f"misaligned leaf {obj.name}")
            leaves.append(dict(name=obj.name, floor=floor, origin=_origin(obj),
                               travel=float(leaf["travel"]), boxes=_boxes(obj)))
        counts = collections.Counter(leaf["floor"] for leaf in leaves)
        _check(counts == {i: 4 for i in range(len(stops) + 1)}, f"incomplete door panel set {name}")
        _check(sorted(s["floor"] for s in stations) == list(range(1, len(stops) + 1)),
               f"incomplete landing set {name}")
        for button in buttons:
            button.update(owner=key, building=block)
            result["buttons"].append(button)
        result["cars"][key] = dict(name=name, sign=sign, origin=pos, stops=stops, block=block,
                                   boxes=_boxes(car), leaves=sorted(leaves, key=lambda x: x["name"]),
                                   stations=sorted(stations, key=lambda x: x["floor"]))
    for key, spec in result["cars"].items():
        available = {button["floor"] for button in result["buttons"]
                     if button["kind"] in ("up", "down") and key in button["cars"]}
        _check(available == set(range(1, len(spec["stops"]) + 1)), f"call coverage {key}")
    return result


def main():
    import bpy
    path = pathlib.Path(sys.argv[sys.argv.index("--") + 1]).resolve()
    data = extract(bpy.context.scene)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("LIFT_EXTRACT", {k: len(v) for k, v in data.items() if isinstance(v, (list, dict))})


if __name__ == "__main__":
    main()

