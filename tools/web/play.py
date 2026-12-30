"""Run with tools/web/serve.py listening on localhost. Headed browsers only."""
import json,time,sys,os,threading,psutil
from pathlib import Path
from playwright.sync_api import sync_playwright
channel=sys.argv[1] if len(sys.argv)>1 else 'chrome'
tag=sys.argv[2] if len(sys.argv)>2 else channel
out=Path('reports/web012')
out.mkdir(parents=True,exist_ok=True)
mobile='touch' in tag
root=Path('.work/web012').resolve()
def log(*args):print(*args,flush=True)
memory=[]
stop=threading.Event()
def monitor():
    while not stop.wait(1):
        for proc in psutil.Process().children(recursive=True):
            try:
                if '--type=gpu-process' not in proc.cmdline():continue
                value=proc.memory_info().private
                memory.append([round(time.time(),2),value])
                if len(memory)%4==1:log('GPU private MiB',round(value/1048576))
                if value>12*1024**3 or psutil.virtual_memory().available<2200*1048576:
                    log('memory stop')
                    for child in psutil.Process().children(recursive=True):
                        if child.name().lower() in ['chrome.exe','msedge.exe'] and '--type=gpu-process' in child.cmdline():child.terminate()
                    return
            except psutil.Error:pass
with sync_playwright() as pw:
    ctx=pw.chromium.launch_persistent_context(root/('profile-'+channel),headless=False,channel=channel,
        viewport=dict(width=844 if mobile else 1280,height=390 if mobile else 720),
        has_touch=mobile,is_mobile=mobile,device_scale_factor=1,locale='zh-CN',
        args=['--disable-background-timer-throttling','--disable-backgrounding-occluded-windows','--no-first-run','--disable-default-apps'])
    page=ctx.pages[0]
    threading.Thread(target=monitor,daemon=True).start()
    cdp=ctx.new_cdp_session(page)
    cdp.send('Network.enable')
    errors=[]
    failures=[]
    def console(msg):
        if msg.type=='error':errors.append(msg.text[:400])
        if len(errors)<50 or msg.type not in ('warning','error'):log(msg.type,msg.text[:700])
    page.on('console',console)
    page.on('pageerror',lambda e:(failures.append(str(e)),log('PAGEERROR',e)))
    page.on('crash',lambda p:log('CRASH'))
    page.on('requestfailed',lambda r:log('REQUEST',r.failure,r.url))
    page.add_init_script("""performance.setResourceTimingBufferSize(8000);
    window.probes={adapter:0,device:0,draw:0,submit:0,buffers:0,freed:0,allocated:0,released:0,textures:0};
    for(const [o,k] of [[globalThis.GPUDevice,'createBuffer'],[globalThis.GPUBuffer,'destroy'],[globalThis.GPUDevice,'createTexture']]){
      if(o){const orig=o.prototype[k];o.prototype[k]=function(...args){
        if(k==='createBuffer'){probes.buffers++;probes.allocated+=args[0].size}
        if(k==='destroy'){probes.freed++;probes.released+=this.size}
        if(k==='createTexture')probes.textures++;
        return orig.apply(this,args)}}}
    for(const [o,k,v] of [[globalThis.GPU,'requestAdapter','adapter'],[globalThis.GPUAdapter,'requestDevice','device'],[globalThis.GPUQueue,'submit','submit'],[globalThis.GPURenderPassEncoder,'drawIndexed','draw']]){
    if(o){const orig=o.prototype[k];o.prototype[k]=function(...args){probes[v]++;return orig.apply(this,args)}}}""")
    page.set_default_timeout(90000)
    try:
        if 'cold' in tag:
            cdp.send('Storage.clearDataForOrigin',dict(origin='http://127.0.0.1:8120',storageTypes='all'))
            cdp.send('Network.clearBrowserCache')
        elif 'offline' in tag:
            ctx.set_offline(True)
        else:
            cdp.send('Storage.clearDataForOrigin',dict(origin='http://127.0.0.1:8120',storageTypes='service_workers,cache_storage'))
        params=[]
        if 'mt' in tag:params.append('threads=1')
        if 'compact' in tag:params.append('memory=low')
        page.goto('http://127.0.0.1:8120/'+('?'+'&'.join(params) if params else ''))
        page.locator('#start').wait_for(state='visible')
        log('start',page.evaluate('performance.now()'))
        page.click('#start')
        for i in range(90):
            page.wait_for_timeout(1000)
            if i%5==0:log('tick',page.evaluate('[bw.stats,bw.module.HEAPU8?.length,probes,bw.school]'))
            if page.evaluate('!!bw.school'):break
            if failures or len(errors)>80:break
        page.wait_for_function("()=>bw.school==='HANASAKIGAWA'",timeout=5000)
        if 'probe' in tag:
            page.bring_to_front()
            page.evaluate("""()=>{
              document.addEventListener('pointerlockchange',()=>console.info('LOCK',bw.locked()));
              document.addEventListener('pointerlockerror',()=>console.info('LOCK_ERROR'));
              document.addEventListener('pointerdown',e=>console.info('POINTER',e.pointerType,bw.capture,document.hasFocus()),true);
            }""")
            page.click('#canvas',position={'x':400,'y':320})
            page.keyboard.down('w')
            page.wait_for_function("()=>bw.samples.some(s=>s[4]<5.25)",timeout=30000)
            page.keyboard.up('w')
            log('movement',page.evaluate('[performance.now(),bw.locked(),bw.samples.at(-1)]'))
        page.wait_for_timeout(6500)
        page.screenshot(path=out/(tag+'.png'))
        log('state',page.evaluate('[bw.stats,bw.ready,bw.school,probes]'))
        if 'roam' in tag:
            page.click('#canvas',position={'x':405,'y':325})
            page.wait_for_timeout(300)
            page.mouse.move(455,325,steps=4)
            page.keyboard.down('w')
            page.wait_for_timeout(6500)
            page.keyboard.up('w')
            page.wait_for_timeout(1000)
            page.screenshot(path=out/(tag+'-walk.png'))
            log('walk',page.evaluate('[bw.stats,bw.locked(),bw.samples.at(-1)]'))
            page.keyboard.press('m')
            page.wait_for_timeout(1300)
            page.screenshot(path=out/(tag+'-map.png'))
            page.keyboard.press('m')
            page.wait_for_timeout(1000)
            page.click('#full')
            page.wait_for_timeout(900)
            log('fullscreen',page.evaluate('!!document.fullscreenElement'))
            page.evaluate("async()=>{if(document.fullscreenElement)await document.exitFullscreen()}")
        if mobile:
            def touch(action,*points):
                cdp.send('Input.dispatchTouchEvent',dict(type='touch'+action,touchPoints=[dict(id=i,x=x,y=y) for i,(x,y) in enumerate(points)]))
            touch('Start',(117,280),(570,190))
            for i in range(12):
                touch('Move',(117,280-i*8),(570+i*5,190))
                page.wait_for_timeout(100)
            page.wait_for_timeout(1300)
            page.screenshot(path=out/(tag+'-move.png'))
            touch('End')
            page.set_viewport_size(dict(width=390,height=844))
            page.wait_for_timeout(1300)
            page.screenshot(path=out/(tag+'-portrait.png'))
        if 'vrm' in tag:
            with page.expect_file_chooser(timeout=10000) as picker:page.keyboard.press('v')
            picker.value.set_files('.work/motion015/cc/HairSample_Female_1.vrm')
            page.wait_for_function('()=>bw.motion?.length>=3 && bw.motion.at(-1)[1]>.99',timeout=50000)
            page.wait_for_timeout(1500)
            log('vrm',page.evaluate('[bw.picking,bw.stats,probes]'))
            page.keyboard.down('w')
            page.wait_for_function('()=>bw.motion.at(-1)[2]>=0',timeout=30000)
            page.wait_for_timeout(900)
            page.screenshot(path=out/(tag+'-walk.png'))
            page.keyboard.up('w')
        checkpoints=[]
        if 'cachewalk' in tag:
            cycles=5 if 'compact' in tag else 2
            for i,dest in enumerate(['M2-360.window','Gym_court','gate']*cycles):
                page.evaluate("dest=>{bw.completed='';bw.destination=dest}",dest)
                page.wait_for_function("id=>bw.completed===id",arg=dest,timeout=48000)
                page.wait_for_function("t=>bw.samples.at(-1)[0]>t",arg=page.evaluate("performance.now()"),timeout=25000)
                page.wait_for_timeout(4400)
                snap=page.evaluate("""()=>({id:bw.completed,resources:bw.history.at(-1),
                    stats:{...bw.stats},allocator:bw.memory.at(-1),sample:bw.samples.at(-1),probes:{...probes},heap:performance.memory.usedJSHeapSize,
                    wasm:bw.module.HEAPU8.byteLength,queued:bw.jobs.size})""")
                snap['gpuPrivate']=memory[-1][1] if memory else None
                checkpoints.append(snap)
                log('visit',dest,snap['resources'],snap['sample'],snap['stats'])
                page.screenshot(path=out/(tag+'-'+str(i)+'.png'))
        if 'tour' in tag and page.evaluate('!!bw.school'):
            for a,b in [(2,'HANEOKA'),(3,'TSUKINOMORI'),(1,'HANASAKIGAWA')]:
                page.keyboard.press('Control+Digit'+str(a))
                page.wait_for_function('id=>bw.school===id',arg=b)
                page.wait_for_timeout(2000)
                page.screenshot(path=out/(tag+'-'+b+'.png'))
                log('switch',page.evaluate('[bw.stats,bw.ready,bw.school,probes]'))
        result=page.evaluate("""()=>({userAgent:navigator.userAgent,probes,stats:bw.stats,ready:bw.ready,school:bw.school,
         gates:bw.gates,residency:bw.history,allocator:bw.memory,samples:bw.samples,motion:bw.motion,wasm:bw.module.HEAPU8?.byteLength,heap:performance.memory?.usedJSHeapSize,isolated:crossOriginIsolated,
         waterfall:performance.getEntriesByType('resource').map(e=>[e.name.split('/').pop(),e.startTime,e.duration,e.transferSize])})""")
        if checkpoints:
            # Collect only after recording the real route, never during gameplay.
            page.wait_for_timeout(5000)
            before=cdp.send("Runtime.getHeapUsage")
            cdp.send("HeapProfiler.collectGarbage")
            after=cdp.send("Runtime.getHeapUsage")
            result['idle']={'beforeGC':before,'afterGC':after,'last':page.evaluate('[bw.history.at(-1),bw.memory.at(-1),bw.shared.size,bw.jobs.size]')}
        result['visits']=checkpoints
        result['errors']=errors[:60]
        result['pageErrors']=failures
        result['locked']=page.evaluate('bw.locked()')
        result['gpuProcessPrivateBytes']=memory
        (out/(tag+'.json')).write_text(json.dumps(result,ensure_ascii=False,indent=1),'utf8')
        assert result['probes']['device'] and result['probes']['draw'] and result['probes']['submit']
        assert not failures and not any(e.startswith(('ERROR:', 'SCRIPT ERROR:', 'Asset ')) for e in errors)
        if 'offline' in tag:assert result['stats']['network']==0
        if 'tour' in tag:assert [g['school'] for g in result['gates']]==['HANASAKIGAWA','HANEOKA','TSUKINOMORI','HANASAKIGAWA']
    finally:
        stop.set()
        ctx.close()
