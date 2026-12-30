// Kamerarechnung des Films, ohne Karten und ohne Bezug auf den Rest der Seite.
// ort = {lon0: Mittelmeridian der UTM-Zone in Grad, sued: 1 auf der Suedhalbkugel, x, y: Nullpunkt der Welt in UTM-Metern}
// h (fehlt = 0): so hoch liegt die Null dieser Welt ueber dem Meer (Orte im Gebirge).
// Welt: x Osten, y Norden, z Hoehe in Metern um diesen Nullpunkt. Winkel aussen in Grad, innen im Bogenmass.
export const ERDE=6371000, BILD30=Math.tan(Math.PI/12); // Apples Karte: 30 Grad ueber die ganze Hoehe, halber Winkel als Tangens

// Breite und Laenge -> Meter dieser Welt (Gauss-Krueger-Reihe, WGS 84, auf Millimeter genau)
export function ortLokal(ort,la,lo){
  const n=1/(2*298.257223563-1),n2=n*n,n3=n2*n,A1=6378137/(1+n)*(1+n2/4+n2*n2/64);
  const al=[n/2-2*n2/3+5*n3/16,13*n2/48-3*n3/5,61*n3/240];
  const p=la*Math.PI/180,l=(lo-ort.lon0)*Math.PI/180,e=2*Math.sqrt(n)/(1+n);
  const t=Math.sinh(Math.atanh(Math.sin(p))-e*Math.atanh(e*Math.sin(p)));
  const x=Math.atan2(t,Math.cos(l)),h=Math.atanh(Math.sin(l)/Math.sqrt(1+t*t));
  let X=x,H=h; al.forEach((a,i)=>{ const j=2*(i+1); X+=a*Math.sin(j*x)*Math.cosh(j*h); H+=a*Math.cos(j*x)*Math.sinh(j*h); });
  return [500000+.9996*A1*H-ort.x,(ort.sued?1e7:0)+.9996*A1*X-ort.y];
}
// So weit weicht Norden an einem Ort von der y-Achse der Karten ab
export function nordRichtung(ort,la,lo){ const a=ortLokal(ort,la,lo),b=ortLokal(ort,la+1e-4,lo); return Math.atan2(b[0]-a[0],b[1]-a[1]); }

// Eine Kamera von aussen [Breite, Laenge, Hoehe des angesehenen Orts, Abstand m, Neigung, Richtung, Bildwinkel (fehlt = 30), Rolle (fehlt = 0)]
// -> innen [x, y, z, ln(Abstand), Neigung, Richtung, Tangens des halben Bildwinkels, Rolle]
export function filmZeile(ort,q){
  const g=Math.PI/180,[x,y]=ortLokal(ort,q[0],q[1]);
  return [x,y,q[2]-(ort.h||0),Math.log(q[3]),q[4]*g,q[5]*g+nordRichtung(ort,q[0],q[1]),q[6]?Math.tan(q[6]*g/2):BILD30,(q[7]||0)*g];
}
// Eine ganze Fahrt; die Richtung laeuft dabei ohne Spruenge ueber 360 Grad weiter
export function filmZeilen(ort,werte){
  const z=werte.map(q=>filmZeile(ort,q));
  for(let i=1;i<z.length;i++){ while(z[i][5]-z[i-1][5]>Math.PI) z[i][5]-=2*Math.PI; while(z[i][5]-z[i-1][5]<-Math.PI) z[i][5]+=2*Math.PI; }
  return z;
}
// Die Kamera zur Zeit t: ab = Filmzeit der ersten Zeile, takt = Zeilen je Sekunde; dazwischen gerade
export function filmZwischen(z,ab,takt,t){
  const x=Math.max(0,Math.min(z.length-1.0001,(t-ab)*takt)),i=Math.floor(x),k=x-i,a=z[i],b=z[Math.min(i+1,z.length-1)];
  return a.map((v,j)=>v+(b[j]-v)*k);
}
// Auge und Achsen: der angesehene Ort liegt 'unten' Punkte unter der Bildmitte, im Abstand der Kamera (wie FilmLens.apple in der App).
// Die Erde ist gekruemmt: Was d Meter weg ist, liegt d*d/(2*ERDE) tiefer. p = Auge, r = rechts, u = oben, f = vorn, tan = halber Bildwinkel
export function filmBlick(q,unten,hoehe){
  const D=Math.exp(q[3]),b=Math.atan(unten/(hoehe*.5/q[6])),cb=Math.cos(b),sb=Math.sin(b),sh=Math.sin(q[5]),ch=Math.cos(q[5]);
  let de=0,dh=0,f,r,u,v;
  for(let i=0;i<3;i++){
    const p=q[4]-de,sp=Math.sin(p),cp=Math.cos(p);
    f=[sh*sp,ch*sp,-cp]; r=[ch,-sh,0]; u=[sh*cp,ch*cp,sp]; v=f.map((a,j)=>a*cb-u[j]*sb);
    dh=D*Math.hypot(v[0],v[1]); de=dh/ERDE;
  }
  if(q[7]){ const c=Math.cos(q[7]),s=Math.sin(q[7]),a=r; r=a.map((x,j)=>x*c+u[j]*s); u=u.map((x,j)=>x*c-a[j]*s); }
  return {p:[q[0]-D*v[0],q[1]-D*v[1],q[2]-dh*dh/(2*ERDE)-D*v[2]],r,u,f,br:1,film:true,tan:q[6]};
}
// Wo ein Ort der Welt auf dem Schirm liegt, in Punkten von links oben; null = hinter der Kamera
export function filmStelle(k,x,y,z,breite,hoehe){
  const d=[x-k.p[0],y-k.p[1],0]; d[2]=z-(d[0]*d[0]+d[1]*d[1])/(2*ERDE)-k.p[2];
  const m=a=>a[0]*d[0]+a[1]*d[1]+a[2]*d[2],t=m(k.f),fo=hoehe*.5/k.tan;
  return t>1?[breite/2+fo*m(k.r)/t,hoehe/2-fo*m(k.u)/t]:null;
}
