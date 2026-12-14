shader_type sky;


float hash21(vec2 uv) {
    vec3 p=fract(vec3(uv.xyx)*vec3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}
float cloud_noise(vec2 p) {
    vec2 cell=floor(p);
    vec2 f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash21(cell),hash21(cell+vec2(1,0)),f.x),
               mix(hash21(cell+vec2(0,1)),hash21(cell+1.),f.x),f.y);
}
// Rectangular cloud banks and a banded summer sky. No panorama or sprites.
void sky() {
    float h=max(0.,EYEDIR.y);
    float band=floor(h*29.)/29.;
    vec3 blue=mix(vec3(1.,.936,.801),vec3(.616,.86,.971),smoothstep(0.,.165,band));
    blue=mix(blue,vec3(.21,.58,.907),smoothstep(.04,.61,band));
    vec2 uv=EYEDIR.xz*vec2(1.65,1.34)/(h+.215);
    vec2 snapped=floor(uv*14.)/14.;
    float coverage=cloud_noise(snapped)*.8+cloud_noise(snapped*2.9+41.)*.2;
    vec3 cloud=mix(vec3(.835,.911,.99),vec3(1.,.993,.92),step(.696,coverage));
    vec3 sky=mix(blue,cloud,step(.635,coverage)*smoothstep(.045,.17,h));
    // Illustrative, non-interactive horizon beyond the campus survey. Keep the
    // silhouettes below the campus rooftops and out of the orthographic map.
    float az=atan(EYEDIR.z,EYEDIR.x)/6.2831853+.5;
    float y=floor(EYEDIR.y*194.);
    float u=floor(az*1216.);
    float tower=floor(u/8.);
    float district=cloud_noise(vec2(floor(az*152.)*.14,12.));
    float roof=floor((3.+hash21(vec2(tower,9.))*17.)*(.43+district));
    roof+=step(abs(mod(u,8.)-3.),1.)*step(.53,hash21(vec2(tower,7.)))*2.;
    if(y<roof){
        float side=step(5.,mod(u,8.));
        float light=step(.5,mod(y,2.))*step(.5,mod(u,2.));
        sky=mix(vec3(.69,.815,.858),vec3(.79,.87,.89),side)+light*.035;
    }
    float tree=floor(2.+cloud_noise(vec2(u*.19,7.))*5.+hash21(vec2(floor(u*.33),2.))*2.);
    if(y<tree) sky=mix(vec3(.38,.635,.575),vec3(.577,.775,.666),step(3.,y));
    if(y<0.) sky=mix(vec3(.49,.67,.372),vec3(.695,.806,.545),clamp((y+25.)*.04,0.,1.));
    COLOR=sky;
}
