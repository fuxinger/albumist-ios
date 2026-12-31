// An invented island for the Mac proof of the own world (A244): the interface (window.welt) and the camera (kamera.js, word for word) of the
// real landscape's page, but no map of anybody: every height is a formula. Its peak is steep, so a line or a marker that takes a wrong
// height lies far beside its place. The real landscape never lies in this repository.
import {ortLokal,filmZeilen,filmZwischen,filmBlick,filmStelle} from './kamera.js';
import {fadenBau,fadenMalen} from './faden.js';
import {stand,beiFoto,fotoMalen,verdeckt} from './foto.js';

const ort={lon0:-153,sued:1,x:0,y:0};
{ const m=ortLokal(ort,-16.5145,-151.7405); ort.x=m[0]; ort.y=m[1]; }
const melden=m=>window.webkit?.messageHandlers?.welt?.postMessage(m);
const ausfall=text=>melden({art:'fehler',text:String(text).slice(0,200)});
addEventListener('error',e=>ausfall(e.message)); addEventListener('unhandledrejection',e=>ausfall(e.reason));

// The formula: a broad island, a ridge, and a tower of 700 metres with sides of more than 60 degrees.
const berge=[[-16.501614,-151.733274,700,260],[-16.5085,-151.7400,420,520],[-16.5230,-151.7385,260,700],[-16.4950,-151.7480,330,450]]
  .map(([la,lo,h,w])=>[...ortLokal(ort,la,lo),h,w]);
function hoehe(x,y){
  let h=60*Math.exp(-((x/3200)**2+(y/4200)**2))-12;
  for(const [a,b,g,w] of berge){ const d=Math.hypot(x-a,y-b)/w; h+=g/(1+d*d*d*d); }
  return Math.max(0,h);
}

const canvas=document.querySelector('canvas'),gl=canvas.getContext('webgl2',{antialias:false,alpha:false});
if(!gl) ausfall('kein WebGL 2');
canvas.addEventListener('webglcontextlost',()=>ausfall('Grafik verloren'));
const N=360,WEITE=9000;
const vs=`#version 300 es
precision highp float; in vec3 o; uniform vec3 p,r,u,f; uniform vec2 s; out vec3 w;
void main(){ w=o; vec3 d=o-p; d.z-=dot(d.xy,d.xy)/(2.*6371000.); float t=dot(d,f); gl_Position=vec4(dot(d,r)*s.x,dot(d,u)*s.y,t*.99-1.,t); }`;
const fs=`#version 300 es
precision highp float; in vec3 w; out vec4 c;
void main(){ vec3 n=normalize(cross(dFdx(w),dFdy(w))); float l=.55+.45*abs(dot(n,normalize(vec3(-.5,.4,.75))));
  vec3 a=w.z<.5?vec3(.16,.30,.36):mix(vec3(.30,.36,.24),vec3(.44,.42,.38),clamp(w.z/500.,0.,1.));
  a*=.92+.08*step(.5,fract(w.x/250.))*step(.5,fract(w.y/250.)); c=vec4(a*l,1.); }`;
function programm(){
  const q=gl.createProgram();
  for(const [a,t] of [[gl.VERTEX_SHADER,vs],[gl.FRAGMENT_SHADER,fs]]){ const h=gl.createShader(a); gl.shaderSource(h,t); gl.compileShader(h); gl.attachShader(q,h); }
  gl.linkProgram(q); if(!gl.getProgramParameter(q,gl.LINK_STATUS)) throw new Error('Programm: '+gl.getProgramInfoLog(q));
  return q;
}
const P=programm(),L=n=>gl.getUniformLocation(P,n),U={p:L('p'),r:L('r'),u:L('u'),f:L('f'),s:L('s')};
const ecken=new Float32Array((N+1)*(N+1)*3),dreiecke=new Uint32Array(N*N*6);
for(let j=0,i=0;j<=N;j++) for(let k=0;k<=N;k++){ const x=(k/N*2-1)*WEITE,y=(j/N*2-1)*WEITE; ecken[i++]=x; ecken[i++]=y; ecken[i++]=hoehe(x,y); }
for(let j=0,i=0;j<N;j++) for(let k=0;k<N;k++){ const a=j*(N+1)+k; for(const v of [a,a+1,a+N+1,a+1,a+N+2,a+N+1]) dreiecke[i++]=v; }
gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER,ecken,gl.STATIC_DRAW);
gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,gl.createBuffer()); gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,dreiecke,gl.STATIC_DRAW);
gl.useProgram(P); { const o=gl.getAttribLocation(P,'o'); gl.enableVertexAttribArray(o); gl.vertexAttribPointer(o,3,gl.FLOAT,false,0,0); } gl.enable(gl.DEPTH_TEST);

let kreuze=[],F=null,zeiten=[],letzte=0,Faden=null,Fotos=[];
function bild(k,t=0){
  const dichte=devicePixelRatio||1,W=Math.round(innerWidth*dichte),H=Math.round(innerHeight*dichte);
  if(canvas.width!==W||canvas.height!==H){ canvas.width=W; canvas.height=H; }
  gl.viewport(0,0,W,H); gl.disable(gl.SCISSOR_TEST); gl.clearColor(.10,.13,.17,1); gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);
  gl.uniform3fv(U.p,k.p); gl.uniform3fv(U.r,k.r); gl.uniform3fv(U.u,k.u); gl.uniform3fv(U.f,k.f); gl.uniform2f(U.s,H/W/k.tan,1/k.tan);
  gl.drawElements(gl.TRIANGLES,dreiecke.length,gl.UNSIGNED_INT,0);
  const f=beiFoto(Fotos,t),jetzt=f?stand(f,t):null;
  if(Faden&&!(jetzt?.u>.5)){ fadenMalen(gl,Faden,k,[H/W/k.tan,1/k.tan],3*dichte,t); gl.useProgram(P); gl.bindVertexArray(null); }
  if(f){ const q=f.sichtbar?filmStelle(k,...f.an,innerWidth,F.hoehe):null; fotoMalen(gl,jetzt,q&&[q[0]*dichte,H-q[1]*dichte],dichte); gl.useProgram(P); }
  // The crosses of the proof: 13 points, in the same picture as the ground.
  if(!kreuze.length) return;
  gl.enable(gl.SCISSOR_TEST); gl.clearColor(1,0,1,1);
  const fleck=(x,y,b,h)=>{ const l=Math.round((x-b/2)*dichte),o=Math.round((y-h/2)*dichte); gl.scissor(l,H-o-Math.round(h*dichte),Math.round(b*dichte),Math.round(h*dichte)); gl.clear(gl.COLOR_BUFFER_BIT); };
  for(const q of kreuze){ const s=filmStelle(k,...q,innerWidth,F.hoehe); if(s){ fleck(s[0],s[1],13,3); fleck(s[0],s[1],3,13); } }
}
const kameraBei=t=>filmBlick(filmZwischen(F.z,F.ab,F.takt,t),F.unten,F.hoehe);
function takt(n){
  requestAnimationFrame(takt); if(!F) return;
  const jetzt=performance.timeOrigin+n+F.vorlauf,t=Math.max(F.ab,Math.min(F.ende,F.steht??F.t0+(jetzt-F.uhr)/1000*F.tempo));
  bild(kameraBei(t),t); F.t=t; F.bilder++;
  if(letzte) zeiten.push(n-letzte); letzte=n; if(zeiten.length>120) zeiten.shift();
  if(n-F.gemeldet>=1000){ const q=[...zeiten].sort((a,b)=>a-b);
    melden({art:'takt',t,uhr:performance.timeOrigin+n,vorlauf:F.vorlauf,bilder:F.bilder*1000/(n-F.gemeldet),ms:q[q.length>>1]||0,ms95:q[Math.floor(q.length*.95)]||0,stufe:0,skala:1,speicher:8});
    F.gemeldet=n; F.bilder=0; }
}

const zuOrt=q=>{ const [x,y]=ortLokal(ort,q[0],q[1]); return [x,y,q[2]??hoehe(x,y)]; };
window.welt={
  // „weit“ looks from nearer with a wider lens, as the real page does; the invented one takes the same share everywhere.
  fahrt:async q=>{
    const kamera=q.werte.map(w=>q.blick==='weit'?[w[0],w[1],w[2],w[3]*.7,w[4],w[5],46]:[...w.slice(0,6),30]);
    F={z:filmZeilen(ort,kamera),ab:q.ab||0,takt:q.takt||60,unten:q.unten||0,hoehe:q.hoehe||innerHeight,vorlauf:q.vorlauf||0,steht:q.ab||0,t0:0,uhr:0,tempo:1,t:q.ab||0,bilder:0,gemeldet:performance.now()};
    F.ende=F.ab+(F.z.length-1)/F.takt; bild(kameraBei(F.ab),F.ab); melden({art:'fahrt'}); return {art:'fahrt',halte:[],licht:[],kamera};
  },
  spiele:q=>{ F.t0=q.t; F.uhr=q.uhr??performance.timeOrigin+performance.now(); F.tempo=q.tempo??1; if(q.vorlauf!==undefined) F.vorlauf=q.vorlauf; F.steht=null; },
  halt:t=>{ F.steht=t; },
  orte:l=>l.map(zuOrt),
  stelle:(t,x,y,z)=>filmStelle(kameraBei(t),x,y,z,innerWidth,F.hoehe),
  // The film's line in the page's own picture, as the real page draws its thread; answers with the number of roads.
  linie:q=>{ Faden=q&&fadenBau(gl,{...q,wege:q.wege.map(w=>w.map(zuOrt))}); return Faden&&q.wege.length; },
  // The photos the film ends in, once after the flight; answers with how many it took.
  fotos:async l=>{ Fotos=(l||[]).filter(f=>f.ort?.length===3&&f.weg>f.da).map(f=>({...f,an:zuOrt(f.ort)})); for(const f of Fotos) f.sichtbar=!verdeckt(kameraBei(f.da),f.an,hoehe); return Fotos.length; },
  // Where such a stop's place lies in the picture at `da`, in shares from the upper left, and whether it is to be seen.
  fotoOrt:h=>{ const f=Fotos.find(f=>f.halt===h),s=f&&filmStelle(kameraBei(f.da),...f.an,innerWidth,F.hoehe); if(!s) return null; const x=s[0]/innerWidth,y=s[1]/F.hoehe; return [x,y,f.sichtbar&&x>0&&x<1&&y>0&&y<1]; },
  probe:l=>{ kreuze=(l||[]).map(zuOrt); },
  stand:()=>({ort,quellen:'Erfundene Insel',film:F&&{t:F.t,steht:F.steht!==null}}),
};
bild(filmBlick([0,0,0,Math.log(20000),.9,0,Math.tan(Math.PI/12)],0,innerHeight));
const punkt=new Uint8Array(4); gl.readPixels(canvas.width>>1,canvas.height>>1,1,1,gl.RGBA,gl.UNSIGNED_BYTE,punkt);
melden({art:'bereit',gut:punkt[3]===255&&punkt[0]+punkt[1]+punkt[2]>30,pruefung:'',ms:0,stufe:0,skala:1,seite:'insel'});
requestAnimationFrame(takt);
