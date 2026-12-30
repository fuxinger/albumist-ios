// The film's line on the invented island (A244): the app hands every page that has a file of this name the roads and how far the line has come
// at each moment (OwnWorldThread), and leaves its own light line out. The real landscape draws a silk thread; here it is a plain red line, in
// the same picture as the ground and hidden behind it.
const vs=`#version 300 es
precision highp float; in vec4 o; uniform vec3 p,r,u,f; uniform vec3 s; out float w;
void main(){ w=o.w; vec3 d=o.xyz+vec3(0.,0.,6.)-p; d.z-=dot(d.xy,d.xy)/(2.*6371000.); float t=dot(d,f); gl_Position=vec4(dot(d,r)*s.x,dot(d,u)*s.y,t*.99-1.-t*.002,t); gl_PointSize=s.z; }`;
const fs=`#version 300 es
precision highp float; in float w; uniform float a; out vec4 c;
void main(){ if(w>a) discard; c=vec4(.78,.10,.12,1.); }`;
export function fadenBau(gl,q){
  const P=gl.createProgram();
  for(const [a,t] of [[gl.VERTEX_SHADER,vs],[gl.FRAGMENT_SHADER,fs]]){ const h=gl.createShader(a); gl.shaderSource(h,t); gl.compileShader(h); gl.attachShader(P,h); }
  gl.linkProgram(P); if(!gl.getProgramParameter(P,gl.LINK_STATUS)) throw new Error('Faden: '+gl.getProgramInfoLog(P));
  const teile=[],alle=[]; for(const w of q.wege){ teile.push([alle.length/4,w.length]); w.forEach((o,i)=>alle.push(...o,i/(w.length-1))); }
  const feld=gl.createVertexArray(); gl.bindVertexArray(feld); gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER,new Float32Array(alle),gl.STATIC_DRAW);
  const o=gl.getAttribLocation(P,'o'); gl.enableVertexAttribArray(o); gl.vertexAttribPointer(o,4,gl.FLOAT,false,0,0); gl.bindVertexArray(null);
  return {...q,P,teile,feld,U:Object.fromEntries(['p','r','u','f','s','a'].map(n=>[n,gl.getUniformLocation(P,n)]))};
}
export function fadenMalen(gl,F,k,s,dick,t){
  const x=Math.max(0,Math.min(F.werte.length-1,Math.round((t-F.ab)*F.takt))),W=F.werte[x],U=F.U;
  gl.useProgram(F.P); gl.bindVertexArray(F.feld); gl.uniform3fv(U.p,k.p); gl.uniform3fv(U.r,k.r); gl.uniform3fv(U.u,k.u); gl.uniform3fv(U.f,k.f); gl.uniform3f(U.s,...s,dick);
  F.teile.forEach(([ab,n],j)=>{ if(W[2*j]>0&&W[2*j+1]>0){ gl.uniform1f(U.a,W[2*j]); gl.drawArrays(gl.LINE_STRIP,ab,n); gl.drawArrays(gl.POINTS,ab,n); } });
}
