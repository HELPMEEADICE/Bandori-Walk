"""In Blender background mode, render the saved campus exactly once per selected camera."""
from __future__ import annotations

import argparse
from pathlib import Path
import hashlib
import json
import math
import sys
import time

import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]


def gpu():
    prefs = bpy.context.preferences.addons['cycles'].preferences
    for kind in ("OPTIX","CUDA"):
        try:
            prefs.compute_device_type=kind
            prefs.get_devices_for_type(kind)
            devices=[device for device in prefs.devices if device.type==kind]
            if devices:
                for device in prefs.devices:
                    device.use=device.type==kind
                return kind, [device.name for device in devices]
        except (AttributeError, TypeError, RuntimeError):
            continue
    return 'CPU', ['CPU']


def inspect_projection(scene, camera, slot):
    matrix = camera.matrix_world
    width,height = scene.render.resolution_x,scene.render.resolution_y
    def to_godot(a):
        return Vector((a[0],a[2],-a[1]))
    delta_pos = (to_godot(matrix.translation) - Vector(slot["origin"])).length
    delta_basis = max((to_godot(matrix.col[i]) - Vector(axis)).length for i,axis in enumerate(slot["basis"]))
    # The matrix actually used by Blender is independent proof of the lens/FOV calculation.
    projection = camera.calc_matrix_camera(bpy.context.evaluated_depsgraph_get(), x=width, y=height,
                                            scale_x=1., scale_y=1.)
    measured = math.degrees(2.*math.atan(1. / projection[1][1]))
    drift = abs(measured-slot["fov"])
    principal = [projection[0][2],projection[1][2]]
    assert delta_pos<.00006 and delta_basis<.00001 and drift<.00005, (slot,delta_pos,delta_basis,drift)
    assert camera.data.type=="PERSP" and max(map(abs,principal)) < .00001
    assert abs(camera.data.clip_start-slot['near']) < 1e-6 and abs(camera.data.clip_end-slot['far']) < .001
    return dict(vertical_fov=measured, fov_delta_degrees=drift, origin_delta_m=delta_pos,
                basis_delta=delta_basis, principal_ndc=principal, dof=bool(camera.data.dof.use_dof))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('manifest',type=Path)
    parser.add_argument('--out',type=Path,default=ROOT/'reports'/'comparison')
    parser.add_argument('--only',nargs='*')
    parser.add_argument('--samples',type=int,default=24)
    parser.add_argument('--redo',action='store_true')
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:])
    manifest=json.loads(args.manifest.read_text(encoding='utf-8'))
    school=manifest['school']
    source=Path(bpy.data.filepath).resolve()
    assert source.samefile(Path(manifest['source']))
    assert hashlib.sha256(source.read_bytes()).hexdigest()==manifest['sha256'], "master changed"
    directory=args.out.resolve()/school
    directory.mkdir(parents=True,exist_ok=True)
    scene=bpy.context.scene
    render=scene.render
    assert render.engine=='CYCLES'
    device, names=gpu()
    scene.cycles.device='GPU' if device!='CPU' else 'CPU'
    scene.cycles.samples=int(args.samples)
    scene.cycles.use_denoising=True
    if device=='OPTIX':
        scene.cycles.denoiser='OPTIX'
    scene.cycles.seed=73022
    scene.cycles.use_animated_seed=False
    render.resolution_x,render.resolution_y=manifest['width'],manifest['height']
    render.resolution_percentage=100
    render.pixel_aspect_x=render.pixel_aspect_y=1.
    render.use_border=False
    render.use_crop_to_border=False
    render.use_stamp=False
    render.use_persistent_data=True
    render.use_sequencer=False
    render.image_settings.file_format='PNG'
    render.image_settings.color_mode='RGB'
    render.image_settings.color_depth='8'
    render.film_transparent=False
    # Never let an embedded File Output node write to paths in the source project.
    compositor=getattr(scene,'compositing_node_group',None)
    if compositor:
        for node in compositor.nodes:
            if node.type=='OUTPUT_FILE':
                node.mute=True
    view=scene.view_settings
    details=dict(blender=bpy.app.version_string, source_sha256=manifest['sha256'],
                 scene=scene.name, time=manifest["hour"], weather=manifest["weather"],
                 renderer=render.engine, device=device, devices=names, samples=scene.cycles.samples,
                 seed=scene.cycles.seed, denoiser=scene.cycles.denoiser,
                 adaptive=scene.cycles.use_adaptive_sampling, threshold=scene.cycles.adaptive_threshold,
                 render_border=render.use_border, crop=render.use_crop_to_border,
                 bounces=dict(maximum=scene.cycles.max_bounces, diffuse=scene.cycles.diffuse_bounces,
                              glossy=scene.cycles.glossy_bounces, transparent=scene.cycles.transparent_max_bounces),
                 image_size=[render.resolution_x,render.resolution_y], film_transparent=render.film_transparent,
                 view_transform=view.view_transform, look=view.look, exposure=view.exposure, gamma=view.gamma,
                 display=scene.display_settings.display_device,
                 light_preset=scene.get('time_preset',scene.get("light_preset","morning")))
    print("REFERENCE_PROFILE",school,details,flush=True)
    for slot in manifest["cameras"]:
        if args.only and slot["id"] not in args.only: continue
        if (ROOT/'.pause_reference').exists():
            print('REFERENCE_PAUSED',school,slot['id'],flush=True)
            break
        output=directory/slot["id"]
        output.mkdir(exist_ok=True)
        image=output/'blender_reference.png'
        meta=output/'blender.json'
        if meta.is_file() and image.exists() and not args.redo:
            prev=json.loads(meta.read_text(encoding='utf-8'))
            # Review may refine an area caption without changing any optical or lighting data.
            original = dict(prev.get('camera',{}))
            original['area'] = slot['area']
            if original==slot and prev.get('profile')==details and prev.get('sha256')==hashlib.sha256(image.read_bytes()).hexdigest():
                if prev['camera'] != slot:
                    prev['camera'] = slot
                    meta.write_text(json.dumps(prev,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
                print('REFERENCE_CACHED',school,slot['id'],flush=True)
                continue
        cam=scene.objects[slot['camera']]
        scene.camera=cam
        bpy.context.view_layer.update()
        proof=inspect_projection(scene,cam,slot)
        start=time.perf_counter()
        render.filepath=str(image)
        status=bpy.ops.render.render(write_still=True)
        elapsed=round(time.perf_counter()-start,3)
        assert status=={'FINISHED'} and image.is_file() and image.stat().st_size>1024, (slot,status)
        note=dict(profile=details, camera=slot, measured=proof, seconds=elapsed, sha256=hashlib.sha256(image.read_bytes()).hexdigest())
        meta.write_text(json.dumps(note,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
        print("REFERENCE_FRAME",school,slot["id"],elapsed,flush=True)


if __name__=='__main__':
    main()

