import Foundation

/// The composite overlay page JoyBar serves to OBS. Self-contained: it polls
/// `/config.json` for the bearer token, cable host, which overlays are enabled,
/// and each overlay's position, connects to the gateway directly, and renders.
/// Point OBS at `/` once. Loading `/?preview=1` runs sample events instead of
/// connecting — used for the in-app preview so it never competes with OBS for
/// the bot's single gateway socket.
enum OverlayAssets {
    static let compositeHTML = #"""
<!doctype html>
<html lang="en"><head><meta charset="utf-8" /><title>JoyBar Overlays</title>
<style>
  :root {
    --panel: rgba(20,16,30,0.70); --stroke: rgba(150,128,255,0.30); --ink: #f3f1fb; --muted:#a49fbb;
    --purple:#7c5cff; --blue:#38a1ff; --green:#34d17f; --gold:#ffcf4d; --pink:#ff5c8a;
    --grad: linear-gradient(135deg,#7c5cff,#38a1ff);
    --ui: system-ui,-apple-system,"SF Pro Rounded","Segoe UI",Roboto,sans-serif;
    --mono: ui-monospace,"SF Mono",Menlo,monospace;
  }
  html,body{margin:0;height:100%;background:transparent;font-family:var(--ui);color:var(--ink);overflow:hidden}
  .hidden{display:none!important}
  .chip{position:absolute;display:inline-flex;align-items:center;gap:8px;padding:9px 14px;border-radius:12px;
    background:var(--panel);border:1px solid var(--stroke);backdrop-filter:blur(14px);font-size:14px;font-weight:600;
    box-shadow:0 8px 24px rgba(0,0,0,.35)}
  #subathon{flex-direction:column;align-items:flex-end;gap:3px}
  .dot{width:8px;height:8px;border-radius:50%;background:var(--green);box-shadow:0 0 0 0 rgba(52,209,127,.6);animation:pulse 2s infinite}
  @keyframes pulse{0%{box-shadow:0 0 0 0 rgba(52,209,127,.55)}70%{box-shadow:0 0 0 8px rgba(52,209,127,0)}100%{box-shadow:0 0 0 0 rgba(52,209,127,0)}}
  .live{color:var(--green);letter-spacing:.06em} .vc{color:var(--muted);font-weight:500} .vc b{color:var(--ink);font-family:var(--mono);font-variant-numeric:tabular-nums}
  #subathon .k{font-size:10px;letter-spacing:.14em;text-transform:uppercase;color:var(--pink);font-weight:700}
  #subathon .t{font-family:var(--mono);font-size:22px;font-weight:700;font-variant-numeric:tabular-nums}
  #alert{position:absolute;left:50%;transform:translateX(-50%) translateY(-16px) scale(.94);min-width:340px;max-width:70vw;
    padding:16px 22px;border-radius:18px;display:flex;flex-direction:column;align-items:center;gap:12px;background:var(--panel);border:1px solid var(--stroke);
    backdrop-filter:blur(16px);box-shadow:0 22px 55px -12px rgba(0,0,0,.6);opacity:0;transition:opacity .35s ease,transform .45s cubic-bezier(.2,1.3,.4,1)}
  .arow{display:flex;align-items:center;gap:15px}
  #amedia{max-height:170px;max-width:100%;border-radius:12px;object-fit:contain}
  #image{position:absolute;max-width:34%;max-height:40%;object-fit:contain;pointer-events:none}
  #alert.show{opacity:1;transform:translateX(-50%) translateY(0) scale(1)}
  #alert .ico{width:50px;height:50px;border-radius:13px;display:grid;place-items:center;font-size:26px;background:rgba(255,255,255,.06);flex:none}
  #alert .glow{position:absolute;inset:-1px;border-radius:18px;padding:1px;background:var(--grad);
    -webkit-mask:linear-gradient(#000 0 0) content-box,linear-gradient(#000 0 0);-webkit-mask-composite:xor;mask-composite:exclude;opacity:.7}
  #alert .t{font-size:12px;letter-spacing:.13em;text-transform:uppercase;font-weight:700} #alert .d{font-size:19px;font-weight:600;margin-top:2px}
  #chat{position:absolute;width:320px;display:flex;flex-direction:column;gap:7px;
    -webkit-mask-image:linear-gradient(180deg,transparent 0,#000 28px);mask-image:linear-gradient(180deg,transparent 0,#000 28px)}
  .msg{padding:9px 13px;border-radius:12px;background:var(--panel);border:1px solid rgba(150,128,255,.18);backdrop-filter:blur(12px);
    font-size:15px;line-height:1.35;animation:msgin .4s cubic-bezier(.2,1,.4,1) both}
  @keyframes msgin{from{opacity:0;transform:translateX(-16px)}to{opacity:1;transform:none}}
  .msg .u{font-weight:700;margin-right:6px} .msg .m{color:#eae7f6}
  #goal{position:absolute;padding:14px 18px;border-radius:15px;background:var(--panel);
    border:1px solid var(--stroke);backdrop-filter:blur(16px);box-shadow:0 14px 36px rgba(0,0,0,.4)}
  #goal .top{display:flex;justify-content:space-between;align-items:baseline;margin-bottom:10px}
  #goal .name{font-weight:700;font-size:15px} #goal .name span{color:var(--gold)}
  #goal .amt{font-family:var(--mono);font-size:14px;color:var(--muted);font-variant-numeric:tabular-nums} #goal .amt b{color:var(--ink)}
  .track{height:13px;border-radius:8px;background:rgba(255,255,255,.08);overflow:hidden}
  .fill{height:100%;width:0%;border-radius:8px;background:linear-gradient(90deg,var(--purple),var(--blue));box-shadow:0 0 18px rgba(124,92,255,.6);transition:width .7s cubic-bezier(.2,.8,.2,1)}
  .fill.met{background:linear-gradient(90deg,#2ecf7a,#35d07f)}
  @media (prefers-reduced-motion: reduce){.dot{animation:none}#alert,.fill,.msg{transition:none;animation:none}}
</style></head>
<body>
  <div class="chip" id="viewers"><span class="dot"></span><span class="live">LIVE</span><span class="vc">·&nbsp;<b id="vc">0</b> watching</span></div>
  <div class="chip" id="subathon"><span class="k">Subathon ends in</span><span class="t" id="timer">0:00</span></div>
  <img id="image" class="hidden" alt="" />
  <div id="alert"><div class="glow"></div><img id="amedia" class="hidden" alt="" /><div class="arow"><div class="ico" id="aico">💸</div><div><div class="t" id="atitle">NEW TIP</div><div class="d" id="adetail"></div></div></div></div>
  <div id="chat"></div>
  <div id="goal"><div class="top"><div class="name">🎯 <span id="gtitle">Tip goal</span></div><div class="amt"><b id="gcur">0</b> / <span id="gtgt">—</span></div></div><div class="track"><div class="fill" id="gfill"></div></div></div>

<script>
class Joystick {
  constructor(host, token){ this.host=host; this.token=token; this.id=JSON.stringify({channel:"GatewayChannel"}); this.h={}; this.backoff=1000; }
  on(t,f){(this.h[t]||=[]).push(f);return this} emit(t,p){(this.h[t]||[]).forEach(f=>f(p))}
  connect(){ this.stopped=false; const ws=new WebSocket(`wss://${this.host}/cable?token=${encodeURIComponent(this.token)}`,"actioncable-v1-json"); this.ws=ws;
    ws.onmessage=e=>this._f(e.data); ws.onclose=()=>{ if(!this.stopped) setTimeout(()=>this.connect(), this.backoff=Math.min(this.backoff*2,30000)); }; ws.onerror=()=>ws.close(); }
  disconnect(){ this.stopped=true; this.ws&&this.ws.close(); }
  send(o){ this.ws&&this.ws.readyState===1&&this.ws.send(JSON.stringify(o)); }
  _f(d){ let f; try{f=JSON.parse(d)}catch{return} if(f.type==="welcome"){this.send({command:"subscribe",identifier:this.id});return} if(f.type==="confirm_subscription"){this.backoff=1000;return} if(f.type)return; if(f.message)this._m(f.message); }
  _m(e){ if(e.event==="ChatMessage")return this.emit("chat",{user:e.author&&e.author.username||"?",text:e.text});
    if(e.event==="StreamEvent")return this._s(e); }
  _s(e){ let m={}; try{m=typeof e.metadata==="string"?JSON.parse(e.metadata):(e.metadata||{})}catch{} const who=m.who||e.text||"";
    switch(e.type){
      case "Tipped": return this.emit("tip",{user:who,amount:+m.how_much||0,note:m.tip_menu_item||null});
      case "Followed": return this.emit("follow",{user:who});
      case "Subscribed": case "Resubscribed": case "GiftedSubscriptions": return this.emit("sub",{user:who});
      case "ViewerCountUpdated": return this.emit("viewers",{count:+m.number_of_viewers||0});
      case "TipGoalIncreased": return this.emit("tipGoal",{current:+m.current||0,met:false});
      case "TipGoalMet": return this.emit("tipGoal",{current:+m.amount||0,target:+m.amount||0,title:m.title,met:true});
      case "SubathonStarted": case "SubathonExtended": return this.emit("subathon",{expiresAt:m.expires_at?new Date(m.expires_at):null});
      case "SubathonEnded": return this.emit("subathon",{expiresAt:null});
    } }
}
const $=(id)=>document.getElementById(id), esc=(s)=>String(s).replace(/[&<>]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;"}[c]));
function color(u){let h=0;for(const c of u)h=(h*31+c.charCodeAt(0))%360;return `hsl(${h} 70% 74%)`}
let aTimer=null, MEDIA={}, MEDIAVER=0;
function alert(kind,ico,title,detail){
  const am=$("amedia");
  if(kind && MEDIA[kind]){ am.src=`/media/${kind}?t=${Date.now()}`; am.classList.remove("hidden"); } else am.classList.add("hidden");
  $("aico").textContent=ico; $("atitle").textContent=title; $("adetail").innerHTML=detail;
  const a=$("alert"); a.classList.remove("show"); void a.offsetWidth; a.classList.add("show"); clearTimeout(aTimer); aTimer=setTimeout(()=>a.classList.remove("show"),4500); }
function chat(u,t){ const c=$("chat"); const el=document.createElement("div"); el.className="msg";
  el.innerHTML=`<span class="u" style="color:${color(u)}">${esc(u)}</span><span class="m">${esc(t)}</span>`; c.appendChild(el); while(c.children.length>10)c.removeChild(c.firstChild); }
let gcur=0,gtgt=null;
function goal(){ $("gcur").textContent=gcur; $("gtgt").textContent=gtgt??"—"; $("gfill").style.width=gtgt?Math.min(100,gcur/gtgt*100)+"%":"0%"; }
let subEnds=null;
setInterval(()=>{ if(!subEnds){return} let s=Math.max(0,Math.round((subEnds-Date.now())/1000)); const h=Math.floor(s/3600),m=Math.floor((s%3600)/60),ss=s%60;
  $("timer").textContent=h>0?`${h}:${String(m).padStart(2,"0")}:${String(ss).padStart(2,"0")}`:`${m}:${String(ss).padStart(2,"0")}`; },1000);
function wire(js){
  js.on("tip",e=>{alert("tip","💸","NEW TIP",`<b>${esc(e.user)}</b> tipped <b>${e.amount}</b>${e.note?" — "+esc(e.note):""}`)});
  js.on("follow",e=>alert("follow","➕","NEW FOLLOWER",`<b>${esc(e.user)}</b> followed`));
  js.on("sub",e=>alert("sub","⭐","NEW SUBSCRIBER",`<b>${esc(e.user)}</b> subscribed`));
  js.on("chat",e=>chat(e.user,e.text));
  js.on("viewers",e=>$("vc").textContent=e.count);
  js.on("tipGoal",e=>{gcur=e.current; if(e.target)gtgt=e.target; if(e.title)$("gtitle").textContent="Tip goal — "+e.title; $("gfill").classList.toggle("met",!!e.met); goal();});
  js.on("subathon",e=>{subEnds=e.expiresAt?e.expiresAt.getTime():null; if(!subEnds)$("timer").textContent="0:00";});
}

// Positioning: 9-anchor presets applied via inline styles per overlay.
const IDS={alerts:"alert",goal:"goal",subathon:"subathon",chat:"chat",viewers:"viewers",image:"image"};
const MODES={alerts:"centerV",goal:"wide",subathon:"anchor",chat:"anchor",viewers:"anchor",image:"anchor"};
function applyPos(el,pos,mode){
  const p=(pos||"top-center").split("-"),v=p[0],h=p[1]||"center",M="20px";
  if(mode==="wide"){ el.style.left=M; el.style.right=M; el.style.top=v==="bottom"?"auto":M; el.style.bottom=v==="bottom"?M:"auto"; return; }
  if(mode==="centerV"){ el.style.top=v==="bottom"?"auto":"24px"; el.style.bottom=v==="bottom"?"24px":"auto"; return; }
  el.style.top=el.style.bottom=el.style.left=el.style.right="auto"; let tx="0",ty="0";
  if(v==="top")el.style.top=M; else if(v==="bottom")el.style.bottom=M; else {el.style.top="50%";ty="-50%";}
  if(h==="left")el.style.left=M; else if(h==="right")el.style.right=M; else {el.style.left="50%";tx="-50%";}
  el.style.transform=`translate(${tx},${ty})`;
}

const PREVIEW=new URLSearchParams(location.search).has("preview");
let js=null, curToken=null, lastTest=0;
function handleTest(t){
  if(!t || t.id===lastTest) return; lastTest=t.id;
  switch(t.kind){
    case "tip": alert("tip","💸","NEW TIP",`<b>${esc(t.user)}</b> tipped <b>${t.amount}</b>`); if(gtgt){gcur=Math.min(gtgt,gcur+(+t.amount||0));goal();} break;
    case "follow": alert("follow","➕","NEW FOLLOWER",`<b>${esc(t.user)}</b> followed`); break;
    case "sub": alert("sub","⭐","NEW SUBSCRIBER",`<b>${esc(t.user)}</b> subscribed`); break;
    case "chat": chat(t.user, t.text||"test message"); break;
  }
}
async function sync(){
  let cfg; try{ cfg=await (await fetch("/config.json",{cache:"no-store"})).json(); }catch{ return; }
  MEDIA=cfg.media||{}; MEDIAVER=cfg.mediaVer||0;
  const pos=cfg.positions||{};
  for(const k in IDS){ const el=$(IDS[k]); applyPos(el,pos[k],MODES[k]); if(k!=="image") el.classList.toggle("hidden",!cfg.overlays[k]); }
  // The image overlay shows only when enabled AND a file is set.
  const showImg = cfg.overlays.image && MEDIA.image;
  $("image").classList.toggle("hidden",!showImg);
  if(showImg) $("image").src="/media/image?v="+MEDIAVER;
  handleTest(cfg.test);
  if(!PREVIEW && cfg.token && cfg.token!==curToken){ curToken=cfg.token; if(js)js.disconnect(); js=new Joystick(cfg.host,cfg.token); wire(js); js.connect(); }
}
setInterval(sync,700); sync();

if(PREVIEW){
  const names=["CamelCase","nightowl","auroraML","bigtipper"], lines=["gm everyone","let's gooo 🔥","!discord","love the overlays"];
  gtgt=1000; $("gtitle").textContent="Tip goal — new lights"; goal(); subEnds=Date.now()+6120000; $("vc").textContent="128";
  let i=0; setInterval(()=>{ const u=names[i%4], r=Math.random();
    if(r<0.5) chat(u,lines[i%4]);
    else if(r<0.75){ alert("tip","💸","NEW TIP",`<b>${u}</b> tipped <b>50</b>`); gcur=Math.min(gtgt,gcur+50); goal(); }
    else if(r<0.9) alert("follow","➕","NEW FOLLOWER",`<b>${u}</b> followed`);
    else alert("sub","⭐","NEW SUBSCRIBER",`<b>${u}</b> subscribed`);
    i++; },2400);
}
</script></body></html>
"""#
}
