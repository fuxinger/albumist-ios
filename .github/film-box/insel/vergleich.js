// node vergleich.js <folder of the page> <folder with frage.json>: has the page answer it in a browser (OwnWorldPageComparisonTests).
const {chromium}=require('playwright'),http=require('http'),fs=require('fs'),path=require('path');
const [,,seite,ordner]=process.argv,arten={'.html':'text/html','.js':'text/javascript','.json':'application/json','.webp':'image/webp','.png':'image/png'};
(async()=>{
  const s=http.createServer((q,r)=>{ const p=path.join(seite,path.normalize(decodeURIComponent(q.url.split('?')[0])));
    fs.readFile(p,(e,d)=>{ r.writeHead(e?404:200,{'content-type':arten[path.extname(p)]||'application/octet-stream'}); r.end(d); }); }).listen(0,'127.0.0.1');
  const b=await chromium.launch({args:['--use-angle=swiftshader','--enable-unsafe-swiftshader','--ignore-gpu-blocklist']});
  const g=await b.newPage({viewport:{width:402,height:874},deviceScaleFactor:1}); g.on('pageerror',e=>console.log('PAGE_ERROR',String(e).slice(0,500)));
  await g.addInitScript(()=>{ window.gesagt=[]; window.webkit={messageHandlers:{welt:{postMessage:m=>window.gesagt.push(m)}}}; });
  await g.goto(`http://127.0.0.1:${s.address().port}/index.html#film`);
  await g.waitForFunction(()=>window.gesagt.some(m=>m.art==='bereit'||m.art==='fehler'),null,{timeout:90000});
  const frage=JSON.parse(fs.readFileSync(path.join(ordner,'frage.json'))); await g.evaluate(()=>welt.guete?.({skala:.5,stufe:4,fest:true}));
  const antwort=await g.evaluate(async f=>{
    const a={hoehen:welt.orte(f.places).map(p=>p[2]),looks:{}},P=welt.orte(f.probes);
    for(const blick of ['heute','weit']){ const k=await welt.fahrt(JSON.parse(f.ways[blick])); a.looks[blick]={kamera:k.kamera,stellen:f.times.map(t=>P.map(p=>welt.stelle(t,...p)))}; }
    return a; },frage);
  fs.writeFileSync(path.join(ordner,'antwort.json'),JSON.stringify(antwort));
  console.log('said',JSON.stringify(await g.evaluate(()=>window.gesagt.map(m=>m.art+(m.art==='bereit'?' '+m.gut:'')+(m.text||'')))),'heights to',Math.max(...antwort.hoehen).toFixed(1));
  await b.close(); s.close();
})().catch(e=>{ console.error(String(e).slice(0,800)); process.exit(1); });
