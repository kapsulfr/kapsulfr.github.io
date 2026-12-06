const C="kapsul-v69",F=["./","./index.html","./app.js","./data.js","./programme.js","./manifest.webmanifest","./icon-192.png","./icon-512.png","./qr.js","./tm.js","./pap.js","./lecons.js","./apple-touch-icon.png","./config.js","./cours.js","./niveaux.js","./manrope-400.woff2","./manrope-500.woff2","./manrope-600.woff2","./manrope-700.woff2","./manrope-800.woff2","./unbounded-800.woff2","./favicon.svg","./favicon-32.png","./favicon-48.png"];
self.addEventListener("install",e=>{e.waitUntil(caches.open(C).then(c=>c.addAll(F)).then(()=>self.skipWaiting()))});
self.addEventListener("activate",e=>{e.waitUntil(caches.keys().then(ks=>Promise.all(ks.filter(k=>k!==C&&k!=="kapsul-data").map(k=>caches.delete(k)))).then(()=>self.clients.claim()))});
self.addEventListener("fetch",e=>{const r=e.request;if(r.method!=="GET")return;const u=new URL(r.url);if(u.origin!==location.origin&&!/fonts\.(googleapis|gstatic)\.com$/.test(u.hostname))return;
  e.respondWith(fetch(r).then(res=>{if(res.ok){const cp=res.clone();caches.open(C).then(c=>c.put(r,cp))}return res}).catch(()=>caches.match(r).then(m=>m||(r.mode==="navigate"?caches.match("./index.html"):undefined))))});

/* rappel de révision même appli fermée (Android, appli installée) */
const rget=k=>caches.open("kapsul-data").then(c=>c.match(k)).then(r=>r?r.json():null).catch(()=>null);
const rput=(k,v)=>caches.open("kapsul-data").then(c=>c.put(k,new Response(JSON.stringify(v))));
self.addEventListener("periodicsync",e=>{if(e.tag!=="kapsul-rappel")return;e.waitUntil((async()=>{const R=await rget("/__rem");if(!R||!R.n)return;const d=new Date(),wd=(d.getDay()+6)%7+1,day=d.toISOString().slice(0,10),hm=String(d.getHours()).padStart(2,"0")+":"+String(d.getMinutes()).padStart(2,"0");
  if(!R.d||!R.d.includes(wd)||hm<R.t)return;const last=await rget("/__remlast");if(last===day)return;if(R.seen===day)return;await rput("/__remlast",day);
  await self.registration.showNotification("Kapsul",{body:R.due?"C'est l'heure de réviser : "+R.due+" chapitre"+(R.due>1?"s":"")+" à revoir.":"C'est l'heure de réviser ! Une petite séance ?",icon:"icon-192.png",badge:"favicon-48.png",tag:"rappel",data:{url:R.due?"./#a-revoir":"./"}})})())});
self.addEventListener("notificationclick",e=>{e.notification.close();const u=(e.notification.data&&e.notification.data.url)||"./";e.waitUntil(self.clients.matchAll({type:"window",includeUncontrolled:true}).then(L=>{for(const c of L){if("focus" in c){c.navigate&&c.navigate(u);return c.focus()}}return self.clients.openWindow(u)}))});
