// Only the small app shell goes in Cache Storage. Asset blocks use the
// budgeted, hash-checked IndexedDB store, including the engine itself.
const prefix='bw-shell-'+self.registration.scope+'-';
const name=prefix+'__REVISION__';
const paths=['index.html','manifest.json','manager.js','main.js','godot.js','godot.audio.worklet.js','godot.audio.position.worklet.js'];
self.addEventListener('install',e=>e.waitUntil((async()=>{
  const cache=await caches.open(name);
  await cache.addAll(paths.map(p=>new Request(new URL(p,self.registration.scope),{cache:'reload'})));
  await self.skipWaiting();
})()));
self.addEventListener('activate',e=>e.waitUntil((async()=>{
  for(const key of await caches.keys())if(key.startsWith(prefix)&&key!==name)await caches.delete(key);
  await self.clients.claim();
})()));
self.addEventListener('fetch',e=>{
  const url=e.request.url;
  if(e.request.method!=='GET'||!url.startsWith(self.registration.scope))return;
  const path=url.slice(self.registration.scope.length).split('?')[0]||'index.html';
  if(!paths.includes(path)&&!/^godot-mt(\.audio(\.position)?\.worklet)?\.js$/.test(path))return;
  e.respondWith((async()=>{
    const cache=await caches.open(name);
    const hit=await cache.match(path);
    if(hit)return hit;
    const response=await fetch(e.request);
    if(response.ok)await cache.put(path,response.clone());
    return response;
  })());
});
