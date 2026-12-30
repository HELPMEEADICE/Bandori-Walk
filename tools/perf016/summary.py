"""Recalculate results without consulting in-game averages. Run from the project root."""
from pathlib import Path
import json, math, hashlib, collections, re, csv
import numpy as np
from PIL import Image
D=Path('reports/perf016')
S=['hanasakigawa','haneoka','tsukinomori']
CN=['花咲川','羽丘','月之森']
labels=dict(gate='校门',aerial='鸟瞰',flight='飞行',room='教室',hall='通道',garden='绿地',glass_rain='临窗雨天',night_rain='夜雨',third='第三人称')
def read(p):return json.loads(p.read_bytes())
def save(name,data):(D/name).write_text(json.dumps(data,ensure_ascii=False,indent=2),encoding='utf8')
def stats(samples):
    x=np.array(samples)
    t=np.sort(x[:,0])
    def low(q):return 1000/t[-math.ceil(len(t)*q):].mean()
    r=dict(n=len(t),fps=1000/t.mean(),low1=low(.01),low01=low(.001),over16=int((t>1000/60).sum()),over33=int((t>1000/30).sum()),worst=t[-1])
    for i,k in enumerate(['wall','cpu','gpu','main','shadow','tri','shadow_tri','visible','physics_us']):
        r[k]=x[:,i].mean()
        if i<=2:
            r[k+'95'],r[k+'99']=np.percentile(x[:,i],[95,99])
    r['calls']=r['main']+r['shadow']
    return {k:round(float(v),4) if isinstance(v,float) else v for k,v in r.items()}
def summarize(tag):
    raw=read(D/tag/'data.json')
    assert len(raw['views'])==27 and raw['size']=='(1280, 720)'
    assert 'P16_DONE' in (D/tag/'engine.log').read_text('utf8') and 'ERROR:' not in (D/tag/'engine.log').read_text('utf8')
    views=raw['views']
    assert all(v['scale']==1 and v['frames'] and min(a[2] for a in v['frames'])>0 for v in views)
    m=np.array(read(D/tag/'memory.json'))
    total={}
    for key in S+['all']:
        group=[v for v in views if key=='all' or v['tag'].startswith(key+'_')]
        total[key]=stats([a for v in group for a in v['frames']])
        for j,label in enumerate(['vram','texture','buffer','engine_ram','resources','orphans','nodes']):
            total[key][label]=round(max(v['memory'][j] for v in group)/(2**20 if j<4 else 1),2)
    items={}
    for v in views:
        items[v['tag']]=dict(**stats(v['frames']),warm_peak=v['warm_max'],pipeline=v['after'],stream=v.get('stream'))
    return dict(tag=tag,totals=total,views=items,loads=raw['loads'],vrm_ms=raw['vrm_ms'],import_frames=raw.get('import_frames'),pipelines=views[-1]['after'],
        rss=round(m[:,1].max()/2**20,2),private=round(m[:,2].max()/2**20,2),free_min=round(m[:,3].min()/2**20,2))
def pixels(name):
    a,b,c=[np.asarray(Image.open(D/t/name).convert('RGB'),dtype=np.float32) for t in ('before','retest','before_hot')]
    assert a.shape==b.shape==c.shape==(720,1280,3)
    def tiles(rgb):
        gray=rgb@np.array([.2126,.7152,.0722],dtype='f')
        return gray.reshape(90,8,160,8).transpose(0,2,1,3).reshape(-1,64)
    x,y=tiles(a),tiles(b)
    mx,my=x.mean(1),y.mean(1)
    cov=((x-mx[:,None])*(y-my[:,None])).mean(1)
    score=((2*mx*my+2.55**2)*(2*cov+7.65**2))/((mx**2+my**2+2.55**2)*(x.var(1)+y.var(1)+7.65**2))
    return dict(mae=round(float(np.abs(a-b).mean()),4),baseline_repeat=round(float(np.abs(a-c).mean()),4),ssim8=round(float(score.mean()),5),delta40_pct=round(float((np.abs(a-b).max(2)>40).mean()*100),3))
def table(old,new,fields):
    def fmt(x):return ('%.2f'%x).rstrip('0').rstrip('.')
    return '| '+' | '.join(fmt(old[k])+' → '+fmt(new[k]) for k in fields)+' |'
def report(allruns):
    out=['# 三校同路线实测表','','每格按 0.1.5 → 0.1.6 排列。帧时单位为 ms，内存单位为 MiB。P95 和 P99 使用线性插值。','']
    for suffix,name in [('','独立空缓存'),('_hot','沿用上次缓存')]:
        a,b=allruns['before'+suffix],allruns['release_hot' if suffix else 'retest']
        out.extend(['## '+name,'','|范围|帧数|FPS|1% Low|0.1% Low|平均帧时|P95|P99|最长帧|超过 16.67 ms|','|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|'])
        for k,cn in zip(S+['all'],CN+['全部']):
            x,y=a['totals'][k],b['totals'][k]
            out.append(f"|{cn}|{x['n']}"+table(x,y,['fps','low1','low01','wall','wall95','wall99','worst','over16']))
        out+=['','|范围|CPU 平均|CPU P95|CPU P99|GPU 平均|GPU P95|GPU P99|主画面调用|阴影调用|主画面图元|阴影图元|可见对象|','|---|'+'---:|'*11]
        for k,cn in zip(S+['all'],CN+['全部']):
            out.append('|'+cn+table(a['totals'][k],b['totals'][k],['cpu','cpu95','cpu99','gpu','gpu95','gpu99','main','shadow','tri','shadow_tri','visible']))
        out+=['','|范围|显存|纹理|缓冲|引擎 RAM|资源|孤立节点|节点|','|---|'+'---:|'*7]
        for k,cn in zip(S+['all'],CN+['全部']):
            out.append('|'+cn+table(a['totals'][k],b['totals'][k],['vram','texture','buffer','engine_ram','resources','orphans','nodes']))
        out+=['','|进程及系统|工作集峰值|私有提交峰值|系统最少可用物理内存|','|---|---:|---:|---:|','|全程'+table(a,b,['rss','private','free_min']),'',
        '|学校|切校及启动 ms|进入校门后 36 帧最大间隔 ms|','|---|---:|---:|']
        for i,k in enumerate(S):
            out.append('|'+CN[i]+table(a['loads'][i],b['loads'][i],['ms'])[:-1]+table(a['views'][k+'_gate'],b['views'][k+'_gate'],['warm_peak']))
        out+=['',f"管线累计计数（画布、网格、表面、绘制、特化）为 {a['pipelines']} → {b['pipelines']}。VRM 总耗时 {a['vrm_ms']} → {b['vrm_ms']} ms，新版导入期间绘制 {b['import_frames']} 帧。",'',
        '|地点|FPS|P95|P99|CPU|GPU|主画面调用|阴影调用|主画面图元|可见对象|','|---|'+'---:|'*9]
        for k,x in a['views'].items():
            sc,label=k.split('_',1)
            out.append('|'+CN[S.index(sc)]+' · '+labels[label]+table(x,b['views'][k],['fps','wall95','wall99','cpu','gpu','main','shadow','tri','visible']))
        out+=['']
    (D/'tables.md').write_text('\n'.join(out),encoding='utf8')
def audit():
    rows={}
    for school in S:
        p=Path('assets/materials')/school
        textures=collections.defaultdict(list)
        for file in p.glob('*.png'):
            config=Path(str(file)+'.import').read_text('utf8')
            assert 'mipmaps/generate=true' in config and 'compress/mode=2' in config
            textures[hashlib.sha256(file.read_bytes()).hexdigest()].append(file.name)
        rows[school]=dict(unique=len(textures),duplicates=[files for files in textures.values() if len(files)>1],hashes=textures)
    save('textures.json',rows)
if __name__=='__main__':
    audit()
    results={k:summarize(k) for k in ['before','before_hot','trial','after','after_hot','final','final_hot','retest','release_hot'] if (D/k/'memory.json').exists()}
    save('metrics.json',results)
    with (D/'views.csv').open('w',encoding='utf8',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=['run','view',*results['before']['views']['hanasakigawa_gate']])
        writer.writeheader()
        for tag,data in results.items():
            for name,row in data['views'].items():writer.writerow(dict(run=tag,view=name,**row))
    if 'release_hot' in results and 'retest' in results:report(results)
    if 'retest' in results:
        vis={p.name:pixels(p.name) for p in sorted((D/'retest').glob('*.png'))}
        assert len(vis)==42
        save('visual.json',vis)
    profiles={}
    for name in ['profile_old','profile_new']:
        p=D/name/'engine.log'
        if not p.exists():continue
        values=collections.defaultdict(list)
        for line in p.read_text('utf8').splitlines():
            match=re.search(r'^\s*-(.*?): ([\d.]+)ms',line)
            if match:values[match[1]].append(float(match[2]))
        profiles[name]={k:[len(v),round(float(np.median(v)),4),round(max(v),4)] for k,v in values.items()}
    save('passes.json',profiles)
