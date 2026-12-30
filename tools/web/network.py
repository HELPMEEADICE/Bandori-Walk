"""Fault injection on a real deployment block, without starting another 3D game."""
from pathlib import Path
from playwright.sync_api import sync_playwright
import json
Path('reports/web012').mkdir(parents=True,exist_ok=True)
with sync_playwright() as pw:
    browser=pw.chromium.launch(headless=False,channel='chrome',args=['--disable-background-timer-throttling'])
    page=browser.new_page()
    page.goto('http://127.0.0.1:8120/LICENSE.txt')
    cdp=page.context.new_cdp_session(page)
    cdp.send('Network.enable')
    cdp.send('Network.setCacheDisabled',{'cacheDisabled':True})
    page.evaluate("""async()=>{
      const {WebAssetManager}=await import('./manager.js');
      const m=window.m=new WebAssetManager(await (await fetch('manifest.json')).json(),true);
      window.c=m.packs['field/birds'].chunks[0];
      window.read=()=>m.part(c,0,new AbortController().signal).then(b=>b.length);
      window.ranges=[];
      const real=window.fetch;
      window.fetch=async(url,opts)=>{
        ranges.push(opts.headers.Range||'full');
        const res=await real(url,opts);
        if(ranges.length===1)return new Response((await res.arrayBuffer()).slice(0,65536));
        return res;
      };
    }""")
    def connect(offline):
        cdp.send('Network.emulateNetworkConditions',dict(offline=offline,latency=80,downloadThroughput=625000,uploadThroughput=125000))
    connect(False)
    data=page.evaluate("""async()=>{
      const start=performance.now(),n=await read();
      await m.disk.run('readonly',s=>s.get(c[0]));
      return {ms:performance.now()-start,bytes:n,ranges,stats:m.stats}
    }""")
    assert data['ranges']==['full','bytes=65536-'] and data['stats']['retries']==1
    connect(True)
    data['offlineHit']=page.evaluate("read()")
    data['optionalOffline']=page.evaluate("""async()=>{
      const retries=m.stats.retries;
      try{await m.part(m.packs.motion.chunks[0],2,new AbortController().signal,true)}
      catch(e){return [e.name,m.stats.retries-retries]}
    }""")
    assert data['optionalOffline']==['NetworkError',0]
    page.evaluate("m.disk.run('readwrite',s=>s.put({at:1,data:new Uint8Array([1,2,3]).buffer},c[0]))")
    page.evaluate("window.recover=read();true")
    page.wait_for_timeout(500)
    connect(False)
    data['recovered']=page.evaluate('recover')
    assert data['offlineHit']==data['recovered']==data['bytes']
    data['aborted']=page.evaluate("""async()=>{
      const ctrl=new AbortController();
      const task=m.part(m.packs.motion.chunks[0],3,ctrl.signal);
      setTimeout(()=>ctrl.abort(),100);
      try{await task;return false}catch(e){return e.name==='AbortError'}
    }""")
    assert data['aborted']
    data['concurrent']=page.evaluate("""async()=>{
      const a=new AbortController(), b=new AbortController(), before=m.stats.blocks;
      const p=m.part(c,3,a.signal).catch(err=>err.name);
      const q=m.part(c,1,b.signal);
      a.abort();
      return [await p,(await q).byteLength,m.stats.blocks-before,m.shared.size];
    }""")
    assert data['concurrent']==['AbortError',data['bytes'],1,0]
    data['statsEnd']=page.evaluate('m.stats')
    page.evaluate('m.disk.clear()')
    assert page.evaluate("m.disk.run('readonly',s=>s.count())")==0
    data['eviction']=page.evaluate("""async()=>{
      m.disk.budget=8*65536;
      const ids=Array.from({length:24},(_,i)=>'test-'+i);
      await Promise.all(ids.map(id=>m.disk.put(id,new Uint8Array(65536).buffer)));
      const keys=await m.disk.run('readonly',s=>s.getAllKeys());
      return [keys.length,m.disk.bytes,keys.includes('test-0'),keys.includes('test-23')];
    }""")
    count,total,oldest,newest=data['eviction']
    assert 0<count<=8 and total==count*65536 and not oldest and newest
    page.evaluate('m.disk.clear()')
    page.add_init_script("Object.defineProperty(navigator,'gpu',{value:undefined})")
    page.goto('http://127.0.0.1:8120/')
    page.wait_for_selector('#retry:visible')
    data['unsupported']=page.inner_text('#msg')
    assert 'WebGPU' in data['unsupported']
    Path('reports/web012/reuse-network.json').write_text(json.dumps(data,ensure_ascii=False,indent=2),'utf8')
    print(data)
    browser.close()
