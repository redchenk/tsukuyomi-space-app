// The isolated WebGL surface has no navigation, account or storage bridge.
// Flutter owns the buttons, keyboard, route, timers, films and overlays.
import {createShrineRenderer} from './services/shrine/renderer.js';
import {nightfallDuration} from './services/shrine/camera.js';

const canvas=document.querySelector('canvas');
const life=new AbortController();
const aim={x:0,y:0}, focus={x:0,y:0};
let night=false, dusk=0, enabled=false, paused=true, phase='hold', scene;
let quality=1, slow=0, frame=0, held=0, travel=0, ambient=0, last=0;
let down, ripple=0;
function state(value){document.title='tsu-sky-'+value;}
function stop(){
  cancelAnimationFrame(frame);
  frame=last=0;
}
function dispose(){
  stop();
  const old=scene;
  scene=null;
  life.abort();
  old?.dispose();
}
function fail(){ state('failed');dispose(); }
function paint(){
  try{scene?.draw(held,travel,ambient,quality,focus,dusk*dusk*(3-2*dusk));}
  catch{fail();}
}
function sync(){
  if(!scene||document.hidden||!enabled||paused||phase==='arrived'){
    stop();
    if(scene && paused && enabled && dusk!==Number(night)){
      dusk=Number(night);
      paint();
    }
    return;
  }
  if(!frame)frame=requestAnimationFrame(tick);
}
function tick(now){
  frame=0;
  if(!scene||document.hidden||!enabled||paused)return;
  const dt=last?Math.max(0,now-last)*.001:0;
  const moving=Math.abs(aim.x-focus.x)+Math.abs(aim.y-focus.y)>.008||dusk!==Number(night);
  if(phase==='hold'&&last&&dt<(moving?.015:.031)){sync();return;}
  last=now;
  slow=dt>.058?slow+1:0;
  if(slow>=6&&quality>.65){quality=Math.max(.65,quality*.84);slow=0;}
  const step=Math.min(.09,dt);
  ambient+=step;
  if(phase==='hold'){
    held+=step;
    const ease=1-Math.exp(-step*4.8);
    focus.x+=(aim.x-focus.x)*ease;focus.y+=(aim.y-focus.y)*ease;
    dusk=Math.max(0,Math.min(1,dusk+(night?1:-1)*step));
  }else if(phase==='entering'){
    travel=Math.min(nightfallDuration,travel+dt);
  }
  paint();
  if(phase==='entering'&&travel>=nightfallDuration){
    phase='arrived';
    state('arrived');
  }
  sync();
}
window.tsukuyomiSky=(show,suspend,moon,arrival)=>{
  const wasEnabled=enabled;
  enabled=show;paused=suspend;night=moon;
  if(!wasEnabled)dusk=Number(night);
  if(arrival&&phase==='hold'){
    phase='entering';travel=0;last=performance.now();
  }
  if(!arrival&&phase!=='hold'){
    phase='hold';travel=0;ambient=held;last=0;
    paint();state('ready');
  }
  sync();
};
function listen(target,event,fn){
  target.addEventListener(event,fn,{signal:life.signal});
}
const active=()=>scene&&enabled&&!paused&&phase==='hold';
const clamp=v=>Math.max(-1.65,Math.min(1.65,v));
const point=e=>({x:e.clientX*2/canvas.clientWidth-1,y:1-e.clientY*2/canvas.clientHeight});
function glance(e){
  const p=point(e);
  aim.x=e.pointerType==='mouse'?p.x*.66:0;
  aim.y=e.pointerType==='mouse'?-p.y*.79:0;
}
listen(canvas,'pointerdown',e=>{
  if(!active()||!e.isPrimary)return;
  down={x:e.clientX,y:e.clientY,dragged:false};
  canvas.setPointerCapture(e.pointerId);
  ripple=performance.now();
});
listen(canvas,'pointermove',e=>{
  if(!active()||!e.isPrimary)return;
  if(!down){glance(e);return;}
  const dx=e.clientX-down.x,dy=e.clientY-down.y;
  if(Math.hypot(dx,dy)<5&&!down.dragged)return;
  down.dragged=true;
  aim.x=clamp(dx*3.4/canvas.clientWidth);
  aim.y=clamp(dy*3.4/canvas.clientHeight);
  if(performance.now()-ripple>245){
    const p=point(e);scene.touch(p.x,p.y,.46);
    ripple=performance.now();
  }
});
listen(canvas,'pointerup',e=>{
  if(!e.isPrimary)return;
  if(active()&&down&&!down.dragged){const p=point(e);scene.touch(p.x,p.y);}
  down=null;glance(e);
});
for(const event of ['pointerleave','pointercancel']){
  listen(canvas,event,()=>{down=null;aim.x=aim.y=0;});
}
listen(window,'resize',()=>{if(scene&&!frame&&!document.hidden)paint();});
listen(canvas,'webglcontextlost',fail);
listen(document,'visibilitychange',sync);
listen(window,'pagehide',dispose);
(async()=>{
  try{
    const gl=canvas.getContext('webgl2',{alpha:false,antialias:false,depth:true,failIfMajorPerformanceCaveat:true});
    if(!gl)return fail();
    scene=await createShrineRenderer(canvas,life.signal,gl);
    if(life.signal.aborted)return;
    state('ready');sync();
  }catch{if(!life.signal.aborted)fail();}
})();
