"""Create a private physics fixture from existing edited Haneoka geometry.

Run only in background Blender with Haneoka_Master.blend open. The binary stream
contains local positions and normals plus flat slot colours for physical review.
Final appearance must be checked separately in the actual game's shader pipeline.
"""
from pathlib import Path
import bpy, json, sys, math
from mathutils import Vector, Euler, Matrix
from collections import Counter
from array import array

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tools/blender'))
sys.dont_write_bytecode = True
from lift_extract import extract

scene = bpy.context.scene
data = extract(scene)
targets = [Vector((spec['origin'][0], -spec['origin'][2], spec['origin'][1]))
           for spec in data["cars"].values()]
out = ROOT/'.cache'
out.mkdir(parents=True,exist_ok=True)
dg = bpy.context.evaluated_depsgraph_get()
convert = Matrix(((1,0,0),(0,0,1),(0,-1,0)))
static = []
geometry = []
stats = Counter()
matinfo = {}
C = convert.to_4x4()
Ci = C.inverted()

def world_xf(m):
    m = C @ m @ Ci
    return [list(m.col[j][:3]) for j in range(4)]


def selected_proxy(obj, p):
    centre, size, xyz, kind = p
    mx = obj.matrix_world @ Matrix.Translation(Vector(centre)) @ Euler(tuple(map(math.radians,xyz))).to_matrix().to_4x4()
    loc = mx.translation
    ext = [sum(abs(mx[i][j])*size[j]*.5 for j in range(3)) for i in range(3)]
    if all(abs(t.x-loc.x) > ext[0] + 2.0 or abs(t.y-loc.y) > ext[1] + 2.9 for t in targets):
        return False
    static.append([obj.name, world_xf(mx),[size[0],size[2],size[1]],kind])
    return True


def extract_mesh(o, stream):
    e = o.evaluated_get(dg)
    mesh = e.to_mesh()
    if not mesh:
        return
    mesh.calc_loop_triangles()
    if not mesh.loop_triangles:
        e.to_mesh_clear()
        return
    buffers = {}
    for t in mesh.loop_triangles:
        mat = mesh.materials[t.material_index] if mesh.materials else None
        name = mat.name if mat else "-"
        if name not in matinfo:
            rgba = list(mat.diffuse_color) if mat else [.38,.40,.42,1.]
            matinfo[name] = dict(albedo=rgba,metallic=mat.metallic if mat else 0.,
                                 roughness=mat.roughness if mat else .75)
        if name not in buffers:
            buffers[name] = array('f'),array('f')
        coords,normals = buffers[name]
        for i in reversed(t.loops):
            coords.extend(convert @ mesh.vertices[mesh.loops[i].vertex_index].co)
            normals.extend(convert @ mesh.corner_normals[i].vector)
    entry = dict(name=o.name, xf=world_xf(e.matrix_world), surfaces={})
    for mat,(coords,normals) in buffers.items():
        entry['surfaces'][mat] = len(coords)//3
        stats["triangles"] += len(coords)//9
        coords.tofile(stream)
        normals.tofile(stream)
    geometry.append(entry)
    e.to_mesh_clear()


with (out/'lift_meshes.bin').open("wb") as stream:
    for o in sorted(scene.objects, key=lambda item:item.name):
        if o.hide_render or o.type not in {"MESH","FONT","CURVE"}: continue
        hit = False
        if o.get("local_proxy") and o.name not in data["visuals"]:
            for proxy in json.loads(o["local_proxy"]):
                hit |= selected_proxy(o, proxy)
        if hit or o.get("category") == "Lifts":
            stats[str(o.get("category","_"))] += 1
            extract_mesh(o,stream)
print("LIFT_FIXTURE",stats,"static OBBs",len(static),"meshes",len(geometry))
(out/'lift_fixture.json').write_text(json.dumps(dict(data=data,geometry=geometry,static=static,
                                                       materials=matinfo),ensure_ascii=False),encoding="utf8")

