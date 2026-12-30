// How the film ends softly in a photo on the invented island (A272): the app hands every page that has a file of this name the photos' places and
// times (OwnWorldPhotos). As on the real landscape's page a light marks the place, the ground gets a little brighter, the red line rests while
// the photo stands, and the photo itself is the app's. The real page also goes out of focus; here it does not. Times in seconds, as the app's
// FilmSoftLanding has them: the light goes on before `da` and again before `weg`, the photo grows .45 s after `da`.
const weich=(t,a,b)=>{ const x=Math.max(0,Math.min(1,(t-a)/(b-a))); return x*x*(3-2*x); };
export function stand(f,t){
  const s=t-f.da,e=t-f.weg,u=weich(s,.1,1.3)*(1-weich(e,-.6,0));
  return {u,licht:Math.max(weich(s,-1.1,-.4)*(1-weich(s,.75,1.15)),weich(e,-.52,-.16)*(1-weich(e,.15,.85)))};
}
export const beiFoto=(fotos,t)=>fotos.find(f=>t>f.da-1.1&&t<f.weg+.85);
const vs=`#version 300 es
void main(){ gl_Position=vec4(gl_VertexID==1?3.:-1.,gl_VertexID==2?3.:-1.,0.,1.); }`;
const fs=`#version 300 es
precision highp float; uniform vec3 l; uniform float u,d; out vec4 c;
void main(){ float r=length(gl_FragCoord.xy-l.xy)/d,g=l.z*min(1.,exp(-r*r/60.)+.45*exp(-r*r/900.)),h=.10*u; c=vec4(mix(vec3(1.),vec3(1.,.97,.88),g)*(g+h*(1.-g)),g+h*(1.-g)); }`;
let P=null,U=null;
// `ort`: the place in the picture's own points from its lower left corner, null where it is not to be seen; `dichte`: those per point of the screen.
export function fotoMalen(gl,s,ort,dichte){
  if(!P){ P=gl.createProgram(); for(const [a,t] of [[gl.VERTEX_SHADER,vs],[gl.FRAGMENT_SHADER,fs]]){ const h=gl.createShader(a); gl.shaderSource(h,t); gl.compileShader(h); gl.attachShader(P,h); }
    gl.linkProgram(P); if(!gl.getProgramParameter(P,gl.LINK_STATUS)) throw new Error('Foto: '+gl.getProgramInfoLog(P)); U=Object.fromEntries(['l','u','d'].map(n=>[n,gl.getUniformLocation(P,n)])); }
  if(s.u<=0&&(s.licht<=0||!ort)) return;
  gl.useProgram(P); gl.bindVertexArray(null); gl.uniform3f(U.l,ort?ort[0]:0,ort?ort[1]:0,ort?s.licht:0); gl.uniform1f(U.u,s.u); gl.uniform1f(U.d,dichte);
  gl.disable(gl.DEPTH_TEST); gl.enable(gl.BLEND); gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA); gl.drawArrays(gl.TRIANGLES,0,3); gl.disable(gl.BLEND); gl.enable(gl.DEPTH_TEST);
}
// Is there higher ground between the camera and the place?
export function verdeckt(k,ort,hoehe){
  for(let i=1;i<200;i++){ const a=i/200*.985,q=k.p.map((v,j)=>v+(ort[j]-v)*a); if(hoehe(q[0],q[1])>q[2]+4) return true; }
  return false;
}
