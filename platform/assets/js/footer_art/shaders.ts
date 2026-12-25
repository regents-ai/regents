export const common = `precision highp float;
precision highp int;
uniform float t;
uniform sampler2D ink;
uniform vec2 size;
uniform bool mobile;
// Platform --color-bg in sRGB. The Regents strip always uses the dark stock.
const vec3 darkPaper=vec3(11.)/255.;
const float clickTravel=.195;
const float PI=3.14159265,TAU=6.2831853;
float sat(float a){return clamp(a,0.,1.);}
float sq(float x){return x*x;}
float bell(float x,float w){return exp(-sq(x/w));}
float rise(float x){return .5+.5*sin(x);}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float hash(vec2 p){
 vec3 v=fract(p.xyx*vec3(.1031,.1141,.0973));
 v+=dot(v,v.yzx+33.33);
 return fract((v.x+v.y)*v.z);
}
float noise(vec2 p){
 vec2 i=floor(p),u=fract(p);u=u*u*(3.-2.*u);
 return mix(mix(hash(i),hash(i+vec2(1,0)),u.x),mix(hash(i+vec2(0,1)),hash(i+1.),u.x),u.y);
}
float mist(vec2 p){
 float s=.54*noise(p);p=rot(.81)*p*2.07+8.;
 s+=.265*noise(p);p=rot(.92)*p*2.12+3.;
 s+=.13*noise(p);return s+.065*noise(2.*p+2.);
}
float box(vec2 p,vec2 b){
 vec2 d=abs(p)-b;return length(max(d,0.))+min(max(d.x,d.y),0.);
}
float capsule(vec2 p,vec2 a,vec2 b,float w){
 vec2 v=b-a;return length(p-a-v*sat(dot(p-a,v)/dot(v,v)))-w;
}
float crown(vec2 p){
 vec2 cell=clamp(round(p),vec2(-2,-1),vec2(2,1));
 if(cell.y>0.&&abs(cell.x)==1.){
   return min(box(p-vec2(2.*round(.5*p.x),1),vec2(.438)),
              box(p-vec2(cell.x,0),vec2(.438)))-.03;
 }
 return box(p-cell,vec2(.438))-.03;
}
float grain(vec2 p){return hash(p)-.5;}
float signet(vec2 p,float unit,float aa){return 1.-smoothstep(-aa,aa,unit*crown(p/unit));}
float tickCode(vec2 p,float x){
 if(max(abs(p.x),abs(p.y))>.5)return 0.;
 float u=floor((p.x+.5)*36.);
 float bit=step(.39,hash(vec2(floor(u*.72),x)))+step(34.,u)+step(u,1.);
 return min(bit,1.)*step(.14,fract(p.x*36.));
}
`

// A 36 x 36 patch covers the burst diameter even at 57 tiles per art unit.
// The first triangle prints the panels. Only lifted tiles need extra geometry.
const side = 36
export const panelVertices = 3 + 4 * side * side * 6
const panelMotion = `
uniform vec4 hits[4]; // pointer in bottom-up UV, signed strength, age
const float height=16./9.;
vec2 layoutSize(){return mobile?vec2(2.,2.):vec2(4.,1.);}
float phase(int col){return mod(t+1.85+3.75*float(col),30.);}
float density(int col){
 const float count[8]=float[8](39.,57.,37.,43.,39.,51.,39.,39.);
 return count[col+(phase(col)>=15.?4:0)];
}
vec2 origin(vec2 cell){
 return vec2(cell.x+.50,layoutSize().y-cell.y-.456)*size/layoutSize();
}
float radius(float strength){return strength<0.?.292:.16;}
vec2 tileRoom(vec2 center,float n,float w){
 return vec2(min(.54,.5*size.x/(layoutSize().x*w)),.62)-abs(center)-.5/n;
}
vec2 centerOf(vec2 p,float n){return (floor(p*n)+.5)/n;}
`

export const panels =
  panelMotion +
  `
flat out vec3 moved;
void main(){
 moved=vec3(0.);
 if(gl_VertexID<3){
   vec2 v=vec2((gl_VertexID<<1)&2,gl_VertexID&2);
   gl_Position=vec4(v*2.-1.,0.,1.);
   return;
 }
 const int side=${side};
 int tile=(gl_VertexID-3)/6;
 int col=tile/(side*side);
 vec4 hit=hits[col];
 gl_Position=vec4(2.,2.,0.,1.);
 if(hit.z==0.)return;
 vec2 layoutDims=layoutSize();
 vec2 cell=mobile?vec2(col%2,col/2):vec2(col,0);
 float w=size.y/(layoutDims.y*height);
 vec2 at=origin(cell);
 float n=density(col);
 vec2 cursor=(hit.xy*size-at)/w;
 vec2 center=centerOf(cursor,n)+(vec2(tile%side,(tile/side)%side)-float(side/2))/n;
 vec2 d=center-cursor;
 float r=length(d),reach=radius(hit.z);
 if(r>=reach)return;
 bool burst=hit.z<0.;
 float seed=hash(floor(center*n));
 float lag=burst?.42*r:0.;
 float life=sat((hit.w-lag)/(1.-lag));
 float lift=burst?1.-pow(1.-sat(life*3.6),3.):1.;
 float pull=1.-smoothstep(burst?.19:0.,burst?1.:.38,life);
 float travel=burst?clickTravel*.5:.006+.013*hit.z;
 vec2 dir=r>.0001?d/r:vec2(cos(seed*TAU),sin(seed*TAU));
 vec2 delta=dir*travel*(.79+.39*seed)*lift*pull*(1.-smoothstep(.12*reach,reach,r));
 // Taper at the panel and type margins so a tile never enters its neighbour.
 vec2 room=tileRoom(center,n,w);
 if(min(room.x,room.y)<=0.)return;
 delta=clamp(delta,-room,room);
 const vec2 corners[6]=vec2[6](vec2(0),vec2(1,0),vec2(0,1),vec2(0,1),vec2(1,0),vec2(1));
 vec2 p=center+delta+(corners[(gl_VertexID-3)%6]-.5)/n;
 moved=vec3(delta,1.);
 gl_Position=vec4((at+p*w)/size*2.-1.,0.,1.);
}
`

export const regents =
  panelMotion +
  `out vec4 frag;
flat in vec3 moved;
const vec3 paper=vec3(.973,.972,.953);
float aa;
float fillShape(float d){return 1.-smoothstep(-aa,aa,d);}
float digits(vec2 p,float v){
 vec2 q=vec2(mod(v,10.),floor(v/10.));
 return textureLod(ink,vec2(0.,.8)+(q+p)*vec2(.10,.02),0.).a;
}
// The printed value on each cell follows the luminance of the field beneath.
vec3 tile(vec3 base,vec3 color,vec2 p,float a,float m){
 float b=box(p,vec2(.469));
 float bright=dot(color,vec3(.28,.56,.16));
 float d=digits(p+.5,floor(8.+91.*sat(bright*.52+a*.48)));
 vec3 letter=bright>.53?vec3(.015,.008,.075):vec3(.937,.959,1.);
 return mix(base,mix(color,letter,d*m),a*(1.-smoothstep(-.036,.036,b)));
}
vec3 plasma(vec2 p,float h){
 vec2 q=(floor(p*39.)+.5)/39.;
 mat2 r=rot(2.*h);
 vec2 st=r*q+vec2(.24*sin(3.*h),.21*cos(2.*h));
 float k=mist(st*2.6+3.1+vec2(cos(h),sin(h)));
 float l=mist(st*5.1+3.*k+vec2(sin(h*2.),cos(h*2.)));
 float d=length(q)+.32*(k-.56)+.16*(l-.5);
 float m=.517+.093*cos(2.*h)+.053*sin(3.*h);
 float angle=atan(st.y,st.x);
 float arc=sin(angle*3.+l*6.+4.*d-h*3.);
 float z=1.-smoothstep(m-.157,m+.063,d+.09*arc);
 float shade=.47*l+.4*k+.19*arc+.067*hash(q)+.28*z-.19;
 vec3 col=mix(vec3(.034,.023,.21),vec3(.145,.283,.95),smoothstep(.02,.28,shade));
 col=mix(col,vec3(.72,.055,1.),smoothstep(.24,.47,shade));
 col=mix(col,vec3(1.,.27,.67),smoothstep(.42,.62,shade));
 col=mix(col,vec3(1.0,.635,.18),smoothstep(.61,.79,shade));
 col=mix(col,vec3(1.,.975,.745),smoothstep(.75,1.,shade));
 float a=smoothstep(.03,.58,z);
 vec3 c=tile(darkPaper,col*(.26+.74*z),fract(p*39.)-.5,a,.60);
 return mix(c,vec3(1.),signet(p,.082,aa));
}
// The stems and every layer of petals flex about their own growing tips.
float bloom(vec2 p,float radius,float a,float count){
 vec2 q=rot(a)*p/radius;
 float d=length(q),theta=atan(q.y,q.x);
 float blade=cos(theta*count+.72*sin(3.*theta+2.*a)+1.23*d);
 float r=.76+.18*blade+.048*sin(3.*theta+2.*a);
 float edge=smoothstep(r-.076,r,d);
 float f=.51+.22*blade+.137*cos(theta*count*2.-2.*d)+.17*d;
 f=mix(f,.94-.32*rise(theta*7.+d*32.),1.-smoothstep(.17,.315,d));
 return (1.-edge)*f;
}
float leaf(vec2 p,float a,vec2 s){
 vec2 uv=rot(a)*p/s;
 float outline=abs(uv.x)+pow(abs(uv.y),1.73);
 float v=sin(18.*uv.y-11.*abs(uv.x));
 return (1.-smoothstep(.87,1.,outline))*(.57+.114*v+.25*uv.x-.29*bell(uv.x,.058));
}
vec3 garden(vec2 p,float h){
 vec2 q=(floor(p*57.)+.5)/57.;
 float y=q.y+.6;
 float wind=.11*sin(2.*h+.9)*y+.036*sin(y*5.-2.*h);
 q.x-=wind;
 float x=.03+.065*sin(y*3.4+.6);
 float x2=x-.38*sat((y-.09)*1.45)+.04;
 float x3=x+.26*sat(y*1.23);
 float f=.64*(1.-smoothstep(.006,.02,min(min(abs(q.x-x)+max(0.,y-.925),
   abs(q.x-x2)+max(0.,y-.686)),abs(q.x-x3)+max(0.,y-.39))));
 f=max(f,leaf(q-vec2(x-.099,-.29),-.77,vec2(.086,.199)));
 f=max(f,leaf(q-vec2(x+.102,-.17),.9+.13*sin(h*2.),vec2(.07,.17)));
 f=max(f,leaf(q-vec2(x-.077,.018),-.49+.12*cos(h*2.),vec2(.078,.181)));
 f=max(f,leaf(q-vec2(x+.11,.095),.93,vec2(.079,.192)));
 f=max(f,leaf(q-vec2(x2-.067,-.137),-.58,vec2(.051,.124)));
 f=max(f,leaf(q-vec2(x3+.05,-.37),.74,vec2(.068,.14)));
 f=max(f,bloom(q-vec2(.249,-.202),.136+.018*sin(3.*h),-h,6.));
 f=max(f,bloom(q-vec2(-.251,.085),.205+.032*cos(2.*h),.4*h,10.));
 f=max(f,bloom(q-vec2(.005,.335),.253+.04*sin(2.*h),-.45*h,9.));
 f*=.79+.33*hash(q);
 vec3 col=mix(vec3(.56,.912,.57),vec3(.012,.305,.185),smoothstep(.1,.8,f));
 col=mix(col,vec3(.018,.156,.131),smoothstep(.78,.96,f));
 return tile(paper,col,fract(p*57.)-.5,smoothstep(.005,.33,f),.51);
}
// Paired wings. The distance to a scalloped contour defines the scales,
// radial veins and the two rows of translucent marginal spots.
vec4 wings(vec2 pt,float h){
 vec2 q=rot(.088*sin(2.*h))*(pt-vec2(.052*sin(3.*h),.066*sin(4.*h)));
 float side=sign(q.x);
 q.x=abs(q.x);
 vec2 body=q;
 float flap=sin(10.*h+.36*sin(3.*h));
 float f=.32+.66*pow(.5+.5*flap,.73);
 q.x/=f*(.98+.13*side*cos(2.*h));
 q.y+=.102*(1.-f)*q.x;
 float r=length(q);
 float a=atan(q.y-.004,q.x+.0001);
 float u=length((rot(-.644)*vec2(q.x-.207,q.y-.164))/vec2(.284,.138));
 float v=length((rot(.78)*vec2(q.x-.141,q.y+.115))/vec2(.236,.144));
 float wing=min(u,v)+.03*sin(33.*a+5.*r)+.008*sin(91.*a);
 float margin=smoothstep(.815,.94,wing);
 float cell=a*13.+sin(a*4.+2.3*r)+3.2*r;
 float vein=bell(sin(cell),.116)+.54*bell(sin(cell*2.+r*7.2),.099);
 float dust=hash(floor(q*1225.));
 float band=bell(wing-.67+.057*sin(a*9.),.116);
 float spots=bell(wing-.88,.038)*pow(rise(cell*2.),4.)+bell(wing-.77,.051)*pow(rise(cell*2.-.22),2.);
 vec3 blue=mix(vec3(.123,.038,.337),vec3(.63,.218,1.),sat(.76+.32*cos(26.*r-3.*h)+.26*side*flap));
 blue=mix(blue,vec3(.35,.827,1.),sat(band*.87+.36*rise(r*24.+4.*h)-vein*.45));
 blue=mix(blue,vec3(1.,.673,.953),bell(r-.163+.051*sin(a*7.),.055)*.85);
 vec3 c=blue*(.36+.81*smoothstep(.015,.27,r))*(1.-.69*vein)*(.63+.55*dust);
 c=mix(c,vec3(.056,.021,.123),margin*.86);
 c+=vec3(1.,.966,1.)*(spots+.18*bell(wing-.986,.014));
 c+=.46*vec3(.77,.64,1.)*bell(r+.071*sin(3.*a)-.3-.18*cos(5.*h),.044);
 float mask=1.-smoothstep(.978,1.,wing);
 float bd=length((body+vec2(0,.025))/vec2(.016,.145));
 float ant=abs(body.x-.08*pow(sat((body.y-.06)*7.),1.6));
 float b=max(1.-smoothstep(.8,1.,bd),bell(ant,.0022)*step(.075,body.y)*step(body.y,.213));
 c=mix(c,vec3(.278,.155,.42)+vec3(.44,.372,.53)*bell(body.x,.006),b);
 return vec4(c,max(mask,b));
}
vec3 moth(vec2 p,float h){
 vec2 n=vec2(cos(h),sin(h));
 float go=.035+.135*sin(2.*h);
 float k=mist(p*2.61+2.*n);
 vec3 bg=mix(darkPaper,vec3(.25,.168,.417),k*k);
 bg+=vec3(.199,.09,.294)*bell(length(p+vec2(.066,.087)),.43);
 float num=37.;
 vec2 pixel=(floor(p*num)+.5)/num;
 vec4 w=wings(p.x<go?p:pixel,h);
 vec3 c;
 if(p.x<go)c=mix(bg,w.rgb,w.a);
 else c=tile(bg,min(w.rgb*1.32+.083,1.),fract(p*num)-.5,w.a,.7);
 c+=vec3(.51,.447,.718)*bell(p.x-go,.0016);
 return c;
}
vec3 mobileWorld(vec2 p,float h){
 vec2 q=(floor(p*43.)+.5)/43.;
 float spin=2.*h;
 float r=.39+.036*sin(h*3.);
 float z=length(q)/r;
 float theta=atan(q.y,q.x);
 vec3 v=normalize(vec3(q/r,sqrt(max(.0,1.-z*z))));
 v.yz=rot(.37*sin(2.*h))*v.yz;
 v.xz=rot(spin)*v.xz;
 float bands=mist(3.*v.xy+v.z+vec2(8.,5.));
 float land=smoothstep(.414,.565,bands);
 float meridian=bell(sin(atan(v.z,v.x)*7.),.234);
 float lat=bell(sin(v.y*14.),.23);
 float a=max(land,.44*max(lat,meridian));
 float mask=smoothstep(.0,.031,1.-z);
 a=mix(mask*a,1.,bell(z-.97,.036));
 float d=box(q,vec2(.17,.389))-.063;
 float handset=max(bell(d,.016),bell(box(q-vec2(0.,.367),vec2(.048,.0)),.019));
 handset=max(handset,.95*signet(q,.064,.001));
 float j=smoothstep(.47,.95,cos(h*2.+1.1));
 a=mix(a,handset,j);
 float f=hash(q);
 vec3 color=mix(vec3(.679,.55,1.),vec3(.212,.032,.587),sat(.74*a+.32*f-.28*v.z+.12*v.x));
 return tile(vec3(.99,.975,1.),color,fract(p*43.)-.5,a*(.81+.19*f),.64);
}


// A hot meridian globe opens into an auction chart.
vec3 auction(vec2 p,float h){
 vec2 q=rot(.18*sin(2.*h))*p;
 float r=.416+.016*cos(4.*h);
 float d=abs(length(q)-r)-.023;
 float k=sqrt(max(.001,1.-sq(q.y/r)));
 float phase=1.12*sin(h*2.);
 float xx=q.x/(.406*k);
 float slice=floor(4.*xx+phase+.5);
 float lon=abs(xx*4.+phase-slice);
 float band=max(abs(q.y)-.397,max(.012-abs(q.y),(lon-.408)*.099*k));
 band=max(band,abs(q.x)-.369*k);
 float globe=min(d,band);
 float j=floor(p.x*12.+.5);
 float dist=abs(p.x-j/12.);
 float y=j*.051+.092*sin(j*1.72-2.*h)+.036*cos(j*6.+h);
 float candle=max(dist-.026,abs(p.y-y)-.059-.047*rise(j*4.+h*2.));
 candle=min(candle,max(dist-.006,abs(p.y-y)-.163));
 candle=max(candle,(abs(j)-4.)*.05);
 float f=smoothstep(.45,.92,cos(2.*h+.4));
 d=mix(globe,candle,f);
 float luminance=sat(-d*43.);
 float hot=rise(4.*h+p.x*3.+p.y*4.);
 vec3 neon=mix(vec3(.25,.038,1.),vec3(1.,.02,.097),smoothstep(.0,.53,luminance));
 neon=mix(neon,vec3(1.,.48,.008),smoothstep(.41,1.,luminance));
 neon+=vec3(.07,.36,.08)*hot*luminance;
 return mix(darkPaper+vec3(.511,.039,.18)*.55*bell(d,.044),neon,fillShape(d-.005));
}
vec3 conversation(vec2 p,float h){
 vec2 q=(floor(p*51.)+.5)/51.*1.139;
 float k=.069*sin(h*2.);
 vec2 u=rot(.14+.3*sin(2.*h))*(q-vec2(-.068+k,.138));
 vec2 v=rot(-.17-.28*sin(h))*(q-vec2(.068-k,-.138));
 float a=box(u,vec2(.215,.076))-.106;
 float b=box(v,vec2(.215,.076))-.106;
 float j=clamp(round(u.x/.093),-1.,1.);
 float dots=length(u-vec2(j*.093,.018*sin(4.*h-j*1.41)))-.031;
 float pulse=length(v-vec2(.075,.018))-.071;
 a=min(a,capsule(u,vec2(-.135,-.147),vec2(-.24,-.247),.026));
 b=min(b,capsule(v,vec2(.11,-.14),vec2(.23,-.23),.027));
 float loop=smoothstep(.48,.96,cos(2.*h));
 float inside=fillShape(a)*smoothstep(.0,.011,dots);
 float fine=max(fillShape(abs(b)-.018),max(fillShape(abs(v.y)-.012)*step(abs(v.x),.157),fillShape(pulse)));
 float f=mix(max(inside,fine),fillShape(min(abs(a),abs(b))-.032),loop);
 float bright=.12+.87*rise(12.*q.x+9.*q.y+h*4.+hash(q));
 vec3 c=mix(vec3(.013,.118,.574),vec3(.196,.551,1.),bright);
 return tile(vec3(.944,.966,1.),c,fract(p*51.)-.5,f*(.72+.28*hash(q)),.68);
}
vec3 fleet(vec2 p,float h){
 vec2 q=rot(.3*sin(2.*h))*p;
 float radius=length(q),angle=atan(q.y,q.x);
 float bend=.48*sin(2.*h);
 float turns=30.;
 float stepAngle=TAU/turns;
 float a=angle+h*.8+radius*bend;
 float i=floor(a/stepAngle+.5);
 float ph=i*stepAngle-h*.8;
 vec2 v=rot(mod(a+stepAngle*.5,stepAngle)-stepAngle*.5)*vec2(radius,0);
 float u=.156+.041*sin(3.*ph+h*2.);
 float top=.424+.045*cos(ph*5.+h*2.);
 float ap=sat((radius-u)/(top-u));
 float width=.009+.018*ap;
 float d=capsule(v,vec2(u,0),vec2(top,0),width);
 float spec=.52+.48*cos(3.*ph+ap*2.1-3.*h);
 float core=bell(v.y/width-.23,.16);
 vec3 c=mix(vec3(.356,.033,.004),vec3(1.,.29,.028),spec);
 c+=vec3(1.,.56,.15)*(.81*bell(d,.0035)+.72*core*spec);
 c+=vec3(1.,.87,.69)*bell(v.y/width+.52,.13)*spec;
 c+=vec3(.19,.068,.006)*bell(v.y/width,.57);
 float dotR=length(q);
 vec3 bg=darkPaper+vec3(.18,.033,.01)*bell(d,.06);
 bg+=vec3(.36,.15,.02)*bell(dotR-.084,.001);
 bg+=vec3(1.,.41,.071)*bell(length(q-.084*vec2(cos(5.*h),sin(5.*h))),.013);
 return mix(bg,c,fillShape(d));
}
vec3 chrome(float x){
 float m=.5+.5*sin(x*6.);
 vec3 c=mix(vec3(.017,.027,.047),vec3(.50,.57,.59),smoothstep(.28,.54,m));
 c=mix(c,vec3(.97,1.,1.),smoothstep(.54,.69,m));
 c+=vec3(.17,.43,.72)*bell(m-.36,.07);
 c+=vec3(.95,.55,.24)*bell(m-.23,.042);
 return c;
}
vec3 access(vec2 p,float h){
 vec2 q=rot(.11*sin(h*2.))*p;
 float a=atan(q.y,q.x);
 float r=length(q);
 float f=.5+.5*cos(2.*h);
 vec2 u=q/.403;
 float d=(mix(length(u),pow(pow(abs(u.x),6.)+pow(abs(u.y),6.),1./6.),f)-.924)*.403;
 float arc=abs(d)-.036;
 float lock=min(length(q-vec2(.0,.059))-.1,box(q-vec2(0.,-.054),vec2(.006-.1*q.y,.081))-.039);
 float edge=min(arc,lock);
 float x=clamp(d/.036,-1.,1.);
 float color=asin(x)*.55+.48*sin(2.*a-3.*h)+.33*cos(3.*a+h);
 if(lock<arc)color=sin(atan(q.y-.06,q.x)+h*3.)*.734-.58*sqrt(sat(-lock*10.));
 vec3 metal=chrome(color)+vec3(.43,.53,.56)*bell(edge,.009);
 metal*=.928+.072*cos(2600.*edge+22.*a);
 float ring=bell(r-.267-.013*sin(h*2.),.003)*(.14+.24*smoothstep(-.9,.99,sin(46.*a+h)));
 vec3 base=vec3(.851,.922,.912)-ring*vec3(.42,.37,.35);
 base-=vec3(.48,.42,.34)*bell(edge,.024)*(.52+.39*sin(2.*a));
 return mix(base,metal,fillShape(edge));
}
void main(){
 vec2 uv=vec2(gl_FragCoord.x,size.y-gl_FragCoord.y)/size;
 vec2 panels=layoutSize();
 vec2 cell=floor(uv*panels);
 int col=int(cell.x+2.*cell.y);
 // One art unit stays 9/16 of the panel height. Wider panels gain paper on both sides.
 float w=size.y/(panels.y*height);
 vec2 pt=fract(uv*panels)*size/(panels*w);
 pt.x+=.5*(1.-size.x/(panels.x*w));
 aa=.68/w;
 vec2 p=(gl_FragCoord.xy-origin(cell))/w-moved.xy;
 // Phase-shifted tile wipes keep three panels readable during each change.
 float clock=phase(col);
 float f=mod(clock+7.5,15.)-7.5;
 float shift=.37*p.y+.31*p.x+.13*(hash(floor(p*39.))-.5);
 float edge=(f-shift);
 int page=clock>=15.?1:0;
 if(f*edge<0. || (f==0.&&edge<0.)) page=1-page;
 int id=col+4*page;
 float h=(mod(clock+31.-15.*float(page),30.)-1.)*TAU/15.;
 float mask=smoothstep(.001,.36,abs(edge));
 float amount=1.-smoothstep(.0,.58,abs(edge));
 vec2 q=p*(1.+.13*amount);
 q.y+=sign(edge)*.066*amount;
 vec3 c;
 if(id==0)c=plasma(q,h);
 else if(id==1)c=garden(q,h);
 else if(id==2)c=moth(q,h);
 else if(id==3)c=mobileWorld(q,h);
 else if(id==4)c=auction(q,h);
 else if(id==5)c=conversation(q,h);
 else if(id==6)c=fleet(q,h);
 else c=access(q,h);
 bool white=(col%2==1);
 vec3 fg=white?vec3(.048,.053,.081):vec3(.99,.98,.965);
 vec3 accent[8]=vec3[8](vec3(1.),vec3(.005,.42,.23),vec3(.84,.72,1.),vec3(.45,.176,.853),
    vec3(1.,.374,.019),vec3(.041,.183,.72),vec3(1.,.413,.068),vec3(.048,.175,.209));
 float fade=max(smoothstep(.47,.683,abs(p.y)),smoothstep(.478,.54,abs(p.x)));
 vec3 bg[8]=vec3[8](darkPaper,paper,darkPaper,vec3(.99,.975,1.),
    darkPaper,vec3(.944,.966,1.),darkPaper,vec3(.851,.922,.912));
 // Expose the matching paper under each lifted tile, leaving the type untouched.
 vec4 hit=hits[col];
 if(moved.z==0. && hit.z!=0.){
    float n=density(col);
    vec2 center=centerOf(p,n);
    vec2 cursor=(hit.xy*size-origin(cell))/w;
    if(length(center-cursor)<radius(hit.z) && all(greaterThan(tileRoom(center,n,w),vec2(0.)))){
       frag=vec4(bg[id],1.);
       return;
    }
 }
 c=mix(c,accent[id],.97*(1.-mask));
 c+=grain(floor(gl_FragCoord.xy))*(white?.022:.027);
 c=mix(c,bg[id],fade);
 float txt=pt.y-height+.329;
 if(txt>=0.&&txt<.25&&pt.x>=0.&&pt.x<1.){
    vec2 st=vec2(pt.x,(float(id)+4.*txt)*.1);
    vec4 a=textureLod(ink,st,0.);
    c=mix(c,mix(fg,accent[id],smoothstep(.156,.176,txt)*.84),a.a*mask);
 }
 float crownMark=signet(vec2(pt.x-.116,.104-pt.y),.0208,aa);
 float bar=tickCode((pt-vec2(.851,.102))/vec2(.167,.043),float(id+3));
 c=mix(c,accent[id],max(crownMark,bar*.8)*mask);
 frag=vec4(c,1.);
}
`

export const cloak = `out vec4 frag;
uniform bool light;
const vec3 lightPaper=vec3(246.,244.,234.)/255.;
// Denser inks keep the pixel type legible against the warm light surface.
vec3 pigment(int id){
 if(id==0)return vec3(.395,.182,.666);
 if(id==1)return vec3(.184,.386,.054);
 if(id==2)return vec3(.018,.347,.606);
 if(id==3)return vec3(.678,.185,.069);
 return vec3(.012,.389,.391);
}
vec3 tint(int id){
 if(id==0)return vec3(.77,.57,1.);
 if(id==1)return vec3(.72,1.,.162);
 if(id==2)return vec3(.216,.82,1.);
 if(id==3)return vec3(1.,.284,.127);
 return vec3(.53,.98,.92);
}
float plane(vec2 p,vec2 start,vec2 span){
 if(min(p.x,p.y)<0.||max(p.x,p.y)>1.)return 0.;
 return textureLod(ink,(start+p*span)/vec2(2048,1536),0.).a;
}
void main(){
 vec2 uv=gl_FragCoord.xy/size;
 vec2 xy=vec2(uv.x,1.-uv.y);
 float k=t*TAU/3.,clock=mod(t,3.);
 int id=int(t/3.),next=(id+1)%5;
 float go=smoothstep(1.73,2.92,clock);
 vec3 accent=mix(tint(id),tint(next),go);
 vec3 pigmentColor=light?mix(pigment(id),pigment(next),go):accent;
 float scale=mobile?size.x*.71:size.y*.932;
 vec2 at=mobile?vec2(.5,.611):vec2(.724,.515);
 vec2 q=(uv-at)*size/scale;
 float r=length(q);
 float turn=atan(q.y,q.x);
 vec3 c=light?lightPaper:darkPaper;
 float wave=sin(go*PI);
 float rad=.451+.046*sin(3.*turn-k)+.032*cos(5.*turn+2.*k);
 float halo=bell(r,.461)*(.79+.21*rise(2.*turn+3.*k));
 vec2 grid=fract(q*68.)-.5;
 float moire=smoothstep(.23,.42,r)*(1.-smoothstep(.38,.74,r));
 float cells=bell(length(grid),.116)*moire*rise(3.*turn-2.*k+28.*r);
 // Confine the halo and grain to the sculpture so the outer edge meets the page exactly.
 vec2 edge=min(uv,1.-uv)*size/scale;
 float coverage=smoothstep(.0,.17,min(edge.x,edge.y))*(1.-smoothstep(.48,.78,r));
 float glow=halo*.176+.046*bell(r-rad,.116)*wave+.36*cells;
 float pulse=wave*(.13*bell(r-rad,.003)*rise(turn*23.-2.*k)+.017*bell(r*.7,.53));
 vec3 aura=light?(pigmentColor-lightPaper)*(glow*.82+pulse):accent*(accent*glow+pulse);
 c+=coverage*(aura+.024*grain(floor(gl_FragCoord.xy)));
 // Wordmark and changing feature line.
 float origin=mobile?.064:.056;
 float baseline=mobile?.715:.335;
 float unit=mobile?.61:.369;
 vec2 local=(xy-vec2(origin,baseline))*size/(unit*size.x);
 c=mix(c,light?vec3(.086):vec3(.985,.985,.967),plane(local*vec2(1.,2048./626.),vec2(0),vec2(2048,626)));
 float v=(clock-2.31)*1.61+local.x*.34-.155;
 float lift=(1.-smoothstep(.0,.33,abs(v)))*.023;
 float iy=768.+float(v<0.?id:next)*142.;
 float label=plane((local-vec2(0.,.366+lift))*vec2(1.,2048./140.),vec2(0.,iy-119.),vec2(2048,140));
 c=mix(c,pigmentColor,label*smoothstep(.0,.22,abs(v)));
 float unitY=size.x/size.y;
 vec2 mark=vec2(xy.x-origin-.025,((mobile?.071:.114)-xy.y)/unitY);
 float logo=signet(mark,mobile?.016:.0102,.67/size.x);
 c=mix(c,pigmentColor,logo);
 vec2 codeCenter=mobile?vec2(.838,.069):vec2(.358,.114);
 float readout=clock<2.31?float(id):float(next);
 float code=tickCode((xy-codeCenter)/(mobile?vec2(.18,.029):vec2(.069,.047)),readout+3.);
 c=mix(c,pigmentColor,code*.91);
 frag=vec4(c,1.);
}
`

export const blocksVertex = `layout(location=0) in vec3 point;
layout(location=1) in vec3 normal;
layout(location=2) in vec4 home;
layout(location=3) in vec4 die;
layout(location=4) in vec4 sky;
layout(location=5) in vec4 links;
layout(location=6) in vec4 vault;
layout(location=7) in vec4 launch;
layout(location=8) in vec4 kick;
out vec4 nextLaunch,nextKick;
uniform float elapsed,force;
uniform vec4 stroke;
out vec3 q,N,P;
flat out vec4 material;
vec4 pose(int i){
  if(i==0)return home;
  if(i==1)return die;
  if(i==2)return sky;
  if(i==3)return links;
  return vault;
}
vec3 turn(vec3 p,vec3 a){
 p.yz=rot(a.x)*p.yz;p.xz=rot(a.y)*p.xz;p.xy=rot(a.z)*p.xy;return p;
}
float pattern(int i,vec4 b,float k){
 if(i==0)return clamp(.51+.79*b.x+.37*b.y,0.,1.);
 if(i==1){
   if(b.z<0.)return .82;
   float logo=crown(b.xy/.092)+.13;
   if(logo<.0)return 1.;
   float outline=max(abs(b.x),abs(b.y));
   return .09+.25*rise(outline*48.-k*5.)+.28*step(.248,outline);
 }
 if(i==2)return .36+.58*rise(b.z*16.+b.y*3.8+1.6*sin(k));
 if(i==3)return .56+.44*sin(atan(b.y,b.x)*2.+k*3.);
 vec2 key=b.xy+vec2(0.,.153);
 if(length(key-vec2(0,.049))<.067||(abs(key.x)<.038&&key.y<.02&&key.y>-.112))return -.8;
 return b.w<.022?.99:.53+.34*rise(b.x*7.+b.y*9.-k*2.);
}
vec3 live(int i,vec4 b,float k,float rnd){
 vec3 v=b.xyz;
 if(i==0)v.z+=.023*sin(9.*v.x+4.*v.y-k*2.)+.013*sin(12.*v.y-2.*k);
 if(i==1){
   if(b.z<0.)v.z+=.012*sin(32.*(v.x+v.y)+k*3.);
   else v.z+=(crown(b.xy/.092)<-.13?.052:.007)*(.84+.16*cos(k*4.));
 }
 if(i==2){v.z+=.018*sin(18.*v.y-2.*k+v.x*7.);v.y+=.012*sin(v.x*12.+k*2.);}
 if(i==3){v.yz=rot(.49*sin(k))*v.yz;v.xy=rot(.49+.21*sin(k))*v.xy;}
 if(i==4&&b.w<.022){
   float amount=smoothstep(-.28,.58,cos(k-1.));
   v.y+=amount*.078*smoothstep(-.13,.14,v.x);
   v.xz=rot(-.35*amount)*(v.xz-vec2(.158,0))+vec2(.158,0);
 }
 return v;
}
void main(){
 int id=int(t/3.),next=(id+1)%5;
 float local=mod(t,3.);
 vec4 a=pose(id),b=pose(next);
 float seed=hash(vec2(float(gl_InstanceID),3.));
 float s=hash(vec2(float(gl_InstanceID),82.));
 float rank=.46*seed+.54*sat(.5+.83*a.x+.23*a.y);
 float u=smoothstep(1.68+.43*rank,2.54+.43*rank,local);
 float f=sin(u*PI);
 float k=t*(TAU/3.);
 vec3 start=live(id,a,k,seed),end=live(next,b,k,seed);
 vec3 center=mix(start,end,u);
 // A bent vortex with a leading and a trailing wave across the surface.
 float ang=atan(start.y,start.x)+s*1.18-.59+u*3.6;
 vec3 lane=vec3((.19+.31*seed)*vec2(cos(ang),sin(ang)),-.21+.48*s);
 center.xy=rot(u*TAU)*center.xy;
 center.xy*=1.-.48*f;
 center=mix(center,lane,f*.86);center.z+=.14*f*cos(u*5.+seed*9.);
 vec3 rig=vec3(.14+.116*sin(k),.27*cos(k*.6)+.18*f,.077*sin(k*.4));
 rig.y+=.28*f;
 float sizeUnit=mix(a.w,b.w,u);
 vec3 offset=point*.5*sizeUnit;
 float depthA=id==0?3.32:id==1?2.74:id==4&&a.w>.022?3.62:1.12;
 float depthB=next==0?3.32:next==1?2.74:next==4&&b.w>.022?3.62:1.12;
 offset.z*=mix(mix(depthA,depthB,u),1.,f);
 vec3 tumble=vec3(3.4*seed,4.*s,-2.1+seed*4.)*f;
 float scale=(mobile?size.x*.71:size.y*.932)*(1.-.132*sq(sin(PI*smoothstep(1.77,2.96,local))));
 vec2 at=mobile?vec2(.5,.611):vec2(.724,.515);
 vec3 target=turn(center,rig);
 vec3 pos=target;
 float age=elapsed-launch.w;
 if(age<1. && kick.z>0.){
   // A click ripples outward. The ripple and the small rebound both fit in one second.
   float life=sat((age-kick.w)/(1.-kick.w));
   float fly=1.-pow(1.-sat(life*3.6),3.);
   float pull=1.-smoothstep(.19,.84,life)-.092*bell(life-.835,.084)*(1.-smoothstep(.86,1.,life));
   vec3 peak=mix(target,launch.xyz,.48*smoothstep(.025,.21,length(kick.xyz)))+kick.xyz;
   pos=mix(target,mix(launch.xyz,peak,fly),pull);
   // Ease a throw into the space left around the sculpture, clear of the type.
   vec2 bounds=(mobile?vec2(.5,.31):vec2(.276,.485))*size/scale;
   vec2 deltaXY=pos.xy-target.xy;
   vec2 room=max(vec2(0.),bounds*(1.-pos.z/3.2)-.06-sign(deltaXY)*target.xy);
   vec2 excess=max(vec2(0.),abs(deltaXY)-.62*room);
   pos.xy-=sign(deltaXY)*excess*excess/(excess+.38*room+.0001);
   vec3 delta=pos-target;
   tumble+=vec3(-delta.y,delta.x,delta.z*(2.*seed-1.))*9.;
 }
 nextLaunch=launch;
 nextKick=kick;
 if(force!=0.){
   // Hit test the projected block against the whole swipe, including between frames.
   vec2 ray=pos.xy*3.2/(3.2-pos.z);
   vec2 segment=(stroke.zw-stroke.xy)*size/scale;
   vec2 d=ray-(stroke.xy-at)*size/scale;
   d-=segment*sat(dot(d,segment)/max(dot(segment,segment),.000001));
   bool burst=force<0.;
   float r=length(d);
   float radius=burst?.292:.106+.043*force;
   float weight=1.-smoothstep(.12*radius,radius,r);
   // Let the block clear the pointer before a continuous stroke can hit it again.
   if(weight>0. && (burst || kick.z==0. || age>.085)){
     vec2 radial=r>.001?d/r:vec2(cos(seed*TAU),sin(seed*TAU));
     vec2 push=segment/max(length(segment),.0001);
     vec2 aim=burst?radial:mix(radial,push,.72*force);
     float power=weight*(burst?clickTravel:.036+.158*force)*(.79+.39*s);
     nextLaunch=vec4(pos,elapsed);
     nextKick=vec4(power*vec3(aim,.45+seed*.69),burst?.42*r:0.);
   }
 }
 vec3 world=pos+turn(turn(offset,tumble),rig);
 N=turn(turn(normal,tumble),rig);
 P=world;q=point;
 float m=mix(pattern(id,a,k),pattern(next,b,k),u);
 material=vec4(m,seed,float(id),u);
 vec2 screen=at+world.xy*(scale/size)*3.2/(3.2-world.z);
 gl_Position=vec4(2.*screen-1.,-world.z,1.);
}
`

export const blocksFragment = `in vec3 q,N,P;
flat in vec4 material;
out vec4 frag;
vec3 palette(int i,float f){
 if(i==0){
   vec3 a=mix(vec3(.22,.075,.96),vec3(.73,.267,1.),smoothstep(.04,.58,f));
   return mix(a,vec3(1.,.65,.922),smoothstep(.49,.99,f));
 }
 if(i==1)return mix(vec3(.028,.156,.118),vec3(.65,1.,.097),smoothstep(.0,.99,f));
 if(i==2)return mix(vec3(.048,.211,.91),vec3(.68,.976,1.),f);
 if(i==3)return mix(vec3(1.,.045,.14),vec3(1.,.734,.052),f);
 return mix(vec3(.08,.39,.48),vec3(.783,1.,.95),f);
}
void main(){
 int id=int(material.z+.1);
 float seed=material.y,f=material.x,u=material.w;
 vec3 n=normalize(N);
 float k=t*TAU/3.;
 vec3 view=normalize(vec3(0.,0.,3.2)-P);
 vec3 r=reflect(-view,n);
 vec3 base=mix(palette(id,f),palette((id+1)%5,f),u);
 float face=max(0.,dot(n,view));
 float v=.62*r.x+.48*r.y+.22*r.z+P.x*.82+P.y*1.18+.27*P.z+.19*sin(k);
 float sheet=.74*bell(v-.18,.103)+.66*bell(v+.394,.048)+.4*bell(v-.52,.032);
 float foil=.27*rise(v*20.+k)*rise(v*46.+k*.60);
 float scan=bell(P.x+.48*P.y-.71*sin(k),.023);
 float v2=.77*r.y-.82*r.x+.56*P.y;
 float rim=pow(1.-face,2.);
 float spec=bell(v2-.3,.05)+.22*bell(v2+.45,.15);
 float line=1.-smoothstep(.0,.05,abs(abs(q.x)-.834)*1.2);
 vec3 col=base*(.28+.57*face+.47*rim+.58*sheet+.43*foil+.09*line)*(.67+.41*seed);
 col+=vec3(.81,.89,1.)*(sheet*.60+.52*spec+.37*scan+.11*rim+.12*foil);
 col*=.75+.25*rise(v*12.+k*2.);
 if(f<0.)col*=.091;
 else col*=mix(id==1?.69:1.,((id+1)%5)==1?.69:1.,u)+smoothstep(.6,.81,f)*.16;

 float faceted=1.-step(.995,max(max(abs(q.x),abs(q.y)),abs(q.z)));
 col+=faceted*(.091+.35*spec);
 float sparkle=smoothstep(.954,.989,seed)*bell(P.y*2.+sin(k*2.)+.14,.057);
 col+=sparkle;
 frag=vec4(col+grain(gl_FragCoord.xy)*.031,1.);
}
`
