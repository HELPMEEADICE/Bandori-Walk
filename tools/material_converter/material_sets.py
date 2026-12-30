"""Shared classification for extraction, static world batching and validation."""
from pathlib import Path
from collections import Counter
import json,sys

WATER = {'PoolWater','Water','IndoorWater','Pond'}
THIN = {'FieldScreen','TennisScreen'}
SOURCES = {
    'hanasakigawa': {'Lamp','Led','Lightbox'},
    'haneoka': {'GateLamp','Lamp','ClassLight','Globe','PanelCool','PanelGlass','PanelWarm','Led','Lightbox','Egress','EgressShade','FireLamp','LiftDigits','RegisterDisplay'},
    'tsukinomori': {'Lamp','GateLamp','Tube','LampCone','PorchGlass','AthLamp','PrismCover','Led','Lightbox','Off.Lamp','Off.GateLamp','Off.PorchGlass','Off.Led','AthClock','AthClockAway','ExitTeal'}
}
def classify(raw, previous=None):
    school=raw['meta']['school']
    kinds={kind:[] for kind in ('glass','water','special','lamp','leaf','mirror','transparent')}
    attrs={}
    palette=[]
    for mid,mat in raw['materials'].items():
        name=mat['name']
        dep=raw['dependencies'][mid]
        nodes=raw['trees'][mat['tree']]['nodes']
        bs=next(n for n in nodes.values() if n['type']=='BSDF_PRINCIPLED')
        opacity=next(x for x in bs['inputs'] if x['name']=='Alpha')
        if dep['attributes']:attrs[name]=dep['attributes']
        if mat['surface_render_method']=='BLENDED' or opacity['default_value']<.9999 or name=='Hall / Frosted lite':
            kinds['transparent'].append(name)
            kinds['water' if name in WATER else 'special' if name in THIN else 'glass'].append(name)
        elif name in SOURCES[school]:
            kinds['lamp'].append(name)
        elif name.startswith(('Leaf:','LeafSkin:')) or name=='Leaf':
            kinds['leaf'].append(name)
        elif name=='StudioMirror':
            kinds['mirror'].append(name)
        elif (not dep['textures'] and not dep['attributes'] and not opacity['is_linked']
              and set(dep['node_types']).issubset({'BSDF_PRINCIPLED','OUTPUT_MATERIAL','MIX','MIX_RGB','VECT_MATH','MATH','GROUP','GROUP_OUTPUT','GROUP_INPUT','VALUE'})
              and set(dep['groups']).issubset({'group/HNK • Palette • indirect tint'})
              and all(n['type'] not in ('MIX','MIX_RGB') or n['settings']['blend_type'] in ('MIX','MULTIPLY','ADD') for n in nodes.values())):
            palette.append(name)
    # Keep UV2.x assignments stable when new material names sort ahead of a current one.
    previous=previous or {}
    next_idx=max(previous.values(),default=-1)+1
    slots={name:i for name,i in previous.items() if name in palette}
    for name in sorted(palette):
        if name not in slots:
            slots[name]=next_idx
            next_idx+=1
    if max(slots.values(),default=-1)>2047:
        raise RuntimeError("UV2.x index exceeds exact integer range for half-float UVs. Use FP32 UV2 or disable new palette entries.")
    return slots,kinds,attrs

def generate(root):
    files=root/'reports'/'material_sources'
    path=root/'reports'/'palette_slots.json'
    extra=root/'reports'/'material_attributes.json'
    sets=root/'reports'/'material_sets.json'
    def load(path):return json.loads(path.read_text(encoding='utf-8')) if path.exists() else {}
    slots=load(path);attrs=load(extra);kinds=load(sets)
    for source in sorted(files.glob('*.json')):
        raw=load(source);school=raw['meta']['school']
        slots[school],kinds[school],attrs[school]=classify(raw,slots.get(school))
        print(school,len(slots[school]),'palette indices',len(attrs[school]),'variant sets',{k:len(v) for k,v in kinds[school].items()})
    for obj,p in [(slots,path),(attrs,extra),(kinds,sets)]:
        p.write_text(json.dumps(obj,ensure_ascii=False,indent=1,sort_keys=True)+'\n',encoding='utf-8')
    return slots,kinds,attrs
if __name__=='__main__':
    generate(Path(sys.argv[1]).resolve() if len(sys.argv)>1 else Path(__file__).resolve().parents[2])
