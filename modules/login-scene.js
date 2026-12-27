/* The login background: a drawn, moving view of Kuala Lumpur. The light follows the real time in Kuala Lumpur.
   Everything is drawn here. No camera, no picture and no other website is used, so nothing leaves the browser before sign-in. */
(function(){'use strict';
const TAU=Math.PI*2,clamp=(v,a,b)=>Math.min(b,Math.max(a,v)),mix=(a,b,t)=>a+(b-a)*t;
const hex=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16)),rgb=(c,a)=>'rgba('+c.map(Math.round).join(',')+','+(a==null?1:a)+')',blend=(a,b,t)=>a.map((v,i)=>mix(v,b[i],t));
/* hour, top of the sky, middle, horizon, buildings behind, buildings in front, how much it is night */
const SKY=[[0,'#030a1e','#081a3f','#16305f','#0d2147','#071430',1],[5.6,'#050e28','#12244f','#33406f','#122650','#091734',1],[6.7,'#24386f','#7a6a9a','#f0a37c','#34406b','#1a2747',.7],[7.5,'#4d86c4','#a9c6e4','#ffe0b8','#6d86a8','#3e5677',.12],[10,'#2f7cc8','#7fb6e6','#d8ecf8','#8ba9c6','#50708f',0],[16.5,'#3380c6','#8abbe4','#e6eef2','#86a3c0','#4d6b8a',0],[18.4,'#3a6cab','#c79a94','#ffc27a','#5d6d94','#33466a',.2],[19.25,'#1c2a5e','#7c4a7c','#ff8a5c','#333c6b','#172344',.75],[20.1,'#071433','#152a5c','#4a3f72','#12244d','#0a1838',1],[24,'#030a1e','#081a3f','#16305f','#0d2147','#071430',1]]
 .map(r=>[r[0],...r.slice(1,6).map(hex),r[6]]);
function light(h){let i=0;while(i<SKY.length-2&&h>=SKY[i+1][0])i++;const a=SKY[i],b=SKY[i+1],t=clamp((h-a[0])/(b[0]-a[0]),0,1);return {top:blend(a[1],b[1],t),mid:blend(a[2],b[2],t),low:blend(a[3],b[3],t),far:blend(a[4],b[4],t),near:blend(a[5],b[5],t),night:mix(a[6],b[6],t)}}
function klHour(){const d=new Date(Date.now()+8*36e5);return d.getUTCHours()+d.getUTCMinutes()/60+d.getUTCSeconds()/3600}
function random(seed){let s=seed;return()=>{s=(s*16807)%2147483647;return s/2147483647}}

let box=null,cv,cx,W=0,H=0,D=1,city,glow,mirror,L,raf=0,last=0,t=0,paused=false,forced=null,stars=[],clouds=[],cars=[],blink=[],lit=[],minute=-1,label,button;
const still=()=>window.matchMedia&&window.matchMedia('(prefers-reduced-motion:reduce)').matches;
const base=()=>H*.8;

function windows(g,x,y,w,h,r,o){const sx=o.sx||7,sy=o.sy||9;for(let yy=y+sy;yy<y+h-4;yy+=sy)for(let xx=x+4;xx<x+w-4;xx+=sx)if(r()<o.p){const warm=r();const c=warm<.62?[255,214,140]:warm<.9?[255,240,214]:[150,214,255];const a=(.35+r()*.6)*o.a;g.fillStyle=rgb(c,a);g.fillRect(xx,yy,o.w||2.4,o.h||3.4);if(o.keep&&r()<.05)lit.push([xx,yy,o.w||2.4,o.h||3.4,c,r()*TAU])}}
function shade(g,x,w,col,k){const s=g.createLinearGradient(x,0,x+w,0);s.addColorStop(0,rgb(blend(col,[255,255,255],.16*k)));s.addColorStop(.45,rgb(col));s.addColorStop(1,rgb(blend(col,[0,0,20],.3*k)));return s}

/* Two slim round towers joined by a bridge. */
function twin(x,h,s,n,r){const g=city,b=base();const col=blend(L.near,[205,220,236],mix(.42,.3,n)),tw=38*s,gap=66*s;
 [0,1].forEach(i=>{const c=x+i*gap;const tiers=[[1,0,.6],[.84,.6,.73],[.66,.73,.83],[.47,.83,.9],[.26,.9,.945]];
  tiers.forEach(([k,a,e])=>{const w=tw*k,y=b-h*e,hh=h*(e-a);g.fillStyle=shade(g,c-w/2,w,col,1.2);g.beginPath();g.moveTo(c-w/2,b-h*a);g.lineTo(c-w/2,y+3);g.quadraticCurveTo(c-w/2,y,c-w/2+3,y);g.lineTo(c+w/2-3,y);g.quadraticCurveTo(c+w/2,y,c+w/2,y+3);g.lineTo(c+w/2,b-h*a);g.fill();
   for(let yy=y+4;yy<y+hh;yy+=4.2*s){g.fillStyle=rgb(n>.4?[255,236,190]:[40,62,92],n>.4?.16+.42*n:.2);g.fillRect(c-w/2+1.5,yy,w-3,n>.4?1.5*s:1)}
   g.fillStyle=rgb(blend(col,[255,255,255],.5),.5);g.fillRect(c-w*.18,y+2,1.4*s,hh-2);g.fillRect(c+w*.16,y+2,1.1*s,hh-2);
   g.fillStyle=rgb([255,246,220],.25+.65*n);g.fillRect(c-w/2,y,w,1.6*s)});
  g.strokeStyle=rgb(blend(col,[255,255,255],.35));g.lineWidth=2.4*s;g.beginPath();g.moveTo(c,b-h*.94);g.lineTo(c,b-h);g.stroke();blink.push([c,b-h,1.7*s,i*.6]);
  if(n>.15){const a=glow.createRadialGradient(c,b-h*.55,4,c,b-h*.55,h*.42);a.addColorStop(0,rgb([255,196,110],.2*n));a.addColorStop(1,rgb([255,196,110],0));glow.fillStyle=a;glow.fillRect(c-h*.5,b-h*1.02,h,h)}});
 const y=b-h*.43;g.strokeStyle=rgb(blend(col,[255,255,255],.3));g.fillStyle=rgb(blend(col,[255,255,255],.22));g.fillRect(x+tw/2-2,y,gap-tw+4,5*s);g.fillRect(x+tw/2-2,y+6.5*s,gap-tw+4,2*s);g.lineWidth=2*s;g.beginPath();g.moveTo(x+gap/2,y+8*s);g.lineTo(x+tw/2,y+30*s);g.moveTo(x+gap/2,y+8*s);g.lineTo(x+gap-tw/2,y+30*s);g.stroke();
 if(n>.2){g.fillStyle=rgb([255,240,200],.9*n);g.fillRect(x+tw/2,y+1.6*s,gap-tw,1.8*s)}}
/* A telecommunication tower on a hill. */
function mast(x,h,s,n){const g=city,b=base()-16*s,col=blend(L.near,[224,226,232],mix(.5,.34,n));g.fillStyle=rgb(blend(L.near,[30,74,52],mix(.5,.25,n)));g.beginPath();g.ellipse(x,b+18*s,100*s,30*s,0,Math.PI,TAU);g.fill();
 g.fillStyle=shade(g,x-6*s,12*s,col,1);g.beginPath();g.moveTo(x-8*s,b);g.lineTo(x-3.6*s,b-h*.66);g.lineTo(x+3.6*s,b-h*.66);g.lineTo(x+8*s,b);g.fill();
 const p=b-h*.66;g.fillStyle=shade(g,x-19*s,38*s,col,1.2);g.beginPath();g.moveTo(x-6*s,p+13*s);g.lineTo(x-19*s,p-1*s);g.lineTo(x-17*s,p-10*s);g.quadraticCurveTo(x,p-21*s,x+17*s,p-10*s);g.lineTo(x+19*s,p-1*s);g.lineTo(x+6*s,p+13*s);g.fill();
 g.fillStyle=rgb(n>.3?[255,205,120]:[52,74,104],n>.3?.35+.6*n:.55);g.fillRect(x-18*s,p-4*s,36*s,2.6*s);g.fillRect(x-15*s,p+2.4*s,30*s,2*s);
 g.fillStyle=rgb(col);g.fillRect(x-3*s,p-h*.12,6*s,h*.12);g.fillRect(x-1.5*s,p-h*.25,3*s,h*.14);g.fillRect(x-.7*s,b-h,1.4*s,h*.12);blink.push([x,b-h,1.8*s,1.1],[x,p-h*.12,1.4*s,.2]);
 if(n>.2){const a=glow.createRadialGradient(x,p,2,x,p,62*s);a.addColorStop(0,rgb([196,120,255],.42*n));a.addColorStop(1,rgb([196,120,255],0));glow.fillStyle=a;glow.fillRect(x-70*s,p-70*s,140*s,140*s)}}
/* A tall glass tower of folded triangles. */
function facet(x,h,s,n){const g=city,b=base(),w=46*s,col=blend(L.near,[120,170,205],mix(.55,.3,n)),top=b-h*.8;const P=(...a)=>{g.beginPath();a.forEach((q,i)=>i?g.lineTo(q[0],q[1]):g.moveTo(q[0],q[1]));g.closePath();g.fill()};
 const rows=[[b,w],[b-h*.24,w*.96],[b-h*.46,w*.8],[b-h*.65,w*.62],[top,w*.3]];for(let i=0;i<4;i++){const [y0,a]=rows[i],[y1,c]=rows[i+1],m=(i%2?-.18:.2);g.fillStyle=rgb(blend(col,[255,255,255],i%2?.18:.05));P([x-a/2,y0],[x+a*m,y0],[x-c/2,y1]);g.fillStyle=rgb(blend(col,[255,255,255],i%2?.02:.24));P([x+a*m,y0],[x-c/2,y1],[x+c*-m,y1]);g.fillStyle=rgb(blend(col,[0,8,34],.28));P([x+a*m,y0],[x+a/2,y0],[x+c/2,y1],[x+c*-m,y1]);
  if(n>.25){g.strokeStyle=rgb([150,214,255],.6*n);g.lineWidth=1.1*s;g.beginPath();g.moveTo(x-c/2,y1);g.lineTo(x+a*m,y0);g.lineTo(x-c*m,y1);g.lineTo(x+c/2,y1);g.stroke()}}
 g.fillStyle=rgb(blend(col,[255,255,255],.25));P([x-w*.15,top],[x+w*.15,top],[x+.8,b-h],[x-.8,b-h]);blink.push([x,b-h,1.9*s,.35])}
function block(g,x,w,h,col,r,n,o){const b=base();g.fillStyle=shade(g,x,w,col,o.k);const top=b-h,style=r();g.beginPath();if(style<.16){g.moveTo(x,b);g.lineTo(x,top+w*.35);g.lineTo(x+w,top);g.lineTo(x+w,b)}else if(style<.3){g.moveTo(x,b);g.lineTo(x,top+8);g.lineTo(x+w*.22,top+8);g.lineTo(x+w*.22,top);g.lineTo(x+w*.78,top);g.lineTo(x+w*.78,top+8);g.lineTo(x+w,top+8);g.lineTo(x+w,b)}else if(style<.4){g.moveTo(x,b);g.lineTo(x,top+w*.4);g.quadraticCurveTo(x+w/2,top-w*.12,x+w,top+w*.4);g.lineTo(x+w,b)}else g.rect(x,top,w,h);g.fill();
 const inset=style<.4&&style>=.3||style<.16?w*.4:style<.3?10:2;if(n>.08)windows(g,x,top+inset,w,h-inset,r,{p:o.p,a:n*o.a,sx:o.sx,sy:o.sy,keep:o.keep});else{g.fillStyle='rgba(20,44,74,.13)';for(let yy=top+inset+5;yy<b;yy+=8)g.fillRect(x+3,yy,w-6,2.4)}}

function build(){if(!W||!H)return;const h=forced==null?klHour():forced;L=light(h);const n=L.night,mk=()=>{const c=document.createElement('canvas');c.width=W*D;c.height=H*D;const g=c.getContext('2d');g.scale(D,D);return g};city=mk();glow=mk();blink=[];lit=[];const b=base(),r=random(77),s=clamp(Math.min(H/820,W/1000),.5,1.35);
 /* hills behind the city */
 [[.17,.0022,.35],[.12,.0038,.2]].forEach(([a,f,k],i)=>{city.fillStyle=rgb(blend(L.far,L.low,k+.28));city.beginPath();city.moveTo(0,b);for(let x=0;x<=W;x+=8)city.lineTo(x,b-H*a*(.5+.3*Math.sin(x*f+i*2)+.2*Math.sin(x*f*2.7+1+i)));city.lineTo(W,b);city.fill()});
 for(let x=-10;x<W;){const w=(18+r()*30)*s;block(city,x,w,(70+r()*150)*s,blend(L.far,L.low,.22),r,n,{k:.4,p:.3,a:.5,sx:6,sy:8});x+=w+r()*5}
 const wide=W>900,a=wide?W*.27:W*.46;facet(wide?W*.075:W*.14,H*.63,s,n);mast(wide?W*.455:W*.84,H*.5,s,n);
 for(let x=-14;x<W;){const w=(28+r()*40)*s,mid=x+w/2;let hh=(60+r()*150)*s;if(Math.abs(mid-a-33*s)<92*s)hh=(34+r()*46)*s;if(Math.abs(mid-(wide?W*.455:W*.84))<56*s)hh=(20+r()*26)*s;if(Math.abs(mid-(wide?W*.075:W*.14))<50*s)hh*=.6;block(city,x,w,hh,blend(L.near,L.far,.3),r,n,{k:.8,p:.42,a:.9,sx:7.5,sy:9,keep:true});x+=w+r()*7}
 twin(a,H*.66,s,n,r);
 for(let x=-14;x<W;){const w=(34+r()*56)*s;block(city,x,w,(16+r()*46)*s,L.near,r,n,{k:.6,p:.34,a:.85,sx:8,sy:9,keep:true});x+=w+r()*12}
 /* rain trees along the lake */
 for(let x=0;x<W;x+=15*s){const q=(9+r()*13)*s;city.fillStyle=rgb(blend(L.near,[24,78,56],mix(.62,.2,n)));city.beginPath();city.arc(x,b-q*.42,q,Math.PI,TAU);city.fill()}
 if(!stars.length){const q=random(5);stars=Array.from({length:150},()=>[q(),q()*.62,q()*1.25+.35,q()*TAU]);clouds=Array.from({length:7},()=>({x:q(),y:.07+q()*.32,s:.6+q()*.9,v:.0016+q()*.0026,p:Array.from({length:7},()=>[q()*2-1,q()*.5-.25,.32+q()*.42])}));cars=Array.from({length:26},()=>({x:q(),v:(.028+q()*.03)*(q()<.5?-1:1),l:q()}))}
 clouds.forEach(c=>puff(c,n));
 /* the lake shows this half-size copy of sky and city */
 mirror=document.createElement('canvas');mirror.width=Math.ceil(W/2);mirror.height=Math.ceil(H/2);const m=mirror.getContext('2d'),sky=m.createLinearGradient(0,0,0,b/2);sky.addColorStop(0,rgb(L.top));sky.addColorStop(.58,rgb(L.mid));sky.addColorStop(1,rgb(L.low));m.fillStyle=sky;m.fillRect(0,0,W,H);m.drawImage(city.canvas,0,0,W/2,H/2)}

/* Each cloud is painted once, softly, and then only moved. */
function puff(c,n){const s=c.s*H*.13,w=Math.ceil(s*5.4),h=Math.ceil(s*2.6),q=document.createElement('canvas');q.width=w;q.height=h;const g=q.getContext('2d'),col=blend(n>.55?[74,94,142]:[255,255,255],L.low,.22);
 c.p.forEach(([dx,dy,k])=>{const px=w/2+dx*s*1.35,py=h/2+dy*s*.9,rr=k*s*1.15;g.save();g.translate(px,py);g.scale(1.75,.72);const a=g.createRadialGradient(0,0,0,0,0,rr);a.addColorStop(0,rgb(col,n>.55?.24:.55));a.addColorStop(.5,rgb(col,n>.55?.11:.27));a.addColorStop(1,rgb(col,0));g.fillStyle=a;g.fillRect(-rr,-rr,rr*2,rr*2);g.restore()});c.img=q;c.w=w;c.h=h}
function cloud(c){cx.drawImage(c.img,((c.x*1.3)%1.3-.15)*W-c.w/2,c.y*H-c.h/2)}
function train(b,n){const s=clamp(H/820,.6,1.3),y=b-15*s;cx.fillStyle=rgb(blend(L.near,[150,166,186],mix(.4,.12,n)));cx.fillRect(0,y,W,3.4*s);for(let x=(W*.02)%70;x<W;x+=70*s)cx.fillRect(x,y,4*s,15*s);
 const len=168*s,x=((t*.06+.12)%1.25-.12)*(W+len)-len;for(let i=0;i<4;i++){const u=x+i*43*s;cx.fillStyle=rgb(blend([226,234,244],L.near,.5*n));cx.beginPath();if(cx.roundRect)cx.roundRect(u,y-13*s,41*s,12*s,3.5*s);else cx.rect(u,y-13*s,41*s,12*s);cx.fill();cx.fillStyle='rgba(20,110,235,.95)';cx.fillRect(u,y-4.6*s,41*s,1.8*s);cx.fillStyle=n>.3?'rgba(255,236,178,.96)':'rgba(38,58,86,.85)';for(let k=0;k<4;k++)cx.fillRect(u+(4+k*9)*s,y-10.4*s,6.4*s,4*s)}
 if(n>.25){const g=cx.createLinearGradient(x+172*s,0,x+290*s,0);g.addColorStop(0,'rgba(255,244,206,'+.5*n+')');g.addColorStop(1,'rgba(255,244,206,0)');cx.fillStyle=g;cx.beginPath();cx.moveTo(x+172*s,y-8*s);cx.lineTo(x+290*s,y-17*s);cx.lineTo(x+290*s,y+2*s);cx.fill()}}
function draw(){const n=L.night,b=base(),h=forced==null?klHour():forced;cx.setTransform(D,0,0,D,0,0);
 const g=cx.createLinearGradient(0,0,0,b);g.addColorStop(0,rgb(L.top));g.addColorStop(.58,rgb(L.mid));g.addColorStop(1,rgb(L.low));cx.fillStyle=g;cx.fillRect(0,0,W,H);
 if(n>.35)stars.forEach(([x,y,r,p])=>{cx.fillStyle='rgba(255,255,255,'+(n-.3)*(.45+.45*Math.sin(t*1.4+p))+')';cx.beginPath();cx.arc(x*W,y*b,r,0,TAU);cx.fill()});
 /* sun from 7 to 19, moon for the rest */
 const day=h>6.6&&h<19.4,f=day?(h-6.6)/12.8:((h<12?h+24:h)-19.4)/11.2,sx=mix(W*.04,W*.96,f),sy=b-Math.sin(f*Math.PI)*b*.82-b*.02,R=H*(day?.034:.024),c=day?blend([255,150,84],[255,244,206],clamp(Math.sin(f*Math.PI)*1.6,0,1)):[236,241,255];
 const q=cx.createRadialGradient(sx,sy,R*.4,sx,sy,R*(day?8:6));q.addColorStop(0,rgb(c,day?.6:.34));q.addColorStop(1,rgb(c,0));cx.fillStyle=q;cx.fillRect(sx-R*8,sy-R*8,R*16,R*16);cx.fillStyle=rgb(c);cx.beginPath();if(day)cx.arc(sx,sy,R,0,TAU);else{const th=-.35,dd=.5,q2=.88,a=Math.acos((dd*dd+1-q2*q2)/(2*dd)),e=Math.PI-Math.acos((dd*dd+q2*q2-1)/(2*dd*q2));cx.arc(sx,sy,R,th+a,th-a+TAU);cx.arc(sx+Math.cos(th)*dd*R,sy+Math.sin(th)*dd*R,q2*R,th-e,th+e,true)}cx.fill();
 clouds.forEach(cloud);
 cx.globalCompositeOperation='lighter';cx.globalAlpha=.86+.14*Math.sin(t*.6);cx.drawImage(glow.canvas,0,0,W,H);cx.globalAlpha=1;cx.globalCompositeOperation='source-over';cx.drawImage(city.canvas,0,0,W,H);
 lit.forEach(([x,y,w,k,col,p])=>{const v=Math.sin(t*.35+p);if(v>.55&&n>.2){cx.fillStyle=rgb(blend(L.near,[0,0,0],.2),.85);cx.fillRect(x,y,w,k)}});
 blink.forEach(([x,y,r,p])=>{const v=Math.max(0,Math.sin(t*2.1+p*3));if(n>.1){const a=cx.createRadialGradient(x,y,0,x,y,r*7);a.addColorStop(0,'rgba(255,70,70,'+.85*v+')');a.addColorStop(1,'rgba(255,40,40,0)');cx.fillStyle=a;cx.fillRect(x-r*7,y-r*7,r*14,r*14)}cx.fillStyle='rgba(255,'+(90+120*(1-n))+',90,'+(.35+.65*v)+')';cx.beginPath();cx.arc(x,y,r,0,TAU);cx.fill()});
 train(b,n);
 /* road */
 const ry=b,rh=Math.max(9,H*.018);cx.fillStyle=rgb(blend(L.near,[8,12,24],.45));cx.fillRect(0,ry,W,rh);cars.forEach(k=>{const x=((k.x+k.v*t)%1.1+1.1)%1.1*W-W*.05,y=ry+(k.v>0?rh*.68:rh*.3),col=k.v>0?[255,246,214]:[255,74,64],len=(n>.2?26:9);if(n>.2){const a=cx.createLinearGradient(x-(k.v>0?len:-len),0,x,0);a.addColorStop(0,rgb(col,0));a.addColorStop(1,rgb(col,.9*n));cx.fillStyle=a;cx.fillRect(Math.min(x,x-(k.v>0?len:-len)),y-1,len,2)}else{cx.fillStyle=rgb([[230,234,240],[196,52,58],[44,88,150],[40,46,58]][Math.floor(k.l*4)]);cx.fillRect(x,y-2,9,3.4)}});
 /* lake: the city upside down, broken by small waves */
 const wy=ry+rh,wh=H-wy,k=1.9;for(let y=0;y<wh;y+=4){const src=(b-y*k)/2;if(src<3)break;const dx=Math.sin(y*.21+t*1.5)*(.6+y*.014)+Math.sin(y*.063-t*.8)*(.4+y*.012);cx.drawImage(mirror,0,src-2*k,mirror.width,2*k,dx-4,wy+y,W+8,4.4)}
 const u=cx.createLinearGradient(0,wy,0,H);u.addColorStop(0,rgb(blend(L.near,L.mid,.25),.38));u.addColorStop(1,rgb(blend(L.near,[2,8,22],mix(.2,.6,n)),.86));cx.fillStyle=u;cx.fillRect(0,wy,W,wh);
 /* fountains */
 const fx=W>900?W*.3:W*.5;for(let i=-3;i<=3;i++){const x=fx+i*H*.036,top=H*(.05+.026*Math.sin(t*1.1+i*.8))*(1-Math.abs(i)*.09),a=cx.createLinearGradient(0,wy+wh*.3-top,0,wy+wh*.3);const col=n>.35?[[120,210,255],[196,150,255],[255,190,140]][(i+3)%3]:[255,255,255];a.addColorStop(0,rgb(col,.08));a.addColorStop(1,rgb(col,.62));cx.fillStyle=a;cx.beginPath();cx.moveTo(x-1,wy+wh*.3);cx.quadraticCurveTo(x-H*.004,wy+wh*.3-top*.8,x-H*.008,wy+wh*.3-top);cx.quadraticCurveTo(x,wy+wh*.3-top*1.14,x+H*.008,wy+wh*.3-top);cx.quadraticCurveTo(x+H*.004,wy+wh*.3-top*.8,x+1,wy+wh*.3);cx.fill()}
}
function frame(now){raf=0;if(!box)return;const dt=Math.min(.1,(now-last)/1000||0);if(now-last>=31||!last){last=now;t+=dt;clouds.forEach(c=>c.x+=c.v*dt);const m=Math.floor((forced==null?klHour():forced)*30);if(m!==minute){minute=m;build();time()}draw()}if(!paused)raf=requestAnimationFrame(frame)}
function time(){if(!label)return;const h=forced==null?klHour():forced,hh=Math.floor(h),mm=Math.floor((h-hh)*60);label.textContent='Kuala Lumpur · '+((hh+11)%12+1)+':'+String(mm).padStart(2,'0')+(hh<12?' am':' pm')}
function size(){if(!box)return;W=box.clientWidth;H=box.clientHeight;D=Math.min(window.devicePixelRatio||1,1.5);cv.width=W*D;cv.height=H*D;build();draw()}
function run(on){paused=!on;button.setAttribute('aria-pressed',String(paused));button.textContent=paused?'Play animation':'Pause animation';if(on&&!raf){last=0;raf=requestAnimationFrame(frame)}}
const hidden=()=>{if(!box)return;if(document.hidden){if(raf){cancelAnimationFrame(raf);raf=0}}else if(!paused&&!raf){last=0;raf=requestAnimationFrame(frame)}};
/** hour: only for a preview of another time of the day. */
function show(hour){if(typeof hour==='number'){forced=hour;minute=-1}if(box)return;box=document.createElement('div');box.className='nv-scene';box.innerHTML='<canvas aria-hidden="true"></canvas><div class="nv-scene-bar"><span></span><button type="button"></button></div>';document.body.prepend(box);document.body.classList.add('has-scene');cv=box.querySelector('canvas');cx=cv.getContext('2d');label=box.querySelector('span');button=box.querySelector('button');button.onclick=()=>run(paused);t=20;size();time();window.addEventListener('resize',size);document.addEventListener('visibilitychange',hidden);run(!still())}
function hide(){if(!box)return;cancelAnimationFrame(raf);raf=0;window.removeEventListener('resize',size);document.removeEventListener('visibilitychange',hidden);box.remove();box=null;city=glow=null;document.body.classList.remove('has-scene')}
window.NoventraScene={show,hide};
})();
