const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
const sha = async bytes => Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)), n=>n.toString(16).padStart(2,'0')).join('');
const database = () => new Promise((resolve,reject)=>{
  const req=indexedDB.open('bandori-walk-blocks',2);
  req.onupgradeneeded=e=>{
    const store=e.oldVersion?req.transaction.objectStore('blocks'):req.result.createObjectStore('blocks');
    if(!e.oldVersion)store.createIndex('access','at');
    store.createIndex('sizes','size');
    if(e.oldVersion){
      const cursor=store.openCursor();
      cursor.onsuccess=()=>{const c=cursor.result;if(c){c.update({...c.value,size:c.value.data.byteLength});c.continue()}};
    }
  };
  req.onsuccess=()=>{const db=req.result;db.onversionchange=()=>db.close();resolve(db)};
  req.onerror=()=>reject(req.error);
  req.onblocked=()=>reject(Error('storage blocked'));
});
class Disk {
  constructor(budget) {
    this.budget=budget;
    this.db=database().catch(()=>null);
    this.bytes=0;
    this.ready=this.scan();
    this.writes=Promise.resolve();
  }
  async run(mode,fn) {
    const db=await this.db;
    if(!db)return;
    return new Promise((resolve,reject)=>{
      const tx=db.transaction('blocks',mode), req=fn(tx.objectStore('blocks'));
      tx.onabort=()=>reject(tx.error);
      tx.oncomplete=()=>resolve(req?.result);
    });
  }
  async scan() {
    await this.run('readonly',s=>{
      const r=s.index('sizes').openKeyCursor();
      r.onsuccess=()=>{const c=r.result;if(c){this.bytes+=c.key;c.continue()}};
    }).catch(()=>{});
  }
  async get(h) {
    await this.ready;
    const row=await this.run('readonly',s=>s.get(h)).catch(()=>null);
    if(!row)return;
    if(await sha(row.data)!==h){
      await this.run('readwrite',s=>s.delete(h)).catch(()=>{});
      this.bytes-=row.data.byteLength;
      return;
    }
    if(Date.now()-row.at>60000)this.run('readwrite',s=>s.put({at:Date.now(),size:row.data.byteLength,data:row.data},h)).catch(()=>{});
    return row.data;
  }
  put(h,data){
    // Serialize admission and eviction. Each downloader awaits its write before
    // unpacking, bounding the compressed buffers waiting for slow storage.
    this.writes=this.writes.then(()=>this.store(h,data)).catch(()=>{});
    return this.writes;
  }
  async store(h,data){
    await this.ready;
    if(!await this.db)return;
    if(data.byteLength>this.budget)return;
    if(this.bytes+data.byteLength>this.budget)await this.run('readwrite',s=>{
      const r=s.index('access').openCursor();
      r.onsuccess=()=>{
        const c=r.result;
        if(c && this.bytes+data.byteLength>this.budget*.9){
          if(!this.pin?.has(c.primaryKey)||this.budget<32*1048576){
            this.bytes-=c.value.data.byteLength;c.delete();
          }
          c.continue();
        }
      };
    });
    if(this.bytes+data.byteLength>this.budget)return;
    await this.run('readwrite',s=>s.put({at:Date.now(),size:data.byteLength,data},h));
    this.bytes+=data.byteLength;
  }
  async clear(){await this.ready;await this.writes;await this.run('readwrite',s=>s.clear());this.bytes=0}
}

export class WebAssetManager {
  constructor(manifest,small) {
    this.packs=manifest.packages;
    this.small=small;
    this.disk=new Disk((small?192:512)*1048576);
    this.disk.pin=new Set(['boot','wasm','wasm-mt'].flatMap(k=>this.packs[k]?.chunks.map(c=>c[0])||[]));
    this.jobs=new Map();
    this.waitingHD=new Set();
    window.addEventListener('online',()=>{
      for(const key of this.waitingHD)if(this.references.has(key))this.textures.add(key);
      this.waitingHD.clear();
    });
    this.shared=new Map();
    this.mounted=new Set();
    this.catalogs=new Map();
    this.queue=[];
    this.busy=0;
    this.limit=small?3:6;
    this.stats={network:0,hits:0,retries:0,cancelled:0,mounted:0,blocks:0,shared:0};
    navigator.storage?.estimate?.().then(e=>{
      if(e.quota)this.disk.budget=Math.min(this.disk.budget,e.quota*.25);
    }).catch(()=>{});
  }
  pump(){
    this.queue.sort((a,b)=>a.priority-b.priority);
    while(this.queue.length && this.busy<this.limit){
      const job=this.queue.shift();
      this.busy++;
      this.download(job.chunk,job.signal,job).then(job.resolve,job.reject).finally(()=>{this.busy--;this.pump()});
    }
  }
  async download([h,len,raw,gz],signal,job){
    signal.throwIfAborted();
    let data=await this.disk.get(h);
    if(data)this.stats.hits++;
    else {
      // An uncached decoration must not hold up cached physics while offline.
      if(job.optional && navigator.onLine===false)throw new DOMException('Offline cache miss','NetworkError');
      let out=new Uint8Array(len), n=0;
      for(let attempt=0;attempt<5;attempt++){
        signal.throwIfAborted();
        const timeout=new AbortController();
        let timer;
        function reset(){clearTimeout(timer);timer=setTimeout(()=>timeout.abort(),20000)}
        const abort=()=>timeout.abort();
        signal.addEventListener('abort',abort,{once:true});
        try {
          reset();
          const r=await fetch('blocks/'+h,{signal:timeout.signal,headers:n?{Range:'bytes='+n+'-'}:{},cache:attempt?'reload':'default'});
          if(!r.ok)throw Error('HTTP '+r.status);
          if(r.status===200)n=0;
          else if(!r.headers.get('content-range')?.startsWith('bytes '+n+'-')){n=0;throw Error('Range')}
          const reader=r.body.getReader();
          for(;;){
            const {done,value}=await reader.read();
            if(done)break;
            reset();
            this.stats.network+=value.length;
            if(n+value.length>len){n=0;throw Error('length')}
            out.set(value,n);n+=value.length;
          }
          if(n!==len)throw Error('truncated');
          if(await sha(out)!==h){n=0;throw Error('SHA-256')}
          data=out.buffer;
          await this.disk.put(h,data);
          break;
        }catch(err){
          signal.throwIfAborted();
          if(n===len)n=0;
          if(attempt===4)throw Error(h+' '+err.message);
          this.stats.retries++;
          await delay(300*2**attempt);
        }finally{clearTimeout(timer);signal.removeEventListener('abort',abort)}
      }
    }
    signal.throwIfAborted();
    this.stats.blocks++;
    if(gz)data=await new Response(new Response(data).body.pipeThrough(new DecompressionStream('gzip'))).arrayBuffer();
    if(data.byteLength!==raw)throw Error('unpacked length');
    return new Uint8Array(data);
  }
  part(chunk,priority,signal,optional=false){
    // Each consumer may leave independently. Cancel the fetch only when nobody needs it.
    if(signal.aborted)return Promise.reject(signal.reason);
    const key=chunk.join('/');
    let job=this.shared.get(key);
    if(!job){
      const ctrl=new AbortController();
      job={chunk,priority,ctrl,signal:ctrl.signal,optional,users:new Set()};
      const finish=(method,value)=>{
        if(this.shared.get(key)===job)this.shared.delete(key);
        for(const user of job.users){
          user.signal.removeEventListener('abort',user.cancel);
          user[method](value);
        }
        job.users.clear();
      };
      job.resolve=data=>finish('resolve',data);
      job.reject=err=>finish('reject',err);
      this.shared.set(key,job);
      this.queue.push(job);
    }else{
      this.stats.shared++;
      job.optional=job.optional && optional;
      job.priority=Math.min(job.priority,priority);
    }
    return new Promise((resolve,reject)=>{
      const user={signal,resolve,reject,cancel:()=>{
        job.users.delete(user);
        reject(signal.reason);
        if(!job.users.size){
          this.shared.delete(key);
          job.ctrl.abort();
        }
      }};
      job.users.add(user);
      signal.addEventListener('abort',user.cancel,{once:true});
      this.pump();
    });
  }
  wasm(key){
    const chunks=this.packs[key].chunks, ctrl=new AbortController();
    let i=0;
    const window=[];
    return Promise.resolve(new Response(new ReadableStream({
      pull:async c=>{
        while(i<chunks.length && window.length<(this.small?2:3)){
          window.push(this.part(chunks[i++],-2,ctrl.signal).catch(err=>({err})));
        }
        if(!window.length)return c.close();
        const part=await window.shift();
        if(part.err){ctrl.abort();throw part.err}
        c.enqueue(part);
      },cancel:()=>ctrl.abort()
    }),{headers:{'content-type':'application/wasm'}}));
  }
  async load(k,signal,priority) {
    const p=this.packs[k];
    if(!p)throw Error('package '+k);
    await Promise.all(p.dependencies.map(id=>this.ensure(id)));
    signal.throwIfAborted();
    if(p.bytes){
      let data;
      const optional=!!p.kind || k.startsWith('hd/');
      if(p.chunks.length===1)data=await this.part(p.chunks[0],priority,signal,optional);
      else {
        data=new Uint8Array(p.bytes);
        let offset=0;
        for(const chunk of p.chunks){
          const part=await this.part(chunk,priority,signal,optional);
          data.set(part,offset);offset+=part.length;
        }
      }
      if(await sha(data)!==p.hash)throw Error('manifest '+k);
      signal.throwIfAborted();
      if(p.catalog){
        const table=JSON.parse(new TextDecoder().decode(data));
        Object.assign(this.packs,table.packages);
        this.catalogs.set(p.school,table);
        this.mounted.add(k);
        return;
      }
      for(const [path,start,length] of p.files){
        this.engine.copyToFS('/'+path,length===data.length?data.buffer:data.subarray(start,start+length));
      }
      this.stats.mounted+=p.bytes;
    }
    this.mounted.add(k);
  }
  ensure(k,priority=this.packs[k]?.priority){
    if(this.mounted.has(k))return Promise.resolve();
    if(!this.jobs.has(k)){
      const ctrl=new AbortController();
      const promise=this.load(k,ctrl.signal,priority).finally(()=>{
        if(this.jobs.get(k)?.ctrl===ctrl)this.jobs.delete(k);
      });
      this.jobs.set(k,{ctrl,promise});
    }
    return this.jobs.get(k).promise;
  }
  request(k,priority){
    this.ensure(k,priority).catch(e=>{
      if(e.name==='AbortError')return;
      if(e.name==='NetworkError' && e.message==='Offline cache miss'){
        this.stats.offlineMiss=(this.stats.offlineMiss||0)+1;
        if(k.startsWith('hd/'))this.waitingHD.add(k.slice(3));
      }else console.error('Asset',k,e);
      this.failed.add(k);
    });
  }
  failed=new Set();
  textures=new Set();
  references=new Map();
  cooling=new Map();
  history=[];
  memory=[];
  tight=false;
  memorySample(live,free,rd,draws,overflow){
    if(this.memory.length>=360)this.memory.shift();
    const mib=1048576;
    if(live>(this.small?475:530)*mib || rd>(this.small?310:480)*mib)this.tight=true;
    else if(live<(this.small?445:485)*mib && rd<(this.small?275:440)*mib)this.tight=false;
    this.memory.push([performance.now(),live,free,rd,draws,overflow,
      this.module?.HEAPU8?.byteLength,performance.memory?.usedJSHeapSize||0]);
  }
  residency(...record){
    if(this.history.length>=360)this.history.shift();
    this.history.push([performance.now(),...record,this.stats.mounted,this.disk.bytes,this.stats.hits]);
  }
  detail(k){
    for(const key of this.packs[k]?.textures||[]){
      const refs=this.references.get(key)||0;
      this.references.set(key,refs+1);
      this.cooling.delete(key);
      if(!refs)this.textures.add(key);
    }
  }
  unref(k){
    for(const key of this.packs[k]?.textures||[]){
      const refs=(this.references.get(key)||1)-1;
      if(refs)this.references.set(key,refs);
      else{
        this.references.delete(key);
        this.textures.delete(key);
        this.cooling.set(key,performance.now());
      }
    }
  }
  nextCold(){
    const first=this.cooling.entries().next().value;
    if(!first||performance.now()-first[1]<(this.small?800:1500))return '';
    this.cooling.delete(first[0]);
    return first[0];
  }
  nextTexture(){
    const key=this.textures.values().next().value;
    if(!key)return '';
    this.textures.delete(key);
    return key;
  }
  status(k){return this.mounted.has(k)?1:this.failed.has(k)?-1:0}
  drop(k){
    this.failed.delete(k);
    const job=this.jobs.get(k);
    if(job){job.ctrl.abort();this.jobs.delete(k);this.stats.cancelled++}
    if(!this.mounted.delete(k))return;
    const p=this.packs[k];
    if(p.catalog)return;
    for(const [path] of p.files)this.module.bwUnlink('/'+path);
    this.stats.mounted-=p.bytes;
  }
  leave(school){
    this.waitingHD.clear();
    this.textures.clear();
    this.references.clear();
    this.cooling.clear();
    for(const k of [...this.jobs.keys(),...this.mounted,...this.failed]){
      if(this.packs[k]?.school===school)this.drop(k);
    }
    const catalog=this.catalogs.get(school);
    if(catalog)for(const key of Object.keys(catalog.packages))delete this.packs[key];
    this.catalogs.delete(school);
  }
}
