"""Read-only validation of CC0 VRoid Studio samples, plus an import/export format test."""
import bpy, json, struct, hashlib, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
INPUT = ROOT.parents[1]/'.work/motion015/cc'
CC0 = 'https://creativecommons.org/publicdomain/zero/1.0/'
SOURCE = 'https://vroid.pixiv.help/hc/en-us/articles/4402614652569'
REV = 'e16eb187100149a315ad92c3c9968f1d5baa6c7d'
ADDON = 'https://github.com/saturday06/VRM-Addon-for-Blender/releases/tag/v4.10.3'

def inspect(file):
    data=file.read_bytes()
    n=struct.unpack_from('<I',data,12)[0]
    body=json.loads(data[20:20+n])
    ext=body['extensions']
    vrm=ext.get('VRM') or ext['VRMC_vrm']
    old='VRM' in ext
    if old:
        assert vrm['meta']['licenseName']=='CC0'
    else:
        assert vrm['meta']['otherLicenseUrl']==CC0
    return dict(name=file.name, sha256=hashlib.sha256(data).hexdigest(), format='0.x' if old else '1.0', bones=len(vrm['humanoid']['humanBones']), primitives=sum(len(m['primitives']) for m in body['meshes']), triangles=sum(body['accessors'][p['indices']]['count']//3 for m in body['meshes'] for p in m['primitives']), materials=len(body['materials']), textures=len(body['images']), morphs=sum(len(m['primitives'][0].get('targets',[])) for m in body['meshes']), spring_groups=len(vrm['secondaryAnimation']['boneGroups']) if old else len(ext['VRMC_springBone']['springs']), expressions=len(vrm['blendShapeMaster']['blendShapeGroups']) if old else len(vrm['expressions']['preset']))

def run():
    target=sys.argv[-1]
    out=ROOT/'HairSample_Female_1.vrm'
    src=out if target=='recheck' else INPUT/('HairSample_'+target+'.vrm')
    stats=inspect(src)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.preferences.addon_enable(module='bl_ext.user_default.vrm')
    assert bpy.ops.import_scene.vrm(filepath=str(src),extract_textures_into_folder=False, use_addon_preferences=False, enable_mtoon_outline_preview=False)=={'FINISHED'}
    rigs=[o for o in bpy.context.scene.objects if o.type=='ARMATURE']
    assert len(rigs)==1
    arm=rigs[0]; ext=arm.data.vrm_addon_extension
    meshes=[o for o in bpy.context.scene.objects if o.type=='MESH']
    stats.update(blender=bpy.app.version_string, addon=ADDON, original=SOURCE, license=CC0, original_download='https://raw.githubusercontent.com/madjin/vrm-samples/'+REV+'/vroid/beta/'+('HairSample_Female.vrm' if src==out else src.name), skeleton_bones=len(arm.data.bones), meshes=len(meshes), points=sum(len(o.data.vertices) for o in meshes), unweighted=sum(not v.groups for o in meshes for v in o.data.vertices))
    if target=='Female':
        ext.spec_version='1.0'
        meta=ext.vrm1.meta
        meta.vrm_name='HairSample_Female'
        meta.version='1.0'
        meta.authors.clear()
        meta.authors.add().value='pixiv Inc.'
        meta.references.add().value=SOURCE
        meta.references.add().value=stats['original_download']
        meta.other_license_url=CC0
        meta.avatar_permission='everyone'
        meta.commercial_usage='corporation'
        meta.credit_notation='unnecessary'
        meta.allow_redistribution=True
        meta.modification='allowModificationRedistribution'
        meta.allow_political_or_religious_usage=True
        meta.allow_antisocial_or_hate_usage=True
        meta.allow_excessively_violent_usage=True
        meta.allow_excessively_sexual_usage=True
        meta.third_party_licenses='VRoid Studio HairSample_Female, CC0. VRM 0.x to 1.0 test conversion.'
        if ext.vrm0.meta.texture:meta.thumbnail_image=ext.vrm0.meta.texture
        for op in (bpy.ops.vrm.assign_vrm1_expressions_from_vrm0,bpy.ops.vrm.assign_spring_bone1_from_vrm0):
            print('Mapping',op(armature_object_name=arm.name))
        assert bpy.ops.export_scene.vrm(filepath=str(out))=={'FINISHED'}
        stats['export']=inspect(out)
    assert stats['sha256']==hashlib.sha256(src.read_bytes()).hexdigest()
    (ROOT/(target+'.json')).write_text(json.dumps(stats,indent=2),encoding='utf8')
    print('RESULT',stats)

run()
