"""Compile the three authored material families, not a generic GLB/PBR fallback.
Run with host Python and numpy after extract_blender.py for selected campuses.
"""
from pathlib import Path
from collections import Counter
import json, sys, hashlib, math
import numpy as np
from material_sets import generate

ROOT=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else Path(__file__).resolve().parents[2]
REP=ROOT/'reports'
def write_json(p,data):
    p.write_text(json.dumps(data,separators=(',',':'),ensure_ascii=False,allow_nan=False)+'\n',encoding='utf-8')

def short(v):
    if isinstance(v,(list,tuple,np.ndarray)):return [short(x) for x in v]
    if isinstance(v,dict):return {k:short(x) for k,x in v.items()}
    if isinstance(v,(float,np.floating)):return round(float(v),7)
    return v

def inp(n,k):
    if isinstance(k,int):return [i for i in n['inputs'] if i['enabled']][k]
    return next(i for i in n['inputs'] if i['name']==k and i['enabled'])

def default(n,k):
    return inp(n,k)['default_value']

class Compiler:
    def __init__(self,raw,mat,kinds):
        self.raw=raw
        self.school=raw['meta']['school']
        self.mat=mat
        self.name=mat['name']
        self.uid=mat['uid']
        self.dep=raw['dependencies'][self.uid]
        self.nodes=raw['trees'][mat['tree']]['nodes']
        self.bs=next(n for n in self.nodes.values() if n['type']=='BSDF_PRINCIPLED')
        self.src=next((n for n in self.nodes.values() if n['type']=='TEX_IMAGE' and 'DRH' not in n['image'] and '_N.' not in n['image']), None)
        self.fixture=self.name in kinds['lamp']
        self.vegetation=self.name in kinds['leaf']
        self.glass=self.name in kinds['glass']
        self.thin=self.name in kinds['special']
        self.water=self.name in kinds['water']
        self.corridor='Mechanical grain' in self.nodes
        self.advanced_glass=self.name in ('Glass','SkyGlass','Hall / Courtyard glazing') or 'Tsuki.Glass' in self.nodes
        self.identifier=[(x/255.)*.84+.07 for x in hashlib.sha256(self.uid.encode('utf-8')).digest()[:3]]
        self.pixel=np.zeros(3)
        self.variants={}
        self.validation_error=0.
    def evaluate(self,node,k):
        i=inp(node,k)
        if not i['is_linked']:
            val=i.get('default_value',0.)
            return np.array(val[:3],float) if isinstance(val,list) else val
        nk,output=i['from'][0]
        n=self.nodes[nk]
        t=n['type']
        sett=n['settings']
        v=lambda key:self.evaluate(n,key)
        if t=='MIX' or t=='MIX_RGB':
            a,b,f=v(1),v(2),v(0)
            method=sett['blend_type']
            if method=='MULTIPLY':m=a*b
            elif method=='MIX':m=b
            elif method=='ADD':m=a+b
            else:raise ValueError((self.name,nk,method))
            return a*(1.-f)+m*f
        if t=='TEX_IMAGE':
            if n['image']!=self.src['image']:raise ValueError((self.name,nk,"unexpected image input"))
            return self.pixel if output==0 else 1.0
        if t in ('VECT_MATH','MATH'):
            op=sett['operation']
            if op=='ADD':return v(0)+v(1)
            if op=='MULTIPLY':return v(0)*v(1)
            if op=='DIVIDE':return v(0)/v(1)
            if op=='MULTIPLY_ADD':return v(0)*v(1)+v(2)
            raise ValueError((self.name,nk,op))
        if t=='ATTRIBUTE':
            return self.variants.get(sett['attribute_name'],0.)
        if t=='GROUP' and n['group']=='group/HNK • Palette • indirect tint':
            return v(0)*self.raw['trees'][n['group']]['nodes']['Sky fill']['outputs'][0]['default_value']
        if t=='AMBIENT_OCCLUSION':return 1.
        if t=='LIGHT_PATH':return 1. if output==0 else 0.
        if t=='MAP_RANGE':
            a,b,c,d=v(1),v(2),v(3),v(4)
            f=min(1.,max(0.,(v(0)-a)/(b-a)))
            if sett['interpolation_type']=='SMOOTHSTEP':f=f*f*(3-2*f)
            return c+(d-c)*f
        if t=='VALTORGB':
            # Stochastic stroke / oxide modulation is sampled explicitly in the shader.
            return np.ones(3)
        raise ValueError((self.name,nk,t))
    def evaluate_colors(self,px):
        self.pixel=np.array(px)
        if self.advanced_glass or (self.name=='Bell' and self.school=='tsukinomori'):
            color=np.array(self.mat['diffuse_color'][:3])
            return color,color*self.mat['custom']['ambient_strength']
        if self.corridor:
            nodes=self.nodes
            pigment=np.array(default(nodes['Pigment'],1)[:3])
            if 'Tinted grain' in nodes:
                fac=default(nodes['Tinted grain'],0)
                pigment=pigment*(1.-fac+fac*self.pixel/np.array(default(nodes['Grain / average'],1)[:3]))
            sky_tint=np.array(default(nodes['Skylight tint'],2)[:3])
            return pigment,pigment*sky_tint*self.evaluate(self.bs,'Emission Strength')
        base=self.evaluate(self.bs,'Base Color')
        emit=self.evaluate(self.bs,'Emission Color')*self.evaluate(self.bs,'Emission Strength')
        return base,emit
    def coefficients(self,options):
        self.variants={'HNK_Lamp':1.0}|options
        color,fill=self.evaluate_colors([0.,0.,0.])
        if self.src:
            base1,fill1=self.evaluate_colors([1.,1.,1.])
            p=np.array((.124,.548,.833))
            midpoint,midfill=self.evaluate_colors(p)
            self.validation_error=max(float(np.max(np.abs(color+(base1-color)*p-midpoint))),float(np.max(np.abs(fill+(fill1-fill)*p-midfill))))
            if self.validation_error>1e-5:
                raise ValueError((self.name,'cannot fold nonlinear color relation',self.validation_error))
            return dict(base=color,fill=fill,base_mul=base1-color,fill_mul=fill1-fill)
        return dict(base=color,fill=fill)
    def recipe(self):
        b=self.bs
        n=self.nodes
        name=self.name
        p=self.coefficients({})
        shader='surface'
        if self.glass or self.thin: shader='glazing'
        elif self.water:shader='water'
        elif self.vegetation:shader='foliage'
        elif self.corridor:shader='corridor'
        elif 'TEX_NOISE' in self.dep['node_types'] or (name=='Bell' and self.school=='tsukinomori'): shader='detail'
        p.update(uid=self.uid,id_color=self.identifier,shader=shader)
        p['surface']=[default(b,k) for k in ('Roughness','Metallic','Specular IOR Level','Coat Weight')]
        p['alpha']=default(b,'Alpha')
        if name=='Hall / Frosted lite':p['alpha']=.765
        if self.src:
            img=self.raw['images'][self.src['image']]
            p['texture']=img['asset']
            p['texture_linear']=img['color_space']=='Non-Color'
        normal=next((a for a in n.values() if a['type']=='NORMAL_MAP'),None)
        if normal:
            source=inp(normal,'Color')['from'][0][0]
            image=self.raw['images'][n[source]['image']]
            if image['color_space']!='Non-Color':raise ValueError((name,'Normal map is color managed'))
            p['normal']=image['asset']
            p['normal_power']=default(normal,'Strength')
        if self.dep['attributes']:
            p['attributes']=self.dep['attributes']
        if self.fixture:
            p['lamp']=True
            p['always_lit']=name in ('AthClock','AthClockAway','ExitTeal','Egress','EgressShade','FireLamp','LiftDigits','RegisterDisplay')
            p['off_by_default']=name.startswith('Off.')
            p['outdoor']=name.removeprefix('Off.') in ('PorchGlass','GateLamp')
        if self.corridor:
            grain=next(a for a in n.values() if a['type']=='TEX_IMAGE' and 'DRH' in a['image'])
            p['grain_map']=self.raw['images'][grain['image']]['asset']
            p['grain_scale']=default(n['Metres / repeat'],1)[:2]
            p['grain']=[default(n['Subtle variations'],'To Max')-1.,default(n['Variable roughness'],'To Min'),default(n['Variable roughness'],'To Max'),
                        default(n['Mechanical grain'],'Strength')*default(n['Mechanical grain'],'Distance')]
            if 'Lower return' in n:p['sill']=[default(n['Lower return'],k) for k in ('From Min','From Max')]
            if 'Turned finish' in n:p['silver']=default(n['Turned finish'],0)
        elif self.vegetation:
            p['leaf_kind']={'hanasakigawa':1,'haneoka':2,'tsukinomori':3}[self.school]
            if 'Tsuki.Leaves' in n:
                p['base']=default(n['Tsuki.Leaves'],0)[:3]
                p['surface']=[.65,0.,.052,0.]
        if self.glass or self.thin:
            p['thin']=self.thin
            p['glass_class']=0
            if self.advanced_glass and self.school=='hanasakigawa':
                p['glass_class']=1
                p['gallery']=name=='Hall / Courtyard glazing'
            if self.advanced_glass and self.school=='haneoka':
                p['glass_class']=2
                p['tower']=default(n['HNK • Glass response'],'Tower')
            if 'Tsuki.Glass' in n:
                g=n['Tsuki.Glass']
                p['glass_class']=3
                p['outer']=g['group'].endswith('Outer')
                p['surface'][0]=default(g,'Roughness')
                p['frost']=default(g,'Frost')
                p['reflection']=default(g,'Reflection')
        if shader=='detail':
            p['special']=1 if name=='Bell' else 2 if name=='Lawn' else 3
        # Compile object-space wash controls into independent linear coefficients.
        for key in ('cool_class_ceiling','HNK_Portico','dark_oak'):
            if key in self.dep['attributes']:
                p['paint_key']=key
                p['paint']=self.coefficients({key:1.0})
        if 'Tsuki.Reflected' in n:
            p['lift']=default(n['Tsuki.Reflected'],'Color')[:3]
            p['lift_key']=next(key for key in self.dep['attributes'] if key not in ('dark_oak',))
            p['western']=1 if 'west_plaster' in self.dep['attributes'] else 2 if 'west_music' in self.dep['attributes'] else 0
        if self.fixture and name.startswith('Off.'):
            full=name.removeprefix('Off.')
            onmat=next((x for x in self.raw['materials'].values() if x['name']==full),None)
            if onmat:
                bs=next(x for x in self.raw['trees'][onmat['tree']]['nodes'].values() if x['type']=='BSDF_PRINCIPLED')
                p['fill']=np.array(default(bs,'Emission Color')[:3])*default(bs,'Emission Strength')
        if 'Print:' in name:
            p['alpha_clip']=inp(b,'Alpha')['is_linked']
        return short(p)

def daylight(raw):
    meta=raw['meta']['colors']
    solar=next(s for s in meta['suns'] if not s['hidden'])
    m=solar['mat'];light=solar['light'];v=meta['view']
    p=dict(sun_direction=[m[0][2],m[2][2],-m[1][2]],color=light['color'],energy=light['energy'],angle=math.degrees(light['angle']),exposure=2.**v['exposure'],gamma=v['gamma'],view_transform=v['view_transform'])
    world=raw['trees'][meta['world_tree']]['nodes']
    cloud=next((x for x in world.values() if x['type']=='TEX_ENVIRONMENT'),None)
    if cloud:p['cloud_map']=raw['images'][cloud['image']]['asset']
    return short(p)
def compile_school(raw,slots,kinds,attrs):
    school=raw['meta']['school'];out=ROOT/'assets'/'materials'/school
    recipes={}
    metrics=Counter()
    for uid,mat in raw['materials'].items():
        c=Compiler(raw,mat,kinds)
        p=c.recipe()
        if c.name in slots:
            if p['shader']!='surface' or p['alpha']<1. or p.get('texture') or p.get('normal') or p.get('attributes') or p.get('lamp'):
                raise ValueError((c.name,'wrong palette assignment',p))
            p['slot']=slots[c.name]
        metrics[p['shader']]+=1
        if p.get('normal'):metrics['normal_bindings']+=1
        if p.get('texture'):metrics['linear_fold_checked']+=1
        if p.get('grain_map'):metrics['dye_rough_height']+=1
        recipes[c.name]=p
    write_json(out/'library.json',dict(name=school,source_sha256=raw['meta']['sha256'],colors=daylight(raw),materials=recipes))
    print(school,len(recipes),dict(metrics))
    return recipes

def classification(p,d):
    shader=p['shader'];types=set(d['node_types'])
    unsupported={}; notes=[]
    if shader=='glazing':
        notes.append('视向相关反射与薄层透射，透明排序仍受屏幕与网格分区影响')
    if shader=='water':notes.append('保留水色与透明度，动态水纹采用实时扰动')
    if shader=='foliage':notes.append('双面与透光近似，世界坐标风场')
    if shader=='detail':notes.append('动态方向与局部细节')
    if shader=='corridor' or p.get('grain_map'):notes.append('保留原 DRH 与颜色配比，局部法线/板面坐标近似')
    if p.get('lamp'):notes.append('实时灯组及供电状态')
    if p.get('western'):notes.append('可见光线方向以世界轴近似')
    if 'AMBIENT_OCCLUSION' in types:unsupported['AMBIENT_OCCLUSION']='屏幕空间 SSAO 近似'
    if 'BEVEL' in types:unsupported['BEVEL']='仅保留实体倒角，无 Cycles 光线圆角'
    if 'LIGHT_PATH' in types:unsupported['LIGHT_PATH']='按当前可见面近似，不追踪反射弹射次数'
    if 'BSDF_TRANSLUCENT' in types:unsupported['BSDF_TRANSLUCENT']='透光或散射近似'
    if 'TEX_NOISE' in types:unsupported['TEX_NOISE']='保留尺度与色阶，噪声核不同'
    if 'BSDF_GLOSSY' in types:unsupported['BSDF_GLOSSY']='实时 GGX 与天空探针'
    if 'VECT_TRANSFORM' in types:unsupported['VECT_TRANSFORM']='已合批面局部轴按世界雅可比或外法线估计'
    if 'BUMP' in types:unsupported['BUMP']='使用屏幕导数重建高度梯度'
    if 'BSDF_TRANSPARENT' in types:unsupported['BSDF_TRANSPARENT']='透明混合替代光路透明'
    kind='D' if shader in ('glazing','water','foliage') or p.get('lamp') else 'E' if unsupported else 'B' if types-{'OUTPUT_MATERIAL','BSDF_PRINCIPLED','TEX_IMAGE','NORMAL_MAP'} else 'A'
    return kind,', '.join(sorted(types-set(unsupported))),', '.join(f'{k}→{v}' for k,v in unsupported.items()) or '无', '，'.join(notes) or '实时 GGX、间接光和色调压缩与 Cycles 有差异'

def main():
    slots,kinds,attrs=generate(ROOT)
    material_db={};graph_db={};dep_db={}
    report=['# 三校材质转换明细','','数据来自三份原始 Master，逐个读取材质节点、对象槽、图像色彩空间、世界环境和驱动。这里只把节点实读和参数转换标为已执行。逐材质的跨引擎目视验收需按实机对照索引继续判定。','',
        '每行对应一份稳定的原始材质 ID。Godot 材质由学校目录下的 library.json 和 shaders 文件在运行时创建。索引项还支持单独构造。未重新烘焙光照，原始绘制贴图与数据图按字节复制，按需创建 ShaderMaterial。使用实际运行时自定义着色器。A 为普通 PBR，B 为已编译的节点运算，D 为实时视角、灯光、风或水面，E 为引擎差异近似。','']
    for src in sorted((REP/'material_sources').glob('*.json')):
        raw=json.loads(src.read_text(encoding='utf-8'));school=raw['meta']['school']
        recipes=compile_school(raw,slots[school],kinds[school],attrs[school])
        material_db[school]={'meta':raw['meta'],'materials':raw['materials']}
        graph_db[school]=raw['trees']
        dep_db[school]={'images':raw['images'],'materials':raw['dependencies']}
        report.extend([f"## {school}",'',f"{len(recipes)} 个源材质，{len(slots[school])} 个不透明单色映射到 UV2.x 查找表。其余按原始名称与必要的对象属性选择实时材质。",'',f'[运行参数库](../assets/materials/{school}/library.json) · [同机位目录](comparison/{school}/)','',
          '|源 ID|源名 / 参数键|Godot shader|类别|支持节点|未逐项等价节点|差异或适配|验收与对照|',
          '|---|---|---|---|---|---|---|---|'])
        for key,p in recipes.items():
            d=raw['dependencies'][p['uid']]
            method,supported,unsupported,notes=classification(p,d)
            shader=p['shader'];sn=f'[{shader}](../shaders/{shader}.gdshader)'
            if 'slot' in p:sn+=f" / [palette](../shaders/palette.gdshader) #{p['slot']}"
            checks='参数已编译，实机逐材质目检待核' if raw['materials'][p['uid']]['render_slots'] else '无活跃对象槽，保留供同步'
            report.append('|'+ '|'.join([p['uid'],key,sn,method,supported,unsupported,notes,checks])+'|')
        report.append('')
    for filename,obj in [('blender_materials',material_db),('shader_graphs',graph_db),('material_dependencies',dep_db)]:
        write_json(REP/(filename+'.json'),obj)
    (REP/'material_conversion_report.md').write_text('\n'.join(report)+'\n',encoding='utf-8')
    if (REP/'material_views.json').exists():
        from evidence import make_links
        previous=json.loads((REP/'material_views.json').read_text(encoding='utf8'))
        if all(previous.get('schools',{}).get(key,{}).get('source_sha256')==entry['meta']['sha256'] for key,entry in material_db.items()):
            make_links(ROOT)
        else:
            print('Material inputs changed. Regenerate the GPU swatches, paired views and view index before accepting this conversion.')
if __name__=='__main__':main()

