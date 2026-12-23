const C="p26-v13",IMG="p26-img";
const CDN=["https://cdn.tailwindcss.com/3.4.17","https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/dist/umd/supabase.js"];
const put=(n,r,x)=>{if(x.ok||x.type==="opaque"){const k=x.clone();caches.open(n).then(c=>c.put(r,k)).catch(()=>{})}return x};
self.addEventListener("install",e=>{self.skipWaiting();e.waitUntil(caches.open(C).then(async c=>{
 await c.addAll(["./","./index.html","./app.js","./admin.js","./manifest.webmanifest","./icon.svg","./icon-192.png"]);
 await Promise.allSettled(CDN.map(u=>fetch(u,{mode:"no-cors"}).then(x=>c.put(u,x))))}))});
self.addEventListener("activate",e=>e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==C&&x!==IMG).map(x=>caches.delete(x)))).then(()=>clients.claim())));
const trim=()=>caches.open(IMG).then(async c=>{const k=await c.keys();await Promise.all(k.slice(0,Math.max(0,k.length-150)).map(r=>c.delete(r)))});
self.addEventListener("fetch",e=>{const r=e.request,u=new URL(r.url);if(r.method!=="GET")return;
 if(r.mode==="navigate"){const net=fetch(r).then(x=>put(C,"./index.html","./app.js","./admin.js",x)),old=()=>caches.match("./index.html");
  e.respondWith(Promise.race([net,new Promise((_,j)=>setTimeout(j,3500))]).catch(()=>old().then(x=>x||net)));return}
 if(u.hostname==="images.unsplash.com"||u.hostname.endsWith(".supabase.co")&&u.pathname.startsWith("/storage/v1/object/public/")){
  e.respondWith(caches.match(r).then(h=>h||fetch(r.url,{mode:"cors",credentials:"omit"}).then(x=>{put(IMG,r,x);trim();return x})));return}
 if(/^(cdn\.tailwindcss\.com|cdn\.jsdelivr\.net|fonts\.googleapis\.com|fonts\.gstatic\.com)$/.test(u.hostname)){
  e.respondWith(caches.match(r).then(h=>h||fetch(r).then(x=>put(C,r,x))));return}
 if(u.origin===location.origin)e.respondWith(fetch(r).then(x=>put(C,r,x)).catch(()=>caches.match(r).then(h=>h||Response.error())))});
self.addEventListener("notificationclick",e=>{e.notification.close();e.waitUntil(clients.matchAll({type:"window"}).then(w=>w[0]?w[0].focus().then(c=>c.navigate("./#jadwal")):clients.openWindow("./#jadwal")))});
