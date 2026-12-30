import {WebAssetManager} from './manager.js';
const $=s=>document.querySelector(s);
const canvas=$('canvas'), msg=$('#msg'), cover=$('#cover');
let bw,device,ready=false;
const touch=matchMedia('(pointer: coarse)').matches;
const small=touch || (navigator.deviceMemory||8)<=4;
const compact=$('#compact');
compact.disabled=small;
compact.checked=small || new URLSearchParams(location.search).get('memory')==='low';
try{if(!compact.checked)compact.checked=localStorage.getItem('bwLowMemory')==='1'}catch{}
compact.onchange=()=>{try{localStorage.setItem('bwLowMemory',compact.checked?'1':'0')}catch{}};
const error=e=>{
  console.error(e);
  cover.hidden=false;
  msg.textContent=String(e.message||e);
  $('#retry').hidden=false;
  $('progress').hidden=true;
};
$('#retry').onclick=()=>location.reload();
$('#clear').onclick=async()=>{
  if(bw)await bw.disk.clear();
  else indexedDB.deleteDatabase('bandori-walk-blocks');
  $('#clear').textContent='已清理下载缓存';
};
$('#full').onclick=async()=>{
  try{if(document.fullscreenElement)await document.exitFullscreen();else await document.documentElement.requestFullscreen()}
  catch{ $('#full').hidden=true }
};
if(!document.fullscreenEnabled)$('#full').hidden=true;
canvas.oncontextmenu=e=>e.preventDefault();
canvas.addEventListener('pointerdown',e=>{
  if(ready && bw.capture && e.pointerType==='mouse' && !document.pointerLockElement)
    canvas.requestPointerLock()?.catch(()=>{});
});
addEventListener('unhandledrejection',e=>error(e.reason));
function resize(){
  const low=bw?.small||compact.checked;
  const dpr=Math.min(devicePixelRatio,low?1.25:1.75,Math.sqrt((low?630000:2100000)/Math.max(1,canvas.clientWidth*canvas.clientHeight)));
  canvas.width=Math.max(1,Math.round(canvas.clientWidth*dpr));
  canvas.height=Math.max(1,Math.round(canvas.clientHeight*dpr));
}
new ResizeObserver(resize).observe(canvas);
visualViewport?.addEventListener('resize',resize);
document.addEventListener('visibilitychange',()=>{if(bw)bw.hidden=document.hidden});
async function run(){
  if(!isSecureContext||!navigator.gpu)throw Error('需要支持 WebGPU 的浏览器，请通过 HTTPS 或 localhost 打开，并启用硬件加速。');
  if('serviceWorker' in navigator)navigator.serviceWorker.register('./sw.js',{updateViaCache:'none'}).catch(e=>console.warn('离线入口不可用',e));
  const r=await fetch('manifest.json',{cache:'no-cache'});
  if(!r.ok)throw Error('无法获取资源清单');
  const manifest=await r.json();
  const mt=!!manifest.packages['wasm-mt'] && crossOriginIsolated && typeof SharedArrayBuffer!=='undefined' && new URLSearchParams(location.search).get('threads')==='1';
  const exe=mt?'godot-mt':'godot';
  await new Promise((resolve,reject)=>{
    const script=document.createElement('script');
    script.src=exe+'.js';
    script.onload=resolve;
    script.onerror=()=>reject(Error('无法载入引擎脚本'));
    document.head.append(script);
  });
  device=await Engine.requestWebGPUDevice({powerPreference:small?'low-power':'high-performance'});
  console.info('BW_DEVICE',device.adapterInfo?.vendor,device.limits.maxSampledTexturesPerShaderStage,[...device.features]);
  device.lost.then(info=>{
    if(info.reason==='destroyed')return;
    const last=Number(sessionStorage.getItem('bwLost')||0);
    if(Date.now()-last>90000){
      sessionStorage.setItem('bwLost',String(Date.now()));
      location.reload();
    }else error(Error('图形设备连接中断，请关闭其他高负载页面后重新载入。'));
  });
  msg.textContent='正在载入引擎';
  bw=window.bw=new WebAssetManager(manifest,small);
  window.bwWasm=()=>bw.wasm(mt?'wasm-mt':'wasm');
  window.bwMounted=m=>bw.module=m;
  bw.pick=()=>{
    const file=document.createElement('input');
    file.type='file';file.accept='.vrm';
    bw.picking=0;
    file.oncancel=()=>bw.picking=-1;
    file.onchange=async()=>{
      try{
        const vrm=file.files[0];
        if(!vrm||vrm.size>268435456)throw Error('VRM 过大或未选择文件');
        await bw.ensure('motion');
        bw.engine.copyToFS('/session.vrm',await vrm.arrayBuffer());
        bw.picking=1;
      }catch(e){console.warn(e);bw.picking=-1}
    };
    file.click();
  };
  bw.releaseVRM=()=>bw.module.bwUnlink('/session.vrm');
  bw.hidden=false;
  bw.locked=()=>document.pointerLockElement===canvas;
  bw.destination='';
  bw.completed='';
  bw.travelling=false;
  bw.samples=[];
  bw.gates=[];
  bw.motion=[];
  bw.animation=(...values)=>{
    if(bw.motion.length>240)bw.motion.shift();
    bw.motion.push([performance.now(),...values]);
  };
  bw.sample=(...values)=>{
    if(bw.samples.length>600)bw.samples.shift();
    bw.samples.push([performance.now(),...values]);
  };
  bw.release=()=>{if(document.pointerLockElement)document.exitPointerLock()};
  bw.capture=false;
  const engine=bw.engine=new Engine({canvas,executable:exe,renderingDriver:'webgpu',
    canvasResizePolicy:0,preinitializedWebGPUDevice:device,focusCanvas:true,
    onExit:code=>error(Error('引擎已退出 · '+code)),
    onPrint:(...args)=>{
      console.log(...args);
      if(String(args[0]).startsWith('CAMPUS_READY')){
        ready=true;bw.ready=performance.now();bw.school=JSON.parse(args.join(' ').slice(13)).id;
        if(!bw.gates.length)bw.destination=new URLSearchParams(location.search).get('place')||'';
        bw.gates.push({school:bw.school,ms:bw.ready,...bw.stats});
      }
    }});
  const timer=setInterval(()=>{
    const n=bw.stats.network/1e6;
    msg.textContent='正在载入引擎与界面　'+n.toFixed(1)+' MB';
  },300);
  try{
    await engine.init(exe);
    await bw.ensure('boot');
  }finally{clearInterval(timer)}
  resize();
  msg.textContent='花咲川女子学园　·　正门';
  $('progress').hidden=true;
  $('#start').hidden=false;
  $('#start').onclick=async()=>{
    bw.small=compact.checked||small;
    bw.limit=bw.small?3:6;
    bw.disk.budget=Math.min(bw.disk.budget,(bw.small?192:512)*1048576);
    resize();
    cover.hidden=true;
    canvas.focus();
    try{
      await engine.start({args:['--rendering-driver','webgpu','--rendering-method','mobile','--',...(touch?['--touch']:[])]});
    }catch(e){error(e)}
  };
}
run().catch(error);
